-- Paso 5b: Seguridad (inicio de sesión, usuario y roles)
USE master;
GO

-- 5.1 Inicio de sesión de Windows: <NOMBRE-DEL-SERVIDOR>\svc_etl
DECLARE @login sysname = CAST(SERVERPROPERTY('MachineName') AS sysname) + N'\svc_etl',
        @sql   nvarchar(max);

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = @login)
BEGIN
    SET @sql = N'CREATE LOGIN ' + QUOTENAME(@login)
             + N' FROM WINDOWS WITH DEFAULT_DATABASE = [InventarioDB];';
    EXEC sys.sp_executesql @sql;
END;

-- Necesario solo si la variante A usa BULK INSERT para leer los archivos
SET @sql = N'GRANT ADMINISTER BULK OPERATIONS TO ' + QUOTENAME(@login) + N';';
EXEC sys.sp_executesql @sql;
GO

USE InventarioDB;
GO

-- 5.2 Usuario de base de datos ligado al inicio de sesión
DECLARE @login sysname = CAST(SERVERPROPERTY('MachineName') AS sysname) + N'\svc_etl',
        @sql   nvarchar(max);

IF DATABASE_PRINCIPAL_ID(N'svc_etl') IS NULL
BEGIN
    SET @sql = N'CREATE USER [svc_etl] FOR LOGIN ' + QUOTENAME(@login)
             + N' WITH DEFAULT_SCHEMA = dbo;';
    EXEC sys.sp_executesql @sql;
END;
GO

-- 5.3 Roles
IF DATABASE_PRINCIPAL_ID(N'rol_etl') IS NULL      CREATE ROLE rol_etl      AUTHORIZATION dbo;
IF DATABASE_PRINCIPAL_ID(N'rol_consulta') IS NULL CREATE ROLE rol_consulta AUTHORIZATION dbo;
GO

-- rol_etl: lo que necesitan las rutinas automatizadas
GRANT SELECT  ON SCHEMA::dbo TO rol_etl;                      -- leer todo
GRANT EXECUTE ON SCHEMA::dbo TO rol_etl;                      -- procedimientos (actividad 6)
GRANT INSERT, UPDATE         ON dbo.Productos     TO rol_etl;  -- alta y sincronización del catálogo
GRANT INSERT, UPDATE         ON dbo.Existencias   TO rol_etl;
GRANT INSERT                 ON dbo.Movimientos   TO rol_etl;  -- solo agregar al historial
DENY  UPDATE, DELETE         ON dbo.Movimientos   TO rol_etl;  -- nunca modificar ni borrar
GRANT INSERT, UPDATE, DELETE ON dbo.stg_Productos TO rol_etl;
GRANT INSERT, UPDATE, DELETE ON dbo.stg_Conteos   TO rol_etl;
GRANT INSERT, UPDATE         ON dbo.BitacoraETL   TO rol_etl;
GRANT INSERT                 ON dbo.Rechazos      TO rol_etl;
GO

-- rol_consulta: solo lectura de las vistas (para otros equipos de la red)
GRANT SELECT ON dbo.vw_ExistenciaPorSeccion TO rol_consulta;
GRANT SELECT ON dbo.vw_ExistenciaTotal      TO rol_consulta;
GRANT SELECT ON dbo.vw_HistorialMovimientos TO rol_consulta;
GRANT SELECT ON dbo.vw_ProductosSinConteo   TO rol_consulta;
GRANT SELECT ON dbo.vw_Rechazos             TO rol_consulta;
GO

-- 5.4 Asignar el usuario al rol
IF IS_ROLEMEMBER(N'rol_etl', N'svc_etl') = 0
    ALTER ROLE rol_etl ADD MEMBER svc_etl;
GO

/* Opcional - usuario de consulta para otro equipo (requiere autenticación en Modo mixto):
CREATE LOGIN consulta_inventario WITH PASSWORD = N'CambiaEstaClave#2026', CHECK_POLICY = ON;
CREATE USER  consulta_inventario FOR LOGIN consulta_inventario;
ALTER ROLE rol_consulta ADD MEMBER consulta_inventario;
*/

-- 5.5 Verificación: permisos de cada rol
SELECT dp.name AS Rol,
       CASE p.class WHEN 3 THEN N'SCHEMA::' + SCHEMA_NAME(p.major_id)
                    ELSE OBJECT_NAME(p.major_id) END AS Objeto,
       p.permission_name AS Permiso,
       p.state_desc      AS Estado
FROM sys.database_permissions p
JOIN sys.database_principals dp ON dp.principal_id = p.grantee_principal_id
WHERE dp.name IN (N'rol_etl', N'rol_consulta')
ORDER BY dp.name, Objeto, p.permission_name;

-- Lo que realmente puede hacer svc_etl sobre el historial (esperado: 1, 1, 0, 0)
EXECUTE AS USER = N'svc_etl';
SELECT HAS_PERMS_BY_NAME(N'dbo.Movimientos', N'OBJECT', N'SELECT') AS PuedeLeer,
       HAS_PERMS_BY_NAME(N'dbo.Movimientos', N'OBJECT', N'INSERT') AS PuedeInsertar,
       HAS_PERMS_BY_NAME(N'dbo.Movimientos', N'OBJECT', N'UPDATE') AS PuedeModificar,
       HAS_PERMS_BY_NAME(N'dbo.Movimientos', N'OBJECT', N'DELETE') AS PuedeBorrar;
REVERT;
GO
