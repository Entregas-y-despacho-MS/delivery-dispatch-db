DROP TRIGGER IF EXISTS trg_settings_capture_route_cutoff_time ON settings;
DROP TABLE IF EXISTS route_cutoff_time_versions;
DROP TABLE IF EXISTS kpi_rule_editors;
DROP FUNCTION IF EXISTS kpi_rule_in_force(VARCHAR, INT, DATE);
DROP TABLE IF EXISTS kpi_rule_versions;
DROP TABLE IF EXISTS kpis;
DROP FUNCTION IF EXISTS fn_route_cutoff_time_versions_capture();
DROP FUNCTION IF EXISTS fn_route_cutoff_time_versions_prevent_update();
DROP FUNCTION IF EXISTS fn_kpi_rule_versions_before_insert();
DROP FUNCTION IF EXISTS fn_kpi_rule_versions_only_close();
DROP FUNCTION IF EXISTS fn_kpi_rule_versions_prevent_delete();
DROP FUNCTION IF EXISTS fn_kpis_keep_meaning();
-- btree_gist is left installed: it may have existed before and holds no data.
