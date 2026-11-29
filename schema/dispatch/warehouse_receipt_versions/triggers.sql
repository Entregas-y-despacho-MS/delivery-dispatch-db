CREATE OR REPLACE FUNCTION fn_warehouse_receipt_versions_capture() RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'UPDATE'
       AND (OLD.reference_type, OLD.reference_id, OLD.result, OLD.status, OLD.received_at, OLD.record_version)
           IS NOT DISTINCT FROM
           (NEW.reference_type, NEW.reference_id, NEW.result, NEW.status, NEW.received_at, NEW.record_version) THEN
        RETURN NEW;
    END IF;
    INSERT INTO warehouse_receipt_versions (receipt_id, reference_type, reference_id, result, status, received_at, record_version)
    VALUES (NEW.receipt_id, NEW.reference_type, NEW.reference_id, NEW.result, NEW.status, NEW.received_at, NEW.record_version);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_warehouse_receipts_capture_version
    AFTER INSERT OR UPDATE ON warehouse_receipts
    FOR EACH ROW EXECUTE FUNCTION fn_warehouse_receipt_versions_capture();

CREATE OR REPLACE FUNCTION fn_warehouse_receipt_versions_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'warehouse_receipt_versions is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_warehouse_receipt_versions_prevent_update
    BEFORE UPDATE ON warehouse_receipt_versions
    FOR EACH ROW EXECUTE FUNCTION fn_warehouse_receipt_versions_prevent_update();
