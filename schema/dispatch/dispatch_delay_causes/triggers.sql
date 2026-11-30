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
