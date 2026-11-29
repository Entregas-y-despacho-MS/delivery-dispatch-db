# add_rma_authorization_outcome_to_delivery_complaint_cases

ST-308.3 (ES-308, RF-U22). Dispatch will consume Inventory's decisions on an RMA authorization (`inventory.return.requested` v2, `inventory.return.authorization_rejected`, `inventory.return.cancelled`) and needs somewhere to record the outcome on the complaint case. Until now the case only kept `authorization_request_id` and `rma_id`: there was no place for a rejection, its reason or its version. This migration adds only that.

Four nullable columns on `delivery_complaint_cases`:
- `authorization_status` (`VARCHAR(20)`): `approved`, `rejected` or `cancelled`. `NULL` = Inventory has not decided. Closed set with `CHECK`, not a Postgres `ENUM`.
- `authorization_reason_code` (`VARCHAR(40)`): `reasonCode` of the rejection or of the cancellation (same pattern as `reason_code`). `NULL` when approved or undecided.
- `authorization_decided_at` (`TIMESTAMPTZ`): the instant Inventory decided, as carried by the message.
- `authorization_record_version` (`INT`): `recordVersion` of the rejection. It is the sequence by `authorizationRequestId` that makes a stale or repeated rejection a no-op. Approvals and cancellations are ordered per RMA by `rma_sync_states.last_record_version`, so it stays `NULL` for them.

**Coherence (`chk_delivery_complaint_cases_authorization_outcome`):** no status means no reason, instant or version. With a status, the case must have `authorization_request_id` and the decision instant, and:
- `rejected`: no `rma_id`, a reason and `authorization_record_version >= 1`;
- `approved`: an `rma_id`, no reason and no version;
- `cancelled`: an `rma_id` and a reason, no version.

Two more checks: `chk_delivery_complaint_cases_authorization_status` (closed set) and `chk_delivery_complaint_cases_authorization_reason_code` (pattern).

**Existing rows:** kept untouched. Every case gets the four columns `NULL`, which satisfies the checks; there is no backfill and no default. Cases that already have an `rma_id` (none are written by the backend before ST-308.3) would stay with status `NULL`, which the check allows.

**`up.sql`** is idempotent (`ADD COLUMN IF NOT EXISTS`, guarded constraints). **`down.sql` is destructive (it drops columns):** it drops the three constraints and the four columns in reverse order. The recorded outcomes are lost, so it should only be used before the backend writes them.

**Backend:** ST-308.3 in `delivery-dispatch-svc` maps these columns. Apply this migration to each database before deploying that change.
