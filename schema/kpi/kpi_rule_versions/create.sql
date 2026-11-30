-- Every version of the rule of an indicator, global or an exception for one zone. A rule is never edited: a
-- new version closes the open one of the same indicator and scope. Dates are Bolivia days and a version is in
-- force in [valid_from, valid_to). A version replaced before its first day keeps an empty range: it stays in
-- the history and never applies. No updated_at: the only change allowed is closing it once.
-- btree_gist lets the exclusion constraint compare the scalar columns next to the date range.
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE kpi_rule_versions (
    kpi_rule_version_id      SERIAL,
    kpi_id                   INT             NOT NULL,
    delivery_zone_id         INT,                                   -- NULL = global rule; set = exception for that zone
    previous_version_id      INT,                                   -- version this one replaced, same indicator and scope
    created_by               INT             NOT NULL,              -- who set the rule
    closed_by                INT,                                   -- who closed it (replacing or retiring it)
    target_value             NUMERIC(10,2)   NOT NULL,              -- on target: at least (higher) or at most (lower) this
    critical_value           NUMERIC(10,2)   NOT NULL,              -- critical beyond it; between both it is a warning
    min_sample               INT             NOT NULL,              -- smallest sample that can be judged against the target
    evaluation_window_days   INT             NOT NULL,              -- days the indicator is evaluated over
    alert_count_threshold    INT,                                   -- optional extra alert: this many events...
    alert_window_days        INT,                                   -- ...within this many days
    change_reason            VARCHAR(500)    NOT NULL,              -- why this version was created
    exception_justification  VARCHAR(500),                          -- why the zone needs its own rule (exceptions only)
    close_reason             VARCHAR(500),                          -- why it was closed
    valid_from               DATE            NOT NULL,              -- first Bolivia day in force
    valid_to                 DATE,                                  -- first Bolivia day no longer in force; NULL = open
    closed_at                TIMESTAMPTZ,
    created_at               TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (kpi_rule_version_id),
    FOREIGN KEY (kpi_id)              REFERENCES kpis(kpi_id),
    FOREIGN KEY (delivery_zone_id)    REFERENCES delivery_zones(delivery_zone_id),
    FOREIGN KEY (previous_version_id) REFERENCES kpi_rule_versions(kpi_rule_version_id),
    FOREIGN KEY (created_by)          REFERENCES users(user_id) ON DELETE RESTRICT,
    FOREIGN KEY (closed_by)           REFERENCES users(user_id) ON DELETE RESTRICT,
    CONSTRAINT chk_kpi_rule_versions_values CHECK (target_value >= 0 AND critical_value >= 0),
    CONSTRAINT chk_kpi_rule_versions_sample CHECK (min_sample >= 1 AND evaluation_window_days >= 1),
    CONSTRAINT chk_kpi_rule_versions_alert CHECK (
        (alert_count_threshold IS NULL AND alert_window_days IS NULL)
        OR (alert_count_threshold >= 1 AND alert_window_days >= 1 AND alert_count_threshold IS NOT NULL AND alert_window_days IS NOT NULL)
    ),
    CONSTRAINT chk_kpi_rule_versions_reason CHECK (char_length(btrim(change_reason)) > 0),
    CONSTRAINT chk_kpi_rule_versions_exception CHECK (
        (delivery_zone_id IS NULL AND exception_justification IS NULL)
        OR (delivery_zone_id IS NOT NULL AND exception_justification IS NOT NULL AND char_length(btrim(exception_justification)) > 0)
    ),
    CONSTRAINT chk_kpi_rule_versions_range CHECK (valid_to IS NULL OR valid_to >= valid_from),
    CONSTRAINT chk_kpi_rule_versions_closing CHECK (
        (valid_to IS NULL AND closed_by IS NULL AND closed_at IS NULL AND close_reason IS NULL)
        OR (valid_to IS NOT NULL AND closed_by IS NOT NULL AND closed_at IS NOT NULL
            AND close_reason IS NOT NULL AND char_length(btrim(close_reason)) > 0)
    ),
    -- Two versions of the same indicator and scope never share a day (zone 0 stands for the global scope).
    CONSTRAINT ex_kpi_rule_versions_no_overlap EXCLUDE USING gist (
        kpi_id WITH =, (COALESCE(delivery_zone_id, 0)) WITH =, daterange(valid_from, valid_to, '[)') WITH &&
    )
);

CREATE INDEX idx_kpi_rule_versions_kpi_zone ON kpi_rule_versions(kpi_id, delivery_zone_id, valid_from);
CREATE INDEX idx_kpi_rule_versions_delivery_zone_id ON kpi_rule_versions(delivery_zone_id);
CREATE INDEX idx_kpi_rule_versions_previous_version_id ON kpi_rule_versions(previous_version_id);
CREATE INDEX idx_kpi_rule_versions_created_by ON kpi_rule_versions(created_by);
CREATE INDEX idx_kpi_rule_versions_closed_by ON kpi_rule_versions(closed_by);

-- The rule that applies to an indicator on a Bolivia day: the exception of the zone if there is one, else the
-- global rule. Without a zone only the global rule applies. No row means the indicator is only informative.
-- For a past period, ask for its last day.
CREATE FUNCTION kpi_rule_in_force(p_kpi_code VARCHAR, p_delivery_zone_id INT, p_day DATE)
RETURNS SETOF kpi_rule_versions AS $$
    SELECT v.*
      FROM kpi_rule_versions v
      JOIN kpis k ON k.kpi_id = v.kpi_id
     WHERE k.code = p_kpi_code
       AND (v.delivery_zone_id IS NULL OR v.delivery_zone_id = p_delivery_zone_id)
       AND v.valid_from <= p_day
       AND (v.valid_to IS NULL OR p_day < v.valid_to)
     ORDER BY v.delivery_zone_id NULLS LAST
     LIMIT 1;
$$ LANGUAGE sql STABLE;
