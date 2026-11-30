-- Actividad 7, variante B: trabajo de SQL Server Agent
-- Escriba la contraseña de svc_etl en @Clave, ejecute y cierre sin guardar.
USE msdb;
GO

DECLARE @Clave  NVARCHAR(128) = N'ESCRIBA_AQUI_LA_CONTRASEÑA_DE_svc_etl';
DECLARE @Cuenta SYSNAME = CAST(SERVERPROPERTY('MachineName') AS SYSNAME) + N'\svc_etl';
DECLARE @sql    NVARCHAR(MAX);

IF @Clave LIKE N'ESCRIBA[_]AQUI%'
    THROW 50170, N'Escriba la contraseña de svc_etl en la línea de @Clave y vuelva a ejecutar.', 1;

-- 1. Credencial con la cuenta de Windows svc_etl
SET @sql = CASE WHEN EXISTS (SELECT 1 FROM sys.credentials WHERE name = N'cred_svc_etl')
                THEN N'ALTER CREDENTIAL cred_svc_etl' ELSE N'CREATE CREDENTIAL cred_svc_etl' END
         + N' WITH IDENTITY = N''' + REPLACE(@Cuenta, N'''', N'''''') + N''', SECRET = N'''
         + REPLACE(@Clave, N'''', N'''''') + N''';';
EXEC master.sys.sp_executesql @sql;

-- 2. Proxy para el subsistema SSIS
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysproxies WHERE name = N'Proxy_ETL')
    EXEC msdb.dbo.sp_add_proxy @proxy_name = N'Proxy_ETL', @credential_name = N'cred_svc_etl', @enabled = 1,
         @description = N'Ejecuta los paquetes SSIS del inventario con la cuenta svc_etl';
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysproxysubsystem ps
               JOIN msdb.dbo.sysproxies p ON p.proxy_id = ps.proxy_id
               JOIN msdb.dbo.syssubsystems s ON s.subsystem_id = ps.subsystem_id
               WHERE p.name = N'Proxy_ETL' AND s.subsystem = N'SSIS')
    EXEC msdb.dbo.sp_grant_proxy_to_subsystem @proxy_name = N'Proxy_ETL', @subsystem_name = N'SSIS';
GO

-- 3. Trabajo (se rehace cada vez que se ejecuta el script)
DECLARE @Trabajo SYSNAME = N'InventarioETL - R2 Variante B (SSIS)';
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = @Trabajo)
    EXEC msdb.dbo.sp_delete_job @job_name = @Trabajo;

EXEC msdb.dbo.sp_add_job @job_name = @Trabajo, @enabled = 1,
     @description = N'Actividad 7, variante B: ingesta de conteos con el paquete SSIS R2_Conteos_B.dtsx. Procesa los .txt de C:\InventarioETL\Entrada\ConteosB.';
EXEC msdb.dbo.sp_add_jobstep @job_name = @Trabajo, @step_name = N'Ejecutar R2_Conteos_B.dtsx',
     @subsystem = N'SSIS',
     @command = N'/FILE "\"C:\InventarioETL\SSIS\R2_Conteos_B.dtsx\"" /CHECKPOINTING OFF /REPORTING E',
     @proxy_name = N'Proxy_ETL',
     @on_success_action = 1, @on_fail_action = 2;
EXEC msdb.dbo.sp_add_jobserver @job_name = @Trabajo, @server_name = N'(local)';
GO

-- 4. Verificación
SELECT c.name AS Credencial, c.credential_identity AS Cuenta FROM sys.credentials c WHERE c.name = N'cred_svc_etl';
SELECT p.name AS Proxy, s.subsystem AS Subsistema
FROM msdb.dbo.sysproxies p
JOIN msdb.dbo.sysproxysubsystem ps ON ps.proxy_id = p.proxy_id
JOIN msdb.dbo.syssubsystems s ON s.subsystem_id = ps.subsystem_id
WHERE p.name = N'Proxy_ETL';
SELECT j.name AS Trabajo, j.enabled AS Habilitado, js.step_name AS Paso, js.subsystem AS Subsistema, js.command AS Comando
FROM msdb.dbo.sysjobs j JOIN msdb.dbo.sysjobsteps js ON js.job_id = j.job_id
WHERE j.name = N'InventarioETL - R2 Variante B (SSIS)';
GO
