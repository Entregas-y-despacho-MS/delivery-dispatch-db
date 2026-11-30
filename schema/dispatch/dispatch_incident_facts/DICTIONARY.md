# dispatch_incident_facts

Incidencias válidas de las entregas en ejecución: una fila por incidencia registrada con la entrega en camino. Es la base del
porcentaje de despachos ejecutados con incidencia.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| dispatch_incident_id | UUID | NO | — | Incidencia a la que corresponde (una fila por incidencia) |
| dispatch_id | INT | NO | — | Entrega a la que le ocurrió |
| occurred_at | TIMESTAMPTZ | NO | — | Instante de la incidencia |
| execution_started_at | TIMESTAMPTZ | NO | — | Primera vez que la entrega pasó a «en camino» |
| reason_code_snapshot | VARCHAR(30) | NO | — | Motivo que tenía el catálogo en ese momento |
| causal_class_snapshot | VARCHAR(10) | NO | — | Clase de causa del motivo en ese momento |
| severity_snapshot | VARCHAR(10) | NO | — | Gravedad (`low` o `high`) del motivo en ese momento |
| counts_as_attempt_snapshot | BOOLEAN | NO | — | Si el motivo consumía un intento: una incidencia no es siempre un intento fallido |
| reconstructed | BOOLEAN | NO | FALSE | Reconstruida del historial, con el catálogo del día de la reconstrucción |
| recorded_at | TIMESTAMPTZ | NO | NOW() | Cuándo se escribió la fila |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| dispatch_incident_id | dispatch_incidents.dispatch_incident_id | La incidencia original; si se borra, se borra su fila |

## Business rules

- Solo entregas. La ejecución empieza la primera vez que la entrega pasa a «en camino», no cuando sale la ruta.
- Es válida la incidencia registrada con la entrega en camino y desde ese inicio. Las de revisión final no aprobada y las de
  reprogramaciones hechas fuera de ejecución no entran.
- Sin evento de inicio no hay fila; no se infiere desde el estado actual.
- Dos reportes distintos de la misma entrega son dos eventos y una sola entrega afectada.
- El motivo, la clase de causa y la gravedad no cambian aunque cambie el catálogo.

## Technical notes

- La escribe el trigger `trg_dispatch_incidents_capture_fact` al insertar en `dispatch_incidents`; ningún servicio inserta aquí.
  El trigger mira el estado de la entrega en el momento del registro, así que quien registre la incidencia debe hacerlo antes
  de sacar la entrega de «en camino».
- Solo agrega: `UPDATE` bloqueado; `DELETE` solo junto con su incidencia (en cascada) o con `app.allow_event_purge = 'on'`.
