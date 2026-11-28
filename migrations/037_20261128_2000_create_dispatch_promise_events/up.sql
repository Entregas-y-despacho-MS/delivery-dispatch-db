-- Append-only history of the delivery promise (the committed window) and of the cancellation of a
-- promised delivery, so a past cohort can be rebuilt without reading the current state of `dispatches`.
-- No updated_at: a recorded event never changes. A trigger blocks UPDATE; DELETE only happens through
-- the cascade of the dispatch (or of its reschedule).
CREATE TABLE IF NOT EXISTS dispatch_promise_events (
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

CREATE INDEX IF NOT EXISTS idx_dispatch_promise_events_dispatch_effective ON dispatch_promise_events(dispatch_id, effective_at, dispatch_promise_event_id);
CREATE INDEX IF NOT EXISTS idx_dispatch_promise_events_dispatch_reschedule_id ON dispatch_promise_events(dispatch_reschedule_id);
CREATE INDEX IF NOT EXISTS idx_dispatch_promise_events_actor_user_id ON dispatch_promise_events(actor_user_id);
-- A delivery is cancelled once: `cancelled` is terminal.
CREATE UNIQUE INDEX IF NOT EXISTS uq_dispatch_promise_events_cancellation ON dispatch_promise_events(dispatch_id) WHERE event_type = 'cancelled';

-- One row per promised delivery: the promise it is measured against. A later window replaces the previous
-- one only if it was set on or before the previous one expired; once a promise expires it stays measured.
CREATE OR REPLACE VIEW dispatch_measured_promises AS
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

CREATE OR REPLACE FUNCTION fn_dispatch_promise_events_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'dispatch_promise_events is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_dispatch_promise_events_prevent_update ON dispatch_promise_events;
CREATE TRIGGER trg_dispatch_promise_events_prevent_update
    BEFORE UPDATE ON dispatch_promise_events
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_promise_events_prevent_update();

-- Backfill from the logs that already exist. Only for deliveries with no history yet, so running this
-- twice adds nothing. Whatever the logs cannot tell is left out: no window is invented.
WITH pending AS (
    SELECT d.dispatch_id, d.created_at, d.promise_notified_at
      FROM dispatches d
      JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id AND t.name = 'delivery'
     WHERE NOT EXISTS (SELECT 1 FROM dispatch_promise_events x WHERE x.dispatch_id = d.dispatch_id)
), approvals AS (
    SELECT e.dispatch_id, NULL::int AS dispatch_reschedule_id, e.actor_user_id,
           'approval'::text AS source, 'coordinator'::text AS requested_by,
           (e.metadata->>'scheduledWindowStart')::timestamptz AS window_start,
           (e.metadata->>'scheduledWindowEnd')::timestamptz AS window_end,
           e.created_at AS effective_at, 1 AS kind_order, e.dispatch_event_id AS source_id
      FROM dispatch_events e
      JOIN pending p ON p.dispatch_id = e.dispatch_id
     WHERE e.event_type = 'promise_approved'
       AND e.metadata->>'scheduledWindowStart' IS NOT NULL AND e.metadata->>'scheduledWindowEnd' IS NOT NULL
), reschedules AS (
    SELECT r.dispatch_id, r.dispatch_reschedule_id, r.rescheduled_by AS actor_user_id,
           r.rescheduled_by_type || '_reschedule' AS source, r.rescheduled_by_type::text AS requested_by,
           r.new_window_start AS window_start, r.new_window_end AS window_end,
           r.created_at AS effective_at, 2 AS kind_order, r.dispatch_reschedule_id AS source_id
      FROM dispatch_reschedules r
      JOIN pending p ON p.dispatch_id = r.dispatch_id
     WHERE r.new_window_start IS NOT NULL AND r.new_window_end IS NOT NULL
), first_reschedule AS (
    SELECT DISTINCT ON (r.dispatch_id) r.dispatch_id, r.previous_window_start, r.previous_window_end, r.created_at
      FROM dispatch_reschedules r
      JOIN pending p ON p.dispatch_id = r.dispatch_id
     WHERE r.previous_window_start IS NOT NULL AND r.previous_window_end IS NOT NULL
     ORDER BY r.dispatch_id, r.created_at, r.dispatch_reschedule_id
), originals AS (
    -- A delivery rescheduled before approvals were logged: the replaced window was a promise. The moment
    -- it started is unknown, so the first notice (or the creation) stands in for it.
    SELECT f.dispatch_id, NULL::int AS dispatch_reschedule_id, NULL::int AS actor_user_id,
           'previous_window'::text AS source, NULL::text AS requested_by,
           f.previous_window_start AS window_start, f.previous_window_end AS window_end,
           LEAST(COALESCE(p.promise_notified_at, p.created_at), f.created_at) AS effective_at, 0 AS kind_order, 0 AS source_id
      FROM first_reschedule f
      JOIN pending p ON p.dispatch_id = f.dispatch_id
     WHERE NOT EXISTS (SELECT 1 FROM approvals a WHERE a.dispatch_id = f.dispatch_id AND a.effective_at <= f.created_at)
), candidates AS (
    SELECT * FROM originals UNION ALL SELECT * FROM approvals UNION ALL SELECT * FROM reschedules
), ordered AS (
    SELECT c.*,
           LAG(c.window_start) OVER w AS last_start,
           LAG(c.window_end)   OVER w AS last_end
      FROM candidates c
     WHERE c.window_end >= c.window_start
    WINDOW w AS (PARTITION BY c.dispatch_id ORDER BY c.effective_at, c.kind_order, c.source_id)
), promises AS (
    -- Approving again the same window is not a new promise.
    SELECT * FROM ordered
     WHERE last_start IS DISTINCT FROM window_start OR last_end IS DISTINCT FROM window_end
), cancellations AS (
    SELECT DISTINCT ON (e.dispatch_id) e.dispatch_id, e.actor_user_id,
           CASE WHEN e.metadata ? 'source' THEN 'order_cancellation' ELSE 'coordinator_cancellation' END AS source,
           COALESCE((e.metadata->>'cancelledAt')::timestamptz, e.created_at) AS effective_at
      FROM dispatch_events e
     WHERE e.event_type = 'status_changed'
       AND (e.metadata->>'status' = 'cancelled' OR e.metadata->>'to' = 'cancelled')
       AND EXISTS (SELECT 1 FROM promises x WHERE x.dispatch_id = e.dispatch_id)
     ORDER BY e.dispatch_id, e.created_at, e.dispatch_event_id
)
INSERT INTO dispatch_promise_events (
    dispatch_id, dispatch_reschedule_id, actor_user_id, event_type, source, requested_by,
    window_start, window_end, effective_at, reconstructed)
SELECT dispatch_id, dispatch_reschedule_id, actor_user_id, event_type, source, requested_by,
       window_start, window_end, effective_at, TRUE
  FROM (
        SELECT dispatch_id, dispatch_reschedule_id, actor_user_id, 'promised' AS event_type, source, requested_by,
               window_start, window_end, effective_at, kind_order, source_id
          FROM promises
         UNION ALL
        SELECT dispatch_id, NULL, actor_user_id, 'cancelled', source, NULL, NULL, NULL, effective_at, 3, 0
          FROM cancellations
       ) AS rebuilt
 ORDER BY dispatch_id, effective_at, kind_order, source_id;
