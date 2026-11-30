# planning_cutoffs

Un corte de planificación: cada corrida del corte de D-1 que dejó un snapshot del universo de planificación del día operativo siguiente. Es la cabecera de `planning_cutoff_dispatches`, que guarda qué despachos eran elegibles o quedaron excluidos en ese corte. Sirve para que la cobertura al corte (ES-302, Dashboard 2) devuelva siempre el mismo denominador aunque las rutas avancen.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| planning_cutoff_id | SERIAL | NO | auto | Identificador del corte |
| shift_date | DATE | NO | — | Día operativo de las rutas que el corte planifica (el próximo día operativo respecto del corte) |
| cutoff_at | TIMESTAMPTZ | NO | — | Instante UTC del corte: el inicio de la corrida |
| operating_timezone | VARCHAR(40) | NO | — | Zona operativa en que se interpreta `shift_date` (`America/La_Paz`) |
| trigger_type | VARCHAR(20) | NO | — | `scheduled` (tarea programada a la hora de `route_cutoff_time`) o `manual` (corrida a pedido) |
| occurrence | VARCHAR(60) | YES | — | Ocurrencia de la tarea (`route-cutoff@AAAA-MM-DDTHH:mm`); NULL si el corte fue manual. Único |
| created_at | TIMESTAMPTZ | NO | NOW() | Cuándo se guardó el snapshot |
| snapshot_at | TIMESTAMPTZ | YES | — | Instante en que se leyó el estado del universo; nunca anterior a `cutoff_at`. NULL = corte sin versionar (anterior a la migración `042`) |
| route_cutoff_time_version_id | INT | YES | — | Versión de la hora de corte (`route_cutoff_time_versions`) con que corrió; NULL = sin versionar |
| eligibility_rule_version | INT | YES | — | Versión de la regla de elegibilidad que aplicó el backend (`>= 1`); NULL = sin versionar |
| eligibility_window_minutes | INT | YES | — | Ventana de respuesta del cliente que usó la regla, en minutos (`>= 0`); NULL = sin versionar |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| route_cutoff_time_version_id | route_cutoff_time_versions.route_cutoff_time_version_id | Hora de corte que regía (`ON DELETE RESTRICT`) |

Es referenciada por `planning_cutoff_dispatches.planning_cutoff_id` (`ON DELETE RESTRICT`).

## Business rules

- Origen funcional: ES-302 / ST-302.2 (Dashboard 2: planificación y ejecución de rutas) y la regla de cobertura al corte de la HU 5.17.
- **Un snapshot por ocurrencia**: `occurrence` es único, así que repetir la misma ocurrencia programada no reescribe el snapshot; se conserva el primero y el denominador no cambia aunque la corrida se repita y ya no encuentre lotes `provisional`.
- `chk_planning_cutoffs_occurrence`: un corte `scheduled` siempre tiene `occurrence`; uno `manual` nunca.
- **Corte oficial del día**: el primer snapshot `scheduled` de un `shift_date`. Los demás (otras horas programadas, corridas manuales) se listan con su `trigger_type` y no lo sustituyen. Es una regla de lectura del backend, no una restricción.
- Una corrida sin lotes que procesar también deja snapshot (con cero despachos). Una corrida bloqueada por configuración incompleta o fuera de día de corte no deja ninguno.
- **Sin backfill**: los cortes anteriores a la migración `033` no tienen fila y se leen como desconocidos (N/D); no se reconstruyen desde estados actuales.
- **Corte versionado (ST-384.1, migración `042`)**: guarda con qué reglas corrió: la versión de la hora de corte, la versión de la regla de elegibilidad, la ventana usada y el instante de lectura (`snapshot_at`). `chk_planning_cutoffs_rule_snapshot` exige los cuatro llenos o los cuatro nulos. Un recálculo del pasado lee estas columnas y las filas de `planning_cutoff_dispatches`; nunca los ajustes ni los estados de hoy.
- **Faltante histórico explícito**: los cortes creados antes de la `042` conservan los cuatro campos en NULL (`snapshot_at IS NULL` los identifica): son «sin versionar» y se leen como N/D, no se infieren. Mientras el backend no escriba estas columnas, sus cortes nuevos también quedan así.
- Cambiar `route_cutoff_time` agrega una versión nueva en `route_cutoff_time_versions` (trigger de `settings`); los cortes ya guardados siguen apuntando a la versión con que corrieron.

## Technical notes

- **Tabla de historia append-only**: no tiene `updated_at`. La inmutabilidad la imponen los triggers `trg_planning_cutoffs_prevent_update` / `fn_planning_cutoffs_prevent_update()` (bloquea todo `UPDATE`) y `trg_planning_cutoffs_prevent_delete` / `fn_planning_cutoffs_prevent_delete()` (bloquea `DELETE` salvo que la sesión tenga `app.allow_event_purge = 'on'`, uso reservado a la limpieza de pruebas). `TRUNCATE` no se bloquea: es convención.
- **Restricciones e índices**: `chk_planning_cutoffs_trigger_type` (`scheduled` o `manual`) y `chk_planning_cutoffs_occurrence` (`scheduled` ⇔ `occurrence` presente). `uq_planning_cutoffs_occurrence` es un índice único **parcial** (`WHERE occurrence IS NOT NULL`): los cortes manuales, sin ocurrencia, pueden repetirse. `idx_planning_cutoffs_shift_date` sirve para listar los cortes de un día operativo.
- **Referencia funcional**: la HU 5.17 (Jira ES-302) no está en `docs/` ni tiene aún un RF; el origen es esa historia.
- **Columnas de versión**: `chk_planning_cutoffs_rule_snapshot` (todo o nada; `eligibility_rule_version >= 1`, `eligibility_window_minutes >= 0`, `snapshot_at >= cutoff_at`) e `idx_planning_cutoffs_route_cutoff_time_version_id` para la FK. Las columnas se agregan sin tocar filas: el trigger de `UPDATE` sigue bloqueando cualquier reescritura.
- Creada por la migración `033_20261122_1100_create_planning_cutoffs_and_route_manifests` (ST-302.2); extendida por `042_20261130_1200_extend_planning_cutoffs_with_rule_versions_and_route_state` (ST-384.1). El backend debe mapear las columnas nuevas.
