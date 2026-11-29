-- Reporting views of supplier appointments and RMA returns. They read facts that are already append-only
-- (`dispatch_events`, `warehouse_receipt_versions`) so a past case can be rebuilt without depending on the
-- current state of the dispatch. They depend on the keys the backend writes in `dispatch_events.metadata`.

-- Every window a supplier pickup was committed to, in order. A pickup whose first logged event is already a
-- rescheduling also gets the window it replaced (`previous_window`, reconstructed).
CREATE VIEW supplier_pickup_appointment_versions AS
WITH events AS (
    SELECT e.dispatch_id, e.dispatch_event_id, e.event_type, e.created_at, e.metadata, d.created_at AS dispatch_created_at,
           (e.metadata->'pickupWindow'->>'startsAt')::timestamptz AS window_start,
           (e.metadata->'pickupWindow'->>'endsAt')::timestamptz   AS window_end
      FROM dispatch_events e
      JOIN dispatches d ON d.dispatch_id = e.dispatch_id
      JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id AND t.name = 'supplier_pickup'
     WHERE e.event_type IN ('pickup_scheduled', 'pickup_rescheduled')
), first_events AS (
    SELECT DISTINCT ON (dispatch_id) * FROM events ORDER BY dispatch_id, created_at, dispatch_event_id
), versions AS (
    SELECT dispatch_id, dispatch_event_id,
           CASE WHEN event_type = 'pickup_scheduled' THEN 'scheduled' ELSE 'rescheduled' END AS source,
           window_start, window_end, created_at AS effective_at, FALSE AS reconstructed, 1 AS kind_order
      FROM events
     UNION ALL
    SELECT dispatch_id, dispatch_event_id, 'previous_window',
           (metadata->'previousWindow'->>'startsAt')::timestamptz,
           (metadata->'previousWindow'->>'endsAt')::timestamptz,
           LEAST(dispatch_created_at, created_at), TRUE, 0
      FROM first_events
     WHERE event_type = 'pickup_rescheduled'
)
SELECT dispatch_id, dispatch_event_id, source, window_start, window_end, effective_at, reconstructed,
       ROW_NUMBER() OVER (PARTITION BY dispatch_id ORDER BY effective_at, kind_order, dispatch_event_id)::int AS position
  FROM versions
 WHERE window_start IS NOT NULL AND window_end >= window_start;

-- One row per supplier pickup with an appointment: the one it is measured against. A later window replaces
-- the previous one only if it was set on or before the previous one expired.
CREATE VIEW supplier_pickup_measured_appointments AS
WITH ordered AS (
    SELECT v.*, LEAD(v.effective_at) OVER (PARTITION BY v.dispatch_id ORDER BY v.position) AS replaced_at
      FROM supplier_pickup_appointment_versions v
), measured AS (
    SELECT DISTINCT ON (dispatch_id) *
      FROM ordered
     WHERE replaced_at IS NULL OR replaced_at > window_end
     ORDER BY dispatch_id, position
), history AS (
    SELECT dispatch_id, COUNT(*)::int AS appointment_count, BOOL_OR(reconstructed) AS has_reconstructed_versions
      FROM supplier_pickup_appointment_versions
     GROUP BY dispatch_id
), cancellations AS (
    SELECT DISTINCT ON (dispatch_id) dispatch_id, COALESCE((metadata->>'cancelledAt')::timestamptz, created_at) AS cancelled_at
      FROM dispatch_events
     WHERE event_type = 'status_changed' AND metadata->>'status' = 'cancelled'
     ORDER BY dispatch_id, created_at, dispatch_event_id
)
SELECT m.dispatch_id,
       d.source_order_ref          AS purchase_order_ref,
       m.window_start,
       m.window_end,
       m.source,
       h.appointment_count,
       h.has_reconstructed_versions,
       m.replaced_at IS NOT NULL   AS replaced_after_expiry,
       d.custody_received_at       AS picked_up_at,
       c.cancelled_at,
       COALESCE(c.cancelled_at <= m.window_end, FALSE) AS excluded_by_cancellation
  FROM measured m
  JOIN history h ON h.dispatch_id = m.dispatch_id
  JOIN dispatches d ON d.dispatch_id = m.dispatch_id
  LEFT JOIN cancellations c ON c.dispatch_id = m.dispatch_id;

-- One row per RMA known by an approval or by a physical receipt, with each clock and where it comes from.
-- `approved_at` is Inventory's first approval; `received_at` is the first physical receipt, as first reported.
CREATE VIEW rma_return_cycles AS
WITH approvals AS (
    SELECT DISTINCT ON (e.metadata->>'rmaId')
           e.metadata->>'rmaId' AS rma_id, e.dispatch_id, (e.metadata->>'approvedAt')::timestamptz AS approved_at
      FROM dispatch_events e
      JOIN dispatches d ON d.dispatch_id = e.dispatch_id
      JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id AND t.name = 'warehouse_return_pickup'
     WHERE e.event_type IN ('created_from_rma', 'updated_from_rma')
       AND e.metadata->>'rmaId' IS NOT NULL AND e.metadata->>'approvedAt' IS NOT NULL
     ORDER BY e.metadata->>'rmaId', e.created_at, e.dispatch_event_id
), first_reports AS (
    SELECT DISTINCT ON (receipt_id, reference_id) *
      FROM warehouse_receipt_versions
     WHERE reference_type = 'rma'
     ORDER BY receipt_id, reference_id, warehouse_receipt_version_id
), first_receipts AS (
    SELECT DISTINCT ON (reference_id) * FROM first_reports ORDER BY reference_id, received_at, warehouse_receipt_version_id
), receipt_totals AS (
    SELECT reference_id, COUNT(DISTINCT receipt_id)::int AS receipt_count, BOOL_OR(reconstructed) AS has_reconstructed_receipts
      FROM warehouse_receipt_versions
     WHERE reference_type = 'rma'
     GROUP BY reference_id
), cycles AS (
    SELECT COALESCE(a.rma_id, r.reference_id) AS rma_id, a.dispatch_id, a.approved_at,
           r.receipt_id, r.received_at, r.result AS received_result, r.status AS received_status, r.record_version
      FROM approvals a
      FULL JOIN first_receipts r ON r.reference_id = a.rma_id
), pickup_cancellations AS (
    SELECT DISTINCT ON (dispatch_id) dispatch_id,
           COALESCE((metadata->>'cancelledAt')::timestamptz, created_at) AS cancelled_at,
           CASE WHEN event_type = 'cancelled_from_rma' THEN 'inventory' ELSE 'coordinator' END AS cancellation_source
      FROM dispatch_events
     WHERE event_type = 'cancelled_from_rma' OR (event_type = 'status_changed' AND metadata->>'status' = 'cancelled')
     ORDER BY dispatch_id, created_at, dispatch_event_id
), cancellation_requests AS (
    SELECT dispatch_id, MIN((metadata->>'receivedAt')::timestamptz) AS cancel_requested_at
      FROM dispatch_events
     WHERE event_type = 'change_requires_attention' AND metadata->>'changeType' = 'rma_cancelled'
     GROUP BY dispatch_id
)
SELECT y.rma_id,
       y.dispatch_id                AS pickup_dispatch_id,
       s.name                       AS pickup_status,
       y.approved_at,
       d.custody_received_at        AS picked_up_at,
       y.receipt_id,
       y.received_at,
       y.received_result,
       y.received_status,
       w.result                     AS current_result,
       (w.record_version > y.record_version) AS receipt_corrected,
       COALESCE(n.receipt_count, 0) AS receipt_count,
       COALESCE(n.has_reconstructed_receipts, FALSE) AS has_reconstructed_receipts,
       k.delivery_complaint_case_id AS complaint_id,
       k.crm_case_id,
       k.dispatch_id                AS complaint_dispatch_id,
       x.cancelled_at,
       x.cancellation_source,
       q.cancel_requested_at
  FROM cycles y
  LEFT JOIN dispatches d ON d.dispatch_id = y.dispatch_id
  LEFT JOIN dispatch_statuses s ON s.dispatch_status_id = d.dispatch_status_id
  LEFT JOIN warehouse_receipts w ON w.receipt_id = y.receipt_id
  LEFT JOIN receipt_totals n ON n.reference_id = y.rma_id
  LEFT JOIN delivery_complaint_cases k ON k.rma_id = y.rma_id
  LEFT JOIN pickup_cancellations x ON x.dispatch_id = y.dispatch_id
  LEFT JOIN cancellation_requests q ON q.dispatch_id = y.dispatch_id
 WHERE y.rma_id NOT LIKE 'MANUAL-%';
