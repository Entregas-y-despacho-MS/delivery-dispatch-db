-- Record of a vehicle failure as it happened: the real moment, the plate, type and severity of that moment,
-- and the route it happened on. It feeds the failures-per-exposure indicator, so it keeps what the numerator
-- needs even if the vehicle or the incident catalog change later. There is no kilometre column: exposure is
-- measured in vehicle operating days (vehicle_operating_days), never in invented distance.
-- Append-only: no updated_at. The only change allowed is voiding an event once (duplicate, wrong class), and
-- the corrected event is a new row. DELETE only with app.allow_event_purge = 'on' (test cleanup).
-- Lives in the dispatch group because it points to route_batches and route_manifests.
CREATE TABLE IF NOT EXISTS vehicle_failure_events (
    vehicle_failure_event_id     SERIAL,
    event_uuid                   UUID            NOT NULL,                  -- identity of the event, set by whoever reports it; the same failure reported twice carries the same one
    vehicle_id                   INT             NOT NULL,                  -- vehicle that failed
    vehicle_maintenance_id       INT,                                       -- maintenance record opened for this failure, if there is one
    dispatch_incident_id         UUID,                                      -- driver's incident report of the same failure, if there is one
    vehicle_incident_type_id     INT             NOT NULL,                  -- incident type chosen when it was reported
    route_batch_id               INT,                                       -- route the vehicle was running; NULL = not during an operation
    route_manifest_id            INT,                                       -- manifest in force on that route when it was reported
    driver_id                    INT,                                       -- driver of the route at that moment; NULL when there was no route
    recorded_by_user_id          INT,                                       -- user who registered it; NULL if the system did
    plate_snapshot               VARCHAR(15)     NOT NULL,                  -- plate at the moment of the failure
    vehicle_type_snapshot        VARCHAR(50)     NOT NULL,                  -- vehicle type at the moment of the failure
    incident_type_code_snapshot  VARCHAR(30)     NOT NULL,                  -- code of the incident type at that moment
    severity_snapshot            VARCHAR(20)     NOT NULL,                  -- minor | moderate | critical, as the type had it at that moment
    classification               VARCHAR(25)     NOT NULL,                  -- mechanical_breakdown | accident | routine_maintenance: only the first counts as a failure
    occurred_at                  TIMESTAMPTZ     NOT NULL,                  -- real moment of the failure; no default on purpose, never the creation date
    reported_at                  TIMESTAMPTZ     NOT NULL DEFAULT NOW(),    -- moment the system registered it
    voided_at                    TIMESTAMPTZ,                               -- set once when the event is discarded; NULL = valid
    voided_by_user_id            INT,                                       -- who discarded it
    void_reason                  VARCHAR(500),                              -- why it was discarded
    PRIMARY KEY (vehicle_failure_event_id),
    FOREIGN KEY (vehicle_id)               REFERENCES vehicles(vehicle_id)                               ON DELETE RESTRICT,
    FOREIGN KEY (vehicle_maintenance_id)   REFERENCES vehicle_maintenances(vehicle_maintenance_id)       ON DELETE RESTRICT,
    FOREIGN KEY (dispatch_incident_id)     REFERENCES dispatch_incidents(dispatch_incident_id)           ON DELETE RESTRICT,
    FOREIGN KEY (vehicle_incident_type_id) REFERENCES vehicle_incident_types(vehicle_incident_type_id)   ON DELETE RESTRICT,
    FOREIGN KEY (route_batch_id)           REFERENCES route_batches(route_batch_id)                      ON DELETE RESTRICT,
    FOREIGN KEY (route_manifest_id)        REFERENCES route_manifests(route_manifest_id)                 ON DELETE RESTRICT,
    FOREIGN KEY (driver_id)                REFERENCES users(user_id)                                     ON DELETE RESTRICT,
    FOREIGN KEY (recorded_by_user_id)      REFERENCES users(user_id)                                     ON DELETE RESTRICT,
    FOREIGN KEY (voided_by_user_id)        REFERENCES users(user_id)                                     ON DELETE RESTRICT,
    CONSTRAINT chk_vehicle_failure_events_severity       CHECK (severity_snapshot IN ('minor', 'moderate', 'critical')),
    CONSTRAINT chk_vehicle_failure_events_classification CHECK (classification IN ('mechanical_breakdown', 'accident', 'routine_maintenance')),
    CONSTRAINT chk_vehicle_failure_events_route          CHECK ((driver_id IS NULL AND route_manifest_id IS NULL) OR route_batch_id IS NOT NULL),
    CONSTRAINT chk_vehicle_failure_events_void           CHECK ((voided_at IS NULL) = (void_reason IS NULL)
                                                            AND (void_reason IS NULL OR btrim(void_reason) <> '')
                                                            AND (voided_at IS NOT NULL OR voided_by_user_id IS NULL))
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_failure_events_event_uuid ON vehicle_failure_events(event_uuid);
-- A maintenance or an incident report backs one valid event; a voided one frees it for the corrected event.
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_failure_events_maintenance ON vehicle_failure_events(vehicle_maintenance_id)
    WHERE vehicle_maintenance_id IS NOT NULL AND voided_at IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_failure_events_incident ON vehicle_failure_events(dispatch_incident_id)
    WHERE dispatch_incident_id IS NOT NULL AND voided_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_vehicle_occurred ON vehicle_failure_events(vehicle_id, occurred_at);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_occurred_at      ON vehicle_failure_events(occurred_at);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_incident_type_id ON vehicle_failure_events(vehicle_incident_type_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_route_batch_id   ON vehicle_failure_events(route_batch_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_route_manifest_id ON vehicle_failure_events(route_manifest_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_driver_id        ON vehicle_failure_events(driver_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_recorded_by      ON vehicle_failure_events(recorded_by_user_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_voided_by        ON vehicle_failure_events(voided_by_user_id);
-- The partial unique indexes above skip voided rows, so the two FKs also get a plain index.
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_maintenance_id   ON vehicle_failure_events(vehicle_maintenance_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_failure_events_incident_id      ON vehicle_failure_events(dispatch_incident_id);

CREATE OR REPLACE FUNCTION fn_vehicle_failure_events_only_void() RETURNS TRIGGER AS $$
BEGIN
    IF OLD.voided_at IS NOT NULL
       OR NEW.voided_at IS NULL
       OR (to_jsonb(NEW) - ARRAY['voided_at', 'voided_by_user_id', 'void_reason'])
          IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['voided_at', 'voided_by_user_id', 'void_reason']) THEN
        RAISE EXCEPTION 'vehicle_failure_events is append-only: the only change allowed is voiding an event once';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION fn_vehicle_failure_events_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'vehicle_failure_events is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_vehicle_failure_events_only_void ON vehicle_failure_events;
CREATE TRIGGER trg_vehicle_failure_events_only_void
    BEFORE UPDATE ON vehicle_failure_events
    FOR EACH ROW EXECUTE FUNCTION fn_vehicle_failure_events_only_void();

DROP TRIGGER IF EXISTS trg_vehicle_failure_events_prevent_delete ON vehicle_failure_events;
CREATE TRIGGER trg_vehicle_failure_events_prevent_delete
    BEFORE DELETE ON vehicle_failure_events
    FOR EACH ROW EXECUTE FUNCTION fn_vehicle_failure_events_prevent_delete();

-- One row per vehicle and Bolivia day on which the vehicle really operated: the route it ran was started.
-- It is the denominator of the failures-per-100-vehicle-days indicator. A vehicle reassigned during the day
-- gets its own row the first time it starts operating; a vehicle with no rows has no exposure (N/D, never 0).
-- Append-only: no updated_at, rows never change. DELETE only with app.allow_event_purge = 'on'.
-- Lives in the dispatch group because it points to route_batches.
CREATE TABLE IF NOT EXISTS vehicle_operating_days (
    vehicle_operating_day_id  SERIAL,
    vehicle_id                INT             NOT NULL,                  -- vehicle that operated
    shift_date                DATE            NOT NULL,                  -- Bolivia day of the route (route_batches.shift_date)
    route_batch_id            INT             NOT NULL,                  -- route that put the vehicle into operation that day
    first_started_at          TIMESTAMPTZ     NOT NULL,                  -- real moment the vehicle started operating that day
    reconstructed             BOOLEAN         NOT NULL DEFAULT FALSE,    -- TRUE when rebuilt from older manifests, not captured when it happened
    created_at                TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (vehicle_operating_day_id),
    FOREIGN KEY (vehicle_id)     REFERENCES vehicles(vehicle_id)           ON DELETE RESTRICT,
    FOREIGN KEY (route_batch_id) REFERENCES route_batches(route_batch_id)  ON DELETE RESTRICT
);

-- A vehicle counts once per day, however many routes or reassignments it went through.
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicle_operating_days_vehicle_date ON vehicle_operating_days(vehicle_id, shift_date);
CREATE INDEX IF NOT EXISTS idx_vehicle_operating_days_shift_date     ON vehicle_operating_days(shift_date);
CREATE INDEX IF NOT EXISTS idx_vehicle_operating_days_route_batch_id ON vehicle_operating_days(route_batch_id);

CREATE OR REPLACE FUNCTION fn_vehicle_operating_days_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'vehicle_operating_days is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION fn_vehicle_operating_days_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'vehicle_operating_days is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_vehicle_operating_days_prevent_update ON vehicle_operating_days;
CREATE TRIGGER trg_vehicle_operating_days_prevent_update
    BEFORE UPDATE ON vehicle_operating_days
    FOR EACH ROW EXECUTE FUNCTION fn_vehicle_operating_days_prevent_update();

DROP TRIGGER IF EXISTS trg_vehicle_operating_days_prevent_delete ON vehicle_operating_days;
CREATE TRIGGER trg_vehicle_operating_days_prevent_delete
    BEFORE DELETE ON vehicle_operating_days
    FOR EACH ROW EXECUTE FUNCTION fn_vehicle_operating_days_prevent_delete();

-- Backfill: a vehicle operated on a day when a route that had it was started. Only 'started' manifests say so
-- with a real moment; routes started before manifests existed, and reassignments after the start (a 'revised'
-- manifest), are not guessed. Running it again adds nothing.
INSERT INTO vehicle_operating_days (vehicle_id, shift_date, route_batch_id, first_started_at, reconstructed)
SELECT DISTINCT ON (m.vehicle_id, b.shift_date)
       m.vehicle_id, b.shift_date, m.route_batch_id, m.created_at, TRUE
  FROM route_manifests m
  JOIN route_batches b ON b.route_batch_id = m.route_batch_id
 WHERE m.kind = 'started' AND m.vehicle_id IS NOT NULL
 ORDER BY m.vehicle_id, b.shift_date, m.created_at, m.route_manifest_id
ON CONFLICT DO NOTHING;
