# planning_cutoff_dispatches

El universo de un corte de planificación: cada despacho que el corte leyó, marcado como elegible o excluido con código y explicación. Con esta tabla la cobertura al corte se calcula sobre el mismo denominador (los `eligible` del corte) y cada exclusión es explicable (ES-302, Dashboard 2).

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| planning_cutoff_dispatch_id | SERIAL | NO | auto | Identificador de la fila |
| planning_cutoff_id | INT | NO | — | Corte al que pertenece |
| dispatch_id | INT | NO | — | Despacho evaluado |
| universe_status | VARCHAR(20) | NO | — | `eligible` (entra al denominador) o `excluded` |
| exclusion_code | VARCHAR(40) | YES | — | Código del motivo (`^[a-z][a-z0-9_]{1,39}$`, p. ej. `cutoff_window_open`, `cutoff_no_promise`); NULL si es elegible |
| exclusion_detail | TEXT | YES | — | Explicación legible del motivo, tal como se dio en el corte; NULL si es elegible |
| route_batch_id | INT | YES | — | Lote provisional en que estaba el despacho al leer el corte; NULL si no tenía lote (demanda sin ruta, desde la `042`) |
| route_version | INT | YES | — | `route_batches.version` de ese lote al leer el corte (`>= 0`); NULL solo si no había lote |
| dispatch_type_id | INT | NO | — | Tipo del despacho (entrega, recojo...) |
| delivery_zone_id | INT | YES | — | Zona del lote al leer el corte |
| origin_warehouse_id | INT | YES | — | Almacén de origen del lote al leer el corte; NULL si el lote no lo tenía |
| scheduled_window_start | TIMESTAMPTZ | YES | — | Inicio de la ventana prometida al leer el corte (sirve para el turno); NULL si no tenía |
| created_at | TIMESTAMPTZ | NO | NOW() | Cuándo se guardó la fila |
| route_confirmed_at_cutoff | BOOLEAN | YES | — | Si el despacho ya tenía ruta confirmada al corte; NULL = desconocido (corte sin versionar) |
| confirmed_manifest_id | INT | YES | — | Manifiesto `confirmed` que respalda el «sí»; NULL salvo que `route_confirmed_at_cutoff` sea TRUE |
| block_reason_code | VARCHAR(40) | YES | — | Motivo por el que un elegible no tenía ruta confirmada al corte, para la cola priorizada por bloqueo (`^[a-z][a-z0-9_]{1,39}$`); NULL = no se conoce |
| block_reason_detail | TEXT | YES | — | Explicación legible del bloqueo, tal como se dio al corte; NULL si no hay código |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| planning_cutoff_id | planning_cutoffs.planning_cutoff_id | Corte (`ON DELETE RESTRICT`) |
| dispatch_id | dispatches.dispatch_id | Despacho evaluado (`ON DELETE RESTRICT`) |
| route_batch_id | route_batches.route_batch_id | Lote en que estaba al leer el corte (`ON DELETE RESTRICT`) |
| dispatch_type_id | dispatch_types.dispatch_type_id | Tipo del despacho (`ON DELETE RESTRICT`) |
| delivery_zone_id | delivery_zones.delivery_zone_id | Zona (`ON DELETE RESTRICT`) |
| origin_warehouse_id | warehouses.warehouse_id | Almacén de origen (`ON DELETE RESTRICT`) |
| confirmed_manifest_id | route_manifests.route_manifest_id | Manifiesto confirmado al corte (`ON DELETE RESTRICT`) |

## Business rules

- Origen funcional: ES-302 / ST-302.2 y la regla 5 de la HU 5.17: la cobertura usa como denominador los despachos elegibles **en ese mismo corte**, registra el snapshot y el motivo de exclusión.
- **Una fila por despacho y corte**: `(planning_cutoff_id, dispatch_id)` es único.
- **Cada exclusión tiene código y explicación**: `chk_planning_cutoff_dispatches_exclusion` exige ambos si `universe_status = 'excluded'` y prohíbe ambos si es `eligible`. El catálogo de códigos vive en el backend (no es un `CHECK`), porque crece con las reglas del corte.
- **Elegible** es el despacho cuya promesa es firme, que es un recojo, o cuya ventana de respuesta del cliente ya venció. **Excluido** es el que espera con la ventana abierta (`cutoff_window_open`) o el que nunca fue aprobado y vuelve a `pending` (`cutoff_no_promise`). Un despacho elegible cuyo lote no se pudo simular sigue siendo elegible (queda en el denominador y sin confirmar).
- El lote, la versión de ruta, la zona, el almacén y el inicio de ventana son los de **la lectura del corte**, no los actuales: permiten filtrar el snapshot sin reconstruirlo.
- **Sin backfill**: los cortes anteriores a la migración `033` no tienen filas.
- **Despacho sin lote (ST-384.1)**: un despacho elegible puede no haber tenido lote al corte; es justo la demanda que saldría sin asignación. Entonces `route_batch_id` y `route_version` son NULL, siempre los dos juntos (`chk_planning_cutoff_dispatches_batch_pair`). Qué despachos sin lote entran al universo lo decide la regla de elegibilidad del backend, y la fila queda con su código si se excluye (p. ej. cancelado antes del corte).
- **Ruta confirmada al corte**: en un corte versionado cada fila dice `route_confirmed_at_cutoff` (`TRUE` o `FALSE`). `TRUE` exige `confirmed_manifest_id` (`chk_planning_cutoff_dispatches_confirmed_route`); el trigger `trg_planning_cutoff_dispatches_check_route_state` comprueba que ese manifiesto sea `confirmed`, que se haya creado hasta `cutoff_at`, que sea del lote y del día operativo del corte y que liste al despacho como parada `planned`. Así el numerador de la cobertura se lee del snapshot y no cambia aunque la ruta avance, se replanifique o el despacho se cancele después.
- **Motivo de bloqueo (ES-384, cola sin ruta)**: un elegible sin ruta confirmada puede traer `block_reason_code` y `block_reason_detail`, siempre los dos juntos (`chk_planning_cutoff_dispatches_block_reason`, mismo formato que el código de exclusión). Solo se admite en un elegible con `route_confirmed_at_cutoff = FALSE` (`chk_planning_cutoff_dispatches_block_scope`); un excluido ya tiene su `exclusion_code` y uno confirmado no está bloqueado. NULL significa que el motivo no se conoce, no que no esté bloqueado. El catálogo de códigos vive en el backend, como el de exclusiones.
- **Faltante histórico**: las filas anteriores a la migración `042` tienen `route_confirmed_at_cutoff` NULL (desconocido, N/D) y no se reconstruyen desde manifiestos ni estados posteriores. Un corte sin versionar no puede traer estado de ruta (lo rechaza el trigger).

## Technical notes

- **Tabla de historia append-only**: no tiene `updated_at`. Triggers `trg_planning_cutoff_dispatches_prevent_update` / `fn_planning_cutoff_dispatches_prevent_update()` (bloquea todo `UPDATE`) y `trg_planning_cutoff_dispatches_prevent_delete` / `fn_planning_cutoff_dispatches_prevent_delete()` (bloquea `DELETE` salvo `app.allow_event_purge = 'on'`, uso reservado a la limpieza de pruebas).
- Todas las FK usan `ON DELETE RESTRICT`: un corte, despacho o lote con historia no se borra en silencio. Cualquier limpieza de datos (seeds, e2e) debe borrar antes estas filas, con `app.allow_event_purge = 'on'`.
- `uq_planning_cutoff_dispatches_cutoff_dispatch` cubre las consultas por corte y despacho; `idx_planning_cutoff_dispatches_cutoff_status` sirve para contar elegibles y excluidos de un corte.
- **Restricciones e índices**: `chk_planning_cutoff_dispatches_universe_status` (`eligible` o `excluded`), `chk_planning_cutoff_dispatches_route_version` (`route_version >= 0`, igual que `route_manifests`) y `chk_planning_cutoff_dispatches_exclusion` (código y explicación presentes solo si es `excluded`, con el formato del código). Un índice por cada FK que no encabeza un compuesto: `idx_planning_cutoff_dispatches_dispatch_id`, `_route_batch_id`, `_dispatch_type_id`, `_delivery_zone_id` y `_origin_warehouse_id`, para filtrar el snapshot por despacho, lote, tipo, zona y almacén.
- **Restricciones de la `042`**: `chk_planning_cutoff_dispatches_batch_pair` (`route_batch_id` y `route_version` nulos o presentes a la vez), `chk_planning_cutoff_dispatches_confirmed_route` (`route_confirmed_at_cutoff IS TRUE` ⇔ `confirmed_manifest_id` presente), `chk_planning_cutoff_dispatches_block_reason`, `chk_planning_cutoff_dispatches_block_scope` e `idx_planning_cutoff_dispatches_confirmed_manifest_id`. `chk_planning_cutoff_dispatches_route_version` sigue valiendo (un `NULL` lo cumple).
- **Trigger de la `042`**: `trg_planning_cutoff_dispatches_check_route_state` / `fn_planning_cutoff_dispatches_check_route_state()` corre `BEFORE INSERT` y es un trigger y no un `CHECK` porque lee otras tablas (`planning_cutoffs`, `route_manifests`, `route_batches` y `route_manifest_stops`). Garantiza: un corte versionado exige `route_confirmed_at_cutoff` no nulo; con `TRUE`, el manifiesto debe existir, ser `confirmed`, haberse creado hasta `cutoff_at`, ser del lote que trae la fila (`route_batch_id`), pertenecer al mismo día operativo (`shift_date`) del corte y listar al despacho como parada `planned`; un corte sin versionar no puede traer estado de ruta. Solo cubre `INSERT`: la tabla es append-only y el `UPDATE` ya está bloqueado. Las paradas de un manifiesto no cambian (otro manifiesto agrega filas nuevas), así que `planned` no depende del momento en que se inserte.
- **Referencia funcional**: la HU 5.17 (Jira ES-302) no está en `docs/` ni tiene aún un RF; el origen es esa historia.
- Creada por la migración `033_20261122_1100_create_planning_cutoffs_and_route_manifests` (ST-302.2); extendida por `042_20261130_1200_extend_planning_cutoffs_with_rule_versions_and_route_state` (ST-384.1). El backend debe mapear las columnas nuevas.
