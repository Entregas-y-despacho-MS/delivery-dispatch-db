# extend_operational_alerts_with_kpi_event_count

ST-388.2 (ES-388, HU «metas, límites, muestras y alertas de los siete KPI»). A KPI rule can carry an extra alert, «N events within M days» (`kpi_rule_versions.alert_count_threshold` / `alert_window_days`, ST-388.1). The backend raises it as an operational alert (ES-66) of a new kind, `kpi_event_count`. The alert counts events; it is never a value of the indicator.

**Changes to `operational_alerts`**
- `kpi_id INT` (nullable, FK to `kpis`, `ON DELETE RESTRICT`): the indicator the alert belongs to.
- `chk_operational_alerts_kind` accepts the new kind `kpi_event_count`.
- `chk_operational_alerts_kpi`: an alert has an indicator if and only if its kind is `kpi_event_count`.
- `uq_operational_alerts_open_subject` is rebuilt with `COALESCE(kpi_id, -1)` as one more column of the subject. Without it, two indicators with an extra alert in the same zone would be the same subject and one would hide the other.
- `idx_operational_alerts_kpi_id` for the foreign key.

**Existing rows:** untouched. Every current alert keeps `kpi_id = NULL`, satisfies the new check and cannot violate the rebuilt index (it has one more column, so it is weaker than the old one). Nothing changes in how the other kinds are raised, acknowledged or listed.

**Order of deployment:** apply this migration and the backend of ST-388.2 **together**. The new `raise()` writes `kpi_id` and infers the new index, so it needs the migration first. The previous `raise()` infers the old index `(kind, zone, dispatch, driver)`, which this migration drops: until the new backend is running, every operational alert (`ON CONFLICT` with no matching index) would fail. The same happens the other way round after a `rollback` with the new backend still deployed.

**Numbering:** `041` leaves `040` to ST-386.1 (`create_vehicle_failure_events_and_operating_days`). The two are independent, so they can be merged in any order: `npm run migrate` applies whatever is not in the `migrations` table, in name order.

**`down.sql` is destructive:** it deletes every `kpi_event_count` alert, open and acknowledged (the history of that kind is lost; they cannot exist under the old constraints), restores the previous index and kind check and drops `kpi_id`.
