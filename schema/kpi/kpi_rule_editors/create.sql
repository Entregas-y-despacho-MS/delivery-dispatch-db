-- Permission for one user to edit the rules of one indicator (its global rule and its zone exceptions). The
-- administrator and root can edit every indicator and need no row. Empty by default. A permission is revoked,
-- never deleted, so the history of who could edit is kept. It does not touch any other permission.
CREATE TABLE kpi_rule_editors (
    kpi_rule_editor_id  SERIAL,
    kpi_id              INT             NOT NULL,
    user_id             INT             NOT NULL,              -- who may edit
    granted_by          INT             NOT NULL,
    revoked_by          INT,
    grant_reason        VARCHAR(500)    NOT NULL,
    revoke_reason       VARCHAR(500),
    granted_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    revoked_at          TIMESTAMPTZ,
    PRIMARY KEY (kpi_rule_editor_id),
    FOREIGN KEY (kpi_id)     REFERENCES kpis(kpi_id),
    FOREIGN KEY (user_id)    REFERENCES users(user_id) ON DELETE RESTRICT,
    FOREIGN KEY (granted_by) REFERENCES users(user_id) ON DELETE RESTRICT,
    FOREIGN KEY (revoked_by) REFERENCES users(user_id) ON DELETE RESTRICT,
    CONSTRAINT chk_kpi_rule_editors_grant_reason CHECK (char_length(btrim(grant_reason)) > 0),
    CONSTRAINT chk_kpi_rule_editors_revocation CHECK (
        (revoked_at IS NULL AND revoked_by IS NULL AND revoke_reason IS NULL)
        OR (revoked_at IS NOT NULL AND revoked_by IS NOT NULL AND revoke_reason IS NOT NULL AND char_length(btrim(revoke_reason)) > 0)
    )
);

CREATE UNIQUE INDEX uq_kpi_rule_editors_active ON kpi_rule_editors(user_id, kpi_id) WHERE revoked_at IS NULL;
CREATE INDEX idx_kpi_rule_editors_kpi_id ON kpi_rule_editors(kpi_id);
CREATE INDEX idx_kpi_rule_editors_granted_by ON kpi_rule_editors(granted_by);
CREATE INDEX idx_kpi_rule_editors_revoked_by ON kpi_rule_editors(revoked_by);
