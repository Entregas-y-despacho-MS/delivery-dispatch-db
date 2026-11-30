# kpi_rule_versions

Historial de las reglas de cada indicador: la regla general y las excepciones por zona, cada una con su meta, límites, vigencia, autor y motivo.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| kpi_rule_version_id | SERIAL | NO | auto | Identificador de la versión |
| kpi_id | INT | NO | — | Indicador |
| delivery_zone_id | INT | YES | — | Zona de la excepción; NULL es la regla general |
| previous_version_id | INT | YES | — | Versión anterior del mismo indicador y ámbito |
| created_by | INT | NO | — | Quién creó la regla |
| closed_by | INT | YES | — | Quién la cerró |
| target_value | NUMERIC(10,2) | NO | — | Meta |
| critical_value | NUMERIC(10,2) | NO | — | Límite a partir del cual es crítico |
| min_sample | INT | NO | — | Muestra mínima para juzgar el resultado |
| evaluation_window_days | INT | NO | — | Días sobre los que se evalúa |
| alert_count_threshold | INT | YES | — | Alerta adicional: cantidad de eventos |
| alert_window_days | INT | YES | — | Alerta adicional: en cuántos días |
| change_reason | VARCHAR(500) | NO | — | Por qué se creó esta versión |
| exception_justification | VARCHAR(500) | YES | — | Por qué la zona necesita su propia regla |
| close_reason | VARCHAR(500) | YES | — | Por qué se cerró |
| valid_from | DATE | NO | — | Primer día (hora de Bolivia) en que rige |
| valid_to | DATE | YES | — | Primer día en que ya no rige; NULL si sigue abierta |
| closed_at | TIMESTAMPTZ | YES | — | Cuándo se cerró |
| created_at | TIMESTAMPTZ | NO | NOW() | Cuándo se creó |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| kpi_id | kpis.kpi_id | Indicador que regula |
| delivery_zone_id | delivery_zones.delivery_zone_id | Zona con regla propia |
| previous_version_id | kpi_rule_versions.kpi_rule_version_id | Regla a la que reemplazó |
| created_by / closed_by | users.user_id | Autores |

## Business rules

- La excepción vigente de la zona gana a la regla general. Sin zona se usa la general.
- Para un período se usa la regla vigente en su último día.
- Si el indicador mejora al subir: en meta desde `target_value`, alerta entre la meta y `critical_value`, crítico por debajo de `critical_value`. Si mejora al bajar es al revés. Con los dos iguales no hay franja de alerta.
- Con menos casos que `min_sample` no se juzga contra la meta.
- Las reglas no empiezan ni se cierran en el pasado, y no se solapan.
- Una versión nueva cierra la anterior. Retirar una regla es cerrarla sin reemplazo.

## Technical notes

- `kpi_rule_in_force(código, zona, día)` devuelve la regla que corresponde, o ninguna fila.
- Un trigger valida y cierra la versión anterior al insertar; dos escrituras simultáneas del mismo indicador y ámbito se ordenan con un bloqueo de transacción.
- Solo se permite el UPDATE que cierra una versión abierta; DELETE está bloqueado salvo con `app.allow_event_purge = 'on'` (limpieza de pruebas).
- La restricción de exclusión usa la extensión `btree_gist`.
