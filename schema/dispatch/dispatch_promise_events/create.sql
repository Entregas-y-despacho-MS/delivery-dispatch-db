-- Append-only history of the delivery promise (the committed window) and of the cancellation of a
-- promised delivery, so a past cohort can be rebuilt without reading the current state of `dispatches`.
-- No updated_at: a recorded event never changes. A trigger blocks UPDATE; DELETE only happens through
-- the cascade of the dispatch (or of its reschedule).
CREATE TABLE dispatch_promise_events (
    dispatch_promise_event_id  SERIAL,
    dispatch_id                INT             NOT NULL,                 -- delivery the event belongs to
    dispatch_reschedule_id     INT,                                      -- reschedule that changed the window, if one did
    actor_user_id              INT,                                      -- user who executed the change; NULL if system or customer
    event_type                 VARCHAR(10)     NOT NULL,                 -- promised | cancelled
    source                     VARCHAR(30)     NOT NULL,                 -- operation that produced the event
    requested_by               VARCHAR(20),                              -- who asked for it: customer | coordinator | system; NULL = not known
    window_start               TIMESTAMPTZ,                              -- promised window (only for 'promised')
    window_end                 TIMESTAMPTZ,                              -- promised window (only for 'promised')
    effective_at               TIMESTAMPTZ     NOT NULL,                 -- moment from which the promise rules, or of the cancellation
    reconstructed              BOOLEAN         NOT NULL DEFAULT FALSE,   -- TRUE when rebuilt from older logs, not captured when it happened
    created_at                 TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (dispatch_promise_event_id),
    FOREIGN KEY (dispatch_id)            REFERENCES dispatches(dispatch_id)                       ON DELETE CASCADE,
    FOREIGN KEY (dispatch_reschedule_id) REFERENCES dispatch_reschedules(dispatch_reschedule_id)  ON DELETE CASCADE,
    FOREIGN KEY (actor_user_id)          REFERENCES users(user_id)                                ON DELETE RESTRICT,
    CONSTRAINT chk_dispatch_promise_events_event_type CHECK (event_type IN ('promised', 'cancelled')),
    CONSTRAINT chk_dispatch_promise_events_source CHECK (
        (event_type = 'promised'  AND source IN ('approval', 'coordinator_reschedule', 'customer_reschedule', 'system_reschedule', 'route_shift', 'previous_window'))
     OR (event_type = 'cancelled' AND source IN ('coordinator_cancellation', 'order_cancellation'))
    ),
    CONSTRAINT chk_dispatch_promise_events_requested_by CHECK (requested_by IN ('customer', 'coordinator', 'system')),
    CONSTRAINT chk_dispatch_promise_events_window CHECK (
        (event_type = 'promised'  AND window_start IS NOT NULL AND window_end IS NOT NULL AND window_end >= window_start)
     OR (event_type = 'cancelled' AND window_start IS NULL AND window_end IS NULL)
    )
);

CREATE INDEX idx_dispatch_promise_events_dispatch_effective ON dispatch_promise_events(dispatch_id, effective_at, dispatch_promise_event_id);
CREATE INDEX idx_dispatch_promise_events_dispatch_reschedule_id ON dispatch_promise_events(dispatch_reschedule_id);
CREATE INDEX idx_dispatch_promise_events_actor_user_id ON dispatch_promise_events(actor_user_id);
-- A delivery is cancelled once: `cancelled` is terminal.
CREATE UNIQUE INDEX uq_dispatch_promise_events_cancellation ON dispatch_promise_events(dispatch_id) WHERE event_type = 'cancelled';

-- One row per promised delivery: the promise it is measured against. A later window replaces the previous
-- one only if it was set on or before the previous one expired; once a promise expires it stays measured.
CREATE VIEW dispatch_measured_promises AS
WITH promised AS (
    SELECT p.*,
           LEAD(p.effective_at) OVER w AS replaced_at,
           ROW_NUMBER()         OVER w AS position
      FROM dispatch_promise_events p
     WHERE p.event_type = 'promised'
    WINDOW w AS (PARTITION BY p.dispatch_id ORDER BY p.effective_at, p.dispatch_promise_event_id)
), measured AS (
    SELECT DISTINCT ON (dispatch_id) *
      FROM promised
     WHERE replaced_at IS NULL OR replaced_at > window_end
     ORDER BY dispatch_id, position
), history AS (
    SELECT dispatch_id,
           COUNT(*) FILTER (WHERE event_type = 'promised')::int AS promise_count,
           BOOL_OR(reconstructed) AS has_reconstructed_events
      FROM dispatch_promise_events
     GROUP BY dispatch_id
)
SELECT m.dispatch_id,
       m.dispatch_promise_event_id,
       m.window_start,
       m.window_end,
       m.source,
       m.requested_by,
       h.promise_count,
       h.has_reconstructed_events,
       m.replaced_at IS NOT NULL AS replaced_after_expiry,
       c.effective_at            AS cancelled_at,
       c.source                  AS cancellation_source,
       c.requested_by            AS cancellation_requested_by,
       COALESCE(c.effective_at <= m.window_end, FALSE) AS excluded_by_cancellation
  FROM measured m
  JOIN history h ON h.dispatch_id = m.dispatch_id
  LEFT JOIN dispatch_promise_events c ON c.dispatch_id = m.dispatch_id AND c.event_type = 'cancelled';
