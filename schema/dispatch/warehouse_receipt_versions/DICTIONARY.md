# warehouse_receipt_versions

Todas las versiones que Almacén informó de cada recepción. `warehouse_receipts` guarda solo la última; esta tabla permite saber cuál fue la primera fecha y resultado informados.

## Columns

| Column | Type | Nullable | Default | Description |
|--------|------|----------|---------|-------------|
| warehouse_receipt_version_id | SERIAL | NO | auto | Identificador de la versión |
| receipt_id | VARCHAR(100) | NO | — | Recepción a la que pertenece |
| reference_type | VARCHAR(20) | NO | — | `rma` o `purchase_order` |
| reference_id | VARCHAR(100) | NO | — | Devolución u orden de compra informada en esta versión |
| result | VARCHAR(20) | NO | — | `complete`, `with_differences` o `rejected` |
| status | VARCHAR(20) | NO | — | Si se pudo asociar al traslado (`applied`) o quedó huérfana (`orphan`) |
| received_at | TIMESTAMPTZ | NO | — | Cuándo llegó físicamente la mercadería, según esta versión |
| record_version | BIGINT | NO | — | Versión del mensaje de Almacén |
| reconstructed | BOOLEAN | NO | FALSE | TRUE si se copió de una recepción anterior a este historial |
| created_at | TIMESTAMPTZ | NO | NOW() | Cuándo se registró la versión |

## Relationships

| Column | Reference | Description |
|--------|-----------|--------------|
| receipt_id | warehouse_receipts.receipt_id | Recepción cuya historia se conserva |

## Business rules

- Cada corrección agrega una versión; la anterior no se modifica.
- Para medir una devolución cuenta la primera recepción física, con cualquier resultado, aunque haya quedado huérfana.
- Las versiones sobrescritas antes de que existiera esta tabla no se pueden recuperar.

## Technical notes

- La llena el trigger `trg_warehouse_receipts_capture_version`; la aplicación no escribe en ella. Un UPDATE que no cambia referencia, resultado, estado, fecha ni versión no agrega fila.
- Un trigger bloquea UPDATE; las filas solo se borran en cascada con la recepción.
- El detalle por ítem (`warehouse_receipt_items`) no se versiona.
