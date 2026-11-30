-- Grupo dispatch (núcleo del microservicio):
-- 1. sus propios catálogos (types, statuses)
-- 2. route_batches (depende de auth/users y fleet/vehicles; dispatches depende de ella)
-- 3. dispatches (depende de catalog/, fleet/, auth/, route_batches y de sus propios catálogos)
-- 4. tablas hijas de dispatches (route_batch_events depende de route_batches y dispatches)
\i schema/dispatch/dispatch_types/init.sql
\i schema/dispatch/dispatch_statuses/init.sql
\i schema/dispatch/route_batches/init.sql
\i schema/dispatch/dispatches/init.sql
\i schema/dispatch/dispatch_pickup_items/init.sql
\i schema/dispatch/dispatch_packages/init.sql
\i schema/dispatch/warehouse_receipts/init.sql
\i schema/dispatch/warehouse_receipt_items/init.sql
\i schema/dispatch/warehouse_receipt_versions/init.sql
\i schema/dispatch/dispatch_reservations/init.sql
\i schema/dispatch/delivery_evidences/init.sql
\i schema/dispatch/dispatch_incidents/init.sql
\i schema/dispatch/dispatch_ratings/init.sql
\i schema/dispatch/dispatch_complaints/init.sql
\i schema/dispatch/delivery_complaint_cases/init.sql
\i schema/dispatch/dispatch_events/init.sql
\i schema/dispatch/customer_notifications/init.sql
\i schema/dispatch/dispatch_reschedules/init.sql
\i schema/dispatch/dispatch_promise_events/init.sql
\i schema/dispatch/route_batch_events/init.sql
-- 5. historia de planificación por corte (ST-302.2): dependen de route_batches, dispatches, dispatch_types y fleet/catalog
-- planning_cutoffs depende de kpi/route_cutoff_time_versions; planning_cutoff_dispatches, de route_manifests (ST-384.1)
\i schema/dispatch/planning_cutoffs/init.sql
\i schema/dispatch/route_manifests/init.sql
\i schema/dispatch/route_manifest_stops/init.sql
\i schema/dispatch/planning_cutoff_dispatches/init.sql
-- 6. vistas de reporte de citas y devoluciones: dependen de dispatch_events, delivery_complaint_cases y las recepciones
\i schema/dispatch/pickup_return_views/init.sql
-- 7. exposición de flota (ST-386.1): dependen de vehicles, vehicle_maintenances, dispatch_incidents, route_batches y route_manifests
\i schema/dispatch/vehicle_failure_events/init.sql
\i schema/dispatch/vehicle_operating_days/init.sql
-- 8. hechos de ejecución e incidencias de las entregas: dependen de dispatch_incidents, dispatch_events y vehicle_failure_events
\i schema/dispatch/dispatch_incident_facts/init.sql
\i schema/dispatch/execution_incident_views/init.sql
-- 9. causa confirmada de los retrasos: depende de dispatches, dispatch_promise_events y auth/users
\i schema/dispatch/dispatch_delay_causes/init.sql
