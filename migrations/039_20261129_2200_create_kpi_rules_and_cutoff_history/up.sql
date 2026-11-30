-- The seven management indicators. Their code, direction and unit are part of what they mean, so they are
-- fixed: a trigger rejects changing them. Formulas and populations live in the backend that computes them.
CREATE TABLE IF NOT EXISTS kpis (
    kpi_id            SERIAL,
    code              VARCHAR(40)     NOT NULL,              -- stable identifier used by the backend
    name              VARCHAR(150)    NOT NULL,              -- label shown to the user
    better_direction  VARCHAR(10)     NOT NULL,              -- higher | lower: which way the value improves
    unit              VARCHAR(30)     NOT NULL,              -- percent | per_100_vehicle_days | days
    created_at        TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (kpi_id),
    CONSTRAINT uq_kpis_code UNIQUE (code),
    CONSTRAINT chk_kpis_better_direction CHECK (better_direction IN ('higher', 'lower')),
    CONSTRAINT chk_kpis_unit CHECK (unit IN ('percent', 'per_100_vehicle_days', 'days'))
);

INSERT INTO kpis (code, name, better_direction, unit) VALUES
    ('delivery_promise_compliance',     'Promesas de entrega cumplidas',                  'higher', 'percent'),
    ('route_cutoff_coverage',           'Despachos con ruta confirmada al corte',         'higher', 'percent'),
    ('execution_incident_rate',         'Despachos ejecutados con incidencia',            'lower',  'percent'),
    ('vehicle_breakdown_rate',          'Averías mecánicas por 100 jornadas-vehículo',    'lower',  'per_100_vehicle_days'),
    ('driver_attributable_delay_rate',  'Retrasos atribuibles al repartidor',             'lower',  'percent'),
    ('pickup_appointment_compliance',   'Citas de recojo cumplidas',                      'higher', 'percent'),
    ('rma_receipt_median_days',         'Mediana de días hasta la recepción de un RMA',   'lower',  'days')
ON CONFLICT (code) DO NOTHING;

CREATE OR REPLACE FUNCTION fn_kpis_keep_meaning() RETURNS TRIGGER AS $$
BEGIN
    IF (NEW.code, NEW.better_direction, NEW.unit) IS DISTINCT FROM (OLD.code, OLD.better_direction, OLD.unit) THEN
        RAISE EXCEPTION 'kpis: code, better_direction and unit are fixed';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_kpis_keep_meaning ON kpis;
CREATE TRIGGER trg_kpis_keep_meaning
    BEFORE UPDATE ON kpis
    FOR EACH ROW EXECUTE FUNCTION fn_kpis_keep_meaning();

-- Every version of the rule of an indicator, global or an exception for one zone. A rule is never edited: a
-- new version closes the open one of the same indicator and scope. Dates are Bolivia days and a version is in
-- force in [valid_from, valid_to). A version replaced before its first day keeps an empty range: it stays in
-- the history and never applies. No updated_at: the only change allowed is closing it once.
-- btree_gist lets the exclusion constraint compare the scalar columns next to the date range.
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE IF NOT EXISTS kpi_rule_versions (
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

CREATE INDEX IF NOT EXISTS idx_kpi_rule_versions_kpi_zone ON kpi_rule_versions(kpi_id, delivery_zone_id, valid_from);
CREATE INDEX IF NOT EXISTS idx_kpi_rule_versions_delivery_zone_id ON kpi_rule_versions(delivery_zone_id);
CREATE INDEX IF NOT EXISTS idx_kpi_rule_versions_previous_version_id ON kpi_rule_versions(previous_version_id);
CREATE INDEX IF NOT EXISTS idx_kpi_rule_versions_created_by ON kpi_rule_versions(created_by);
CREATE INDEX IF NOT EXISTS idx_kpi_rule_versions_closed_by ON kpi_rule_versions(closed_by);

-- The rule that applies to an indicator on a Bolivia day: the exception of the zone if there is one, else the
-- global rule. Without a zone only the global rule applies. No row means the indicator is only informative.
-- For a past period, ask for its last day.
CREATE OR REPLACE FUNCTION kpi_rule_in_force(p_kpi_code VARCHAR, p_delivery_zone_id INT, p_day DATE)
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

CREATE OR REPLACE FUNCTION fn_kpi_rule_versions_before_insert() RETURNS TRIGGER AS $$
DECLARE
    today     DATE := (NOW() AT TIME ZONE 'America/La_Paz')::date;
    indicator kpis%ROWTYPE;
    open_row  kpi_rule_versions%ROWTYPE;
BEGIN
    IF NEW.valid_to IS NOT NULL THEN
        RAISE EXCEPTION 'kpi_rule_versions: a new version is created open';
    END IF;
    IF NEW.valid_from < today THEN
        RAISE EXCEPTION 'kpi_rule_versions: a rule cannot start in the past (valid_from %, today %)', NEW.valid_from, today;
    END IF;

    SELECT * INTO indicator FROM kpis WHERE kpi_id = NEW.kpi_id;
    IF indicator.unit = 'percent' AND (NEW.target_value > 100 OR NEW.critical_value > 100) THEN
        RAISE EXCEPTION 'kpi_rule_versions: a percentage cannot exceed 100';
    END IF;
    IF (indicator.better_direction = 'higher' AND NEW.critical_value > NEW.target_value)
       OR (indicator.better_direction = 'lower' AND NEW.critical_value < NEW.target_value) THEN
        RAISE EXCEPTION 'kpi_rule_versions: the critical limit must be on the worse side of the target';
    END IF;

    -- One writer at a time per indicator and scope; the next one sees what the previous one committed.
    PERFORM pg_advisory_xact_lock(hashtext('kpi_rule_versions'), NEW.kpi_id * 100000 + COALESCE(NEW.delivery_zone_id, 0));
    SELECT * INTO open_row FROM kpi_rule_versions
     WHERE kpi_id = NEW.kpi_id AND delivery_zone_id IS NOT DISTINCT FROM NEW.delivery_zone_id AND valid_to IS NULL
       FOR UPDATE;
    NEW.previous_version_id := open_row.kpi_rule_version_id;
    IF open_row.kpi_rule_version_id IS NOT NULL THEN
        IF NEW.valid_from < open_row.valid_from THEN
            RAISE EXCEPTION 'kpi_rule_versions: a new version cannot start before the open one (%)', open_row.valid_from;
        END IF;
        UPDATE kpi_rule_versions
           SET valid_to = NEW.valid_from, closed_by = NEW.created_by, closed_at = NOW(), close_reason = NEW.change_reason
         WHERE kpi_rule_version_id = open_row.kpi_rule_version_id;
    ELSE
        -- After a retirement, the next version still records which one came before it.
        SELECT kpi_rule_version_id INTO NEW.previous_version_id FROM kpi_rule_versions
         WHERE kpi_id = NEW.kpi_id AND delivery_zone_id IS NOT DISTINCT FROM NEW.delivery_zone_id
         ORDER BY valid_to DESC, kpi_rule_version_id DESC LIMIT 1;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_kpi_rule_versions_before_insert ON kpi_rule_versions;
CREATE TRIGGER trg_kpi_rule_versions_before_insert
    BEFORE INSERT ON kpi_rule_versions
    FOR EACH ROW EXECUTE FUNCTION fn_kpi_rule_versions_before_insert();

-- The only change allowed: closing an open version once, from today on. Nothing else is rewritten.
CREATE OR REPLACE FUNCTION fn_kpi_rule_versions_only_close() RETURNS TRIGGER AS $$
BEGIN
    IF OLD.valid_to IS NOT NULL OR NEW.valid_to IS NULL
       OR (to_jsonb(NEW) - ARRAY['valid_to', 'closed_by', 'closed_at', 'close_reason'])
          IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['valid_to', 'closed_by', 'closed_at', 'close_reason']) THEN
        RAISE EXCEPTION 'kpi_rule_versions is append-only: only an open version can be closed';
    END IF;
    IF NEW.valid_to < (NOW() AT TIME ZONE 'America/La_Paz')::date THEN
        RAISE EXCEPTION 'kpi_rule_versions: a rule cannot be closed in the past';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_kpi_rule_versions_only_close ON kpi_rule_versions;
CREATE TRIGGER trg_kpi_rule_versions_only_close
    BEFORE UPDATE ON kpi_rule_versions
    FOR EACH ROW EXECUTE FUNCTION fn_kpi_rule_versions_only_close();

CREATE OR REPLACE FUNCTION fn_kpi_rule_versions_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'kpi_rule_versions is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_kpi_rule_versions_prevent_delete ON kpi_rule_versions;
CREATE TRIGGER trg_kpi_rule_versions_prevent_delete
    BEFORE DELETE ON kpi_rule_versions
    FOR EACH ROW EXECUTE FUNCTION fn_kpi_rule_versions_prevent_delete();

-- Permission for one user to edit the rules of one indicator (its global rule and its zone exceptions). The
-- administrator and root can edit every indicator and need no row. Empty by default. A permission is revoked,
-- never deleted, so the history of who could edit is kept. It does not touch any other permission.
CREATE TABLE IF NOT EXISTS kpi_rule_editors (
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

CREATE UNIQUE INDEX IF NOT EXISTS uq_kpi_rule_editors_active ON kpi_rule_editors(user_id, kpi_id) WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_kpi_rule_editors_kpi_id ON kpi_rule_editors(kpi_id);
CREATE INDEX IF NOT EXISTS idx_kpi_rule_editors_granted_by ON kpi_rule_editors(granted_by);
CREATE INDEX IF NOT EXISTS idx_kpi_rule_editors_revoked_by ON kpi_rule_editors(revoked_by);

-- History of the route planning cutoff time. The value in force stays in `settings` (`route_cutoff_time`);
-- a trigger there records every change, so a past cutoff can tell which time ruled. Who changed it is in the
-- administrative audit, not here.
CREATE TABLE IF NOT EXISTS route_cutoff_time_versions (
    route_cutoff_time_version_id  SERIAL,
    cutoff_time                   TEXT            NOT NULL,              -- value of the setting as it was saved
    reconstructed                 BOOLEAN         NOT NULL DEFAULT FALSE, -- TRUE for the value found when the history started
    changed_at                    TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (route_cutoff_time_version_id)
);

CREATE INDEX IF NOT EXISTS idx_route_cutoff_time_versions_changed_at ON route_cutoff_time_versions(changed_at);

-- The value in force when the history starts. Earlier changes cannot be known.
INSERT INTO route_cutoff_time_versions (cutoff_time, reconstructed, changed_at)
SELECT s.setting_value, TRUE, s.updated_at
  FROM settings s
 WHERE s.setting_key = 'route_cutoff_time'
   AND NOT EXISTS (SELECT 1 FROM route_cutoff_time_versions);

CREATE OR REPLACE FUNCTION fn_route_cutoff_time_versions_capture() RETURNS TRIGGER AS $$
BEGIN
    IF NEW.setting_key = 'route_cutoff_time' AND (TG_OP = 'INSERT' OR NEW.setting_value IS DISTINCT FROM OLD.setting_value) THEN
        INSERT INTO route_cutoff_time_versions (cutoff_time) VALUES (NEW.setting_value);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_settings_capture_route_cutoff_time ON settings;
CREATE TRIGGER trg_settings_capture_route_cutoff_time
    AFTER INSERT OR UPDATE ON settings
    FOR EACH ROW EXECUTE FUNCTION fn_route_cutoff_time_versions_capture();

CREATE OR REPLACE FUNCTION fn_route_cutoff_time_versions_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'route_cutoff_time_versions is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_route_cutoff_time_versions_prevent_update ON route_cutoff_time_versions;
CREATE TRIGGER trg_route_cutoff_time_versions_prevent_update
    BEFORE UPDATE ON route_cutoff_time_versions
    FOR EACH ROW EXECUTE FUNCTION fn_route_cutoff_time_versions_prevent_update();
