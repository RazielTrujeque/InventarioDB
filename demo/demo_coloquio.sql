-- Demostración del coloquio: qué pasó con el archivo
USE InventarioDB;
GO
DECLARE @Lote INT = (SELECT MAX(LoteCargaID) FROM dbo.BitacoraETL WHERE NombreArchivo LIKE N'comparacion[_]demo[_]%');

-- 1. La bitácora: 6 leídas, 3 cargadas, 3 rechazadas
SELECT LoteCargaID, Rutina, Variante, NombreArchivo, Estado, FilasLeidas, FilasCargadas, FilasRechazadas,
       DuracionMs, EjecutadoPor, Mensaje
FROM dbo.BitacoraETL WHERE LoteCargaID = @Lote;

-- 2. Los rechazos: qué fila del archivo y por qué
SELECT FilaOrigen, CausaRechazo, DatosFila
FROM dbo.vw_Rechazos WHERE LoteCargaID = @Lote ORDER BY FilaOrigen;

-- 3. El historial del producto: cada movimiento con su existencia antes y después
DECLARE @Codigo NVARCHAR(100) = (SELECT TOP (1) p.Codigo FROM dbo.Movimientos m
                                 JOIN dbo.Productos p ON p.ProductoID = m.ProductoID
                                 WHERE m.LoteCargaID = @Lote ORDER BY m.MovimientoID);
SELECT TOP (10) MovimientoID, Codigo, Producto, Area, Seccion, TipoMovimiento,
       CantidadAnterior, Diferencia, CantidadNueva, ExistenciaTotalProducto, Motivo, Usuario, FechaHoraMovimiento, LoteCargaID
FROM dbo.vw_HistorialMovimientos WHERE Codigo = @Codigo ORDER BY MovimientoID DESC;
GO
