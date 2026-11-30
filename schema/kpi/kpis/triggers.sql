CREATE OR REPLACE FUNCTION fn_kpis_keep_meaning() RETURNS TRIGGER AS $$
BEGIN
    IF (NEW.code, NEW.better_direction, NEW.unit) IS DISTINCT FROM (OLD.code, OLD.better_direction, OLD.unit) THEN
        RAISE EXCEPTION 'kpis: code, better_direction and unit are fixed';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_kpis_keep_meaning
    BEFORE UPDATE ON kpis
    FOR EACH ROW EXECUTE FUNCTION fn_kpis_keep_meaning();
