-- Reverts up.sql in reverse order. The rule versions and route state stored in the new columns are lost.
DROP TRIGGER IF EXISTS trg_planning_cutoff_dispatches_check_route_state ON planning_cutoff_dispatches;
DROP FUNCTION IF EXISTS fn_planning_cutoff_dispatches_check_route_state();

DROP INDEX IF EXISTS idx_planning_cutoff_dispatches_confirmed_manifest_id;
ALTER TABLE planning_cutoff_dispatches DROP CONSTRAINT IF EXISTS chk_planning_cutoff_dispatches_block_scope;
ALTER TABLE planning_cutoff_dispatches DROP CONSTRAINT IF EXISTS chk_planning_cutoff_dispatches_block_reason;
ALTER TABLE planning_cutoff_dispatches DROP CONSTRAINT IF EXISTS chk_planning_cutoff_dispatches_confirmed_route;
ALTER TABLE planning_cutoff_dispatches DROP CONSTRAINT IF EXISTS chk_planning_cutoff_dispatches_batch_pair;
ALTER TABLE planning_cutoff_dispatches
    DROP COLUMN IF EXISTS block_reason_detail,
    DROP COLUMN IF EXISTS block_reason_code,
    DROP COLUMN IF EXISTS confirmed_manifest_id,
    DROP COLUMN IF EXISTS route_confirmed_at_cutoff;

-- NOT NULL comes back only if no dispatch without a batch was stored since; otherwise those rows stay valid
-- and the columns remain nullable (the history is never deleted to make a constraint fit).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM planning_cutoff_dispatches WHERE route_batch_id IS NULL OR route_version IS NULL) THEN
        ALTER TABLE planning_cutoff_dispatches
            ALTER COLUMN route_batch_id SET NOT NULL,
            ALTER COLUMN route_version  SET NOT NULL;
    ELSE
        RAISE NOTICE 'planning_cutoff_dispatches keeps route_batch_id and route_version nullable: rows without a batch exist';
    END IF;
END $$;

DROP INDEX IF EXISTS uq_planning_cutoffs_deadline_shift_date;
DROP INDEX IF EXISTS idx_planning_cutoffs_final_review_end_time_version_id;
DROP INDEX IF EXISTS idx_planning_cutoffs_route_cutoff_time_version_id;
ALTER TABLE planning_cutoffs DROP CONSTRAINT IF EXISTS chk_planning_cutoffs_deadline;
ALTER TABLE planning_cutoffs DROP CONSTRAINT IF EXISTS chk_planning_cutoffs_cutoff_kind;
ALTER TABLE planning_cutoffs DROP CONSTRAINT IF EXISTS chk_planning_cutoffs_rule_snapshot;
ALTER TABLE planning_cutoffs
    DROP COLUMN IF EXISTS final_review_end_time_version_id,
    DROP COLUMN IF EXISTS cutoff_kind,
    DROP COLUMN IF EXISTS eligibility_window_minutes,
    DROP COLUMN IF EXISTS eligibility_rule_version,
    DROP COLUMN IF EXISTS route_cutoff_time_version_id,
    DROP COLUMN IF EXISTS snapshot_at;

-- The history of the final review end time goes last: planning_cutoffs referenced it. Its rows are lost.
DROP TRIGGER IF EXISTS trg_final_review_end_time_versions_prevent_update ON final_review_end_time_versions;
DROP TRIGGER IF EXISTS trg_settings_capture_final_review_end_time ON settings;
DROP FUNCTION IF EXISTS fn_final_review_end_time_versions_prevent_update();
DROP FUNCTION IF EXISTS fn_final_review_end_time_versions_capture();
DROP TABLE IF EXISTS final_review_end_time_versions;
