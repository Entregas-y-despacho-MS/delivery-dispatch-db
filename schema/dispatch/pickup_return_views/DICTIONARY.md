# Vistas de citas de proveedor y devoluciones

Vistas de solo lectura para medir dos cosas por separado: si los recojos a proveedor cumplieron su cita y cuánto tarda una devolución desde la aprobación hasta que llega al almacén.

## supplier_pickup_appointment_versions

Cada ventana comprometida de un recojo a proveedor, en orden: `scheduled`, `rescheduled` o `previous_window` (cita original reconstruida cuando el primer registro es una reprogramación).

## supplier_pickup_measured_appointments

Una fila por recojo a proveedor con cita: la ventana contra la que se mide, cuántas tuvo, `picked_up_at` (cuando el transportista recibió la carga), la cancelación y si lo excluye (`excluded_by_cancellation`).

- Un cambio hecho hasta el fin de la cita vigente la reemplaza; uno posterior no (`replaced_after_expiry`).
- Una cancelación hasta el fin de la cita medida la excluye; una posterior no.
- La vista no decide si se cumplió ni si ya venció: eso depende del momento de la consulta.

## rma_return_cycles

Una fila por devolución (`rma_id`) con aprobación o recepción conocida.

| Dato | Origen |
|---|---|
| `approved_at` | Primera aprobación de Inventarios |
| `picked_up_at` | Cuando el transportista recibió la carga |
| `received_at`, `received_result`, `received_status` | Primera recepción física de Almacén, tal como se informó la primera vez |
| `current_result`, `receipt_corrected`, `receipt_count` | Correcciones y cantidad de recepciones |
| `complaint_id`, `crm_case_id`, `complaint_dispatch_id` | Reclamo de origen; NULL si no se puede relacionar |
| `cancelled_at`, `cancellation_source` | Cancelación aplicada al recojo (`inventory` o `coordinator`) |
| `cancel_requested_at` | Inventarios pidió cancelar y quedó esperando al coordinador |

- Los recojos registrados a mano no aparecen.
- Lo que falta queda en NULL; no se completa con la llegada del repartidor ni con otra fecha.
- `pickup_status` es el estado actual del recojo, solo informativo.
