-- Verificación de las rutinas 1 y 2 (ejecutar después de cada carga)
USE InventarioDB;
GO

-- 1) Últimas ejecuciones registradas en la bitácora
SELECT TOP (10) LoteCargaID, Rutina, Variante, NombreArchivo, Estado,
       FilasLeidas, FilasCargadas, FilasRechazadas, DuracionMs, Mensaje, EjecutadoPor, Inicio
FROM dbo.BitacoraETL
ORDER BY LoteCargaID DESC;

-- 2) Rechazos del último lote que se procesó (catálogo o conteos), con su causa
SELECT RechazoID, LoteCargaID, Rutina, NombreArchivo, FilaOrigen, CausaRechazo, DatosFila
FROM dbo.vw_Rechazos
WHERE LoteCargaID = (SELECT MAX(LoteCargaID) FROM dbo.BitacoraETL WHERE Estado <> 'OMITIDO')
ORDER BY FilaOrigen;

-- 3) Catálogo cargado (rutina 1)
SELECT Codigo, CodigoOriginal, Nombre, UnidadMedida, Impuesto1, Precio1, CostoEstandar,
       Activo, FechaAltaOrigen, FechaAlta, FechaUltimaModificacion
FROM dbo.Productos
ORDER BY Codigo;

-- 4) Existencia por sección y total (rutina 2)
SELECT * FROM dbo.vw_ExistenciaPorSeccion ORDER BY Codigo, Area, Seccion;

SELECT Codigo, Producto, ExistenciaTotal, ValorInventario, SeccionesRegistradas
FROM dbo.vw_ExistenciaTotal
WHERE SeccionesRegistradas > 0
ORDER BY Codigo;

-- 5) Historial del producto del ejemplo (B448M): debe terminar en 98
SELECT Codigo, Area, Seccion, TipoMovimiento, CantidadAnterior, Diferencia, CantidadNueva,
       ExistenciaTotalProducto, Motivo, Usuario, FechaConteo, LoteCargaID
FROM dbo.vw_HistorialMovimientos
WHERE Codigo = N'B448M'
ORDER BY MovimientoID;
GO
