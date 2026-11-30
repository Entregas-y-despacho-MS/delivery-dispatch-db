# Vistas de ejecución e incidencias

## dispatch_execution_starts

Entregas cuya ejecución comenzó, una fila por entrega: es el denominador del indicador. Se filtra por `execution_started_at` y
`delivery_zone_id` (la zona actual de la entrega).

| Column | Description |
|--------|-------------|
| dispatch_id | Entrega |
| delivery_zone_id | Zona de la entrega |
| execution_started_at | Primera vez que pasó a «en camino» |

## dispatch_execution_incidents

Un evento por incidencia válida, con la causa vigente. Para la tasa se cuentan entregas distintas; para el detalle, eventos.

| Column | Description |
|--------|-------------|
| dispatch_incident_id | Incidencia |
| dispatch_id | Entrega |
| occurred_at | Instante de la incidencia |
| execution_started_at | Inicio de ejecución de la entrega |
| reason_code | Motivo registrado |
| causal_class | `customer`, `dispatch`, `vehicle`, `product` u `other` (sin confirmar) |
| confirmed_by_vehicle_failure | La causa es `vehicle` porque hay una avería mecánica válida enlazada |
| severity | `low` o `high` |
| counts_as_attempt | Si consume un intento de entrega |
| reconstructed | Reconstruida del historial |

## Business rules

- Una avería de vehículo enlazada no agrega un evento: solo confirma la causa. Si se anula, la causa vuelve a la clase congelada.
- `dispatch` existe como clase, pero ningún motivo se asigna a ella sin confirmación.
