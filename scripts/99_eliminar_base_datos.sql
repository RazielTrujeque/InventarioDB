-- Eliminar la base de datos (solo para volver a empezar)
USE master;
GO
IF DB_ID(N'InventarioDB') IS NOT NULL
BEGIN
    ALTER DATABASE InventarioDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;  -- cierra conexiones abiertas
    DROP DATABASE InventarioDB;
    PRINT N'InventarioDB eliminada.';
END
ELSE
    PRINT N'InventarioDB no existe.';
GO

-- Lo que el script 15 deja fuera de la base: logins de la aplicación (inv.*) y la firma en master
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'DROP LOGIN ' + QUOTENAME(name) + N';' + NCHAR(10)
FROM sys.server_principals
WHERE type = 'S' AND name LIKE N'inv.%';
IF SUSER_ID(N'login_InventarioAccesos') IS NOT NULL SET @sql += N'DROP LOGIN login_InventarioAccesos;' + NCHAR(10);
IF CERT_ID(N'cert_InventarioAccesos') IS NOT NULL SET @sql += N'DROP CERTIFICATE cert_InventarioAccesos;';
IF @sql <> N'' BEGIN EXEC sys.sp_executesql @sql; PRINT N'Logins de la aplicación y certificado eliminados.'; END;
GO
