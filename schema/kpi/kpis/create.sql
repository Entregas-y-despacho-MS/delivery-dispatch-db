-- The seven management indicators. Their code, direction and unit are part of what they mean, so they are
-- fixed: a trigger rejects changing them. Formulas and populations live in the backend that computes them.
CREATE TABLE kpis (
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
