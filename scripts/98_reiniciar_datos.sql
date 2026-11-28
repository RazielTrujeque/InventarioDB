-- Reiniciar los datos (solo para dejar la base limpia después de pruebas)
USE InventarioDB;
GO
SET XACT_ABORT ON;
BEGIN TRANSACTION;

    DISABLE TRIGGER dbo.trg_Movimientos_SoloAgregar ON dbo.Movimientos;

    DELETE FROM dbo.Movimientos;
    DELETE FROM dbo.Existencias;
    DELETE FROM dbo.Rechazos;
    DELETE FROM dbo.stg_Conteos;
    DELETE FROM dbo.stg_Productos;
    DELETE FROM dbo.Productos;
    DELETE FROM dbo.BitacoraETL;

    ENABLE TRIGGER dbo.trg_Movimientos_SoloAgregar ON dbo.Movimientos;

    -- Los identificadores vuelven a empezar en 1
    DBCC CHECKIDENT ('dbo.Movimientos',   RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.Rechazos',      RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.stg_Conteos',   RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.stg_Productos', RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.Productos',     RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.BitacoraETL',   RESEED, 0) WITH NO_INFOMSGS;

COMMIT TRANSACTION;
GO

-- Verificación: todo en 0 y el disparador activo otra vez
SELECT (SELECT COUNT(*) FROM dbo.Productos)   AS Productos,
       (SELECT COUNT(*) FROM dbo.Movimientos) AS Movimientos,
       (SELECT COUNT(*) FROM dbo.Existencias) AS Existencias,
       (SELECT COUNT(*) FROM dbo.BitacoraETL) AS Bitacora,
       (SELECT is_disabled FROM sys.triggers WHERE name = N'trg_Movimientos_SoloAgregar') AS DisparadorDesactivado;
GO
