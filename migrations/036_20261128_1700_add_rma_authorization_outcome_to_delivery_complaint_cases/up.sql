-- ST-308.3 (ES-308, RF-U22): record the outcome of the RMA authorization (Inventory's decision) on the complaint case.
-- Extends delivery_complaint_cases (030/032/035); nothing is duplicated. All four columns are nullable: NULL = no decision yet,
-- which is the legitimate state of every existing case, so there is no backfill and no temporary default.

ALTER TABLE delivery_complaint_cases
    ADD COLUMN IF NOT EXISTS authorization_status          VARCHAR(20),   -- approved | rejected | cancelled; NULL = Inventory has not decided
    ADD COLUMN IF NOT EXISTS authorization_reason_code     VARCHAR(40),   -- reasonCode of the rejection or of the cancellation; NULL when approved or undecided
    ADD COLUMN IF NOT EXISTS authorization_decided_at      TIMESTAMPTZ,   -- when Inventory decided (the instant carried by the message)
    ADD COLUMN IF NOT EXISTS authorization_record_version  INT;           -- recordVersion of the rejection (sequence by authorizationRequestId); NULL otherwise

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_delivery_complaint_cases_authorization_status' AND conrelid = 'delivery_complaint_cases'::regclass) THEN
        ALTER TABLE delivery_complaint_cases
            ADD CONSTRAINT chk_delivery_complaint_cases_authorization_status
            CHECK (authorization_status IS NULL OR authorization_status IN ('approved', 'rejected', 'cancelled'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_delivery_complaint_cases_authorization_reason_code' AND conrelid = 'delivery_complaint_cases'::regclass) THEN
        ALTER TABLE delivery_complaint_cases
            ADD CONSTRAINT chk_delivery_complaint_cases_authorization_reason_code
            CHECK (authorization_reason_code IS NULL OR authorization_reason_code ~ '^[A-Z][A-Z0-9_]{1,39}$');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_delivery_complaint_cases_authorization_outcome' AND conrelid = 'delivery_complaint_cases'::regclass) THEN
        ALTER TABLE delivery_complaint_cases
            ADD CONSTRAINT chk_delivery_complaint_cases_authorization_outcome
            CHECK (
                (authorization_status IS NULL
                    AND authorization_reason_code IS NULL AND authorization_decided_at IS NULL AND authorization_record_version IS NULL)
                OR (authorization_status IS NOT NULL
                    AND authorization_request_id IS NOT NULL AND authorization_decided_at IS NOT NULL
                    AND (
                        (authorization_status = 'rejected' AND rma_id IS NULL
                            AND authorization_reason_code IS NOT NULL AND authorization_record_version IS NOT NULL AND authorization_record_version >= 1)
                        OR (authorization_status = 'approved' AND rma_id IS NOT NULL
                            AND authorization_reason_code IS NULL AND authorization_record_version IS NULL)
                        OR (authorization_status = 'cancelled' AND rma_id IS NOT NULL
                            AND authorization_reason_code IS NOT NULL AND authorization_record_version IS NULL)
                    ))
            );
    END IF;
END $$;
