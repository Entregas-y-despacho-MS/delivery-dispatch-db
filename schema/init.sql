-- ==========================================================
-- SCHEMA LOAD ORDER
-- Paths are always from the project root. Dependencies first.
-- ==========================================================

-- Standalone: sin dependencias
\i schema/settings/init.sql

-- Grupos, en orden de dependencia:
-- auth      -> sin dependencias externas
-- fleet     -> depende de auth (ninguna, en realidad no depende de auth; independiente)
-- catalog   -> sin dependencias externas
-- kpi       -> depende de settings, auth (users) y catalog (zones); va antes de dispatch porque
--              planning_cutoffs referencia kpi/route_cutoff_time_versions (ST-384.1)
-- dispatch  -> depende de auth (users), fleet (vehicles), catalog (zones, service_levels) y kpi
-- audit     -> depende de auth (users) y dispatch (dispatches, route_batches)
\i schema/auth/init.sql
\i schema/fleet/init.sql
\i schema/catalog/init.sql
\i schema/kpi/init.sql
\i schema/dispatch/init.sql
-- messaging/pending_* references dispatches after consolidation
\i schema/messaging/init.sql
\i schema/audit/init.sql
-- operational_alerts: standalone, references auth (users), fleet (vehicles), catalog (zones) and dispatch (dispatches)
\i schema/operational_alerts/init.sql
