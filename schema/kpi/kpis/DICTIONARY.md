# kpis

Los siete indicadores de gestión. Su código, sentido y unidad son parte de lo que significan y no se pueden cambiar.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| kpi_id | SERIAL | NO | auto | Identificador |
| code | VARCHAR(40) | NO | — | Código estable que usa la aplicación |
| name | VARCHAR(150) | NO | — | Nombre que ve el usuario |
| better_direction | VARCHAR(10) | NO | — | `higher` si mejora al subir, `lower` si mejora al bajar |
| unit | VARCHAR(30) | NO | — | `percent`, `per_100_vehicle_days` o `days` |
| created_at | TIMESTAMPTZ | NO | NOW() | Fecha de alta |

## Business rules

- Se cargan los siete sin ninguna meta: sin una regla aprobada, el indicador es solo informativo.
- Las fórmulas y poblaciones no se configuran.

## Technical notes

- Un trigger rechaza cambiar `code`, `better_direction` o `unit`.
