-- planning_cutoffs: which rules the cutoff ran under and when its state was read. Rows from before this
-- migration keep all four columns NULL: that is "not versioned, cannot be rebuilt" (never inferred from today's
-- settings). ADD COLUMN does not fire the append-only UPDATE trigger, so no old row is rewritten.
ALTER TABLE planning_cutoffs
    ADD COLUMN IF NOT EXISTS snapshot_at                   TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS route_cutoff_time_version_id  INT REFERENCES route_cutoff_time_versions(route_cutoff_time_version_id) ON DELETE RESTRICT,
    ADD COLUMN IF NOT EXISTS eligibility_rule_version      INT,
    ADD COLUMN IF NOT EXISTS eligibility_window_minutes    INT;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_planning_cutoffs_rule_snapshot') THEN
        ALTER TABLE planning_cutoffs ADD CONSTRAINT chk_planning_cutoffs_rule_snapshot CHECK (
            (snapshot_at IS NULL AND route_cutoff_time_version_id IS NULL
                AND eligibility_rule_version IS NULL AND eligibility_window_minutes IS NULL)
            OR (snapshot_at IS NOT NULL AND route_cutoff_time_version_id IS NOT NULL
                AND eligibility_rule_version IS NOT NULL AND eligibility_window_minutes IS NOT NULL
                AND eligibility_rule_version >= 1 AND eligibility_window_minutes >= 0
                AND snapshot_at >= cutoff_at)
        );
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_planning_cutoffs_route_cutoff_time_version_id
    ON planning_cutoffs(route_cutoff_time_version_id);

-- planning_cutoff_dispatches: an eligible dispatch may have had no batch at all (that is the demand left
-- without a route), and the confirmed-route state at the cutoff is now stored instead of inferred later.
ALTER TABLE planning_cutoff_dispatches
    ALTER COLUMN route_batch_id DROP NOT NULL,
    ALTER COLUMN route_version  DROP NOT NULL;

ALTER TABLE planning_cutoff_dispatches
    ADD COLUMN IF NOT EXISTS route_confirmed_at_cutoff  BOOLEAN,
    ADD COLUMN IF NOT EXISTS confirmed_manifest_id      INT REFERENCES route_manifests(route_manifest_id) ON DELETE RESTRICT;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_planning_cutoff_dispatches_batch_pair') THEN
        ALTER TABLE planning_cutoff_dispatches ADD CONSTRAINT chk_planning_cutoff_dispatches_batch_pair CHECK (
            (route_batch_id IS NULL) = (route_version IS NULL)
        );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_planning_cutoff_dispatches_confirmed_route') THEN
        ALTER TABLE planning_cutoff_dispatches ADD CONSTRAINT chk_planning_cutoff_dispatches_confirmed_route CHECK (
            (route_confirmed_at_cutoff IS TRUE) = (confirmed_manifest_id IS NOT NULL)
        );
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_planning_cutoff_dispatches_confirmed_manifest_id
    ON planning_cutoff_dispatches(confirmed_manifest_id);

-- Cross-table rules the CHECKs cannot see. A versioned cutoff states, for every dispatch, whether it already had
-- a confirmed route; "yes" must point to a `confirmed` manifest created no later than the cutoff that lists the
-- dispatch as planned. A cutoff without versions (legacy) cannot carry route state.
CREATE OR REPLACE FUNCTION fn_planning_cutoff_dispatches_check_route_state() RETURNS TRIGGER AS $$
DECLARE
    cutoff   planning_cutoffs%ROWTYPE;
    manifest route_manifests%ROWTYPE;
BEGIN
    SELECT * INTO cutoff FROM planning_cutoffs WHERE planning_cutoff_id = NEW.planning_cutoff_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'planning_cutoff_dispatches: the cutoff % does not exist', NEW.planning_cutoff_id;
    END IF;
    IF cutoff.snapshot_at IS NULL THEN
        IF NEW.route_confirmed_at_cutoff IS NOT NULL THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: a cutoff without rule versions cannot carry the route state';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.route_confirmed_at_cutoff IS NULL THEN
        RAISE EXCEPTION 'planning_cutoff_dispatches: a versioned cutoff must state whether the dispatch had a confirmed route';
    END IF;
    IF NEW.route_confirmed_at_cutoff THEN
        IF NEW.confirmed_manifest_id IS NULL THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: a confirmed route at the cutoff needs its confirmed manifest';
        END IF;
        SELECT * INTO manifest FROM route_manifests WHERE route_manifest_id = NEW.confirmed_manifest_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % does not exist', NEW.confirmed_manifest_id;
        END IF;
        IF manifest.kind <> 'confirmed' THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % is not a confirmed one', manifest.route_manifest_id;
        END IF;
        IF manifest.created_at > cutoff.cutoff_at THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % was confirmed after the cutoff', manifest.route_manifest_id;
        END IF;
        IF NEW.route_batch_id IS DISTINCT FROM manifest.route_batch_id THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the row must carry the batch of its confirmed manifest (row %, manifest %)', NEW.route_batch_id, manifest.route_batch_id;
        END IF;
        IF (SELECT shift_date FROM route_batches WHERE route_batch_id = manifest.route_batch_id) IS DISTINCT FROM cutoff.shift_date THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % belongs to another operating day than the cutoff', manifest.route_manifest_id;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM route_manifest_stops
             WHERE route_manifest_id = manifest.route_manifest_id
               AND dispatch_id = NEW.dispatch_id
               AND stop_state = 'planned'
        ) THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the dispatch % is not a planned stop of the manifest %', NEW.dispatch_id, manifest.route_manifest_id;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_planning_cutoff_dispatches_check_route_state ON planning_cutoff_dispatches;
CREATE TRIGGER trg_planning_cutoff_dispatches_check_route_state
    BEFORE INSERT ON planning_cutoff_dispatches
    FOR EACH ROW EXECUTE FUNCTION fn_planning_cutoff_dispatches_check_route_state();
