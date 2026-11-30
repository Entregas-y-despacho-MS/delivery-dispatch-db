-- The value in force when the history starts. Earlier changes cannot be known.
INSERT INTO route_cutoff_time_versions (cutoff_time, reconstructed, changed_at)
SELECT s.setting_value, TRUE, s.updated_at
  FROM settings s
 WHERE s.setting_key = 'route_cutoff_time'
   AND NOT EXISTS (SELECT 1 FROM route_cutoff_time_versions);
