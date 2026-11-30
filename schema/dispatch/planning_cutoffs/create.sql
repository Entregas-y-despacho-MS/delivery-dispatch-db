-- Tabla de historia append-only: no lleva updated_at porque un corte ya registrado nunca se modifica.
-- La inmutabilidad la imponen dos triggers (UPDATE siempre bloqueado; DELETE solo con
-- app.allow_event_purge = 'on', para limpieza de pruebas). TRUNCATE no se bloquea: es convención.
CREATE TABLE planning_cutoffs (
    planning_cutoff_id   SERIAL,
    shift_date           DATE            NOT NULL,                        -- día operativo de las rutas que el corte planifica
    cutoff_at            TIMESTAMPTZ     NOT NULL,                        -- instante UTC del corte (inicio de la corrida)
    operating_timezone   VARCHAR(40)     NOT NULL,                        -- zona operativa en que se interpreta shift_date (America/La_Paz)
    trigger_type         VARCHAR(20)     NOT NULL,                        -- scheduled | manual
    occurrence           VARCHAR(60),                                     -- ocurrencia programada (route-cutoff@AAAA-MM-DDTHH:mm); NULL si fue manual
    created_at           TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    snapshot_at                   TIMESTAMPTZ,                            -- instante en que se leyó el estado del universo (nunca antes de cutoff_at); NULL = corte sin versionar (anterior a la migración 042)
    route_cutoff_time_version_id  INT,                                    -- versión de la hora de corte (route_cutoff_time_versions) con que corrió; NULL = sin versionar
    eligibility_rule_version      INT,                                    -- versión de la regla de elegibilidad que aplicó el backend; NULL = sin versionar
    eligibility_window_minutes    INT,                                    -- ventana de respuesta del cliente usada por la regla, en minutos; NULL = sin versionar
    PRIMARY KEY (planning_cutoff_id),
    FOREIGN KEY (route_cutoff_time_version_id) REFERENCES route_cutoff_time_versions(route_cutoff_time_version_id) ON DELETE RESTRICT,
    CONSTRAINT chk_planning_cutoffs_trigger_type CHECK (trigger_type IN ('scheduled', 'manual')),
    CONSTRAINT chk_planning_cutoffs_occurrence   CHECK ((trigger_type = 'scheduled') = (occurrence IS NOT NULL)),
    CONSTRAINT chk_planning_cutoffs_rule_snapshot CHECK (
        (snapshot_at IS NULL AND route_cutoff_time_version_id IS NULL
            AND eligibility_rule_version IS NULL AND eligibility_window_minutes IS NULL)
        OR (snapshot_at IS NOT NULL AND route_cutoff_time_version_id IS NOT NULL
            AND eligibility_rule_version IS NOT NULL AND eligibility_window_minutes IS NOT NULL
            AND eligibility_rule_version >= 1 AND eligibility_window_minutes >= 0
            AND snapshot_at >= cutoff_at)
    )
);

CREATE INDEX idx_planning_cutoffs_shift_date ON planning_cutoffs(shift_date);
CREATE INDEX idx_planning_cutoffs_route_cutoff_time_version_id ON planning_cutoffs(route_cutoff_time_version_id);
CREATE UNIQUE INDEX uq_planning_cutoffs_occurrence ON planning_cutoffs(occurrence) WHERE occurrence IS NOT NULL;

CREATE FUNCTION fn_planning_cutoffs_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'planning_cutoffs is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE FUNCTION fn_planning_cutoffs_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'planning_cutoffs is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_planning_cutoffs_prevent_update
    BEFORE UPDATE ON planning_cutoffs
    FOR EACH ROW EXECUTE FUNCTION fn_planning_cutoffs_prevent_update();

CREATE TRIGGER trg_planning_cutoffs_prevent_delete
    BEFORE DELETE ON planning_cutoffs
    FOR EACH ROW EXECUTE FUNCTION fn_planning_cutoffs_prevent_delete();
