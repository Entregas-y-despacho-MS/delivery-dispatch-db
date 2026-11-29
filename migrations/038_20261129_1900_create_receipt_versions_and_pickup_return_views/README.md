# create_receipt_versions_and_pickup_return_views

ST-387.1 (ES-387). Two indicators need an auditable clock and origin per case: supplier appointments met within the accepted window, and the days between Inventory's approval and the physical receipt of an RMA.

Supplier appointments and the first approval of an RMA are already in `dispatch_events`, which is append-only, so they are only read. The one fact that could be lost was the receipt: a correction overwrites `warehouse_receipts`. **`warehouse_receipt_versions`** keeps every version, filled by a trigger, so the backend does not change.

**Views**
- `supplier_pickup_appointment_versions`: every window a supplier pickup was committed to, in order.
- `supplier_pickup_measured_appointments`: the appointment each supplier pickup is measured against.
- `rma_return_cycles`: per RMA, complaint (CRM), pickup, approval and physical receipt.

**Rules**
1. An appointment is only the one of a supplier pickup (`pickup_scheduled` / `pickup_rescheduled`). A customer return pickup has no accepted appointment: the plan assigns its slot.
2. A change made on or before the end of the window in force replaces it; a later one does not, so the expired appointment stays measured (`replaced_after_expiry`). A cancellation on or before that end excludes it. The appointment was met if the carrier took custody (`picked_up_at`) on or before that end; the view does not classify it.
3. The return clock starts at Inventory's first approval (`approved_at`), with or without a complaint. Manual pickups are left out.
4. An RMA is received at the first physical receipt of the warehouse, whatever its result and even if it could not be applied to the pickup (`received_status = 'orphan'`). `received_at` and `received_result` are the first report: a correction does not move them (`receipt_corrected`, `current_result`). The driver's arrival is never used as the receipt.

A missing fact stays `NULL`: no `crm_case_id` (the RMA did not come from a complaint, or came without correlation), no `approved_at` (a receipt of an RMA with no approval), no `received_at` (still open).

**Contract with the backend:** the views read these `dispatch_events` metadata keys: `pickupWindow`, `previousWindow`, `rmaId`, `approvedAt`, `cancelledAt`, `status`, `changeType`, `receivedAt`. Renaming one empties part of a view without an error.

**What cannot be rebuilt:** receipt versions overwritten before this migration (the backfill copies the version in force, `reconstructed = TRUE`), and supplier windows that were never logged by a scheduling or rescheduling.

**`down.sql` is destructive:** it drops the receipt history. A later re-apply only recovers the versions in force.
