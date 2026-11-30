-- Tabla de historia append-only: no lleva updated_at porque el universo de un corte nunca se modifica.
-- Inmutabilidad por triggers (UPDATE siempre bloqueado; DELETE solo con app.allow_event_purge = 'on').
CREATE TABLE planning_cutoff_dispatches (
    planning_cutoff_dispatch_id  SERIAL,
    planning_cutoff_id           INT             NOT NULL,                -- corte al que pertenece la fila
    dispatch_id                  INT             NOT NULL,                -- despacho evaluado
    universe_status              VARCHAR(20)     NOT NULL,                -- eligible | excluded
    exclusion_code               VARCHAR(40),                             -- código del motivo de exclusión; NULL si es elegible
    exclusion_detail             TEXT,                                    -- explicación legible del motivo, tal como se dio en el corte; NULL si es elegible
    route_batch_id               INT,                                     -- lote provisional en que estaba el despacho al leer el corte; NULL si no tenía lote (demanda sin ruta)
    route_version                INT,                                     -- route_batches.version de ese lote al leer el corte; NULL solo si no había lote
    dispatch_type_id             INT             NOT NULL,                -- tipo del despacho (entrega, recojo...)
    delivery_zone_id             INT,                                     -- zona del lote al leer el corte
    origin_warehouse_id          INT,                                     -- almacén de origen del lote al leer el corte; NULL si el lote no lo tenía
    scheduled_window_start       TIMESTAMPTZ,                             -- inicio de la ventana prometida al leer el corte (turno); NULL si no tenía
    created_at                   TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    route_confirmed_at_cutoff    BOOLEAN,                                 -- si ya tenía ruta confirmada al corte; NULL = desconocido (corte sin versionar)
    confirmed_manifest_id        INT,                                     -- manifiesto confirmed (creado hasta cutoff_at) que lo respalda; NULL salvo que route_confirmed_at_cutoff sea TRUE
    block_reason_code            VARCHAR(40),                             -- por qué un elegible no tenía ruta confirmada (bloqueo de la cola); NULL = no se conoce
    block_reason_detail          TEXT,                                    -- explicación legible del bloqueo, tal como se dio al corte; NULL si no hay código
    PRIMARY KEY (planning_cutoff_dispatch_id),
    FOREIGN KEY (planning_cutoff_id)  REFERENCES planning_cutoffs(planning_cutoff_id) ON DELETE RESTRICT,
    FOREIGN KEY (dispatch_id)         REFERENCES dispatches(dispatch_id)              ON DELETE RESTRICT,
    FOREIGN KEY (route_batch_id)      REFERENCES route_batches(route_batch_id)        ON DELETE RESTRICT,
    FOREIGN KEY (dispatch_type_id)    REFERENCES dispatch_types(dispatch_type_id)     ON DELETE RESTRICT,
    FOREIGN KEY (delivery_zone_id)    REFERENCES delivery_zones(delivery_zone_id)     ON DELETE RESTRICT,
    FOREIGN KEY (origin_warehouse_id) REFERENCES warehouses(warehouse_id)             ON DELETE RESTRICT,
    FOREIGN KEY (confirmed_manifest_id) REFERENCES route_manifests(route_manifest_id) ON DELETE RESTRICT,
    CONSTRAINT chk_planning_cutoff_dispatches_universe_status CHECK (universe_status IN ('eligible', 'excluded')),
    CONSTRAINT chk_planning_cutoff_dispatches_route_version   CHECK (route_version >= 0),
    CONSTRAINT chk_planning_cutoff_dispatches_batch_pair      CHECK ((route_batch_id IS NULL) = (route_version IS NULL)),
    CONSTRAINT chk_planning_cutoff_dispatches_confirmed_route CHECK ((route_confirmed_at_cutoff IS TRUE) = (confirmed_manifest_id IS NOT NULL)),
    CONSTRAINT chk_planning_cutoff_dispatches_block_reason    CHECK (
        (block_reason_code IS NULL AND block_reason_detail IS NULL)
        OR (block_reason_code IS NOT NULL AND block_reason_code ~ '^[a-z][a-z0-9_]{1,39}$' AND block_reason_detail IS NOT NULL AND btrim(block_reason_detail) <> '')
    ),
    -- Solo un elegible que no tenía ruta confirmada puede estar bloqueado.
    CONSTRAINT chk_planning_cutoff_dispatches_block_scope     CHECK (
        block_reason_code IS NULL OR (universe_status = 'eligible' AND route_confirmed_at_cutoff IS FALSE)
    ),
    CONSTRAINT chk_planning_cutoff_dispatches_exclusion CHECK (
        (universe_status = 'eligible' AND exclusion_code IS NULL AND exclusion_detail IS NULL)
        OR (universe_status = 'excluded'
            AND exclusion_code IS NOT NULL AND exclusion_code ~ '^[a-z][a-z0-9_]{1,39}$'
            AND exclusion_detail IS NOT NULL AND btrim(exclusion_detail) <> '')
    )
);

CREATE UNIQUE INDEX uq_planning_cutoff_dispatches_cutoff_dispatch ON planning_cutoff_dispatches(planning_cutoff_id, dispatch_id);
CREATE INDEX idx_planning_cutoff_dispatches_cutoff_status       ON planning_cutoff_dispatches(planning_cutoff_id, universe_status);
CREATE INDEX idx_planning_cutoff_dispatches_dispatch_id         ON planning_cutoff_dispatches(dispatch_id);
CREATE INDEX idx_planning_cutoff_dispatches_route_batch_id      ON planning_cutoff_dispatches(route_batch_id);
CREATE INDEX idx_planning_cutoff_dispatches_dispatch_type_id    ON planning_cutoff_dispatches(dispatch_type_id);
CREATE INDEX idx_planning_cutoff_dispatches_delivery_zone_id    ON planning_cutoff_dispatches(delivery_zone_id);
CREATE INDEX idx_planning_cutoff_dispatches_origin_warehouse_id ON planning_cutoff_dispatches(origin_warehouse_id);
CREATE INDEX idx_planning_cutoff_dispatches_confirmed_manifest_id ON planning_cutoff_dispatches(confirmed_manifest_id);

CREATE FUNCTION fn_planning_cutoff_dispatches_prevent_update() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'planning_cutoff_dispatches is append-only: UPDATE is not allowed';
END;
$$ LANGUAGE plpgsql;

CREATE FUNCTION fn_planning_cutoff_dispatches_prevent_delete() RETURNS TRIGGER AS $$
BEGIN
    IF COALESCE(current_setting('app.allow_event_purge', true), '') = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'planning_cutoff_dispatches is append-only: DELETE is not allowed';
END;
$$ LANGUAGE plpgsql;

-- Reglas entre tablas que los CHECK no ven (ST-384.1). Un corte versionado dice, por cada despacho, si ya tenía ruta
-- confirmada; «sí» debe apuntar a un manifiesto confirmed creado hasta cutoff_at que lo liste como parada planned.
-- Un corte sin versiones (anterior a la migración 042) no puede traer estado de ruta.
CREATE FUNCTION fn_planning_cutoff_dispatches_check_route_state() RETURNS TRIGGER AS $$
DECLARE
    cutoff   planning_cutoffs%ROWTYPE;
    manifest route_manifests%ROWTYPE;
BEGIN
    SELECT * INTO cutoff FROM planning_cutoffs WHERE planning_cutoff_id = NEW.planning_cutoff_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'planning_cutoff_dispatches: the cutoff % does not exist', NEW.planning_cutoff_id;
    END IF;
    IF cutoff.snapshot_at IS NULL THEN
        IF NEW.route_confirmed_at_cutoff IS NOT NULL THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: a cutoff without rule versions cannot carry the route state';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.route_confirmed_at_cutoff IS NULL THEN
        RAISE EXCEPTION 'planning_cutoff_dispatches: a versioned cutoff must state whether the dispatch had a confirmed route';
    END IF;
    IF NEW.route_confirmed_at_cutoff THEN
        IF NEW.confirmed_manifest_id IS NULL THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: a confirmed route at the cutoff needs its confirmed manifest';
        END IF;
        SELECT * INTO manifest FROM route_manifests WHERE route_manifest_id = NEW.confirmed_manifest_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % does not exist', NEW.confirmed_manifest_id;
        END IF;
        IF manifest.kind <> 'confirmed' THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % is not a confirmed one', manifest.route_manifest_id;
        END IF;
        IF manifest.created_at > cutoff.cutoff_at THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % was confirmed after the cutoff', manifest.route_manifest_id;
        END IF;
        IF NEW.route_batch_id IS DISTINCT FROM manifest.route_batch_id THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the row must carry the batch of its confirmed manifest (row %, manifest %)', NEW.route_batch_id, manifest.route_batch_id;
        END IF;
        IF (SELECT shift_date FROM route_batches WHERE route_batch_id = manifest.route_batch_id) IS DISTINCT FROM cutoff.shift_date THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the manifest % belongs to another operating day than the cutoff', manifest.route_manifest_id;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM route_manifest_stops
             WHERE route_manifest_id = manifest.route_manifest_id
               AND dispatch_id = NEW.dispatch_id
               AND stop_state = 'planned'
        ) THEN
            RAISE EXCEPTION 'planning_cutoff_dispatches: the dispatch % is not a planned stop of the manifest %', NEW.dispatch_id, manifest.route_manifest_id;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_planning_cutoff_dispatches_check_route_state
    BEFORE INSERT ON planning_cutoff_dispatches
    FOR EACH ROW EXECUTE FUNCTION fn_planning_cutoff_dispatches_check_route_state();

CREATE TRIGGER trg_planning_cutoff_dispatches_prevent_update
    BEFORE UPDATE ON planning_cutoff_dispatches
    FOR EACH ROW EXECUTE FUNCTION fn_planning_cutoff_dispatches_prevent_update();

CREATE TRIGGER trg_planning_cutoff_dispatches_prevent_delete
    BEFORE DELETE ON planning_cutoff_dispatches
    FOR EACH ROW EXECUTE FUNCTION fn_planning_cutoff_dispatches_prevent_delete();
