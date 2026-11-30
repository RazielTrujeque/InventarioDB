-- Acceso desde otras PCs de la red (login por persona)
USE InventarioDB;
GO

-- 1. Tipos tabla para recibir los renglones desde la aplicación
IF TYPE_ID(N'dbo.tt_Conteos') IS NULL
    CREATE TYPE dbo.tt_Conteos AS TABLE (
        FilaOrigen  INT           NOT NULL PRIMARY KEY,
        Codigo      NVARCHAR(100) NULL,
        Area        NVARCHAR(100) NULL,
        Seccion     NVARCHAR(100) NULL,
        Cantidad    NVARCHAR(100) NULL,
        Usuario     NVARCHAR(100) NULL,
        FechaConteo NVARCHAR(100) NULL,
        Tipo        NVARCHAR(100) NULL,
        Motivo      NVARCHAR(400) NULL
    );
GO
IF TYPE_ID(N'dbo.tt_Productos') IS NULL
    CREATE TYPE dbo.tt_Productos AS TABLE (
        FilaOrigen    INT           NOT NULL PRIMARY KEY,
        Codigo        NVARCHAR(100) NULL,
        Nombre        NVARCHAR(400) NULL,
        Impuesto1     NVARCHAR(100) NULL,
        Precio1       NVARCHAR(100) NULL,
        Estatus       NVARCHAR(100) NULL,
        CostoEstandar NVARCHAR(100) NULL,
        FechaAlta     NVARCHAR(100) NULL,
        Unidad        NVARCHAR(100) NULL
    );
GO

-- 2. Recepción de conteos desde la aplicación (rutina 2 por red)
CREATE OR ALTER PROCEDURE dbo.usp_RecibirConteos
    @NombreArchivo NVARCHAR(260),
    @HashArchivo   CHAR(64),
    @Filas         dbo.tt_Conteos READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;          -- usp_CargarConteos atiende cada renglón en su propio CATCH

    DECLARE @Sesion NVARCHAR(30) = dbo.fn_UsuarioSesion(),
            @Rol VARCHAR(15), @Lote INT, @YaProcesado BIT, @msg NVARCHAR(4000);

    SELECT @Rol = Rol FROM dbo.Usuarios WHERE NombreUsuario = @Sesion AND Activo = 1;
    IF @Sesion IS NOT NULL AND @Rol IS NULL
        THROW 50110, N'Su usuario está inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Filas)
        THROW 50111, N'No hay renglones para enviar.', 1;
    IF NULLIF(LTRIM(RTRIM(@NombreArchivo)), N'') IS NULL OR @HashArchivo IS NULL
        THROW 50112, N'Falta el nombre o la huella (hash) del archivo.', 1;
    -- Un capturista solo envía conteos a su nombre; supervisor y administrador pueden transcribir los de otros
    IF @Rol = 'CAPTURISTA'
       AND EXISTS (SELECT 1 FROM @Filas WHERE LOWER(LTRIM(RTRIM(ISNULL(Usuario, N'')))) <> @Sesion)
        THROW 50113, N'Un capturista solo puede enviar conteos registrados a su propio usuario.', 1;

    EXEC dbo.usp_IniciarLote @Rutina = N'R2-CONTEOS', @Variante = 'A', @NombreArchivo = @NombreArchivo,
                             @HashArchivo = @HashArchivo, @LoteCargaID = @Lote OUTPUT, @YaProcesado = @YaProcesado OUTPUT;
    IF @YaProcesado = 1
    BEGIN
        SELECT @Lote AS LoteCargaID, 'OMITIDO' AS Estado, (SELECT COUNT(*) FROM @Filas) AS Leidas,
               0 AS Cargadas, 0 AS Conteos, 0 AS Ajustes, 0 AS Rechazadas;
        RETURN;
    END;

    BEGIN TRY
        INSERT INTO dbo.stg_Conteos (Codigo, Area, Seccion, Cantidad, Usuario, FechaConteo, Tipo, Motivo,
                                     NombreArchivo, LoteCargaID, FilaOrigen)
        SELECT Codigo, Area, Seccion, Cantidad, Usuario, FechaConteo, Tipo, Motivo, @NombreArchivo, @Lote, FilaOrigen
        FROM @Filas;

        EXEC dbo.usp_CargarConteos @LoteCargaID = @Lote;       -- devuelve el renglón de resumen
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @msg = ERROR_MESSAGE();
        IF EXISTS (SELECT 1 FROM dbo.BitacoraETL WHERE LoteCargaID = @Lote AND Estado = 'EN PROCESO')
            EXEC dbo.usp_FinalizarLote @LoteCargaID = @Lote, @Estado = 'FALLIDO', @Mensaje = @msg;
        THROW;
    END CATCH;
END;
GO

-- 3. Recepción del catálogo desde la aplicación (rutina 1 por red)
CREATE OR ALTER PROCEDURE dbo.usp_RecibirCatalogo
    @NombreArchivo NVARCHAR(260),
    @HashArchivo   CHAR(64),
    @Filas         dbo.tt_Productos READONLY
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Sesion NVARCHAR(30) = dbo.fn_UsuarioSesion(),
            @Rol VARCHAR(15), @Lote INT, @YaProcesado BIT, @msg NVARCHAR(4000);

    SELECT @Rol = Rol FROM dbo.Usuarios WHERE NombreUsuario = @Sesion AND Activo = 1;
    IF @Sesion IS NOT NULL AND (@Rol IS NULL OR @Rol NOT IN ('ADMINISTRADOR', 'SUPERVISOR'))
        THROW 50120, N'Solo un SUPERVISOR o ADMINISTRADOR activo puede cargar el catálogo.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Filas)
        THROW 50121, N'El archivo no tiene productos.', 1;
    IF NULLIF(LTRIM(RTRIM(@NombreArchivo)), N'') IS NULL OR @HashArchivo IS NULL
        THROW 50122, N'Falta el nombre o la huella (hash) del archivo.', 1;

    EXEC dbo.usp_IniciarLote @Rutina = N'R1-CATALOGO', @Variante = 'A', @NombreArchivo = @NombreArchivo,
                             @HashArchivo = @HashArchivo, @LoteCargaID = @Lote OUTPUT, @YaProcesado = @YaProcesado OUTPUT;
    IF @YaProcesado = 1
    BEGIN
        SELECT @Lote AS LoteCargaID, 'OMITIDO' AS Estado, (SELECT COUNT(*) FROM @Filas) AS Leidas,
               0 AS Nuevos, 0 AS Actualizados, 0 AS SinCambios, 0 AS Rechazadas;
        RETURN;
    END;

    BEGIN TRY
        INSERT INTO dbo.stg_Productos (Codigo, Nombre, Impuesto1, Precio1, Estatus, CostoEstandar, FechaAlta, Unidad,
                                       NombreArchivo, LoteCargaID, FilaOrigen)
        SELECT Codigo, Nombre, Impuesto1, Precio1, Estatus, CostoEstandar, FechaAlta, Unidad, @NombreArchivo, @Lote, FilaOrigen
        FROM @Filas;

        EXEC dbo.usp_CargarCatalogo @LoteCargaID = @Lote;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @msg = ERROR_MESSAGE();
        IF EXISTS (SELECT 1 FROM dbo.BitacoraETL WHERE LoteCargaID = @Lote AND Estado = 'EN PROCESO')
            EXEC dbo.usp_FinalizarLote @LoteCargaID = @Lote, @Estado = 'FALLIDO', @Mensaje = @msg;
        THROW;
    END CATCH;
END;
GO

-- 4. Cambio de la propia contraseña
CREATE OR ALTER PROCEDURE dbo.usp_CambiarMiContrasena
    @Actual NVARCHAR(128),
    @Nueva  NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Login NVARCHAR(128) = ORIGINAL_LOGIN(), @sql NVARCHAR(MAX);

    IF NOT EXISTS (SELECT 1 FROM dbo.AccesosRed WHERE LoginSQL = @Login)
        THROW 50130, N'Esta sesión no usa un login de la aplicación; la contraseña de Windows se cambia en Windows.', 1;
    IF LEN(ISNULL(@Nueva, N'')) < 8
        THROW 50131, N'La contraseña nueva debe tener al menos 8 caracteres.', 1;
    IF @Nueva = @Actual
        THROW 50132, N'La contraseña nueva debe ser distinta de la actual.', 1;

    SET @sql = N'ALTER LOGIN ' + QUOTENAME(@Login)
             + N' WITH PASSWORD = N''' + REPLACE(@Nueva, N'''', N'''''') + N''''
             + N' OLD_PASSWORD = N''' + REPLACE(@Actual, N'''', N'''''') + N''';';
    EXEC sys.sp_executesql @sql;

    UPDATE dbo.AccesosRed SET FechaCambioContrasena = SYSDATETIME(), CambiadoPor = @Login WHERE LoginSQL = @Login;
    SELECT CAST(NULL AS INT) AS ID, 'MODIFICACION' AS Accion, N'Contraseña cambiada.' AS Mensaje;
END;
GO

-- 5. Alta, cambio de contraseña y sincronización del acceso de red
DROP FUNCTION IF EXISTS dbo.fn_EsMiembroRol;
GO
DROP PROCEDURE IF EXISTS dbo.usp_GuardarAcceso;
GO
CREATE PROCEDURE dbo.usp_GuardarAcceso
    @NombreUsuario NVARCHAR(30),
    @Contrasena    NVARCHAR(128) = NULL,
    @Responsable   NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @UsuarioID INT, @Rol VARCHAR(15), @Activo BIT, @Login NVARCHAR(128),
            @ExisteLogin BIT, @sql NVARCHAR(MAX), @Accion VARCHAR(12), @Detalle NVARCHAR(1000);

    SET @NombreUsuario = LOWER(LTRIM(RTRIM(@NombreUsuario)));
    SELECT @UsuarioID = UsuarioID, @Rol = Rol, @Activo = Activo
    FROM dbo.Usuarios WHERE NombreUsuario = @NombreUsuario;

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @Contrasena IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.Usuarios WHERE NombreUsuario = LTRIM(RTRIM(@Responsable)) AND Rol = 'ADMINISTRADOR')
        THROW 50140, N'Solo un ADMINISTRADOR puede asignar contraseñas.', 1;
    IF @UsuarioID IS NULL OR @Rol = 'SISTEMA'
        THROW 50141, N'El usuario no existe o es del sistema.', 1;
    IF @Contrasena IS NOT NULL AND LEN(@Contrasena) < 8
        THROW 50142, N'La contraseña debe tener al menos 8 caracteres.', 1;

    SET @Login = N'inv.' + @NombreUsuario;              -- prefijo fijo: nunca toca otros logins del servidor
    SET @ExisteLogin = CASE WHEN SUSER_ID(@Login) IS NULL THEN 0 ELSE 1 END;

    IF @ExisteLogin = 0 AND @Contrasena IS NULL
    BEGIN
        SELECT @UsuarioID AS ID, 'SIN CAMBIOS' AS Accion,
               CONCAT(N'El usuario ', @NombreUsuario, N' no tiene acceso de red (asígnele una contraseña para crearlo).') AS Mensaje;
        RETURN;
    END;

    -- Login (nivel servidor). La directiva de contraseñas de Windows se aplica (CHECK_POLICY).
    IF @ExisteLogin = 0
    BEGIN
        SET @sql = N'CREATE LOGIN ' + QUOTENAME(@Login) + N' WITH PASSWORD = N''' + REPLACE(@Contrasena, N'''', N'''''')
                 + N''', DEFAULT_DATABASE = InventarioDB, CHECK_POLICY = ON, CHECK_EXPIRATION = OFF;';
        EXEC sys.sp_executesql @sql;
        SELECT @Accion = 'ALTA', @Detalle = N'Acceso de red creado';
    END
    ELSE IF @Contrasena IS NOT NULL
    BEGIN
        SET @sql = N'ALTER LOGIN ' + QUOTENAME(@Login) + N' WITH PASSWORD = N''' + REPLACE(@Contrasena, N'''', N'''''')
                 + N''' UNLOCK;';
        EXEC sys.sp_executesql @sql;
        SELECT @Accion = 'MODIFICACION', @Detalle = N'Contraseña de red asignada por el administrador';
    END
    ELSE
        SELECT @Accion = 'MODIFICACION', @Detalle = N'Acceso de red sincronizado';

    SET @sql = N'ALTER LOGIN ' + QUOTENAME(@Login) + CASE WHEN @Activo = 1 THEN N' ENABLE;' ELSE N' DISABLE;' END;
    EXEC sys.sp_executesql @sql;

    -- Usuario de base de datos y roles según el rol de la aplicación
    IF DATABASE_PRINCIPAL_ID(@Login) IS NULL
    BEGIN
        SET @sql = N'CREATE USER ' + QUOTENAME(@Login) + N' FOR LOGIN ' + QUOTENAME(@Login) + N' WITH DEFAULT_SCHEMA = dbo;';
        EXEC sys.sp_executesql @sql;
    END;
    -- La membresía se lee aquí mismo y no en una función aparte: la firma solo da sus
    -- permisos (y la visibilidad del catálogo) dentro de este procedimiento.
    DECLARE @EnCaptura BIT = 0, @EnAdmin BIT = 0;
    SELECT @EnCaptura = MAX(CASE WHEN r.name = N'rol_captura'        THEN 1 ELSE 0 END),
           @EnAdmin   = MAX(CASE WHEN r.name = N'rol_administracion' THEN 1 ELSE 0 END)
    FROM sys.database_role_members rm
    JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
    JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
    WHERE m.name = @Login;
    SELECT @EnCaptura = ISNULL(@EnCaptura, 0), @EnAdmin = ISNULL(@EnAdmin, 0);

    IF @EnCaptura = 0
    BEGIN
        SET @sql = N'ALTER ROLE rol_captura ADD MEMBER ' + QUOTENAME(@Login) + N';';
        EXEC sys.sp_executesql @sql;
    END;
    IF @Rol IN ('ADMINISTRADOR', 'SUPERVISOR') AND @EnAdmin = 0
    BEGIN
        SET @sql = N'ALTER ROLE rol_administracion ADD MEMBER ' + QUOTENAME(@Login) + N';';
        EXEC sys.sp_executesql @sql;
    END;
    IF @Rol = 'CAPTURISTA' AND @EnAdmin = 1
    BEGIN
        SET @sql = N'ALTER ROLE rol_administracion DROP MEMBER ' + QUOTENAME(@Login) + N';';
        EXEC sys.sp_executesql @sql;
    END;

    -- Registro de la relación y auditoría (nunca se guarda la contraseña)
    IF NOT EXISTS (SELECT 1 FROM dbo.AccesosRed WHERE UsuarioID = @UsuarioID)
        INSERT INTO dbo.AccesosRed (UsuarioID, LoginSQL) VALUES (@UsuarioID, @Login);
    IF @Contrasena IS NOT NULL
        UPDATE dbo.AccesosRed SET FechaCambioContrasena = SYSDATETIME(), CambiadoPor = ORIGINAL_LOGIN()
        WHERE UsuarioID = @UsuarioID;

    SET @Detalle = CONCAT(@Detalle, N'; login ', @Login, N'; rol ', @Rol, CASE WHEN @Activo = 1 THEN N'; habilitado' ELSE N'; deshabilitado' END);
    INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
    VALUES ('USUARIO', @NombreUsuario, @Accion, @Detalle, @Responsable);

    SELECT @UsuarioID AS ID, @Accion AS Accion, CONCAT(N'Acceso de red de ', @NombreUsuario, N': ', @Detalle) AS Mensaje;
END;
GO

-- 6. Firma de usp_GuardarAcceso con certificado
IF DATABASE_PRINCIPAL_ID(N'usr_InventarioAccesos') IS NOT NULL DROP USER usr_InventarioAccesos;
IF CERT_ID(N'cert_InventarioAccesos') IS NOT NULL
BEGIN
    IF EXISTS (SELECT 1 FROM sys.crypt_properties WHERE major_id = OBJECT_ID(N'dbo.usp_GuardarAcceso'))
        DROP SIGNATURE FROM dbo.usp_GuardarAcceso BY CERTIFICATE cert_InventarioAccesos;
    DROP CERTIFICATE cert_InventarioAccesos;
END;
EXEC master.sys.sp_executesql N'
    IF SUSER_ID(N''login_InventarioAccesos'') IS NOT NULL DROP LOGIN login_InventarioAccesos;
    IF CERT_ID(N''cert_InventarioAccesos'') IS NOT NULL DROP CERTIFICATE cert_InventarioAccesos;';
GO

DECLARE @clave NVARCHAR(100) = CONVERT(NVARCHAR(36), NEWID()) + N'aA9#' + CONVERT(NVARCHAR(36), NEWID()),
        @sql NVARCHAR(MAX), @publico NVARCHAR(MAX);

SET @sql = N'CREATE CERTIFICATE cert_InventarioAccesos ENCRYPTION BY PASSWORD = N''' + @clave + N'''
             WITH SUBJECT = N''InventarioDB - firma de usp_GuardarAcceso'', EXPIRY_DATE = ''20991231'';
             ADD SIGNATURE TO dbo.usp_GuardarAcceso BY CERTIFICATE cert_InventarioAccesos WITH PASSWORD = N''' + @clave + N''';
             ALTER CERTIFICATE cert_InventarioAccesos REMOVE PRIVATE KEY;';
EXEC sys.sp_executesql @sql;

-- Copia pública del certificado en master + login con el permiso de servidor
SET @publico = CONVERT(NVARCHAR(MAX), CERTENCODED(CERT_ID(N'cert_InventarioAccesos')), 1);
SET @sql = N'CREATE CERTIFICATE cert_InventarioAccesos FROM BINARY = ' + @publico + N';
             CREATE LOGIN login_InventarioAccesos FROM CERTIFICATE cert_InventarioAccesos;
             GRANT ALTER ANY LOGIN TO login_InventarioAccesos;';
EXEC master.sys.sp_executesql @sql;
GO

CREATE USER usr_InventarioAccesos FROM CERTIFICATE cert_InventarioAccesos;
GRANT ALTER ANY USER                 TO usr_InventarioAccesos;
GRANT ALTER ON ROLE::rol_captura        TO usr_InventarioAccesos;
GRANT ALTER ON ROLE::rol_administracion TO usr_InventarioAccesos;
GO

-- 7. Permisos de los roles
GRANT EXECUTE ON dbo.usp_RecibirConteos       TO rol_captura;
GRANT EXECUTE ON dbo.usp_CambiarMiContrasena  TO rol_captura;
GRANT EXECUTE ON dbo.fn_UsuarioSesion         TO rol_captura;
GRANT EXECUTE ON TYPE::dbo.tt_Conteos         TO rol_captura;
GRANT EXECUTE ON dbo.usp_RecibirCatalogo      TO rol_administracion;
GRANT EXECUTE ON dbo.usp_GuardarAcceso        TO rol_administracion;
GRANT EXECUTE ON TYPE::dbo.tt_Productos       TO rol_administracion;
GO

-- 8. Verificación
SELECT OBJECT_NAME(cp.major_id) AS ProcedimientoFirmado, c.name AS Certificado,
       c.pvt_key_encryption_type_desc AS ClavePrivada              -- NO_PRIVATE_KEY = ya no puede firmar otra cosa
FROM sys.crypt_properties cp
JOIN sys.certificates c ON c.thumbprint = cp.thumbprint;

SELECT p.permission_name AS PermisoDeServidor, sp.name AS LoginDelCertificado, sp.type_desc AS Tipo   -- CERTIFICATE_MAPPED_LOGIN: no puede iniciar sesión
FROM sys.server_permissions p
JOIN sys.server_principals sp ON sp.principal_id = p.grantee_principal_id
WHERE sp.name = N'login_InventarioAccesos' AND p.permission_name = N'ALTER ANY LOGIN';

-- 8.2 Modo de autenticación (debe decir 0 = modo mixto; 1 = solo Windows)
SELECT SERVERPROPERTY('IsIntegratedSecurityOnly') AS SoloWindows;

-- 8.3 Rechazos esperados (no crean nada)
DECLARE @Pruebas TABLE (Num INT, Prueba NVARCHAR(80), Resultado NVARCHAR(400));
BEGIN TRY
    EXEC dbo.usp_GuardarAcceso @NombreUsuario = N'frazo', @Contrasena = N'corta', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas VALUES (1, N'Contraseña de menos de 8 caracteres', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (1, N'Contraseña de menos de 8 caracteres', ERROR_MESSAGE());
END CATCH;
BEGIN TRY
    EXEC dbo.usp_GuardarAcceso @NombreUsuario = N'sistema_etl', @Contrasena = N'Prueba#2026x', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas VALUES (2, N'Acceso para el usuario del sistema', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (2, N'Acceso para el usuario del sistema', ERROR_MESSAGE());
END CATCH;
BEGIN TRY
    EXEC dbo.usp_GuardarAcceso @NombreUsuario = N'frazo', @Contrasena = N'Prueba#2026x', @Responsable = N'frazo';
    INSERT INTO @Pruebas VALUES (3, N'Capturista asignando contraseñas', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (3, N'Capturista asignando contraseñas', ERROR_MESSAGE());
END CATCH;
SELECT Num, Prueba, Resultado FROM @Pruebas ORDER BY Num;
GO
