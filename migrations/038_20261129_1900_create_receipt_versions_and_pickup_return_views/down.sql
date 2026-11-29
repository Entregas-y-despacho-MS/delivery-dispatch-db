DROP VIEW IF EXISTS rma_return_cycles;
DROP VIEW IF EXISTS supplier_pickup_measured_appointments;
DROP VIEW IF EXISTS supplier_pickup_appointment_versions;
DROP TRIGGER IF EXISTS trg_warehouse_receipts_capture_version ON warehouse_receipts;
DROP TABLE IF EXISTS warehouse_receipt_versions;
DROP FUNCTION IF EXISTS fn_warehouse_receipt_versions_capture();
DROP FUNCTION IF EXISTS fn_warehouse_receipt_versions_prevent_update();
