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
