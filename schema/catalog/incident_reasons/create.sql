CREATE TABLE incident_reasons (
    incident_reason_id   SERIAL,
    code                 VARCHAR(30)     NOT NULL,                        -- unique reference code (ej. INC-CLI-AUS)
    name                 VARCHAR(150)    NOT NULL,                        -- motivo de incidencia de entrega
    requires_evidence    BOOLEAN         NOT NULL DEFAULT FALSE,          -- exige foto al registrar la incidencia
    counts_as_attempt    BOOLEAN         NOT NULL DEFAULT FALSE,          -- consume un intento de entrega del pedido (max_delivery_attempts)
    criticality          VARCHAR(10)     NOT NULL DEFAULT 'low',          -- 'low' | 'high'; solo 'high' levanta alerta crítica (ES-66)
    active              BOOLEAN         NOT NULL DEFAULT TRUE,           -- asignable a incidencias nuevas / desactivado
    deleted_at           TIMESTAMPTZ,                                     -- soft delete
    created_at           TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at           TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    causal_class         VARCHAR(10)     NOT NULL DEFAULT 'other',        -- customer | dispatch | vehicle | product | other (unconfirmed)
    PRIMARY KEY (incident_reason_id),
    CONSTRAINT chk_incident_reasons_criticality CHECK (criticality IN ('low', 'high')),
    CONSTRAINT chk_incident_reasons_causal_class CHECK (causal_class IN ('customer', 'dispatch', 'vehicle', 'product', 'other'))
);

CREATE UNIQUE INDEX uq_incident_reasons_name ON incident_reasons(name) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_incident_reasons_code ON incident_reasons(code) WHERE deleted_at IS NULL;
