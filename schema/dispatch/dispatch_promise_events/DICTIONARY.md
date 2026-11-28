# dispatch_promise_events

Historial de lo que se le prometió al cliente en cada entrega: cada ventana comprometida y, si ocurrió, la cancelación. Sirve para reconstruir qué entregas debían cumplirse en un período sin depender del estado actual del despacho.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| dispatch_promise_event_id | SERIAL | NO | auto | Identificador del registro |
| dispatch_id | INT | NO | — | Entrega a la que pertenece |
| dispatch_reschedule_id | INT | YES | — | Reprogramación que cambió la ventana, si la hubo |
| actor_user_id | INT | YES | — | Usuario que ejecutó el cambio; NULL si fue el sistema o el cliente |
| event_type | VARCHAR(10) | NO | — | `promised` (ventana comprometida) o `cancelled` |
| source | VARCHAR(30) | NO | — | Operación que lo originó: `approval`, `coordinator_reschedule`, `customer_reschedule`, `system_reschedule`, `route_shift` (la hora se movió porque otro cliente entró en la ruta), `previous_window` (promesa original reconstruida), `coordinator_cancellation` u `order_cancellation` (el sistema de pedidos canceló la orden) |
| requested_by | VARCHAR(20) | YES | — | Quién pidió el cambio: `customer`, `coordinator` o `system`; NULL si no se sabe |
| window_start | TIMESTAMPTZ | YES | — | Inicio de la ventana prometida (solo `promised`) |
| window_end | TIMESTAMPTZ | YES | — | Fin de la ventana prometida (solo `promised`) |
| effective_at | TIMESTAMPTZ | NO | — | Desde cuándo rige la promesa, o momento de la cancelación |
| reconstructed | BOOLEAN | NO | FALSE | TRUE si se reconstruyó a partir de registros anteriores |
| created_at | TIMESTAMPTZ | NO | NOW() | Fecha de registro |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| dispatch_id | dispatches.dispatch_id | Entrega a la que se le hizo la promesa |
| dispatch_reschedule_id | dispatch_reschedules.dispatch_reschedule_id | Reprogramación que produjo el cambio |
| actor_user_id | users.user_id | Usuario que ejecutó el cambio |

## Business rules

- Solo se registran entregas (`delivery`).
- La promesa empieza cuando el coordinador la aprueba, aunque el correo falle.
- Un cambio hecho antes de que venza la promesa vigente (o en el mismo instante) la reemplaza, lo pida quien lo pida.
- Un cambio posterior al vencimiento no la reemplaza: se sigue midiendo la promesa vencida. Cada entrega cuenta una sola vez.
- Una cancelación hecha antes del fin de la promesa medida (o en ese instante) deja la entrega fuera del cálculo; una posterior no.
- Volver a aprobar la misma ventana no crea una promesa nueva.
- Quién pidió una cancelación queda en NULL: hoy no se registra ese dato.

## Technical notes

- Tabla append-only: un trigger bloquea UPDATE. Las filas solo se borran en cascada con el despacho o su reprogramación.
- La vista `dispatch_measured_promises` aplica las reglas anteriores y devuelve una fila por entrega con la promesa que se mide, si se reemplazó después de vencer (`replaced_after_expiry`) y si la cancelación la excluye (`excluded_by_cancellation`).
- `uq_dispatch_promise_events_cancellation` permite una sola cancelación por entrega.
