-- One row per vehicle and Bolivia day on which the vehicle really operated: the route it ran was started.
-- It is the denominator of the failures-per-100-vehicle-days indicator. A vehicle reassigned during the day
-- gets its own row the first time it starts operating; a vehicle with no rows has no exposure (N/D, never 0).
-- Append-only: no updated_at, rows never change. DELETE only with app.allow_event_purge = 'on'.
-- Lives in the dispatch group because it points to route_batches.
CREATE TABLE vehicle_operating_days (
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
CREATE UNIQUE INDEX uq_vehicle_operating_days_vehicle_date ON vehicle_operating_days(vehicle_id, shift_date);
CREATE INDEX idx_vehicle_operating_days_shift_date     ON vehicle_operating_days(shift_date);
CREATE INDEX idx_vehicle_operating_days_route_batch_id ON vehicle_operating_days(route_batch_id);

CREATE FUNCTION fn_vehicle_operating_days_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'vehicle_operating_days is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE FUNCTION fn_vehicle_operating_days_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'vehicle_operating_days is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_vehicle_operating_days_prevent_update
    BEFORE UPDATE ON vehicle_operating_days
    FOR EACH ROW EXECUTE FUNCTION fn_vehicle_operating_days_prevent_update();

CREATE TRIGGER trg_vehicle_operating_days_prevent_delete
    BEFORE DELETE ON vehicle_operating_days
    FOR EACH ROW EXECUTE FUNCTION fn_vehicle_operating_days_prevent_delete();
