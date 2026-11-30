# vehicle_operating_days

Una fila por vehículo y día (Bolivia) en que el vehículo realmente operó: se inició una ruta que lo tenía asignado. Es el denominador del indicador de fallas por 100 jornadas-vehículo (ES-386, KPI 4). Migración `040` (ST-386.1).

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| vehicle_operating_day_id | SERIAL | NO | auto | Identificador del registro |
| vehicle_id | INT | NO | — | Vehículo que operó |
| shift_date | DATE | NO | — | Día de la ruta (`route_batches.shift_date`) |
| route_batch_id | INT | NO | — | Ruta que puso al vehículo en operación ese día |
| first_started_at | TIMESTAMPTZ | NO | — | Instante real en que el vehículo empezó a operar ese día |
| reconstructed | BOOLEAN | NO | FALSE | TRUE si se reconstruyó desde manifiestos antiguos, no se capturó al ocurrir |
| created_at | TIMESTAMPTZ | NO | NOW() | Cuándo se registró |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| vehicle_id | vehicles.vehicle_id | Vehículo (`ON DELETE RESTRICT`) |
| route_batch_id | route_batches.route_batch_id | Ruta (`ON DELETE RESTRICT`) |

## Business rules

- `uq_vehicle_operating_days_vehicle_date`: un vehículo cuenta una vez por día, sin importar cuántas rutas o reasignaciones tuvo. Un vehículo reasignado durante el día suma su propia fila la primera vez que empieza a operar.
- Un vehículo sin filas no tiene exposición: el indicador es N/D, no 0.
- Append-only: no se actualiza; `DELETE` solo con `app.allow_event_purge = 'on'`.
- La asignación histórica (vehículo y repartidor por versión) ya vive en `route_manifests`; esta tabla solo cuenta la exposición.

## Technical notes

- Relacionada con RF-A17 y RF-A34 (flota); la ruta que la origina es la del lote (`route_batches`).
- Índices: `uq_vehicle_operating_days_vehicle_date` (único), `idx_vehicle_operating_days_shift_date` e `idx_vehicle_operating_days_route_batch_id`.
- Triggers: `trg_vehicle_operating_days_prevent_update` (`fn_vehicle_operating_days_prevent_update`) bloquea todo `UPDATE`; `trg_vehicle_operating_days_prevent_delete` (`fn_vehicle_operating_days_prevent_delete`) bloquea el `DELETE` salvo con `app.allow_event_purge = 'on'`.

- Backfill de la migración `040`: desde manifiestos `started` (`reconstructed = TRUE`); ahí `first_started_at` es la fecha de creación del manifiesto, no el inicio exacto de la ruta. No se reconstruyen rutas iniciadas antes de los manifiestos ni cambios de vehículo posteriores al inicio (manifiesto `revised`).
- El backend inserta la fila al iniciar la ruta (`ON CONFLICT DO NOTHING`).
