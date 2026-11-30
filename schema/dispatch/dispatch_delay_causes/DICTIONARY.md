# dispatch_delay_causes

Causa confirmada de una entrega que no cumplió su promesa. La dice una persona; el sistema nunca la deduce.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| dispatch_delay_cause_id | SERIAL | NO | auto | Identificador de la confirmación |
| dispatch_id | INT | NO | — | Entrega atrasada |
| dispatch_promise_event_id | INT | NO | — | Promesa medida que no se cumplió |
| driver_id | INT | NO | — | Repartidor que tenía la entrega cuando venció la promesa |
| confirmed_by_user_id | INT | NO | — | Coordinador o supervisor que confirmó |
| cause | VARCHAR(30) | NO | — | `driver_controllable`, `impossible_route`, `vehicle_failure`, `customer_change`, `force_majeure`, `other_external` o `unattributed` |
| reason | VARCHAR(500) | NO | — | Por qué esa causa |
| confirmed_at | TIMESTAMPTZ | NO | NOW() | Cuándo se confirmó |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| dispatch_id | dispatches.dispatch_id | Entrega atrasada |
| dispatch_promise_event_id | dispatch_promise_events.dispatch_promise_event_id | Promesa incumplida |
| driver_id | users.user_id | Repartidor de ese momento |
| confirmed_by_user_id | users.user_id | Quién confirmó |

## Business rules

- Solo `driver_controllable` cuenta contra el repartidor. Sin filas, o con `unattributed` como última, la entrega está sin atribuir.
- Cada cambio es una fila nueva: la última es la vigente y las anteriores quedan como historial.
- La confirmación vale para la promesa que se midió: si cambia la promesa medida, la causa anterior no se aplica.

## Technical notes

- Solo agrega: `UPDATE` bloqueado; `DELETE` solo en cascada con la entrega o la promesa, o con `app.allow_event_purge = 'on'`.
