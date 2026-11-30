ALTER TABLE incident_reasons ADD COLUMN IF NOT EXISTS causal_class VARCHAR(10) NOT NULL DEFAULT 'other';
ALTER TABLE incident_reasons DROP CONSTRAINT IF EXISTS chk_incident_reasons_causal_class;
ALTER TABLE incident_reasons ADD CONSTRAINT chk_incident_reasons_causal_class
    CHECK (causal_class IN ('customer', 'dispatch', 'vehicle', 'product', 'other'));

-- Only rows still unclassified, so running it again never overwrites a class set later.
UPDATE incident_reasons SET causal_class = 'customer' WHERE code IN ('INC-CUST-ABSENT', 'INC-CUST-REJECTED') AND causal_class = 'other';
UPDATE incident_reasons SET causal_class = 'product'  WHERE code = 'INC-PROD-DAMAGED' AND causal_class = 'other';

-- One row per valid incident of a delivery in execution: an incident recorded while the dispatch was in transit, at or after
-- the first time it went in transit. Incidents recorded outside execution (final review not approved, rescheduling) never get a
-- row. The reason, causal class and severity are frozen as the catalog had them, so a later change of the catalog does not
-- rewrite the past. Filled by a trigger on dispatch_incidents; no writer inserts here. Append-only: no updated_at.
CREATE TABLE IF NOT EXISTS dispatch_incident_facts (
    dispatch_incident_id        UUID,                                          -- the incident (same identity as its source: one fact per incident)
    dispatch_id                 INT             NOT NULL,                       -- delivery it happened to
    occurred_at                 TIMESTAMPTZ     NOT NULL,                       -- instant of the incident
    execution_started_at        TIMESTAMPTZ     NOT NULL,                       -- first time the delivery went in transit
    reason_code_snapshot        VARCHAR(30)     NOT NULL,                       -- reason of the catalog at that moment
    causal_class_snapshot       VARCHAR(10)     NOT NULL,                       -- causal class of the reason at that moment
    severity_snapshot           VARCHAR(10)     NOT NULL,                       -- low | high, as the reason had it
    counts_as_attempt_snapshot  BOOLEAN         NOT NULL,                       -- an incident is not necessarily a failed attempt
    reconstructed               BOOLEAN         NOT NULL DEFAULT FALSE,         -- TRUE: rebuilt from history, with the catalog of the day it was rebuilt
    recorded_at                 TIMESTAMPTZ     NOT NULL DEFAULT NOW(),         -- instant the row was written
    PRIMARY KEY (dispatch_incident_id),
    FOREIGN KEY (dispatch_incident_id) REFERENCES dispatch_incidents(dispatch_incident_id) ON DELETE CASCADE,
    CONSTRAINT chk_dispatch_incident_facts_causal_class CHECK (causal_class_snapshot IN ('customer', 'dispatch', 'vehicle', 'product', 'other')),
    CONSTRAINT chk_dispatch_incident_facts_severity     CHECK (severity_snapshot IN ('low', 'high')),
    CONSTRAINT chk_dispatch_incident_facts_execution    CHECK (occurred_at >= execution_started_at)
);

CREATE INDEX IF NOT EXISTS idx_dispatch_incident_facts_dispatch_id          ON dispatch_incident_facts(dispatch_id);
CREATE INDEX IF NOT EXISTS idx_dispatch_incident_facts_execution_started_at ON dispatch_incident_facts(execution_started_at);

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

-- Past incidents: only those whose own history proves they happened in execution, that is, the driver's report that moved the
-- delivery from in_transit to incident (same id as the incident), at or after the first in_transit event. Marked as rebuilt.
INSERT INTO dispatch_incident_facts (
    dispatch_incident_id, dispatch_id, occurred_at, execution_started_at, reason_code_snapshot, causal_class_snapshot,
    severity_snapshot, counts_as_attempt_snapshot, reconstructed)
SELECT i.dispatch_incident_id, i.dispatch_id, i.created_at, start.started_at, r.code, r.causal_class, r.criticality,
       r.counts_as_attempt, TRUE
  FROM dispatch_incidents i
  JOIN dispatches d ON d.dispatch_id = i.dispatch_id
  JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id
  JOIN incident_reasons r ON r.incident_reason_id = i.incident_reason_id
 CROSS JOIN LATERAL (
        SELECT MIN(e.created_at) AS started_at
          FROM dispatch_events e
         WHERE e.dispatch_id = i.dispatch_id AND e.event_type = 'status_changed' AND e.metadata->>'status' = 'in_transit'
       ) AS start
 WHERE t.name = 'delivery'
   AND i.created_at >= start.started_at
   AND EXISTS (
        SELECT 1 FROM dispatch_events e
         WHERE e.dispatch_id = i.dispatch_id AND e.client_event_id = i.dispatch_incident_id
           AND e.event_type = 'status_changed'
           AND e.metadata->>'previousStatus' = 'in_transit' AND e.metadata->>'status' = 'incident')
ON CONFLICT (dispatch_incident_id) DO NOTHING;

-- Reporting of deliveries with incidents (rate = distinct deliveries with a fact / distinct deliveries that started).
-- Denominator: every delivery that went in transit, once, by the first time it did. A delivery without that event is not here
-- (the indicator is not available for it); nothing is rebuilt from its current status.
CREATE OR REPLACE VIEW dispatch_execution_starts AS
SELECT e.dispatch_id, d.delivery_zone_id, MIN(e.created_at) AS execution_started_at
  FROM dispatch_events e
  JOIN dispatches d ON d.dispatch_id = e.dispatch_id
  JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id
 WHERE t.name = 'delivery' AND e.event_type = 'status_changed' AND e.metadata->>'status' = 'in_transit'
 GROUP BY e.dispatch_id, d.delivery_zone_id;

-- One row per valid incident, with the cause in force: a valid mechanical breakdown linked to the incident confirms 'vehicle'
-- (it adds no event of its own); otherwise the class frozen with the incident. 'other' means not confirmed.
CREATE OR REPLACE VIEW dispatch_execution_incidents AS
SELECT f.dispatch_incident_id, f.dispatch_id, f.occurred_at, f.execution_started_at, f.reason_code_snapshot AS reason_code,
       CASE WHEN vehicle.confirmed THEN 'vehicle' ELSE f.causal_class_snapshot END AS causal_class,
       vehicle.confirmed AS confirmed_by_vehicle_failure,
       f.severity_snapshot AS severity, f.counts_as_attempt_snapshot AS counts_as_attempt, f.reconstructed
  FROM dispatch_incident_facts f
 CROSS JOIN LATERAL (
        SELECT EXISTS (
            SELECT 1 FROM vehicle_failure_events v
             WHERE v.dispatch_incident_id = f.dispatch_incident_id
               AND v.classification = 'mechanical_breakdown' AND v.voided_at IS NULL
        ) AS confirmed
       ) AS vehicle;
