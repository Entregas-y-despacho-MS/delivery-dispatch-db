ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_outcome;
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_reason_code;
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_status;

ALTER TABLE delivery_complaint_cases
    DROP COLUMN IF EXISTS authorization_record_version,
    DROP COLUMN IF EXISTS authorization_decided_at,
    DROP COLUMN IF EXISTS authorization_reason_code,
    DROP COLUMN IF EXISTS authorization_status;
