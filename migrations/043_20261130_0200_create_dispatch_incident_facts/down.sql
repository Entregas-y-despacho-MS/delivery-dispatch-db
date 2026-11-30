DROP VIEW IF EXISTS dispatch_execution_incidents;
DROP VIEW IF EXISTS dispatch_execution_starts;
DROP TRIGGER IF EXISTS trg_dispatch_incidents_capture_fact ON dispatch_incidents;
DROP TABLE IF EXISTS dispatch_incident_facts;
DROP FUNCTION IF EXISTS fn_dispatch_incidents_capture_fact();
DROP FUNCTION IF EXISTS fn_dispatch_incident_facts_prevent_update();
DROP FUNCTION IF EXISTS fn_dispatch_incident_facts_prevent_delete();
ALTER TABLE incident_reasons DROP CONSTRAINT IF EXISTS chk_incident_reasons_causal_class;
ALTER TABLE incident_reasons DROP COLUMN IF EXISTS causal_class;
