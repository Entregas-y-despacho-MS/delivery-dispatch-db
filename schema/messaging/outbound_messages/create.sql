-- Durable outbox for messages that must be published to another system.
CREATE TABLE outbound_messages (
    message_id        UUID            NOT NULL,                          -- unique outgoing message identifier
    status            VARCHAR(20)     NOT NULL DEFAULT 'pending',        -- pending | sent | failed
    type              VARCHAR(100)    NOT NULL,                          -- event type to publish
    payload           JSONB           NOT NULL,                          -- message body to publish
    attempts          INT             NOT NULL DEFAULT 0,                -- number of publish attempts already made
    next_attempt_at   TIMESTAMPTZ     NOT NULL DEFAULT NOW(),            -- earliest time the publisher may retry
    created_at        TIMESTAMPTZ     NOT NULL DEFAULT NOW(),            -- time the outbox message was created
    updated_at        TIMESTAMPTZ     NOT NULL DEFAULT NOW(),            -- time the delivery state last changed
    -- Correlation of the complaint updates sent to CRM (ST-299.2, migration 035); NULL for every other message type.
    crm_case_id       VARCHAR(64),                                       -- CRM case the update belongs to
    record_version    INT,                                               -- per-complaint counter that orders the updates (the contract's recordVersion)
    last_error        VARCHAR(500),                                      -- sanitized reason of the last failed publish attempt (no stack, no payload)
    PRIMARY KEY (message_id),
    FOREIGN KEY (status) REFERENCES outbound_message_statuses(status),
    CONSTRAINT chk_outbound_messages_attempts CHECK (attempts >= 0),
    CONSTRAINT chk_outbound_messages_crm_correlation CHECK (
        (crm_case_id IS NULL AND record_version IS NULL)
        OR (crm_case_id IS NOT NULL AND char_length(btrim(crm_case_id)) > 0 AND record_version IS NOT NULL AND record_version >= 1)
    )
);

CREATE INDEX idx_outbound_messages_status_next_attempt_at
    ON outbound_messages(status, next_attempt_at);

-- One outgoing update per (CRM case, recordVersion): a retried operation never queues a second logical message.
CREATE UNIQUE INDEX uq_outbound_messages_crm_case_record_version
    ON outbound_messages(crm_case_id, record_version) WHERE crm_case_id IS NOT NULL;
