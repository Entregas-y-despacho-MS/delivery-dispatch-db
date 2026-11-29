DROP INDEX IF EXISTS uq_delivery_complaint_cases_cancellation_request_id;

ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_outcome;
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_status;
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_cancellation_request;

-- A cancellation that was asked for and not confirmed goes back to approved (its pending request is lost with the columns).
UPDATE delivery_complaint_cases SET authorization_status = 'approved' WHERE authorization_status = 'cancel_pending';

ALTER TABLE delivery_complaint_cases
    DROP COLUMN IF EXISTS cancellation_record_version,
    DROP COLUMN IF EXISTS cancellation_reason_code,
    DROP COLUMN IF EXISTS cancellation_requested_at,
    DROP COLUMN IF EXISTS cancellation_request_id;

-- The checks of migration 036.
ALTER TABLE delivery_complaint_cases
    ADD CONSTRAINT chk_delivery_complaint_cases_authorization_status
    CHECK (authorization_status IS NULL OR authorization_status IN ('approved', 'rejected', 'cancelled'));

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

ALTER TABLE dispatches DROP CONSTRAINT IF EXISTS chk_dispatches_return_pickup_record_version;
ALTER TABLE dispatches DROP COLUMN IF EXISTS return_pickup_record_version;
