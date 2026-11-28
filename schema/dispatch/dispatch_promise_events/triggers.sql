CREATE OR REPLACE FUNCTION fn_dispatch_promise_events_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'dispatch_promise_events is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_dispatch_promise_events_prevent_update
    BEFORE UPDATE ON dispatch_promise_events
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_promise_events_prevent_update();
