# extend_outbox_with_complaint_update_correlation

ST-299.2 (ES-299, RF-U22). Dispatch will publish `dispatch.delivery_complaint.updated` to the simulated CRM from its outbox, written in the same transaction as the change of the case (ES-45 verdict or investigation start; HU 16 transitions later). This migration adds only what that needs; the existing outbox (`outbound_messages`, migration `012`) already has the message id, type, payload, delivery state, attempts and the `(status, next_attempt_at)` index for pending messages, so none of that is duplicated.

**`delivery_complaint_cases.outbound_record_version`** (`INT NOT NULL DEFAULT 0`, `CHECK >= 0`): last `recordVersion` assigned to an update of the case. It is the per-complaint counter of the contract (ST-299.1): it orders the updates, while `caseVersion` (CRM's version) only correlates. The backend increments it under the row lock the case commands already take. `0` means no update yet, so the `DEFAULT` is permanent, not a temporary backfill default.

**`outbound_messages`** gets three nullable columns, all `NULL` for every other message type:
- `crm_case_id` (`VARCHAR(64)`) and `record_version` (`INT`): the correlation of an update. `chk_outbound_messages_crm_correlation` requires both or neither, a non-blank case id and `record_version >= 1`.
- `last_error` (`VARCHAR(500)`): sanitized reason of the last failed publish attempt (no stack, no payload). The length is the cap.

**Uniqueness:** `uq_outbound_messages_crm_case_record_version` is a partial unique index on `(crm_case_id, record_version) WHERE crm_case_id IS NOT NULL`. The contract orders by `recordVersion`, so the key is not `(crmCaseId, caseVersion, eventType)` as the ticket text says: several updates share one `caseVersion`, and that key would discard every later one.

**Existing rows:** kept. Cases get `outbound_record_version = 0`; outbox rows get the three new columns `NULL`, which satisfies the check and stays outside the partial index. No backfill.

**`up.sql`** is idempotent (`ADD COLUMN IF NOT EXISTS`, guarded constraints, `CREATE UNIQUE INDEX IF NOT EXISTS`).

**`down.sql` is destructive (it drops columns).** It drops the index, the constraints and the columns in reverse order. The counter, the correlation and `last_error` stored in them are lost; messages already published are unaffected, but a rollback after updates were queued would let a later re-apply restart the counter at 0 for those cases, so it should only be used before the backend writes updates.
