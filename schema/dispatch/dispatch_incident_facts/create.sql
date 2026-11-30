-- One row per valid incident of a delivery in execution: an incident recorded while the dispatch was in transit, at or after
-- the first time it went in transit. Incidents recorded outside execution (final review not approved, rescheduling) never get a
-- row. The reason, causal class and severity are frozen as the catalog had them, so a later change of the catalog does not
-- rewrite the past. Filled by a trigger on dispatch_incidents; no writer inserts here. Append-only: no updated_at.
CREATE TABLE dispatch_incident_facts (
    dispatch_incident_id        UUID,                                          -- the incident (same identity as its source: one fact per incident)
    dispatch_id                 INT             NOT NULL,                       -- delivery it happened to
    occurred_at                 TIMESTAMPTZ     NOT NULL,                       -- instant of the incident
    execution_started_at        TIMESTAMPTZ     NOT NULL,                       -- first time the delivery went in transit
    reason_code_snapshot        VARCHAR(30)     NOT NULL,                       -- reason of the catalog at that moment
    causal_class_snapshot       VARCHAR(10)     NOT NULL,                       -- causal class of the reason at that moment
    severity_snapshot           VARCHAR(10)     NOT NULL,                       -- low | high, as the reason had it
    counts_as_attempt_snapshot  BOOLEAN         NOT NULL,                       -- an incident is not necessarily a failed attempt
    reconstructed               BOOLEAN         NOT NULL DEFAULT FALSE,         -- TRUE: rebuilt from history, with the catalog of the day it was rebuilt
    recorded_at                 TIMESTAMPTZ     NOT NULL DEFAULT NOW(),         -- instant the row was written
    PRIMARY KEY (dispatch_incident_id),
    FOREIGN KEY (dispatch_incident_id) REFERENCES dispatch_incidents(dispatch_incident_id) ON DELETE CASCADE,
    CONSTRAINT chk_dispatch_incident_facts_causal_class CHECK (causal_class_snapshot IN ('customer', 'dispatch', 'vehicle', 'product', 'other')),
    CONSTRAINT chk_dispatch_incident_facts_severity     CHECK (severity_snapshot IN ('low', 'high')),
    CONSTRAINT chk_dispatch_incident_facts_execution    CHECK (occurred_at >= execution_started_at)
);

CREATE INDEX idx_dispatch_incident_facts_dispatch_id          ON dispatch_incident_facts(dispatch_id);
CREATE INDEX idx_dispatch_incident_facts_execution_started_at ON dispatch_incident_facts(execution_started_at);
