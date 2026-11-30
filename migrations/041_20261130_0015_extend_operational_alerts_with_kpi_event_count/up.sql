-- ST-388.2 (ES-388): the extra alert of a KPI rule ("N events in M days") is raised as an operational alert. It belongs to one
-- indicator, so the indicator becomes part of the subject: two indicators of the same zone must not hide each other.
-- The indicator column is nullable and only a kpi_event_count alert carries it; every existing alert keeps NULL.
ALTER TABLE operational_alerts ADD COLUMN IF NOT EXISTS kpi_id INT REFERENCES kpis(kpi_id) ON DELETE RESTRICT;

ALTER TABLE operational_alerts DROP CONSTRAINT IF EXISTS chk_operational_alerts_kind;
ALTER TABLE operational_alerts ADD CONSTRAINT chk_operational_alerts_kind
    CHECK (kind IN ('critical_incident', 'gps_stale', 'driver_incidents', 'sla_below_threshold', 'kpi_event_count'));

-- An alert has an indicator if and only if it is an extra alert of a KPI rule.
ALTER TABLE operational_alerts DROP CONSTRAINT IF EXISTS chk_operational_alerts_kpi;
ALTER TABLE operational_alerts ADD CONSTRAINT chk_operational_alerts_kpi
    CHECK ((kind = 'kpi_event_count') = (kpi_id IS NOT NULL));

-- Same rule as before (one open alert per kind and subject) with the indicator added to the subject. The new index is weaker than
-- the old one (one more column), so no existing open alert can violate it.
DROP INDEX IF EXISTS uq_operational_alerts_open_subject;
CREATE UNIQUE INDEX IF NOT EXISTS uq_operational_alerts_open_subject
    ON operational_alerts(kind, COALESCE(zone_id, -1), COALESCE(dispatch_id, -1), COALESCE(driver_id, -1), COALESCE(kpi_id, -1))
    WHERE status = 'open';

CREATE INDEX IF NOT EXISTS idx_operational_alerts_kpi_id ON operational_alerts(kpi_id);
