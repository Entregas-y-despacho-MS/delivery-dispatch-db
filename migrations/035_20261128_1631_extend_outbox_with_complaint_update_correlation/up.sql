-- ST-299.2 (ES-299, RF-U22): store the complaint updates sent to CRM in the outbox, correlated by case and version.
-- Extends outbound_messages (migration 012) and delivery_complaint_cases (030/032); nothing is duplicated and
-- every other outbox message keeps working: the new outbox columns are NULL for them.

-- Last recordVersion assigned to an update of the case (the contract's per-complaint counter). 0 = none yet,
-- which is the legitimate initial state, so the DEFAULT is permanent.
ALTER TABLE delivery_complaint_cases
    ADD COLUMN IF NOT EXISTS outbound_record_version  INT  NOT NULL DEFAULT 0;  -- last recordVersion assigned to an update of the case

ALTER TABLE outbound_messages
    ADD COLUMN IF NOT EXISTS crm_case_id     VARCHAR(64),   -- CRM case the update belongs to; NULL for other message types
    ADD COLUMN IF NOT EXISTS record_version  INT,           -- per-complaint counter that orders the updates; NULL for other message types
    ADD COLUMN IF NOT EXISTS last_error      VARCHAR(500);  -- sanitized reason of the last failed publish attempt

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_delivery_complaint_cases_outbound_record_version' AND conrelid = 'delivery_complaint_cases'::regclass) THEN
        ALTER TABLE delivery_complaint_cases
            ADD CONSTRAINT chk_delivery_complaint_cases_outbound_record_version
            CHECK (outbound_record_version >= 0);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_outbound_messages_crm_correlation' AND conrelid = 'outbound_messages'::regclass) THEN
        ALTER TABLE outbound_messages
            ADD CONSTRAINT chk_outbound_messages_crm_correlation
            CHECK (
                (crm_case_id IS NULL AND record_version IS NULL)
                OR (crm_case_id IS NOT NULL AND char_length(btrim(crm_case_id)) > 0 AND record_version IS NOT NULL AND record_version >= 1)
            );
    END IF;
END $$;

-- One outgoing update per (CRM case, recordVersion): a retried operation never queues a second logical message.
CREATE UNIQUE INDEX IF NOT EXISTS uq_outbound_messages_crm_case_record_version
    ON outbound_messages(crm_case_id, record_version) WHERE crm_case_id IS NOT NULL;
