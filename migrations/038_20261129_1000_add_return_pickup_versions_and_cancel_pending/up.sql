-- ST-308.4 (ES-308, RF-U22): the lifecycle of a return pickup is told to Inventory (dispatch.return_pickup.status_changed and
-- .exception_reported share one version sequence per pickup) and a cancellation of an approved RMA is asked for before it is done
-- (dispatch.return_authorization.cancel_requested, `cancel_pending` until Inventory confirms). Extends dispatches (migration 013 and
-- later) and delivery_complaint_cases (030/032/035/036); nothing is duplicated and existing rows keep working.

-- Last recordVersion assigned to a message about the return pickup. 0 = none yet, which is the legitimate initial state, so the
-- DEFAULT is permanent. Only a warehouse_return_pickup ever raises it; every other dispatch stays at 0.
ALTER TABLE dispatches
    ADD COLUMN IF NOT EXISTS return_pickup_record_version  INT  NOT NULL DEFAULT 0;  -- last recordVersion of the Inventory messages about the return pickup

-- The cancellation Despachos asks Inventory for. All four are NULL until one is requested; they are kept once it is done (history).
ALTER TABLE delivery_complaint_cases
    ADD COLUMN IF NOT EXISTS cancellation_request_id       VARCHAR(100),   -- messageId of dispatch.return_authorization.cancel_requested
    ADD COLUMN IF NOT EXISTS cancellation_requested_at     TIMESTAMPTZ,    -- when Despachos asked for the cancellation
    ADD COLUMN IF NOT EXISTS cancellation_reason_code      VARCHAR(40),    -- coded cause of the request
    ADD COLUMN IF NOT EXISTS cancellation_record_version   INT;            -- recordVersion of the request (assigned by Despachos, per RMA)

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_dispatches_return_pickup_record_version' AND conrelid = 'dispatches'::regclass) THEN
        ALTER TABLE dispatches
            ADD CONSTRAINT chk_dispatches_return_pickup_record_version
            CHECK (return_pickup_record_version >= 0);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_delivery_complaint_cases_cancellation_request' AND conrelid = 'delivery_complaint_cases'::regclass) THEN
        ALTER TABLE delivery_complaint_cases
            ADD CONSTRAINT chk_delivery_complaint_cases_cancellation_request
            CHECK (
                (cancellation_request_id IS NULL AND cancellation_requested_at IS NULL
                    AND cancellation_reason_code IS NULL AND cancellation_record_version IS NULL)
                OR (cancellation_request_id IS NOT NULL AND char_length(btrim(cancellation_request_id)) > 0
                    AND cancellation_requested_at IS NOT NULL
                    AND cancellation_reason_code IS NOT NULL AND cancellation_reason_code ~ '^[A-Z][A-Z0-9_]{1,39}$'
                    AND cancellation_record_version IS NOT NULL AND cancellation_record_version >= 1
                    AND rma_id IS NOT NULL)
            );
    END IF;
END $$;

-- The status set grows (`cancel_pending`) and the coherence check learns it. Both are replaced; the rows that exist satisfy the
-- new, wider definition (it only adds a branch), so the replacement cannot fail on data.
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_outcome;
ALTER TABLE delivery_complaint_cases DROP CONSTRAINT IF EXISTS chk_delivery_complaint_cases_authorization_status;

ALTER TABLE delivery_complaint_cases
    ADD CONSTRAINT chk_delivery_complaint_cases_authorization_status
    CHECK (authorization_status IS NULL OR authorization_status IN ('approved', 'cancel_pending', 'rejected', 'cancelled'));

-- `cancel_pending` is an approved RMA whose cancellation was requested and not confirmed yet: it keeps the RMA and the approval
-- instant, has no reason of its own (the request's reason is in cancellation_reason_code) and must have the request.
ALTER TABLE delivery_complaint_cases
    ADD CONSTRAINT chk_delivery_complaint_cases_authorization_outcome
    CHECK (
        (authorization_status IS NULL
            AND authorization_reason_code IS NULL AND authorization_decided_at IS NULL AND authorization_record_version IS NULL
            AND cancellation_request_id IS NULL)
        OR (authorization_status IS NOT NULL
            AND authorization_request_id IS NOT NULL AND authorization_decided_at IS NOT NULL
            AND (
                (authorization_status = 'rejected' AND rma_id IS NULL
                    AND authorization_reason_code IS NOT NULL AND authorization_record_version IS NOT NULL AND authorization_record_version >= 1
                    AND cancellation_request_id IS NULL)
                OR (authorization_status = 'approved' AND rma_id IS NOT NULL
                    AND authorization_reason_code IS NULL AND authorization_record_version IS NULL
                    AND cancellation_request_id IS NULL)
                OR (authorization_status = 'cancel_pending' AND rma_id IS NOT NULL
                    AND authorization_reason_code IS NULL AND authorization_record_version IS NULL
                    AND cancellation_request_id IS NOT NULL)
                OR (authorization_status = 'cancelled' AND rma_id IS NOT NULL
                    AND authorization_reason_code IS NOT NULL AND authorization_record_version IS NULL)
            ))
    );

-- A cancellation request belongs to one case.
CREATE UNIQUE INDEX IF NOT EXISTS uq_delivery_complaint_cases_cancellation_request_id
    ON delivery_complaint_cases(cancellation_request_id) WHERE cancellation_request_id IS NOT NULL;
