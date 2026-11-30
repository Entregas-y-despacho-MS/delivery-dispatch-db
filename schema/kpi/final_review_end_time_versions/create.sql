-- History of the final route review end time (the confirmation deadline, the fixed cutoff of the KPI). The value
-- in force stays in `settings` (`final_review_end_time`); a trigger there records every change, so a past cutoff
-- can tell which deadline ruled. Same shape as route_cutoff_time_versions. Who changed it is in the
-- administrative audit, not here.
CREATE TABLE final_review_end_time_versions (
    final_review_end_time_version_id  SERIAL,
    review_end_time                   TEXT            NOT NULL,              -- value of the setting as it was saved
    reconstructed                     BOOLEAN         NOT NULL DEFAULT FALSE, -- TRUE for the value found when the history started
    changed_at                        TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    PRIMARY KEY (final_review_end_time_version_id)
);

CREATE INDEX idx_final_review_end_time_versions_changed_at ON final_review_end_time_versions(changed_at);
