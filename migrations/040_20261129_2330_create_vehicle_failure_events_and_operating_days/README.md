# create_vehicle_failure_events_and_operating_days

ST-386.1 (ES-386). The failures-per-100-vehicle-days indicator needs a numerator (real failures, with their real moment) and a denominator (vehicle days really operated), and both must be auditable later, even if the vehicle, its plate or the incident catalog change.

**`vehicle_failure_events`** (numerator): one row per failure.
- `occurred_at` is the real moment of the failure and has no default; `reported_at` is when the system registered it. The creation date is never used as the failure date.
- `plate_snapshot`, `vehicle_type_snapshot`, `incident_type_code_snapshot` and `severity_snapshot` freeze what the vehicle and the incident type were at that moment.
- `event_uuid` is the identity of the event: the same failure reported twice carries the same one and the second insert is rejected. A maintenance (`vehicle_maintenance_id`) or a driver's incident report (`dispatch_incident_id`) can back one valid event each.
- `classification` (`mechanical_breakdown`, `accident`, `routine_maintenance`): only the first counts as a failure; the others are kept but excluded.
- `route_batch_id`, `route_manifest_id` and `driver_id` say which route, manifest and driver were in force; all `NULL` when the vehicle was not on a route (not "during operation").
- Append-only. The only change allowed is voiding once (`voided_at`, `voided_by_user_id`, `void_reason`); the corrected event is a new row, and voiding frees its maintenance and incident report. No kilometre column exists.

**`vehicle_operating_days`** (denominator): one row per vehicle and Bolivia day on which a route with that vehicle was started. Unique on `(vehicle_id, shift_date)`, so a vehicle counts once per day however many routes or reassignments it had. A vehicle with no rows has no exposure and the indicator is N/D, not 0. Append-only.

**Historic assignment** needs no new table: `route_manifests` already keeps the vehicle and the driver of every confirmed, started and revised version.

**Backfill:** `vehicle_operating_days` is rebuilt from `started` manifests (`reconstructed = TRUE`); running it again adds nothing. Not rebuilt (nothing is invented): routes started before manifests existed, and a vehicle swapped after the start (a `revised` manifest). **Failures are not backfilled**: old `vehicle_maintenances` rows only have their registration date, not the real moment, so they stay out of the numerator.

**Not enforced here:** that `route_manifest_id` belongs to `route_batch_id`; that `plate_snapshot` and the other snapshots match the vehicle, and who may see the driver of an event. The backend that writes the rows and computes the indicator does both. Apply this migration before the backend that writes them.

**Caveats**
- `event_uuid` is set by whoever reports the failure (the backend or, if the report starts offline in the mobile app, the device). If it is generated on the device it must be a UUID v7, and the backend must accept it with `version: '7'` (NestJS validators only take v3/v4/v5 by default).
- Append-only is enforced by row triggers: `DELETE` passes only with `app.allow_event_purge = 'on'` (any session can set it; it is for test cleanup) and `TRUNCATE` is not blocked. Same convention as the other append-only tables.
- In the backfill `first_started_at` is the creation time of the `started` manifest, not the exact start of the route; that is why those rows are `reconstructed = TRUE`.

**`down.sql` is destructive:** it drops both tables and their data.
