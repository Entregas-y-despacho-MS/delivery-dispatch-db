CREATE OR REPLACE FUNCTION fn_final_review_end_time_versions_capture() RETURNS TRIGGER AS $$
BEGIN
    IF NEW.setting_key = 'final_review_end_time' AND (TG_OP = 'INSERT' OR NEW.setting_value IS DISTINCT FROM OLD.setting_value) THEN
        INSERT INTO final_review_end_time_versions (review_end_time) VALUES (COALESCE(NEW.setting_value, ''));
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_settings_capture_final_review_end_time
    AFTER INSERT OR UPDATE ON settings
    FOR EACH ROW EXECUTE FUNCTION fn_final_review_end_time_versions_capture();

CREATE OR REPLACE FUNCTION fn_final_review_end_time_versions_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'final_review_end_time_versions is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_final_review_end_time_versions_prevent_update
    BEFORE UPDATE ON final_review_end_time_versions
    FOR EACH ROW EXECUTE FUNCTION fn_final_review_end_time_versions_prevent_update();
