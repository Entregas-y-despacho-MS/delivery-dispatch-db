# route_cutoff_time_versions

Historial de la hora de corte de planificación de rutas, para saber qué hora regía en un momento pasado.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| route_cutoff_time_version_id | SERIAL | NO | auto | Identificador |
| cutoff_time | TEXT | NO | — | Valor guardado en el ajuste |
| reconstructed | BOOLEAN | NO | FALSE | TRUE para el valor encontrado al empezar el historial |
| changed_at | TIMESTAMPTZ | NO | NOW() | Desde cuándo se guardó ese valor |

## Business rules

- El valor vigente sigue en `settings` (`route_cutoff_time`); aquí solo queda su historia.
- Los cambios anteriores al historial no se pueden conocer.
- Quién hizo el cambio está en la auditoría administrativa.

## Technical notes

- La llena un trigger sobre `settings`; guardar el mismo valor no agrega filas. UPDATE bloqueado.
