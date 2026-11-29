-- Append-only copy of every version of a warehouse receipt. `warehouse_receipts` keeps only the latest
-- one (a correction overwrites its date and result), so the first physical receipt of an RMA would be
-- lost. Written only by the trigger on `warehouse_receipts`. No updated_at: a version never changes.
CREATE TABLE warehouse_receipt_versions (
    warehouse_receipt_version_id  SERIAL,
    receipt_id                    VARCHAR(100)    NOT NULL,                  -- receipt the version belongs to
    reference_type                VARCHAR(20)     NOT NULL,                  -- rma | purchase_order
    reference_id                  VARCHAR(100)    NOT NULL,                  -- rmaId or purchase order id, as reported in this version
    result                        VARCHAR(20)     NOT NULL,                  -- complete | with_differences | rejected
    status                        VARCHAR(20)     NOT NULL,                  -- applied | orphan
    received_at                   TIMESTAMPTZ     NOT NULL,                  -- physical receipt, as reported in this version
    record_version                BIGINT          NOT NULL,                  -- version of the message
    reconstructed                 BOOLEAN         NOT NULL DEFAULT FALSE,    -- TRUE when copied from a receipt that existed before this history
    created_at                    TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (warehouse_receipt_version_id),
    FOREIGN KEY (receipt_id) REFERENCES warehouse_receipts(receipt_id) ON DELETE CASCADE
);

CREATE INDEX idx_warehouse_receipt_versions_receipt_id ON warehouse_receipt_versions(receipt_id);
CREATE INDEX idx_warehouse_receipt_versions_reference ON warehouse_receipt_versions(reference_type, reference_id);
