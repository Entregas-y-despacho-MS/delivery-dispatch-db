-- History of the route planning cutoff time. The value in force stays in `settings` (`route_cutoff_time`);
-- a trigger there records every change, so a past cutoff can tell which time ruled. Who changed it is in the
-- administrative audit, not here.
CREATE TABLE route_cutoff_time_versions (
    route_cutoff_time_version_id  SERIAL,
    cutoff_time                   TEXT            NOT NULL,              -- value of the setting as it was saved
    reconstructed                 BOOLEAN         NOT NULL DEFAULT FALSE, -- TRUE for the value found when the history started
    changed_at                    TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (route_cutoff_time_version_id)
);

CREATE INDEX idx_route_cutoff_time_versions_changed_at ON route_cutoff_time_versions(changed_at);
