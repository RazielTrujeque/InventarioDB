-- Actividad 8, prueba de reconstrucción, PASO 3 de 3
-- Primero ejecútelo con @Confirmar = 0 (vista previa); después con 1.
USE master;
GO
DECLARE @Confirmar BIT = 0;
DECLARE @Archivo NVARCHAR(260) = N'C:\InventarioETL\Respaldos\InventarioDB_antes_reproducibilidad.bak';

RESTORE VERIFYONLY FROM DISK = @Archivo WITH CHECKSUM;     -- si el respaldo está dañado, se detiene aquí

IF @Confirmar = 0
BEGIN
    PRINT N'Vista previa: el respaldo está bien. Cambie @Confirmar a 1 para restaurar.';
    RETURN;
END;

IF DB_ID(N'InventarioDB') IS NOT NULL
    ALTER DATABASE InventarioDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE InventarioDB FROM DISK = @Archivo WITH REPLACE, CHECKSUM, RECOVERY, STATS = 25;
ALTER DATABASE InventarioDB SET MULTI_USER;
PRINT N'InventarioDB restaurada con los datos reales.';

IF DB_ID(N'InventarioDB_Original') IS NOT NULL
BEGIN
    ALTER DATABASE InventarioDB_Original SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE InventarioDB_Original;
    PRINT N'Copia InventarioDB_Original eliminada.';
END;
GO

-- Mismos números que mostró el paso 1 (20a): deben coincidir
SELECT (SELECT COUNT(*) FROM InventarioDB.dbo.Productos)   AS Productos,
       (SELECT COUNT(*) FROM InventarioDB.dbo.Existencias) AS Existencias,
       (SELECT COUNT(*) FROM InventarioDB.dbo.Movimientos) AS Movimientos,
       (SELECT COUNT(*) FROM InventarioDB.dbo.BitacoraETL) AS Lotes,
       (SELECT COUNT(*) FROM InventarioDB.dbo.Usuarios)    AS Usuarios,
       (SELECT ISNULL(SUM(Cantidad), 0) FROM InventarioDB.dbo.Existencias) AS SumaExistencias;

-- Los usuarios de la base siguen ligados a sus logins (mismo SID): debe salir vacío
SELECT dp.name AS UsuarioSinLogin
FROM InventarioDB.sys.database_principals dp
LEFT JOIN sys.server_principals sp ON sp.sid = dp.sid
WHERE dp.type IN ('S', 'U') AND dp.authentication_type IN (1, 3) AND sp.sid IS NULL
  AND dp.name NOT IN (N'dbo', N'guest', N'INFORMATION_SCHEMA', N'sys');
GO
