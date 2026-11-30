# vehicle_failure_events

Registro de una falla de vehículo tal como ocurrió: instante real, placa, tipo y gravedad de ese momento y la ruta en la que pasó. Es el numerador del indicador de fallas por 100 jornadas-vehículo (ES-386, KPI 4). Migración `040` (ST-386.1).

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| vehicle_failure_event_id | SERIAL | NO | auto | Identificador del registro |
| event_uuid | UUID | NO | — | Identidad del evento, la fija quien lo reporta; la misma falla reportada dos veces lleva el mismo |
| vehicle_id | INT | NO | — | Vehículo que falló |
| vehicle_maintenance_id | INT | YES | — | Mantenimiento abierto por esta falla, si existe |
| dispatch_incident_id | UUID | YES | — | Incidencia reportada por el repartidor sobre la misma falla, si existe |
| vehicle_incident_type_id | INT | NO | — | Tipo de incidente elegido al reportar |
| route_batch_id | INT | YES | — | Ruta que el vehículo recorría; NULL = no estaba en operación |
| route_manifest_id | INT | YES | — | Manifiesto vigente de esa ruta al reportar |
| driver_id | INT | YES | — | Repartidor de la ruta en ese momento; NULL si no había ruta |
| recorded_by_user_id | INT | YES | — | Usuario que lo registró; NULL si fue el sistema |
| plate_snapshot | VARCHAR(15) | NO | — | Placa en el momento de la falla |
| vehicle_type_snapshot | VARCHAR(50) | NO | — | Tipo de vehículo en ese momento |
| incident_type_code_snapshot | VARCHAR(30) | NO | — | Código del tipo de incidente en ese momento |
| severity_snapshot | VARCHAR(20) | NO | — | `minor`, `moderate` o `critical`, según el tipo en ese momento |
| classification | VARCHAR(25) | NO | — | `mechanical_breakdown`, `accident` o `routine_maintenance`; solo la primera cuenta como falla |
| occurred_at | TIMESTAMPTZ | NO | — | Instante real de la falla. Sin default a propósito: nunca es la fecha de creación |
| reported_at | TIMESTAMPTZ | NO | NOW() | Momento en que el sistema lo registró |
| voided_at | TIMESTAMPTZ | YES | — | Se fija una sola vez al descartar el evento; NULL = válido |
| voided_by_user_id | INT | YES | — | Quién lo descartó |
| void_reason | VARCHAR(500) | YES | — | Por qué se descartó |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| vehicle_id | vehicles.vehicle_id | Vehículo (`ON DELETE RESTRICT`) |
| vehicle_maintenance_id | vehicle_maintenances.vehicle_maintenance_id | Mantenimiento asociado |
| dispatch_incident_id | dispatch_incidents.dispatch_incident_id | Incidencia del repartidor |
| vehicle_incident_type_id | vehicle_incident_types.vehicle_incident_type_id | Tipo de incidente |
| route_batch_id | route_batches.route_batch_id | Ruta en operación |
| route_manifest_id | route_manifests.route_manifest_id | Manifiesto vigente |
| driver_id, recorded_by_user_id, voided_by_user_id | users.user_id | Repartidor y autores |

## Business rules

- Solo `classification = 'mechanical_breakdown'` con `voided_at IS NULL` entra al numerador; accidentes, mantenimiento rutinario y eventos descartados se conservan pero se excluyen.
- Duplicados: `uq_vehicle_failure_events_event_uuid` rechaza la misma falla reportada dos veces; un mantenimiento y una incidencia respaldan cada uno un solo evento válido (índices únicos parciales con `voided_at IS NULL`).
- Append-only: el único cambio permitido es descartar una vez (`voided_at` + `void_reason` no vacío). La corrección es un evento nuevo. `DELETE` solo con `app.allow_event_purge = 'on'`.
- `driver_id` y `route_manifest_id` exigen `route_batch_id` (`chk_vehicle_failure_events_route`). Sin ruta no hay repartidor ni atribución.
- No hay columna de kilómetros: la exposición se mide en jornadas-vehículo (`vehicle_operating_days`).

## Technical notes

- `event_uuid` lo fija quien reporta. Si nace en el móvil sin conexión debe ser UUID v7 y el backend lo valida con `version: '7'` (NestJS solo acepta v3/v4/v5 por defecto).
- `TRUNCATE` no está bloqueado y `app.allow_event_purge` lo puede fijar cualquier sesión: es la misma convención de las demás tablas append-only, pensada para limpiar pruebas.
- Excepción deliberada a la convención de timestamps: es un registro append-only, así que no lleva `created_at` ni `updated_at`; `reported_at` cumple el papel de fecha de alta. `vehicle_operating_days` tampoco lleva `updated_at`.
- La base no valida que `route_manifest_id` pertenezca a `route_batch_id`; lo garantiza el backend que escribe la fila.
- Relacionada con RF-A17 (historial de mantenimientos) y RF-A34 (registro de incidentes de vehículo), de donde sale la falla; las demás FK son también `ON DELETE RESTRICT`.
- Constraints: `chk_vehicle_failure_events_severity` (`minor`, `moderate`, `critical`), `chk_vehicle_failure_events_classification` (`mechanical_breakdown`, `accident`, `routine_maintenance`) y `chk_vehicle_failure_events_void` (`voided_at` y `void_reason` van juntos; el motivo no puede ser solo espacios; `voided_by_user_id` exige `voided_at`).
- `uq_vehicle_failure_events_vehicle_instant`: un vehículo no puede tener dos fallas válidas en el mismo instante (migración `044`).
- Índices únicos: `uq_vehicle_failure_events_event_uuid`, `uq_vehicle_failure_events_maintenance` y `uq_vehicle_failure_events_incident` (los dos últimos parciales, `WHERE ... IS NOT NULL AND voided_at IS NULL`).
- Triggers: `trg_vehicle_failure_events_only_void` (`fn_vehicle_failure_events_only_void`) solo deja pasar el `UPDATE` que descarta una vez sin cambiar el resto de columnas; `trg_vehicle_failure_events_prevent_delete` (`fn_vehicle_failure_events_prevent_delete`) bloquea el `DELETE` salvo con `app.allow_event_purge = 'on'`.

- Vive en el grupo `dispatch` porque `fleet` se carga antes que `route_batches`.
- Las fallas anteriores a la migración no se reconstruyen: `vehicle_maintenances` solo tiene fecha de registro, no el instante real.
- El backend escribe las filas y calcula el indicador; que los *snapshots* coincidan con el vehículo y quién ve al repartidor no lo garantiza la base.
