# final_review_end_time_versions

Historial de la hora límite de la revisión final de rutas (`final_review_end_time`), que es la hora del corte fijo del KPI de cobertura al corte, para saber qué hora regía en un momento pasado.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| final_review_end_time_version_id | SERIAL | NO | auto | Identificador |
| review_end_time | TEXT | NO | — | Valor guardado en el ajuste |
| reconstructed | BOOLEAN | NO | FALSE | TRUE para el valor encontrado al empezar el historial |
| changed_at | TIMESTAMPTZ | NO | NOW() | Desde cuándo se guardó ese valor |

## Relationships

Ninguna FK propia. Es referenciada por `planning_cutoffs.final_review_end_time_version_id` (`ON DELETE RESTRICT`).

## Business rules

- Origen funcional: ES-384 / ST-384.1 (la HU no está en `docs/` ni tiene aún un RF; el origen es esa historia, que pide que la hora de corte se versione). La hora de la corrida de D-1 (`route_cutoff_time`) tiene su propio historial en `route_cutoff_time_versions`; esta tabla es su gemela para la hora límite de confirmación.
- El valor vigente sigue en `settings` (`final_review_end_time`); aquí solo queda su historia. Cada corte `confirmation_deadline` apunta a la versión con que corrió, así un cambio posterior de la hora no reescribe el pasado.
- Los cambios anteriores al historial no se pueden conocer: la primera fila es el valor encontrado al aplicar la migración `042`, con `reconstructed = TRUE`.
- Quién hizo el cambio está en la auditoría administrativa, no aquí.

## Technical notes

- La llena el trigger `trg_settings_capture_final_review_end_time` / `fn_final_review_end_time_versions_capture()` sobre `settings` (`AFTER INSERT OR UPDATE`); guardar el mismo valor no agrega filas.
- Tabla append-only: no tiene `updated_at`. `trg_final_review_end_time_versions_prevent_update` / `fn_final_review_end_time_versions_prevent_update()` bloquea todo `UPDATE`. No se bloquea `DELETE` (misma decisión que `route_cutoff_time_versions`).
- `idx_final_review_end_time_versions_changed_at` sirve para buscar la versión vigente en un instante.
- Creada por la migración `042_20261130_1200_extend_planning_cutoffs_with_rule_versions_and_route_state` (ST-384.1). Vive en el grupo `kpi`, que carga antes que `dispatch`.
