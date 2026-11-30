# kpi_rule_editors

Quién puede editar las reglas de un indicador además del administrador y root. Empieza vacía.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| kpi_rule_editor_id | SERIAL | NO | auto | Identificador |
| kpi_id | INT | NO | — | Indicador que puede editar |
| user_id | INT | NO | — | Usuario con permiso |
| granted_by | INT | NO | — | Quién lo dio |
| revoked_by | INT | YES | — | Quién lo quitó |
| grant_reason | VARCHAR(500) | NO | — | Motivo del permiso |
| revoke_reason | VARCHAR(500) | YES | — | Motivo de la revocación |
| granted_at | TIMESTAMPTZ | NO | NOW() | Cuándo se dio |
| revoked_at | TIMESTAMPTZ | YES | — | Cuándo se quitó; NULL si sigue activo |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| kpi_id | kpis.kpi_id | Indicador |
| user_id / granted_by / revoked_by | users.user_id | Usuarios implicados |

## Business rules

- El permiso cubre la regla general y las excepciones por zona de ese indicador.
- Está pensado para coordinadores y supervisores; la aplicación comprueba el rol al momento de usarlo.
- Un permiso se revoca, no se borra. No cambia ningún otro permiso del sistema.

## Technical notes

- Un solo permiso activo por usuario e indicador (`uq_kpi_rule_editors_active`).
