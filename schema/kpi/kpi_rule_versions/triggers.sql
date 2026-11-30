CREATE OR REPLACE FUNCTION fn_kpi_rule_versions_before_insert() RETURNS TRIGGER AS $$
DECLARE
    today     DATE := (NOW() AT TIME ZONE 'America/La_Paz')::date;
    indicator kpis%ROWTYPE;
    open_row  kpi_rule_versions%ROWTYPE;
BEGIN
    IF NEW.valid_to IS NOT NULL THEN
        RAISE EXCEPTION 'kpi_rule_versions: a new version is created open';
    END IF;
    IF NEW.valid_from < today THEN
        RAISE EXCEPTION 'kpi_rule_versions: a rule cannot start in the past (valid_from %, today %)', NEW.valid_from, today;
    END IF;

    SELECT * INTO indicator FROM kpis WHERE kpi_id = NEW.kpi_id;
    IF indicator.unit = 'percent' AND (NEW.target_value > 100 OR NEW.critical_value > 100) THEN
        RAISE EXCEPTION 'kpi_rule_versions: a percentage cannot exceed 100';
    END IF;
    IF (indicator.better_direction = 'higher' AND NEW.critical_value > NEW.target_value)
       OR (indicator.better_direction = 'lower' AND NEW.critical_value < NEW.target_value) THEN
        RAISE EXCEPTION 'kpi_rule_versions: the critical limit must be on the worse side of the target';
    END IF;

    -- One writer at a time per indicator and scope; the next one sees what the previous one committed.
    PERFORM pg_advisory_xact_lock(hashtext('kpi_rule_versions'), NEW.kpi_id * 100000 + COALESCE(NEW.delivery_zone_id, 0));
    SELECT * INTO open_row FROM kpi_rule_versions
     WHERE kpi_id = NEW.kpi_id AND delivery_zone_id IS NOT DISTINCT FROM NEW.delivery_zone_id AND valid_to IS NULL
       FOR UPDATE;
    NEW.previous_version_id := open_row.kpi_rule_version_id;
    IF open_row.kpi_rule_version_id IS NOT NULL THEN
        IF NEW.valid_from < open_row.valid_from THEN
            RAISE EXCEPTION 'kpi_rule_versions: a new version cannot start before the open one (%)', open_row.valid_from;
        END IF;
        UPDATE kpi_rule_versions
           SET valid_to = NEW.valid_from, closed_by = NEW.created_by, closed_at = NOW(), close_reason = NEW.change_reason
         WHERE kpi_rule_version_id = open_row.kpi_rule_version_id;
    ELSE
        -- After a retirement, the next version still records which one came before it.
        SELECT kpi_rule_version_id INTO NEW.previous_version_id FROM kpi_rule_versions
         WHERE kpi_id = NEW.kpi_id AND delivery_zone_id IS NOT DISTINCT FROM NEW.delivery_zone_id
         ORDER BY valid_to DESC, kpi_rule_version_id DESC LIMIT 1;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_kpi_rule_versions_before_insert
    BEFORE INSERT ON kpi_rule_versions
    FOR EACH ROW EXECUTE FUNCTION fn_kpi_rule_versions_before_insert();

-- The only change allowed: closing an open version once, from today on. Nothing else is rewritten.
CREATE OR REPLACE FUNCTION fn_kpi_rule_versions_only_close() RETURNS TRIGGER AS $$
BEGIN
    IF OLD.valid_to IS NOT NULL OR NEW.valid_to IS NULL
       OR (to_jsonb(NEW) - ARRAY['valid_to', 'closed_by', 'closed_at', 'close_reason'])
          IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['valid_to', 'closed_by', 'closed_at', 'close_reason']) THEN
        RAISE EXCEPTION 'kpi_rule_versions is append-only: only an open version can be closed';
    END IF;
    IF NEW.valid_to < (NOW() AT TIME ZONE 'America/La_Paz')::date THEN
        RAISE EXCEPTION 'kpi_rule_versions: a rule cannot be closed in the past';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_kpi_rule_versions_only_close
    BEFORE UPDATE ON kpi_rule_versions
    FOR EACH ROW EXECUTE FUNCTION fn_kpi_rule_versions_only_close();

CREATE OR REPLACE FUNCTION fn_kpi_rule_versions_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'kpi_rule_versions is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_kpi_rule_versions_prevent_delete
    BEFORE DELETE ON kpi_rule_versions
    FOR EACH ROW EXECUTE FUNCTION fn_kpi_rule_versions_prevent_delete();
