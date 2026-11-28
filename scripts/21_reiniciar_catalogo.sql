-- Borrar el catálogo de productos para volver a cargarlo
-- Primero ejecútelo con @Ejecutar = 0 (vista previa); después con 1.
USE InventarioDB;
GO
SET XACT_ABORT ON;
SET NOCOUNT ON;

DECLARE @Ejecutar BIT = 0;          -- 0 = solo mostrar, 1 = borrar

-- Lo que se perdería (revise sobre todo ConteosYAjustes y CostosCapturados)
SELECT (SELECT COUNT(*) FROM dbo.Productos)                                         AS Productos,
       (SELECT COUNT(*) FROM dbo.Movimientos WHERE TipoMovimiento = 'ALTA')         AS MovimientosAlta,
       (SELECT COUNT(*) FROM dbo.Movimientos WHERE TipoMovimiento <> 'ALTA')        AS ConteosYAjustes,
       (SELECT COUNT(*) FROM dbo.Existencias)                                       AS Existencias,
       (SELECT COUNT(*) FROM dbo.Productos WHERE CostoInventario IS NOT NULL)       AS CostosCapturados,
       (SELECT COUNT(*) FROM dbo.HistorialCostos)                                   AS HistorialCostos,
       (SELECT COUNT(*) FROM dbo.BitacoraETL WHERE Rutina = N'R1-CATALOGO')         AS LotesDeCatalogo;

IF @Ejecutar = 0
BEGIN
    PRINT N'Vista previa: no se borró nada. Si ConteosYAjustes o CostosCapturados no son 0, esos datos se perderían.';
    PRINT N'Cambie @Ejecutar a 1 para borrar.';
    RETURN;
END;

DECLARE @Lotes TABLE (LoteCargaID INT PRIMARY KEY);
INSERT INTO @Lotes SELECT LoteCargaID FROM dbo.BitacoraETL WHERE Rutina = N'R1-CATALOGO';

BEGIN TRANSACTION;

    -- El historial es inmutable: el disparador se apaga solo durante este borrado
    DISABLE TRIGGER dbo.trg_Movimientos_SoloAgregar ON dbo.Movimientos;
    DELETE FROM dbo.Movimientos;
    ENABLE TRIGGER dbo.trg_Movimientos_SoloAgregar ON dbo.Movimientos;

    DELETE FROM dbo.Existencias;
    DELETE FROM dbo.HistorialCostos;
    IF OBJECT_ID(N'dbo.stg_ConteosValidosB', N'U') IS NOT NULL DELETE FROM dbo.stg_ConteosValidosB;
    DELETE FROM dbo.stg_Conteos;
    DELETE FROM dbo.stg_Productos;
    DELETE FROM dbo.Productos;

    -- Lotes del catálogo y sus rechazos: así el mismo archivo se puede volver a cargar
    DELETE r FROM dbo.Rechazos r JOIN @Lotes l ON l.LoteCargaID = r.LoteCargaID;
    DELETE b FROM dbo.BitacoraETL b JOIN @Lotes l ON l.LoteCargaID = b.LoteCargaID;

    -- Los demás lotes se conservan como evidencia, con una nota
    UPDATE dbo.BitacoraETL
    SET Mensaje = CONCAT(Mensaje, N' [Catálogo reiniciado el ', FORMAT(SYSDATETIME(), 'dd/MM/yyyy HH:mm'),
                         N': sus movimientos se borraron.]')
    WHERE Mensaje NOT LIKE N'%Catálogo reiniciado%';

    DBCC CHECKIDENT ('dbo.Productos', RESEED, 0) WITH NO_INFOMSGS;

COMMIT TRANSACTION;

-- Verificación: todo en 0 y el disparador activo otra vez
SELECT (SELECT COUNT(*) FROM dbo.Productos)   AS Productos,
       (SELECT COUNT(*) FROM dbo.Movimientos) AS Movimientos,
       (SELECT COUNT(*) FROM dbo.Existencias) AS Existencias,
       (SELECT COUNT(*) FROM dbo.BitacoraETL WHERE Rutina = N'R1-CATALOGO') AS LotesDeCatalogo,
       (SELECT is_disabled FROM sys.triggers WHERE name = N'trg_Movimientos_SoloAgregar') AS DisparadorDesactivado;
PRINT N'Listo. Vuelva a cargar el catálogo desde la aplicación (pestaña Catálogo).';
GO
