-- The value in force when the history starts. Earlier changes cannot be known.
INSERT INTO final_review_end_time_versions (review_end_time, reconstructed, changed_at)
SELECT COALESCE(s.setting_value, ''), TRUE, s.updated_at
  FROM settings s
 WHERE s.setting_key = 'final_review_end_time'
   AND NOT EXISTS (SELECT 1 FROM final_review_end_time_versions);
