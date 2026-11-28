# outbound_messages

Mensajes que el backend debe publicar a otros sistemas, con el estado y la próxima fecha de reintento.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| message_id | UUID | NO | — | Identificador único del mensaje saliente |
| status | VARCHAR(20) | NO | `pending` | Estado del envío: `pending`, `sent` o `failed` |
| type | VARCHAR(100) | NO | — | Tipo de evento que se publicará |
| payload | JSONB | NO | — | Contenido del mensaje que se publicará |
| attempts | INT | NO | 0 | Cantidad de intentos de publicación realizados |
| next_attempt_at | TIMESTAMPTZ | NO | NOW() | Momento a partir del cual puede reintentarse la publicación |
| created_at | TIMESTAMPTZ | NO | NOW() | Momento en que el mensaje fue registrado en el outbox |
| updated_at | TIMESTAMPTZ | NO | NOW() | Momento del último cambio de estado o intento |
| crm_case_id | VARCHAR(64) | YES | — | Caso de CRM al que pertenece una actualización de reclamo (`dispatch.delivery_complaint.updated`); NULL en los demás tipos (migración `035`) |
| record_version | INT | YES | — | Contador por reclamo que ordena las actualizaciones (`recordVersion` del contrato, `>= 1`); NULL en los demás tipos (migración `035`) |
| last_error | VARCHAR(500) | YES | — | Causal saneada del último intento de publicación fallido, sin traza ni contenido del mensaje (migración `035`) |

## Business rules

- El mensaje se guarda en el outbox dentro de la misma transacción que produce el evento que debe publicarse.
- Solo los mensajes `pending` cuya fecha `next_attempt_at` ya llegó están listos para publicación o reintento.
- Cada reintento incrementa `attempts` y programa una nueva fecha; los estados `sent` y `failed` son terminales.
- El estado debe existir en el catálogo `outbound_message_statuses`.
- **Actualizaciones de reclamo hacia CRM (ST-299.2, ES-299, RF-U22):** `crm_case_id` y `record_version` van juntos o ninguno de los dos. Solo los mensajes `dispatch.delivery_complaint.updated` los llevan, pero eso lo garantiza el backend: el `CHECK` no mira `type`. Para cada caso de CRM hay a lo sumo un mensaje por `record_version`: repetir la operación no genera una segunda salida lógica. El orden lo da `record_version`, no la versión del caso de CRM.
- `last_error` nunca guarda el payload ni una traza: solo la causal corta del último fallo, para que un mensaje agotado sea observable.

## Technical notes

- `message_id` es la clave primaria del registro.
- La clave foránea de `status` restringe los valores a `pending`, `sent` y `failed`.
- El índice `idx_outbound_messages_status_next_attempt_at` ayuda a encontrar los mensajes pendientes listos para reintento.
- `chk_outbound_messages_crm_correlation` exige `crm_case_id` y `record_version` ambos presentes (caso no vacío y versión `>= 1`) o ambos nulos. `uq_outbound_messages_crm_case_record_version` es único parcial sobre `(crm_case_id, record_version)` donde `crm_case_id IS NOT NULL`: es la guarda real de idempotencia de la salida. Columnas agregadas por la migración `035_20261128_1631_extend_outbox_with_complaint_update_correlation` al final de la tabla; los mensajes anteriores quedan con las tres en NULL.
- El trigger `trg_outbound_messages_set_updated_at` actualiza `updated_at` en cada cambio.
