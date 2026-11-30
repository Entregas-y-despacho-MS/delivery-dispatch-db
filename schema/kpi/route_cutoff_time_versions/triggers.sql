CREATE OR REPLACE FUNCTION fn_route_cutoff_time_versions_capture() RETURNS TRIGGER AS $$
BEGIN
    IF NEW.setting_key = 'route_cutoff_time' AND (TG_OP = 'INSERT' OR NEW.setting_value IS DISTINCT FROM OLD.setting_value) THEN
        INSERT INTO route_cutoff_time_versions (cutoff_time) VALUES (NEW.setting_value);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_settings_capture_route_cutoff_time
    AFTER INSERT OR UPDATE ON settings
    FOR EACH ROW EXECUTE FUNCTION fn_route_cutoff_time_versions_capture();

CREATE OR REPLACE FUNCTION fn_route_cutoff_time_versions_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'route_cutoff_time_versions is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_route_cutoff_time_versions_prevent_update
    BEFORE UPDATE ON route_cutoff_time_versions
    FOR EACH ROW EXECUTE FUNCTION fn_route_cutoff_time_versions_prevent_update();
