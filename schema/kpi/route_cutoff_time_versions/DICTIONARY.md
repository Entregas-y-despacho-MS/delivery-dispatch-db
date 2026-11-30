# route_cutoff_time_versions

Historial de la hora de corte de planificación de rutas, para saber qué hora regía en un momento pasado.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| route_cutoff_time_version_id | SERIAL | NO | auto | Identificador |
| cutoff_time | TEXT | NO | — | Valor guardado en el ajuste |
| reconstructed | BOOLEAN | NO | FALSE | TRUE para el valor encontrado al empezar el historial |
| changed_at | TIMESTAMPTZ | NO | NOW() | Desde cuándo se guardó ese valor |

## Relationships

Ninguna FK propia. Es referenciada por `planning_cutoffs.route_cutoff_time_version_id` (`ON DELETE RESTRICT`, desde la migración `042`): cada corte guarda la versión de la hora de la corrida con que corrió. Su gemela para la hora límite de confirmación es `final_review_end_time_versions`.

## Business rules

- El valor vigente sigue en `settings` (`route_cutoff_time`); aquí solo queda su historia.
- Los cambios anteriores al historial no se pueden conocer.
- Quién hizo el cambio está en la auditoría administrativa.

## Technical notes

- La llena el trigger `trg_settings_capture_route_cutoff_time` / `fn_route_cutoff_time_versions_capture()` sobre `settings`; guardar el mismo valor no agrega filas. `trg_route_cutoff_time_versions_prevent_update` / `fn_route_cutoff_time_versions_prevent_update()` bloquea todo `UPDATE`; `DELETE` no se bloquea.
- Creada por la migración `039_20261129_2200_create_kpi_rules_and_cutoff_history` (ST-388.1).
