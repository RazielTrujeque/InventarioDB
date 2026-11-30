/* ============================================================================
   InventarioDB - Reiniciar los datos para empezar el inventario desde cero
   Borra productos, movimientos, existencias, costos, rechazos, staging y la
   bitácora de cargas. Conserva la estructura, unidades, áreas, secciones,
   usuarios, accesos de red, la seguridad y los procedimientos.

   1) Ejecútelo tal cual (@Ejecutar = 0): solo MUESTRA lo que se borraría.
   2) Cambie @Ejecutar a 1 y vuelva a ejecutarlo para borrar.
   3) Cierre el script SIN guardar.
   Recomendación: respalde antes con la rutina 4.
   ============================================================================ */
USE InventarioDB;
GO
SET XACT_ABORT ON;
SET NOCOUNT ON;

DECLARE @Ejecutar BIT = 0;          -- 0 = solo mostrar, 1 = borrar

SELECT (SELECT COUNT(*) FROM dbo.Productos)            AS Productos,
       (SELECT COUNT(*) FROM dbo.Movimientos)          AS Movimientos,
       (SELECT COUNT(*) FROM dbo.Existencias)          AS Existencias,
       (SELECT COUNT(*) FROM dbo.HistorialCostos)      AS HistorialCostos,
       (SELECT COUNT(*) FROM dbo.Rechazos)             AS Rechazos,
       (SELECT COUNT(*) FROM dbo.BitacoraETL)          AS LotesBitacora,
       (SELECT COUNT(*) FROM dbo.AuditoriaCatalogos
         WHERE Catalogo = 'PRODUCTO')                  AS AuditoriaProductos;

IF @Ejecutar = 0
BEGIN
    PRINT 'Vista previa: no se borró nada. Cambie @Ejecutar a 1 para borrar.';
    RETURN;
END;

BEGIN TRANSACTION;

    DISABLE TRIGGER dbo.trg_Movimientos_SoloAgregar ON dbo.Movimientos;

    DELETE FROM dbo.Movimientos;
    DELETE FROM dbo.Existencias;
    DELETE FROM dbo.HistorialCostos;
    DELETE FROM dbo.Rechazos;
    DELETE FROM dbo.stg_Conteos;
    DELETE FROM dbo.stg_ConteosValidosB;
    DELETE FROM dbo.stg_Productos;
    DELETE FROM dbo.AuditoriaCatalogos WHERE Catalogo = 'PRODUCTO';
    DELETE FROM dbo.Productos;
    DELETE FROM dbo.BitacoraETL;

    ENABLE TRIGGER dbo.trg_Movimientos_SoloAgregar ON dbo.Movimientos;

    -- Los identificadores vuelven a empezar en 1
    DBCC CHECKIDENT ('dbo.Movimientos',         RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.HistorialCostos',     RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.Rechazos',            RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.stg_Conteos',         RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.stg_ConteosValidosB', RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.stg_Productos',       RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.Productos',           RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.BitacoraETL',         RESEED, 0) WITH NO_INFOMSGS;

COMMIT TRANSACTION;

-- Verificación: todo en 0 y el disparador activo otra vez
SELECT (SELECT COUNT(*) FROM dbo.Productos)       AS Productos,
       (SELECT COUNT(*) FROM dbo.Movimientos)     AS Movimientos,
       (SELECT COUNT(*) FROM dbo.Existencias)     AS Existencias,
       (SELECT COUNT(*) FROM dbo.HistorialCostos) AS HistorialCostos,
       (SELECT COUNT(*) FROM dbo.BitacoraETL)     AS Bitacora,
       (SELECT is_disabled FROM sys.triggers
         WHERE name = N'trg_Movimientos_SoloAgregar') AS DisparadorDesactivado;
GO