INSERT INTO kpis (code, name, better_direction, unit) VALUES
    ('delivery_promise_compliance',     'Promesas de entrega cumplidas',                  'higher', 'percent'),
    ('route_cutoff_coverage',           'Despachos con ruta confirmada al corte',         'higher', 'percent'),
    ('execution_incident_rate',         'Despachos ejecutados con incidencia',            'lower',  'percent'),
    ('vehicle_breakdown_rate',          'Averías mecánicas por 100 jornadas-vehículo',    'lower',  'per_100_vehicle_days'),
    ('driver_attributable_delay_rate',  'Retrasos atribuibles al repartidor',             'lower',  'percent'),
    ('pickup_appointment_compliance',   'Citas de recojo cumplidas',                      'higher', 'percent'),
    ('rma_receipt_median_days',         'Mediana de días hasta la recepción de un RMA',   'lower',  'days')
ON CONFLICT (code) DO NOTHING;
