CREATE OR REPLACE FUNCTION fn_dispatch_incidents_capture_fact() RETURNS TRIGGER AS $$
BEGIN
    -- Without a recorded start (NULL) the comparison is not true and there is no fact: nothing is inferred.
    INSERT INTO dispatch_incident_facts (
        dispatch_incident_id, dispatch_id, occurred_at, execution_started_at, reason_code_snapshot, causal_class_snapshot,
        severity_snapshot, counts_as_attempt_snapshot)
    SELECT NEW.dispatch_incident_id, NEW.dispatch_id, NEW.created_at, start.started_at, r.code, r.causal_class,
           r.criticality, r.counts_as_attempt
      FROM dispatches d
      JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id
      JOIN dispatch_statuses s ON s.dispatch_status_id = d.dispatch_status_id
      JOIN incident_reasons r ON r.incident_reason_id = NEW.incident_reason_id
     CROSS JOIN LATERAL (
            SELECT MIN(e.created_at) AS started_at
              FROM dispatch_events e
             WHERE e.dispatch_id = d.dispatch_id AND e.event_type = 'status_changed' AND e.metadata->>'status' = 'in_transit'
           ) AS start
     WHERE d.dispatch_id = NEW.dispatch_id
       AND t.name = 'delivery'
       AND s.name = 'in_transit'
       AND NEW.created_at >= start.started_at;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION fn_dispatch_incident_facts_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'dispatch_incident_facts is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

-- A fact only goes away with its incident (the cascade runs once the incident is gone), or in a test cleanup.
CREATE OR REPLACE FUNCTION fn_dispatch_incident_facts_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on'
       OR NOT EXISTS (SELECT 1 FROM dispatch_incidents i WHERE i.dispatch_incident_id = OLD.dispatch_incident_id) THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'dispatch_incident_facts is append-only: DELETE is not allowed while its incident exists';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_dispatch_incidents_capture_fact ON dispatch_incidents;
CREATE TRIGGER trg_dispatch_incidents_capture_fact
    AFTER INSERT ON dispatch_incidents
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_incidents_capture_fact();

DROP TRIGGER IF EXISTS trg_dispatch_incident_facts_prevent_update ON dispatch_incident_facts;
CREATE TRIGGER trg_dispatch_incident_facts_prevent_update
    BEFORE UPDATE ON dispatch_incident_facts
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_incident_facts_prevent_update();

DROP TRIGGER IF EXISTS trg_dispatch_incident_facts_prevent_delete ON dispatch_incident_facts;
CREATE TRIGGER trg_dispatch_incident_facts_prevent_delete
    BEFORE DELETE ON dispatch_incident_facts
    FOR EACH ROW EXECUTE FUNCTION fn_dispatch_incident_facts_prevent_delete();
