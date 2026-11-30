-- Actividad 8, prueba de reconstrucción, PASO 1 de 3
-- Primero ejecútelo con @Confirmar = 0 (vista previa); después con 1.
USE master;
GO
DECLARE @Confirmar BIT = 0;
DECLARE @Archivo NVARCHAR(260) = N'C:\InventarioETL\Respaldos\InventarioDB_antes_reproducibilidad.bak';

-- Datos actuales: anótelos (o guarde la captura) para compararlos al restaurar
SELECT (SELECT COUNT(*) FROM InventarioDB.dbo.Productos)   AS Productos,
       (SELECT COUNT(*) FROM InventarioDB.dbo.Existencias) AS Existencias,
       (SELECT COUNT(*) FROM InventarioDB.dbo.Movimientos) AS Movimientos,
       (SELECT COUNT(*) FROM InventarioDB.dbo.BitacoraETL) AS Lotes,
       (SELECT COUNT(*) FROM InventarioDB.dbo.Usuarios)    AS Usuarios,
       (SELECT ISNULL(SUM(Cantidad), 0) FROM InventarioDB.dbo.Existencias) AS SumaExistencias;

IF @Confirmar = 0
BEGIN
    PRINT N'Vista previa: no se hizo nada. Se respaldaría en ' + @Archivo + N' y después se borraría InventarioDB.';
    RETURN;
END;

BEGIN TRY
    IF CAST(SERVERPROPERTY('EngineEdition') AS INT) = 4          -- Express: sin compresión
        BACKUP DATABASE InventarioDB TO DISK = @Archivo
            WITH COPY_ONLY, INIT, CHECKSUM, STATS = 25,
                 NAME = N'InventarioDB antes de la prueba de reproducibilidad';
    ELSE
        BACKUP DATABASE InventarioDB TO DISK = @Archivo
            WITH COPY_ONLY, INIT, CHECKSUM, COMPRESSION, STATS = 25,
                 NAME = N'InventarioDB antes de la prueba de reproducibilidad';
    RESTORE VERIFYONLY FROM DISK = @Archivo WITH CHECKSUM;
    PRINT N'Respaldo creado y verificado: ' + @Archivo;
END TRY
BEGIN CATCH
    PRINT N'El respaldo falló; NO se borró la base. ' + ERROR_MESSAGE();
    THROW;
END CATCH;

ALTER DATABASE InventarioDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;   -- cierra conexiones abiertas
DROP DATABASE InventarioDB;
PRINT N'InventarioDB borrada. Siguiente paso: 00_reconstruir_base.sql en modo SQLCMD.';

SELECT name AS Respaldo, backup_finish_date AS Fecha, CAST(compressed_backup_size / 1048576.0 AS DECIMAL(10,2)) AS MB,
       has_backup_checksums AS ConChecksum
FROM msdb.dbo.backupset
WHERE database_name = N'InventarioDB' AND name = N'InventarioDB antes de la prueba de reproducibilidad'
ORDER BY backup_finish_date DESC
OFFSET 0 ROWS FETCH NEXT 1 ROWS ONLY;
GO
