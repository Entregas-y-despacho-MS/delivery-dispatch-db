# delivery_complaint_cases

Inbox y referencia única de los reclamos que el CRM (simulado) publica por Pub/Sub sobre entregas completadas (ES-298, ST-298.2). Una fila es un caso de CRM resuelto a un despacho concreto. Es también el caso que ES-45 investiga: ST-45.1 la extendió con estado de investigación, responsable, dictamen, hallazgos y referencias RMA, sin crear otro inbox. ST-299.2 (migración `035`) le agregó el contador de avisos hacia CRM, ST-308.3 (migración `036`) el resultado de la autorización RMA de Inventarios y ST-308.4 (migración `038`) la solicitud de cancelación y el estado `cancel_pending`. No reemplaza a `dispatch_complaints` (reclamo simple del portal).

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| delivery_complaint_case_id | SERIAL | NO | auto | Identificador del caso |
| message_id | UUID | NO | — | `messageId` del broker del último mensaje aplicado al caso. Único |
| source | VARCHAR(100) | NO | — | Sistema productor (`crm`) |
| crm_case_id | VARCHAR(64) | NO | — | Id del caso en CRM. Con `source` forma la clave funcional única |
| case_version | INT | NO | — | Versión del caso en CRM (`>= 1`) |
| dispatch_id | INT | NO | — | Despacho individual (parada) al que resuelve el reclamo |
| tracking_code | VARCHAR(20) | YES | — | Código `DSP-AAAA-NNNNN` tal como llegó; NULL si el mensaje solo trajo `dispatchId` |
| reason_code | VARCHAR(40) | NO | — | Código de motivo del catálogo de CRM; patrón `^[A-Z][A-Z0-9_]{1,39}$`, no enum |
| affected_items | JSONB | NO | — | Producto/bulto afectado: arreglo de 1 a 100 elementos (`packageId` o `itemCode`, y `quantity`), sin datos personales |
| opened_at | TIMESTAMPTZ | NO | — | Apertura del caso en CRM |
| intake_status | VARCHAR(20) | NO | `received` | `received` (persistido) o `acknowledged` (acuse publicado) |
| consumed_at | TIMESTAMPTZ | NO | NOW() | Cuándo Despachos consumió el mensaje |
| acknowledged_at | TIMESTAMPTZ | YES | — | Cuándo se publicó el acuse `received` |
| created_at | TIMESTAMPTZ | NO | NOW() | Fecha de alta |
| updated_at | TIMESTAMPTZ | NO | NOW() | Última modificación |
| investigation_status | VARCHAR(20) | NO | `received` | Estado de la investigación: `received`, `assigned`, `in_investigation` o `decided`. Independiente de `intake_status` (migración `032`) |
| assigned_user_id | INT | YES | — | Usuario responsable de la investigación; NULL mientras el caso está `received` |
| assigned_at | TIMESTAMPTZ | YES | — | Cuándo se tomó o asignó el caso |
| investigation_started_at | TIMESTAMPTZ | YES | — | Cuándo se inició la investigación |
| verdict | VARCHAR(30) | YES | — | Dictamen: `no_return_required`, `not_confirmed` o `request_RMA`; NULL hasta decidir |
| decision_reason | VARCHAR(500) | YES | — | Causal saneada del dictamen; obligatoria al decidir |
| findings | TEXT | YES | — | Hallazgos saneados (hasta 4000 caracteres); sin expediente CRM, secretos ni evidencia binaria |
| decided_by_user_id | INT | YES | — | Usuario que emitió el dictamen |
| decided_at | TIMESTAMPTZ | YES | — | Cuándo se emitió el dictamen |
| authorization_request_id | VARCHAR(100) | YES | — | Solicitud de autorización RMA enviada a Inventarios; NULL si el caso no tiene RMA |
| rma_id | VARCHAR(100) | YES | — | Id externo del RMA tras la aprobación de Inventarios; NULL si no hay RMA |
| outbound_record_version | INT | NO | `0` | Último `recordVersion` asignado a una actualización del caso hacia CRM (`>= 0`); `0` = ninguna aún (migración `035`) |
| authorization_status | VARCHAR(20) | YES | — | Resultado de la autorización RMA de Inventarios: `approved`, `cancel_pending` (aprobado y con cancelación pedida, sin confirmar; migración `038`), `rejected` o `cancelled`; NULL = Inventarios aún no decide (migración `036`) |
| authorization_reason_code | VARCHAR(40) | YES | — | Causal del rechazo o de la cancelación (mismo patrón que `reason_code`); obligatoria en `rejected` y `cancelled`; NULL en `approved`, `cancel_pending` o sin decisión (migración `036`) |
| authorization_decided_at | TIMESTAMPTZ | YES | — | Instante en que Inventarios decidió, tal como viaja en el mensaje (migración `036`) |
| authorization_record_version | INT | YES | — | `recordVersion` del rechazo (`>= 1`), secuencia por `authorization_request_id`; NULL en `approved`, `cancel_pending`, `cancelled` o sin decisión (migración `036`) |
| cancellation_request_id | VARCHAR(100) | YES | — | `messageId` de `dispatch.return_authorization.cancel_requested`, la cancelación que Despachos pide a Inventarios; NULL si no se pidió. Único (migración `038`) |
| cancellation_requested_at | TIMESTAMPTZ | YES | — | Cuándo Despachos pidió la cancelación; NULL si no se pidió (migración `038`) |
| cancellation_reason_code | VARCHAR(40) | YES | — | Causal codificada de la solicitud (mismo patrón que `reason_code`); NULL si no se pidió (migración `038`) |
| cancellation_record_version | INT | YES | — | `recordVersion` de la solicitud (`>= 1`), lo asigna Despachos por RMA; NULL si no se pidió (migración `038`) |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| dispatch_id | dispatches.dispatch_id | Despacho del reclamo (`ON DELETE RESTRICT`: el caso no se pierde) |
| assigned_user_id | users.user_id | Responsable asignado (`ON DELETE RESTRICT`) |
| decided_by_user_id | users.user_id | Autor del dictamen (`ON DELETE RESTRICT`) |
| rma_id | rma_sync_states.rma_id | Referencia lógica, **sin FK**: el caso puede apuntar al RMA antes de que Inventarios lo sincronice |

## Business rules

- Origen funcional: RF-U22 (reclamos sobre entregas finalizadas) vía el reclamo de CRM de ES-298.
- **Un caso por clave funcional**: `(source, crm_case_id)` es único, y `message_id` también. Reinsertar el mismo mensaje o el mismo caso no crea otra fila: el backend inserta con `ON CONFLICT DO NOTHING`, y solo una `case_version` mayor modifica la fila existente (con un `UPDATE` condicionado por versión, ver más abajo).
- **Cada caso resuelve un despacho específico**: `dispatch_id` es obligatorio. Un pedido con varios despachos no se resuelve por `salesOrderId`; que `dispatch_id` y `tracking_code` sean el mismo despacho lo valida el backend.
- Solo entra un reclamo de un despacho `delivered`, aunque su lote siga `in_execution`; esa elegibilidad también la valida el backend, no la base. Los mensajes inválidos, ambiguos o no elegibles no crean caso: quedan en `inbound_messages` como `rejected`.
- **Versionado**: una `case_version` mayor actualiza la fila (y su `message_id`); una menor o igual se ignora en el backend. El reenvío de un `messageId` ya procesado lo frena `inbound_messages`.
- **Intake**: `received` significa persistencia idempotente, no confirmación comercial ni aprobación RMA. `acknowledged_at` está presente si y solo si `intake_status = 'acknowledged'`. Un caso `received` es un acuse pendiente de publicar (recuperable si el broker cae).
- Sin datos personales, conversación comercial, secretos ni evidencia binaria: la evidencia se consulta por referencia autorizada.
- **Investigación (ST-45.1, RF-U22)**: el caso avanza `received` → `assigned` → `in_investigation` → `decided`. La elegibilidad (despacho `delivered`) y las transiciones válidas las valida el backend; la base garantiza la coherencia de los datos: un estado distinto de `received` exige responsable y su instante; `in_investigation` y `decided` exigen `investigation_started_at`; `decided` exige dictamen, causal, autor e instante, y un caso no decidido no puede tener ninguno de los cuatro.
- **Dictamen**: `no_return_required` y `not_confirmed` no crean RMA ni parada, así que dejan `authorization_request_id` y `rma_id` en NULL. `request_RMA` es el único dictamen que admite esas referencias; un caso sin RMA persiste con ambas en NULL. El recojo solo se crea tras la aprobación externa de Inventarios.
- **Versiones**: `case_version` sigue siendo la del CRM; un cambio repetido o una versión atrasada no revierte el dictamen más reciente (lo aplica el backend).
- **Actualizaciones hacia CRM (ST-299.2, ES-299)**: `outbound_record_version` es el contador por reclamo que ordena los avisos `dispatch.delivery_complaint.updated`. El backend lo incrementa en la misma transacción que cambia el caso, con la fila ya bloqueada, y lo escribe como `record_version` del mensaje en la outbox. Es independiente de `case_version` (versión de CRM, que solo correlaciona). Una repetición del mismo comando no lo incrementa. La base no impone esa relación (no hay FK ni `CHECK` entre ambas columnas): la mantiene el backend.
- **Resultado de la autorización RMA (ST-308.3, ES-308, RF-U22)**: Inventarios es el único que aprueba, rechaza o confirma la cancelación; Despachos solo registra su decisión y, para cancelar un RMA aprobado, pide la cancelación (`cancel_requested`, ST-308.4). `authorization_status` NULL significa sin decisión. La base garantiza la coherencia (`chk_delivery_complaint_cases_authorization_outcome`): sin estado no hay causal, instante, versión ni solicitud de cancelación; con estado, el caso tiene `authorization_request_id` e instante, y además: `rejected` no tiene `rma_id`, exige causal y `authorization_record_version >= 1`, y no admite solicitud de cancelación; `approved` tiene `rma_id`, sin causal, versión ni solicitud; `cancel_pending` (RMA aprobado con cancelación pedida y sin confirmar, RF-U22) tiene `rma_id` y **exige** la solicitud, sin causal ni versión de la autorización; `cancelled` tiene `rma_id` y causal, sin versión, y admite la solicitud (si Inventarios cancela por su cuenta no la hay). Aprobación y cancelación se ordenan por RMA en `rma_sync_states.last_record_version`; el rechazo, por esta columna. Que un rechazo no pise una aprobación (y viceversa) y que una versión atrasada no cambie nada lo aplica el backend.
- Dispatch no guarda conversación, compensación, reembolso ni cierre comercial: eso es del CRM.
- Un despacho con casos no se puede borrar físicamente; cualquier limpieza de datos (seeds, e2e) debe borrar antes sus filas de esta tabla.

## Technical notes

- `uq_delivery_complaint_cases_message_id` y `uq_delivery_complaint_cases_source_crm_case_id` son las guardas reales de idempotencia (el backend las usa con `ON CONFLICT`).
- `idx_delivery_complaint_cases_dispatch_id` indexa la FK `dispatch_id` (consultas por despacho).
- `CHECK`: `chk_delivery_complaint_cases_case_version` (`case_version >= 1`), `chk_delivery_complaint_cases_reason_code` (patrón del código de motivo), `chk_delivery_complaint_cases_affected_items` (arreglo JSONB de 1 a 100 elementos), `chk_delivery_complaint_cases_intake_status` (`received` o `acknowledged`) y `chk_delivery_complaint_cases_acknowledged_at` (`acknowledged_at` presente si y solo si `acknowledged`).
- `idx_delivery_complaint_cases_pending_ack` es parcial (`intake_status = 'received'`) para el barrido de acuses pendientes.
- Investigación (migración `032_20261122_1000_extend_delivery_complaint_cases_with_investigation`, ST-45.1): `CHECK` `chk_delivery_complaint_cases_investigation_status`, `_verdict`, `_findings_length` (`<= 4000`), `_assignment`, `_started_at`, `_decision` (dictamen, causal, autor e instante todos presentes si y solo si `decided`) y `_rma_references` (referencias RMA solo con `request_RMA` y no vacías). FK `fk_delivery_complaint_cases_assigned_user_id` y `fk_delivery_complaint_cases_decided_by_user_id` a `users`.
- Índices de la bandeja: `idx_delivery_complaint_cases_status_consumed_at` (`investigation_status`, `consumed_at DESC`) para consultas por estado y fecha, e `idx_delivery_complaint_cases_dispatch_status` (`dispatch_id`, `investigation_status`) para consultas por despacho y estado. `idx_delivery_complaint_cases_dispatch_id` se conserva (lo creó la `030`). Los parciales `idx_delivery_complaint_cases_assigned_user_id` e `idx_delivery_complaint_cases_decided_by_user_id` indexan las FK a `users`.
- `chk_delivery_complaint_cases_outbound_record_version` (`outbound_record_version >= 0`). La columna va al final de la tabla (migración `035_20261128_1631_extend_outbox_with_complaint_update_correlation`); los casos anteriores quedan en `0`. El `DEFAULT 0` es permanente: es el estado inicial legítimo, no un valor de backfill temporal.
- **Cancelación pedida (ST-308.4, ES-308, RF-U22)**: Despachos no cancela un RMA aprobado por su cuenta: pide la cancelación a Inventarios (`cancel_requested`) y el caso queda `cancel_pending` hasta que llega `inventory.return.cancelled` (entonces `cancelled`, conservando la solicitud como historial). Las cuatro columnas `cancellation_*` van juntas o todas en NULL (`chk_delivery_complaint_cases_cancellation_request`) y exigen `rma_id`. `chk_delivery_complaint_cases_authorization_outcome` pide la solicitud en `cancel_pending`, la prohíbe en `approved` y `rejected`, y la admite en `cancelled` (Inventarios también puede cancelar por su cuenta). La secuencia de `cancellation_record_version` la lleva el backend. `uq_delivery_complaint_cases_cancellation_request_id`: una solicitud pertenece a un solo caso.
- Cancelación pedida (migración `038_20261129_1000_add_return_pickup_versions_and_cancel_pending`): cuatro columnas nulables al final de la tabla, el estado `cancel_pending` en `chk_delivery_complaint_cases_authorization_status` y `_authorization_outcome` (reemplazados), el `CHECK` `chk_delivery_complaint_cases_cancellation_request` y el índice único parcial `uq_delivery_complaint_cases_cancellation_request_id`. Los casos anteriores quedan con las cuatro en NULL, sin backfill ni default.
- Resultado de la autorización RMA (migración `036_20261128_1700_add_rma_authorization_outcome_to_delivery_complaint_cases`): cuatro columnas nulables al final de la tabla y los `CHECK` `chk_delivery_complaint_cases_authorization_status` (conjunto cerrado), `_authorization_reason_code` (patrón) y `_authorization_outcome` (coherencia por estado). Los casos anteriores quedan con las cuatro en NULL, sin backfill ni default.
- `uq_delivery_complaint_cases_authorization_request_id` y `uq_delivery_complaint_cases_rma_id` son únicos parciales (`IS NOT NULL`): una referencia externa pertenece a un solo caso.
- Las columnas de investigación van después de las columnas base (y antes de las de las migraciones `035`, `036` y `038`) para coincidir con el orden de la migración `032`. Los casos creados antes de la `032` quedan `received`, sin responsable, dictamen ni referencias RMA (sin backfill).
- `updated_at` se mantiene con el trigger `trg_delivery_complaint_cases_set_updated_at` (función `fn_delivery_complaint_cases_set_updated_at`).
- Creada por la migración `030_20261121_1000_create_delivery_complaint_cases`. Contrato: `contracts/messages/schemas/crm.delivery_complaint.opened.schema.json` en `delivery-dispatch-svc`.
- Entidad TypeORM: se mapea en ST-298.3 (backend).
