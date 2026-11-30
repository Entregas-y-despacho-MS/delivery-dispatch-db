DROP INDEX IF EXISTS uq_vehicle_failure_events_vehicle_instant;

-- Open alerts of several plates of one indicator cannot exist under the old index: the oldest of each subject stays.
DELETE FROM operational_alerts a
 WHERE a.status = 'open' AND a.kind = 'kpi_event_count'
   AND EXISTS (SELECT 1 FROM operational_alerts o
                WHERE o.status = 'open' AND o.kind = a.kind AND o.kpi_id = a.kpi_id
                  AND COALESCE(o.zone_id, -1) = COALESCE(a.zone_id, -1) AND o.operational_alert_id < a.operational_alert_id);
DROP INDEX IF EXISTS uq_operational_alerts_open_subject;
CREATE UNIQUE INDEX uq_operational_alerts_open_subject
    ON operational_alerts(kind, COALESCE(zone_id, -1), COALESCE(dispatch_id, -1), COALESCE(driver_id, -1), COALESCE(kpi_id, -1))
    WHERE status = 'open';

DROP TABLE IF EXISTS dispatch_delay_causes;
DROP FUNCTION IF EXISTS fn_dispatch_delay_causes_prevent_update();
DROP FUNCTION IF EXISTS fn_dispatch_delay_causes_prevent_delete();
