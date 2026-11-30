-- Confirmed cause of a late delivery: who was responsible for missing the promise, said by a person, never inferred.
-- Each confirmation is a new row and the last one of a delivery is the one in force ('unattributed' takes a confirmation
-- back), so every change keeps who made it, when and why. Append-only: no updated_at.
CREATE TABLE dispatch_delay_causes (
    dispatch_delay_cause_id    SERIAL,
    dispatch_id                INT             NOT NULL,                   -- late delivery
    dispatch_promise_event_id  INT             NOT NULL,                   -- the measured promise that was missed
    driver_id                  INT             NOT NULL,                   -- driver who held the delivery when that promise expired
    confirmed_by_user_id       INT             NOT NULL,                   -- coordinator or supervisor who confirmed
    cause                      VARCHAR(30)     NOT NULL,                   -- driver_controllable | impossible_route | vehicle_failure | customer_change | force_majeure | other_external | unattributed
    reason                     VARCHAR(500)    NOT NULL,                   -- why that cause
    confirmed_at               TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (dispatch_delay_cause_id),
    FOREIGN KEY (dispatch_id)               REFERENCES dispatches(dispatch_id)                              ON DELETE CASCADE,
    FOREIGN KEY (dispatch_promise_event_id) REFERENCES dispatch_promise_events(dispatch_promise_event_id)    ON DELETE CASCADE,
    FOREIGN KEY (driver_id)                 REFERENCES users(user_id)                                        ON DELETE RESTRICT,
    FOREIGN KEY (confirmed_by_user_id)      REFERENCES users(user_id)                                        ON DELETE RESTRICT,
    CONSTRAINT chk_dispatch_delay_causes_cause  CHECK (cause IN ('driver_controllable', 'impossible_route', 'vehicle_failure', 'customer_change', 'force_majeure', 'other_external', 'unattributed')),
    CONSTRAINT chk_dispatch_delay_causes_reason CHECK (btrim(reason) <> '')
);

CREATE INDEX idx_dispatch_delay_causes_dispatch_id          ON dispatch_delay_causes(dispatch_id, dispatch_delay_cause_id);
CREATE INDEX idx_dispatch_delay_causes_promise_event_id     ON dispatch_delay_causes(dispatch_promise_event_id);
CREATE INDEX idx_dispatch_delay_causes_driver_id            ON dispatch_delay_causes(driver_id);
CREATE INDEX idx_dispatch_delay_causes_confirmed_by_user_id ON dispatch_delay_causes(confirmed_by_user_id);
