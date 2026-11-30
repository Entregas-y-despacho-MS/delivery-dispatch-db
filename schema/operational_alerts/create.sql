-- Alerta operativa para el supervisor de flota (RF-A19): incidencia crítica, GPS sin reportar, muchas
-- incidencias de un repartidor en el día, SLA de zona bajo el umbral, o la alerta adicional de la regla
-- de un KPI (N eventos en M días, ST-388.2). El sujeto de la alerta (a
-- quién o qué se refiere) depende de `kind` — por eso zone_id/dispatch_id/driver_id/vehicle_id/kpi_id son
-- todos nullable, solo los que correspondan a ese `kind` se completan.
CREATE TABLE operational_alerts (
    operational_alert_id  SERIAL,
    zone_id               INT             ,                               -- zona del despacho/incidente, cuando aplica (sla_below_threshold; kpi_event_count si es excepción de zona)
    dispatch_id           INT             ,                               -- despacho de la incidencia crítica, cuando aplica
    driver_id             INT             ,                               -- repartidor del que se alerta (gps_stale, driver_incidents)
    vehicle_id            INT             ,                               -- vehículo del que se alerta, cuando aplica
    acknowledged_by       INT             ,                               -- supervisor/coordinador que reconoció la alerta
    kind                  VARCHAR(30)     NOT NULL,                       -- critical_incident | gps_stale | driver_incidents | sla_below_threshold | kpi_event_count
    severity              VARCHAR(20)     NOT NULL,                       -- critical | warning
    detail                JSONB           NOT NULL DEFAULT '{}',          -- contexto propio de cada kind (ej. motivo, minutos sin GPS, % de SLA)
    status                VARCHAR(20)     NOT NULL DEFAULT 'open',        -- open | acknowledged
    acknowledged_at       TIMESTAMPTZ     ,                               -- momento en que se reconoció; NULL mientras status = open
    created_at            TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at            TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    kpi_id                INT             ,                               -- indicador al que pertenece la alerta (solo kpi_event_count)
    PRIMARY KEY (operational_alert_id),
    FOREIGN KEY (zone_id)         REFERENCES delivery_zones(delivery_zone_id) ON DELETE SET NULL,
    FOREIGN KEY (dispatch_id)     REFERENCES dispatches(dispatch_id)         ON DELETE SET NULL,
    FOREIGN KEY (driver_id)       REFERENCES users(user_id)                  ON DELETE SET NULL,
    FOREIGN KEY (vehicle_id)      REFERENCES vehicles(vehicle_id)            ON DELETE SET NULL,
    FOREIGN KEY (kpi_id)          REFERENCES kpis(kpi_id)                    ON DELETE RESTRICT,
    FOREIGN KEY (acknowledged_by) REFERENCES users(user_id)                  ON DELETE RESTRICT,
    CONSTRAINT chk_operational_alerts_kind CHECK (kind IN ('critical_incident', 'gps_stale', 'driver_incidents', 'sla_below_threshold', 'kpi_event_count')),
    CONSTRAINT chk_operational_alerts_kpi CHECK ((kind = 'kpi_event_count') = (kpi_id IS NOT NULL)),
    CONSTRAINT chk_operational_alerts_severity CHECK (severity IN ('critical', 'warning')),
    CONSTRAINT chk_operational_alerts_status CHECK (status IN ('open', 'acknowledged')),
    CONSTRAINT chk_operational_alerts_acknowledged CHECK (
        (status = 'open' AND acknowledged_by IS NULL AND acknowledged_at IS NULL)
        OR (status = 'acknowledged' AND acknowledged_by IS NOT NULL AND acknowledged_at IS NOT NULL)
    )
);

-- Evita dos alertas abiertas del mismo tipo para el mismo sujeto (el supervisor ya tiene una pendiente).
-- El indicador es parte del sujeto de kpi_event_count: dos indicadores de una misma zona no se ocultan entre sí.
-- vehicle_id solo es sujeto en kpi_event_count (la alerta de inspección es por placa). En los demás tipos queda
-- fuera a propósito: es dato auxiliar de un driver_id o dispatch_id (ej. "este repartidor, que además andaba
-- en este vehículo") — incluirlo rompería la unicidad si se completa de forma inconsistente.
-- COALESCE a -1: un índice único normal no bloquea dos filas con NULL en la misma columna (NULL no es
-- igual a NULL para unicidad), y la mayoría de estas columnas son NULL salvo la que importa por `kind`.
CREATE UNIQUE INDEX uq_operational_alerts_open_subject
    ON operational_alerts(kind, COALESCE(zone_id, -1), COALESCE(dispatch_id, -1), COALESCE(driver_id, -1), COALESCE(kpi_id, -1),
                          COALESCE(CASE WHEN kind = 'kpi_event_count' THEN vehicle_id END, -1))
    WHERE status = 'open';

CREATE INDEX idx_operational_alerts_status ON operational_alerts(status);
CREATE INDEX idx_operational_alerts_zone_id ON operational_alerts(zone_id);
CREATE INDEX idx_operational_alerts_driver_id ON operational_alerts(driver_id);
CREATE INDEX idx_operational_alerts_dispatch_id ON operational_alerts(dispatch_id);
CREATE INDEX idx_operational_alerts_kpi_id ON operational_alerts(kpi_id);
