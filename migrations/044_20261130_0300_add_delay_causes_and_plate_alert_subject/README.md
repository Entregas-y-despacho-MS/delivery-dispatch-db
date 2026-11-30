# add_delay_causes_and_plate_alert_subject

ST-386.2 (ES-386). The delay indicator of drivers only counts causes a person confirmed, and the vehicle inspection alert is
raised per plate.

- `dispatch_delay_causes`: confirmed cause of a late delivery, one row per confirmation (the last one is in force).
- `uq_operational_alerts_open_subject`: the vehicle is part of the subject of `kpi_event_count` only.
- `uq_vehicle_failure_events_vehicle_instant`: one valid failure per vehicle and instant.

**Deploy it together with the backend of this task:** the alert writer infers this index, and the previous one infers the old
index, so either alone breaks every operational alert.

**`down.sql` is destructive:** it drops the confirmed causes and, of several open plate alerts of one indicator, keeps the oldest.
