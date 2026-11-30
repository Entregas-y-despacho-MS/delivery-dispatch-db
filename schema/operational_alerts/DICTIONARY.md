# operational_alerts

Alerta operativa que el sistema levanta para el supervisor de flota (RF-A19): una incidencia crítica de un despacho, un repartidor sin reportar GPS, muchas incidencias de un mismo repartidor en el día, el SLA de una zona por debajo del umbral configurado, o la alerta adicional de la regla de un KPI («N eventos en M días», ST-388.2).

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| operational_alert_id | SERIAL | NO | auto | Identificador de la alerta |
| zone_id | INT | YES | — | Zona a la que se refiere, cuando el tipo de alerta es por zona (`sla_below_threshold`) o es la excepción de una zona (`kpi_event_count`) |
| dispatch_id | INT | YES | — | Despacho al que se refiere, cuando el tipo de alerta es por despacho (`critical_incident`) |
| driver_id | INT | YES | — | Repartidor al que se refiere, cuando el tipo de alerta es por repartidor (`gps_stale`, `driver_incidents`) |
| vehicle_id | INT | YES | — | Vehículo al que se refiere, cuando aplica |
| acknowledged_by | INT | YES | — | Supervisor o coordinador que reconoció la alerta |
| kind | VARCHAR(30) | NO | — | Tipo de alerta: `critical_incident`, `gps_stale`, `driver_incidents`, `sla_below_threshold` o `kpi_event_count` |
| severity | VARCHAR(20) | NO | — | `critical` o `warning` |
| detail | JSONB | NO | `{}` | Contexto propio de cada tipo (ej. motivo de la incidencia, minutos sin GPS, porcentaje de SLA) |
| status | VARCHAR(20) | NO | `open` | `open` mientras nadie la atendió, `acknowledged` una vez reconocida |
| acknowledged_at | TIMESTAMPTZ | YES | — | Momento en que se reconoció; NULL mientras `status = open` |
| created_at | TIMESTAMPTZ | NO | NOW() | Fecha de alta |
| updated_at | TIMESTAMPTZ | NO | NOW() | Última modificación |
| kpi_id | INT | YES | — | Indicador al que pertenece la alerta; solo lo completa `kpi_event_count`. Lo agregó la migración `041_20261130_0015_extend_operational_alerts_with_kpi_event_count`: las alertas anteriores quedaron con NULL |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| zone_id | delivery_zones.delivery_zone_id | Zona del despacho/SLA que la alerta describe |
| dispatch_id | dispatches.dispatch_id | Despacho cuya incidencia crítica generó la alerta |
| driver_id | users.user_id | Repartidor al que se refiere la alerta |
| vehicle_id | vehicles.vehicle_id | Vehículo al que se refiere la alerta |
| kpi_id | kpis.kpi_id | Indicador cuya regla tiene la alerta adicional (`ON DELETE RESTRICT`: el catálogo de indicadores es fijo) |
| acknowledged_by | users.user_id | Quién reconoció la alerta (`ON DELETE RESTRICT`: no se puede borrar a quien reconoció una alerta) |

## Business rules

- El sujeto de la alerta depende de `kind`: cada tipo completa solo las columnas que le corresponden (zona, despacho, repartidor o, en `kpi_event_count`, indicador y zona opcional), el resto queda en NULL. En `kpi_event_count` el vehículo es parte del sujeto cuando la alerta es de inspección por placa; en los demás tipos `vehicle_id` es dato auxiliar y no participa en la regla de unicidad.
- No puede haber dos alertas `open` del mismo `kind` para el mismo sujeto (`zone_id`/`dispatch_id`/`driver_id`/`kpi_id`) — el supervisor ya tiene una pendiente de ese tipo y sujeto.
- `kpi_event_count` cuenta eventos de un indicador dentro de la ventana de su regla (ST-388.2): lleva `kpi_id` (y `zone_id` si es la excepción de una zona, NULL si es la regla general) y su `detail` guarda el conteo, el umbral, la ventana y la versión de la regla. Es un conteo de eventos, nunca el valor del indicador. `chk_operational_alerts_kpi` impone que solo este tipo lleve `kpi_id` (ES-388, ST-388.2; la alerta sale de la regla del indicador, no de RF-A19).
- `acknowledged_by`/`acknowledged_at` van juntos: ambos NULL mientras `status = open`, ambos obligatorios cuando `status = acknowledged`.

## Technical notes

- `uq_operational_alerts_open_subject` es el índice único parcial (`WHERE status = 'open'`) sobre (`kind`, `zone_id`, `dispatch_id`, `driver_id`, `kpi_id` y, solo en `kpi_event_count`, `vehicle_id`) que impone la regla de no duplicar alertas abiertas, con `COALESCE(..., -1)`: un índice único normal no bloquea dos filas con NULL en la misma columna. `kpi_id` forma parte del sujeto para que dos indicadores con alerta adicional en una misma zona no se oculten entre sí; como el índice nuevo tiene una columna más que el anterior, ninguna alerta abierta existente puede violarlo. `vehicle_id` solo es parte del sujeto en `kpi_event_count` (alerta de inspección por placa, migración `044`); en los demás tipos queda fuera a propósito.
- `chk_operational_alerts_kpi` garantiza en la base que hay `kpi_id` si y solo si `kind = 'kpi_event_count'`; `chk_operational_alerts_kind` acota los tipos válidos (se amplió en la migración `041`) y `chk_operational_alerts_severity` / `chk_operational_alerts_status` acotan severidad y estado.
- `chk_operational_alerts_acknowledged` impone la correlación `status`/`acknowledged_by`/`acknowledged_at` a nivel de base.
- `updated_at` se mantiene con el trigger `trg_operational_alerts_set_updated_at`.
