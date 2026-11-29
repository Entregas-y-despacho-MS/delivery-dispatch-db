# add_return_pickup_versions_and_cancel_pending

ST-308.4 (ES-308, RF-U22). Despachos will tell Inventory how a return pickup advances (`dispatch.return_pickup.status_changed`, `dispatch.return_pickup.exception_reported`) and, when a cancellation of an approved RMA is asked for, publish `dispatch.return_authorization.cancel_requested` and wait for `inventory.return.cancelled` before cancelling anything. This migration adds only what that needs.

**`dispatches.return_pickup_record_version`** (`INT NOT NULL DEFAULT 0`, `CHECK >= 0`): last `recordVersion` assigned to a message about the return pickup. The contract makes it **one increasing sequence per pickup shared by `status_changed` and `exception_reported`**, so it cannot be derived from the history of `dispatch_events` (that one orders the generic `dispatch.status_changed`) and it must be raised in the same transaction as the change, under the dispatch lock. `0` means no message yet, so the `DEFAULT` is permanent, not a temporary backfill default. Only a `warehouse_return_pickup` ever raises it; every other dispatch stays at `0`.

**`delivery_complaint_cases`** learns the pending cancellation:
- `authorization_status` admits `cancel_pending` besides `approved`, `rejected` and `cancelled`: an approved RMA whose cancellation was requested and not confirmed yet. The pickup is not cancelled until `inventory.return.cancelled`.
- Four nullable columns, set together or all `NULL` (`chk_delivery_complaint_cases_cancellation_request`): `cancellation_request_id` (the `messageId` of the request), `cancellation_requested_at`, `cancellation_reason_code` (same pattern as the other reason codes) and `cancellation_record_version` (`>= 1`, assigned by Despachos per RMA). They require an `rma_id`, and they are **kept** when the cancellation is confirmed (history).
- `chk_delivery_complaint_cases_authorization_outcome` is replaced to learn the new status: `cancel_pending` has an `rma_id`, no reason or version of the authorization and **must** have the request; `approved` and `rejected` cannot have one; `cancelled` may or may not (Inventory can cancel on its own); without a status there is no request. The other branches are those of migration `036`.
- `uq_delivery_complaint_cases_cancellation_request_id` (partial, `IS NOT NULL`): a request belongs to one case.

**Existing rows:** kept. Dispatches get `return_pickup_record_version = 0`; cases get the four new columns `NULL`, which satisfies every check. No backfill. The two replaced constraints only gain a branch, so the rows that exist satisfy them.

**`up.sql`** is idempotent (`ADD COLUMN IF NOT EXISTS`, guarded constraints, the two replaced ones are dropped and added again, `CREATE UNIQUE INDEX IF NOT EXISTS`).

**`down.sql` is destructive.** It drops the index, the constraints and the five columns, and turns every `cancel_pending` case back into `approved` before it restores the checks of `036`: the pending request, the counter and the history of the cancellations already confirmed (the four `cancellation_*` columns are kept on `cancelled` rows) are lost. Use it only before the backend writes them.

**Backend:** ST-308.4 in `delivery-dispatch-svc` maps these columns. Apply this migration to each database before deploying it.
