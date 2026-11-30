# planning_cutoffs

Un corte de planificación: cada corrida del corte de D-1 (`planning_run`) y cada corte fijo a la hora límite de confirmación (`confirmation_deadline`, el del KPI) que dejó un snapshot del universo de planificación del día operativo siguiente. Es la cabecera de `planning_cutoff_dispatches`, que guarda qué despachos eran elegibles o quedaron excluidos en ese corte. Sirve para que la cobertura al corte (ES-302, Dashboard 2) devuelva siempre el mismo denominador aunque las rutas avancen.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| planning_cutoff_id | SERIAL | NO | auto | Identificador del corte |
| shift_date | DATE | NO | — | Día operativo de las rutas que el corte planifica (el próximo día operativo respecto del corte) |
| cutoff_at | TIMESTAMPTZ | NO | — | Instante UTC del corte: el inicio de la corrida (`planning_run`) o la hora límite de confirmación (`confirmation_deadline`) |
| operating_timezone | VARCHAR(40) | NO | — | Zona operativa en que se interpreta `shift_date` (`America/La_Paz`) |
| trigger_type | VARCHAR(20) | NO | — | `scheduled` (tarea programada a la hora de `route_cutoff_time` si es una corrida, o de `final_review_end_time` si es un corte a la hora límite de confirmación) o `manual` (corrida a pedido) |
| occurrence | VARCHAR(60) | YES | — | Ocurrencia de la tarea (`route-cutoff@AAAA-MM-DDTHH:mm` en una corrida; el corte a la hora límite usa su propio prefijo, p. ej. `final-review-end@AAAA-MM-DDTHH:mm`); NULL si el corte fue manual. Único |
| created_at | TIMESTAMPTZ | NO | NOW() | Cuándo se guardó el snapshot |
| snapshot_at | TIMESTAMPTZ | YES | — | Instante en que se leyó el estado del universo; nunca anterior a `cutoff_at`. NULL = corte sin versionar (anterior a la migración `042`) |
| route_cutoff_time_version_id | INT | YES | — | Versión de la hora de corte (`route_cutoff_time_versions`) con que corrió; NULL = sin versionar |
| eligibility_rule_version | INT | YES | — | Versión de la regla de elegibilidad que aplicó el backend (`>= 1`); NULL = sin versionar |
| eligibility_window_minutes | INT | YES | — | Ventana de respuesta del cliente que usó la regla, en minutos (`>= 0`); NULL = sin versionar |
| cutoff_kind | VARCHAR(30) | NO | `'planning_run'` | `planning_run` (la corrida de D-1 que prepara las rutas; todos los cortes anteriores a la `042`) o `confirmation_deadline` (el corte fijo del KPI, a la hora límite de confirmación) |
| final_review_end_time_version_id | INT | YES | — | Versión de la hora límite de confirmación (`final_review_end_time_versions`) que regía; solo en `confirmation_deadline` |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| route_cutoff_time_version_id | route_cutoff_time_versions.route_cutoff_time_version_id | Hora de la corrida de D-1 que regía (`ON DELETE RESTRICT`) |
| final_review_end_time_version_id | final_review_end_time_versions.final_review_end_time_version_id | Hora límite de confirmación que regía (`ON DELETE RESTRICT`) |

Es referenciada por `planning_cutoff_dispatches.planning_cutoff_id` (`ON DELETE RESTRICT`).

## Business rules

- Origen funcional: ES-302 / ST-302.2 (Dashboard 2: planificación y ejecución de rutas) y la regla de cobertura al corte de la HU 5.17.
- **Un snapshot por ocurrencia**: `occurrence` es único, así que repetir la misma ocurrencia programada no reescribe el snapshot; se conserva el primero y el denominador no cambia aunque la corrida se repita y ya no encuentre lotes `provisional`.
- `chk_planning_cutoffs_occurrence`: un corte `scheduled` siempre tiene `occurrence`; uno `manual` nunca.
- **Corte oficial del día de las corridas (ES-302)**: entre los `planning_run`, el primer snapshot `scheduled` de un `shift_date`; el oficial del KPI es el `confirmation_deadline` programado de ese día (ver «Un corte fijo por día»). Los demás (otras horas programadas, corridas manuales) se listan con su `trigger_type` y no lo sustituyen. Es una regla de lectura del backend, no una restricción.
- Una corrida sin lotes que procesar también deja snapshot (con cero despachos). Una corrida bloqueada por configuración incompleta o fuera de día de corte no deja ninguno.
- **Sin backfill**: los cortes anteriores a la migración `033` no tienen fila y se leen como desconocidos (N/D); no se reconstruyen desde estados actuales.
- **Corte versionado (ST-384.1, migración `042`)**: guarda con qué reglas corrió: la versión de la hora de corte, la versión de la regla de elegibilidad, la ventana usada y el instante de lectura (`snapshot_at`). `chk_planning_cutoffs_rule_snapshot` exige los cuatro llenos o los cuatro nulos. Un recálculo del pasado lee estas columnas y las filas de `planning_cutoff_dispatches`; nunca los ajustes ni los estados de hoy.
- **Faltante histórico explícito**: los cortes creados antes de la `042` conservan los cuatro campos en NULL (`snapshot_at IS NULL` los identifica): son «sin versionar» y se leen como N/D, no se infieren. Mientras el backend no escriba estas columnas, sus cortes nuevos también quedan así.
- **Dos tipos de corte (`cutoff_kind`)**: la corrida `planning_run` (a la hora de `route_cutoff_time`, que prepara las rutas y deja los lotes en `pending_final_review`) y el corte fijo del KPI `confirmation_deadline` (a la hora límite de confirmación, `final_review_end_time`, cuando ya hubo tiempo de confirmar). La cobertura «con ruta confirmada al corte» se mide en el segundo: con la foto al empezar la corrida casi ninguna ruta estaría confirmada todavía. Los cortes de ES-302 siguen leyendo la corrida; cada lectura debe filtrar por `cutoff_kind`.
- **`occurrence` no se comparte entre tipos**: `uq_planning_cutoffs_occurrence` es único sobre todo `planning_cutoffs`, así que el corte `confirmation_deadline` debe usar un prefijo propio (por ejemplo `final-review-end@AAAA-MM-DDTHH:mm`) distinto de `route-cutoff@...`; si no, chocaría con la corrida cuando ambas horas coincidan.
- **Un corte fijo por día**: `uq_planning_cutoffs_deadline_shift_date` permite un solo `confirmation_deadline` programado por `shift_date`; ese es el corte oficial del KPI. Uno manual puede repetirse y no lo sustituye. `chk_planning_cutoffs_deadline` exige que un `confirmation_deadline` esté versionado (`snapshot_at`) y diga qué hora límite regía; una corrida nunca la lleva.
- Cambiar `route_cutoff_time` agrega una versión nueva en `route_cutoff_time_versions` (trigger de `settings`), y cambiar `final_review_end_time` lo hace en `final_review_end_time_versions`; los cortes ya guardados siguen apuntando a la versión con que corrieron.

## Technical notes

- **Tabla de historia append-only**: no tiene `updated_at`. La inmutabilidad la imponen los triggers `trg_planning_cutoffs_prevent_update` / `fn_planning_cutoffs_prevent_update()` (bloquea todo `UPDATE`) y `trg_planning_cutoffs_prevent_delete` / `fn_planning_cutoffs_prevent_delete()` (bloquea `DELETE` salvo que la sesión tenga `app.allow_event_purge = 'on'`, uso reservado a la limpieza de pruebas). `TRUNCATE` no se bloquea: es convención.
- **Restricciones e índices**: `chk_planning_cutoffs_trigger_type` (`scheduled` o `manual`) y `chk_planning_cutoffs_occurrence` (`scheduled` ⇔ `occurrence` presente). `uq_planning_cutoffs_occurrence` es un índice único **parcial** (`WHERE occurrence IS NOT NULL`): los cortes manuales, sin ocurrencia, pueden repetirse. `idx_planning_cutoffs_shift_date` sirve para listar los cortes de un día operativo.
- **Referencia funcional**: la HU 5.17 (Jira ES-302) no está en `docs/` ni tiene aún un RF; el origen es esa historia.
- **Corte fijo del KPI**: `chk_planning_cutoffs_deadline` (un `confirmation_deadline` exige `final_review_end_time_version_id` y `snapshot_at`; una corrida no lleva la versión) y el índice único parcial `uq_planning_cutoffs_deadline_shift_date` (`WHERE cutoff_kind = 'confirmation_deadline' AND trigger_type = 'scheduled'`) dejan un solo corte fijo programado por día operativo.
- **Tipo de corte**: `chk_planning_cutoffs_cutoff_kind` (`planning_run` o `confirmation_deadline`) e `idx_planning_cutoffs_final_review_end_time_version_id` para la FK. `cutoff_kind` lleva un `DEFAULT 'planning_run'` permanente: el writer anterior a la `042` no lo conoce y sus cortes son corridas.
- **Columnas de versión**: `chk_planning_cutoffs_rule_snapshot` (todo o nada; `eligibility_rule_version >= 1`, `eligibility_window_minutes >= 0`, `snapshot_at >= cutoff_at`) e `idx_planning_cutoffs_route_cutoff_time_version_id` para la FK. Las columnas se agregan sin tocar filas: el trigger de `UPDATE` sigue bloqueando cualquier reescritura.
- Creada por la migración `033_20261122_1100_create_planning_cutoffs_and_route_manifests` (ST-302.2); extendida por `042_20261130_1200_extend_planning_cutoffs_with_rule_versions_and_route_state` (ST-384.1). El backend debe mapear las columnas nuevas.
