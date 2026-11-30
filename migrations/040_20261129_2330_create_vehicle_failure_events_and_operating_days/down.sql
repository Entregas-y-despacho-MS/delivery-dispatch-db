DROP TABLE IF EXISTS vehicle_operating_days;
DROP TABLE IF EXISTS vehicle_failure_events;
DROP FUNCTION IF EXISTS fn_vehicle_operating_days_prevent_update();
DROP FUNCTION IF EXISTS fn_vehicle_operating_days_prevent_delete();
DROP FUNCTION IF EXISTS fn_vehicle_failure_events_only_void();
DROP FUNCTION IF EXISTS fn_vehicle_failure_events_prevent_delete();
