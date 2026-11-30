-- Confirmed cause of a late delivery: who was responsible for missing the promise, said by a person, never inferred.
-- Each confirmation is a new row and the last one of a delivery is the one in force ('unattributed' takes a confirmation
-- back), so every change keeps who made it, when and why. Append-only: no updated_at.
CREATE TABLE IF NOT EXISTS dispatch_delay_causes (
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

CREATE INDEX IF NOT EXISTS idx_dispatch_delay_causes_dispatch_id          ON dispatch_delay_causes(dispatch_id, dispatch_delay_cause_id);
CREATE INDEX IF NOT EXISTS idx_dispatch_delay_causes_promise_event_id     ON dispatch_delay_causes(dispatch_promise_event_id);
CREATE INDEX IF NOT EXISTS idx_dispatch_delay_causes_driver_id            ON dispatch_delay_causes(driver_id);
CREATE INDEX IF NOT EXISTS idx_dispatch_delay_causes_confirmed_by_user_id ON dispatch_delay_causes(confirmed_by_user_id);

CREATE OR REPLACE FUNCTION fn_dispatch_delay_causes_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'dispatch_delay_causes is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

-- A row only goes away with its delivery or its promise (the cascade runs once they are gone), or in a test cleanup.
CREATE OR REPLACE FUNCTION fn_dispatch_delay_causes_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on'
       OR NOT EXISTS (SELECT 1 FROM dispatches d WHERE d.dispatch_id = OLD.dispatch_id)
       OR NOT EXISTS (SELECT 1 FROM dispatch_promise_events p WHERE p.dispatch_promise_event_id = OLD.dispatch_promise_event_id) THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'dispatch_delay_causes is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_dispatch_delay_causes_prevent_update ON dispatch_delay_causes;
CREATE TRIGGER trg_dispatch_delay_causes_prevent_update
    BEFORE UPDATE ON dispatch_delay_causes
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_delay_causes_prevent_update();

DROP TRIGGER IF EXISTS trg_dispatch_delay_causes_prevent_delete ON dispatch_delay_causes;
CREATE TRIGGER trg_dispatch_delay_causes_prevent_delete
    BEFORE DELETE ON dispatch_delay_causes
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_delay_causes_prevent_delete();

-- The inspection alert is per plate: the vehicle is part of the subject of kpi_event_count only. The new index has one more
-- column than the old one, so no open alert can violate it.
DROP INDEX IF EXISTS uq_operational_alerts_open_subject;
CREATE UNIQUE INDEX uq_operational_alerts_open_subject
    ON operational_alerts(kind, COALESCE(zone_id, -1), COALESCE(dispatch_id, -1), COALESCE(driver_id, -1), COALESCE(kpi_id, -1),
                          COALESCE(CASE WHEN kind = 'kpi_event_count' THEN vehicle_id END, -1))
    WHERE status = 'open';

-- The same vehicle cannot have two valid failures at the same instant: that is one failure reported twice.
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_failure_events_vehicle_instant ON vehicle_failure_events(vehicle_id, occurred_at)
    WHERE voided_at IS NULL;
