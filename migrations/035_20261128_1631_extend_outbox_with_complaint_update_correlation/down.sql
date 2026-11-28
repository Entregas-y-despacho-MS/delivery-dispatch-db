DROP INDEX IF EXISTS uq_outbound_messages_crm_case_record_version;

ALTER TABLE outbound_messages DROP CONSTRAINT IF EXISTS chk_outbound_messages_crm_correlation;
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_outbound_record_version;

ALTER TABLE outbound_messages
    DROP COLUMN IF EXISTS last_error,
    DROP COLUMN IF EXISTS record_version,
    DROP COLUMN IF EXISTS crm_case_id;

ALTER TABLE delivery_complaint_cases
    DROP COLUMN IF EXISTS outbound_record_version;
