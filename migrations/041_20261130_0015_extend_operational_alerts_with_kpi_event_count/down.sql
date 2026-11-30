-- The alerts of the new kind cannot exist under the old constraints, so they are removed first.
DELETE FROM operational_alerts WHERE kind = 'kpi_event_count';

DROP INDEX IF EXISTS idx_operational_alerts_kpi_id;
DROP INDEX IF EXISTS uq_operational_alerts_open_subject;
CREATE UNIQUE INDEX IF NOT EXISTS uq_operational_alerts_open_subject
    ON operational_alerts(kind, COALESCE(zone_id, -1), COALESCE(dispatch_id, -1), COALESCE(driver_id, -1))
    WHERE status = 'open';

ALTER TABLE operational_alerts DROP CONSTRAINT IF EXISTS chk_operational_alerts_kpi;
ALTER TABLE operational_alerts DROP CONSTRAINT IF EXISTS chk_operational_alerts_kind;
ALTER TABLE operational_alerts ADD CONSTRAINT chk_operational_alerts_kind
    CHECK (kind IN ('critical_incident', 'gps_stale', 'driver_incidents', 'sla_below_threshold'));

ALTER TABLE operational_alerts DROP COLUMN IF EXISTS kpi_id;
