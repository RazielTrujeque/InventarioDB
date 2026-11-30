-- Administración de catálogos desde la interfaz
USE InventarioDB;
GO

-- 1. Auditoría de cambios a catálogos
IF OBJECT_ID(N'dbo.AuditoriaCatalogos', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.AuditoriaCatalogos (
        AuditoriaID  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AuditoriaCatalogos PRIMARY KEY,
        Fecha        DATETIME2(0)   NOT NULL CONSTRAINT DF_Auditoria_Fecha DEFAULT (SYSDATETIME()),
        Catalogo     VARCHAR(10)    NOT NULL
            CONSTRAINT CK_Auditoria_Catalogo CHECK (Catalogo IN ('PRODUCTO', 'UNIDAD', 'USUARIO', 'AREA', 'SECCION')),
        Clave        NVARCHAR(120)  NOT NULL,      -- código, usuario o "Área / Sección"
        Accion       VARCHAR(12)    NOT NULL
            CONSTRAINT CK_Auditoria_Accion CHECK (Accion IN ('ALTA', 'MODIFICACION')),
        Detalle      NVARCHAR(1000) NULL,          -- "Campo: antes -> después; ..."
        Responsable  NVARCHAR(30)   NOT NULL,      -- usuario de la aplicación
        LoginWindows NVARCHAR(128)  NOT NULL CONSTRAINT DF_Auditoria_Login DEFAULT (ORIGINAL_LOGIN())
    );
    CREATE INDEX IX_Auditoria_Fecha ON dbo.AuditoriaCatalogos (Fecha DESC);
END;
GO

-- 2. Usuario de la sesión y responsable válido
IF OBJECT_ID(N'dbo.AccesosRed', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.AccesosRed (
        UsuarioID              INT           NOT NULL CONSTRAINT PK_AccesosRed PRIMARY KEY
            CONSTRAINT FK_AccesosRed_Usuarios REFERENCES dbo.Usuarios (UsuarioID),
        LoginSQL               NVARCHAR(128) NOT NULL CONSTRAINT UQ_AccesosRed_Login UNIQUE,
        FechaAlta              DATETIME2(0)  NOT NULL CONSTRAINT DF_AccesosRed_Alta DEFAULT (SYSDATETIME()),
        FechaCambioContrasena  DATETIME2(0)  NULL,
        CambiadoPor            NVARCHAR(128) NULL
    );
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_UsuarioSesion ()
RETURNS NVARCHAR(30)
AS
BEGIN
    RETURN (SELECT u.NombreUsuario
            FROM dbo.AccesosRed a
            JOIN dbo.Usuarios u ON u.UsuarioID = a.UsuarioID
            WHERE a.LoginSQL = ORIGINAL_LOGIN());
END;
GO

-- Responsable válido: ADMINISTRADOR o SUPERVISOR activo. Si la sesión es de un usuario
CREATE OR ALTER FUNCTION dbo.fn_ResponsableValido (@Usuario NVARCHAR(30))
RETURNS BIT
AS
BEGIN
    DECLARE @Sesion NVARCHAR(30) = dbo.fn_UsuarioSesion();
    RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.Usuarios
                             WHERE NombreUsuario = LTRIM(RTRIM(@Usuario))
                               AND Activo = 1
                               AND Rol IN ('ADMINISTRADOR', 'SUPERVISOR'))
                 AND (@Sesion IS NULL OR @Sesion = LTRIM(RTRIM(@Usuario)))
                THEN 1 ELSE 0 END;
END;
GO

-- 3. Productos: alta individual o cambio
CREATE OR ALTER PROCEDURE dbo.usp_GuardarProducto
    @Codigo        NVARCHAR(100),
    @Nombre        NVARCHAR(400),
    @UnidadMedida  NVARCHAR(100) = NULL,
    @Impuesto1     DECIMAL(5,2)  = 16,
    @Precio1       DECIMAL(18,4) = 0,
    @CostoEstandar DECIMAL(18,4) = 0,
    @Activo        BIT           = 1,
    @Responsable   NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @CodigoNorm NVARCHAR(4000) = dbo.fn_NormalizarCodigo(@Codigo),
            @ProductoID INT,
            @Accion     VARCHAR(12),
            @Detalle    NVARCHAR(1000),
            @msg        NVARCHAR(400);

    SET @Nombre        = dbo.fn_LimpiarTexto(@Nombre);
    SET @UnidadMedida  = ISNULL(UPPER(dbo.fn_LimpiarTexto(@UnidadMedida)), N'SIN UNIDAD');
    SET @Impuesto1     = ISNULL(@Impuesto1, 0);
    SET @Precio1       = ISNULL(@Precio1, 0);
    SET @CostoEstandar = ISNULL(@CostoEstandar, 0);
    SET @Activo        = ISNULL(@Activo, 1);

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @CodigoNorm IS NULL
        THROW 50061, N'Escriba el código del producto.', 1;
    IF @Nombre IS NULL OR LEN(@Nombre) > 150
        THROW 50062, N'El nombre está vacío o excede 150 caracteres.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.UnidadesMedida WHERE UnidadMedida = @UnidadMedida)
    BEGIN
        SET @msg = CONCAT(N'La unidad "', @UnidadMedida, N'" no está registrada.');
        THROW 50063, @msg, 1;
    END;
    IF @Precio1 < 0 OR @CostoEstandar < 0
        THROW 50064, N'El precio y el costo no pueden ser negativos.', 1;
    IF @Impuesto1 NOT BETWEEN 0 AND 100
        THROW 50065, N'El IVA debe estar entre 0 y 100.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @ProductoID = ProductoID
        FROM dbo.Productos WITH (UPDLOCK, HOLDLOCK)
        WHERE Codigo = @CodigoNorm;

        IF @ProductoID IS NULL
        BEGIN
            -- Alta: se reutiliza el procedimiento de la sección 5 (registra también el movimiento ALTA)
            EXEC dbo.usp_AltaProducto @Codigo = @Codigo, @Nombre = @Nombre, @UnidadMedida = @UnidadMedida,
                                      @CostoEstandar = @CostoEstandar, @Precio1 = @Precio1,
                                      @Impuesto1 = @Impuesto1, @Activo = @Activo,
                                      @Usuario = @Responsable, @ProductoID = @ProductoID OUTPUT;
            SET @Accion  = 'ALTA';
            SET @Detalle = N'Alta individual desde la interfaz';
        END
        ELSE
        BEGIN
            -- Una unidad sin decimales no puede quedar con existencias fraccionarias
            IF EXISTS (SELECT 1 FROM dbo.UnidadesMedida WHERE UnidadMedida = @UnidadMedida AND PermiteDecimales = 0)
               AND EXISTS (SELECT 1 FROM dbo.Existencias
                           WHERE ProductoID = @ProductoID AND Cantidad <> ROUND(Cantidad, 0))
            BEGIN
                SET @msg = CONCAT(N'El producto tiene existencias con decimales; no puede pasar a ', @UnidadMedida, N'.');
                THROW 50066, @msg, 1;
            END;

            SELECT @Detalle = CONCAT_WS(N'; ',
                   CASE WHEN Nombre COLLATE Latin1_General_BIN <> @Nombre COLLATE Latin1_General_BIN THEN CONCAT(N'Nombre: ', Nombre, N' -> ', @Nombre) END,
                   CASE WHEN UnidadMedida  <> @UnidadMedida  THEN CONCAT(N'Unidad: ', UnidadMedida, N' -> ', @UnidadMedida) END,
                   CASE WHEN Impuesto1     <> @Impuesto1     THEN CONCAT(N'IVA: ', Impuesto1, N' -> ', @Impuesto1) END,
                   CASE WHEN Precio1       <> @Precio1       THEN CONCAT(N'Precio: ', Precio1, N' -> ', @Precio1) END,
                   CASE WHEN CostoEstandar <> @CostoEstandar THEN CONCAT(N'Costo: ', CostoEstandar, N' -> ', @CostoEstandar) END,
                   CASE WHEN Activo        <> @Activo        THEN CONCAT(N'Activo: ', Activo, N' -> ', @Activo) END)
            FROM dbo.Productos WHERE ProductoID = @ProductoID;

            IF NULLIF(@Detalle, N'') IS NULL
            BEGIN
                COMMIT TRANSACTION;
                SELECT @ProductoID AS ID, 'SIN CAMBIOS' AS Accion,
                       CONCAT(N'El producto ', @CodigoNorm, N' no tenía cambios.') AS Mensaje;
                RETURN;
            END;

            UPDATE dbo.Productos
            SET Nombre = @Nombre, UnidadMedida = @UnidadMedida, Impuesto1 = @Impuesto1, Precio1 = @Precio1,
                CostoEstandar = @CostoEstandar, Activo = @Activo, FechaUltimaModificacion = SYSDATETIME()
            WHERE ProductoID = @ProductoID;
            SET @Accion = 'MODIFICACION';
        END;

        INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
        VALUES ('PRODUCTO', @CodigoNorm, @Accion, @Detalle, @Responsable);

        COMMIT TRANSACTION;

        SELECT @ProductoID AS ID, @Accion AS Accion,
               CONCAT(N'Producto ', @CodigoNorm, CASE @Accion WHEN 'ALTA' THEN N' dado de alta.' ELSE N' actualizado: ' + @Detalle END) AS Mensaje;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- 4. Unidades de medida
CREATE OR ALTER PROCEDURE dbo.usp_GuardarUnidad
    @UnidadMedida     NVARCHAR(100),
    @PermiteDecimales BIT,
    @Responsable      NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @Actual BIT, @Accion VARCHAR(12), @Detalle NVARCHAR(1000), @msg NVARCHAR(400);
    SET @UnidadMedida = UPPER(dbo.fn_LimpiarTexto(@UnidadMedida));

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @UnidadMedida IS NULL OR LEN(@UnidadMedida) > 30
        THROW 50070, N'La unidad está vacía o excede 30 caracteres.', 1;
    IF @UnidadMedida = N'SIN UNIDAD' AND @PermiteDecimales = 0
        THROW 50071, N'SIN UNIDAD debe permitir decimales: es la unidad de los productos aún no clasificados.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @Actual = PermiteDecimales
        FROM dbo.UnidadesMedida WITH (UPDLOCK, HOLDLOCK)
        WHERE UnidadMedida = @UnidadMedida;

        IF @Actual IS NULL
        BEGIN
            INSERT INTO dbo.UnidadesMedida (UnidadMedida, PermiteDecimales) VALUES (@UnidadMedida, @PermiteDecimales);
            SELECT @Accion = 'ALTA', @Detalle = CONCAT(N'Permite decimales: ', @PermiteDecimales);
        END
        ELSE IF @Actual = @PermiteDecimales
        BEGIN
            COMMIT TRANSACTION;
            SELECT CAST(NULL AS INT) AS ID, 'SIN CAMBIOS' AS Accion, CONCAT(N'La unidad ', @UnidadMedida, N' no tenía cambios.') AS Mensaje;
            RETURN;
        END
        ELSE
        BEGIN
            IF @PermiteDecimales = 0 AND EXISTS (
                   SELECT 1 FROM dbo.Existencias e
                   JOIN dbo.Productos p ON p.ProductoID = e.ProductoID
                   WHERE p.UnidadMedida = @UnidadMedida AND e.Cantidad <> ROUND(e.Cantidad, 0))
            BEGIN
                SET @msg = CONCAT(N'Hay productos en ', @UnidadMedida, N' con existencias fraccionarias; no puede dejar de permitir decimales.');
                THROW 50072, @msg, 1;
            END;
            UPDATE dbo.UnidadesMedida SET PermiteDecimales = @PermiteDecimales WHERE UnidadMedida = @UnidadMedida;
            SELECT @Accion = 'MODIFICACION', @Detalle = CONCAT(N'Permite decimales: ', @Actual, N' -> ', @PermiteDecimales);
        END;

        INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
        VALUES ('UNIDAD', @UnidadMedida, @Accion, @Detalle, @Responsable);

        COMMIT TRANSACTION;
        SELECT CAST(NULL AS INT) AS ID, @Accion AS Accion, CONCAT(N'Unidad ', @UnidadMedida, N' guardada. ', @Detalle) AS Mensaje;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- 5. Usuarios (capturistas, supervisores y administradores)
CREATE OR ALTER PROCEDURE dbo.usp_GuardarUsuario
    @NombreUsuario  NVARCHAR(100),
    @NombreCompleto NVARCHAR(200),
    @Rol            VARCHAR(15),
    @Activo         BIT = 1,
    @Responsable    NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @UsuarioID INT, @RolActual VARCHAR(15), @ActivoActual BIT, @NombreActual NVARCHAR(100),
            @Accion VARCHAR(12), @Detalle NVARCHAR(1000);

    SET @NombreUsuario  = LOWER(dbo.fn_LimpiarTexto(@NombreUsuario));
    SET @NombreCompleto = dbo.fn_LimpiarTexto(@NombreCompleto);
    SET @Rol            = UPPER(LTRIM(RTRIM(@Rol)));
    SET @Activo         = ISNULL(@Activo, 1);

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @NombreUsuario IS NULL OR LEN(@NombreUsuario) NOT BETWEEN 3 AND 30
       OR @NombreUsuario COLLATE Latin1_General_BIN LIKE N'%[^a-z0-9._]%'
        THROW 50080, N'El usuario debe tener de 3 a 30 caracteres: letras sin acento, números, punto o guion bajo (ej. frazo).', 1;
    IF @NombreCompleto IS NULL OR LEN(@NombreCompleto) > 100
        THROW 50081, N'El nombre completo está vacío o excede 100 caracteres.', 1;
    IF @Rol NOT IN ('ADMINISTRADOR', 'SUPERVISOR', 'CAPTURISTA')
        THROW 50082, N'El rol debe ser ADMINISTRADOR, SUPERVISOR o CAPTURISTA.', 1;

    -- Solo un ADMINISTRADOR puede dar o quitar el rol ADMINISTRADOR (un supervisor no puede ascenderse)
    IF (@Rol = 'ADMINISTRADOR'
        OR EXISTS (SELECT 1 FROM dbo.Usuarios WHERE NombreUsuario = @NombreUsuario AND Rol = 'ADMINISTRADOR'))
       AND NOT EXISTS (SELECT 1 FROM dbo.Usuarios
                       WHERE NombreUsuario = LTRIM(RTRIM(@Responsable)) AND Rol = 'ADMINISTRADOR')
        THROW 50085, N'Solo un ADMINISTRADOR puede asignar, cambiar o quitar el rol ADMINISTRADOR.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @UsuarioID = UsuarioID, @RolActual = Rol, @ActivoActual = Activo, @NombreActual = NombreCompleto
        FROM dbo.Usuarios WITH (UPDLOCK, HOLDLOCK)
        WHERE NombreUsuario = @NombreUsuario;

        IF @UsuarioID IS NULL
        BEGIN
            INSERT INTO dbo.Usuarios (NombreUsuario, NombreCompleto, Rol, Activo)
            VALUES (@NombreUsuario, @NombreCompleto, @Rol, @Activo);
            SELECT @UsuarioID = SCOPE_IDENTITY(), @Accion = 'ALTA',
                   @Detalle = CONCAT(@NombreCompleto, N', ', @Rol);
        END
        ELSE
        BEGIN
            IF @RolActual = 'SISTEMA'
                THROW 50083, N'El usuario del sistema no se modifica desde la interfaz.', 1;

            -- Debe quedar al menos un administrador activo
            IF @RolActual = 'ADMINISTRADOR' AND @ActivoActual = 1 AND (@Rol <> 'ADMINISTRADOR' OR @Activo = 0)
               AND NOT EXISTS (SELECT 1 FROM dbo.Usuarios WITH (UPDLOCK, HOLDLOCK)
                               WHERE Rol = 'ADMINISTRADOR' AND Activo = 1 AND UsuarioID <> @UsuarioID)
                THROW 50084, N'Es el único ADMINISTRADOR activo: dé de alta otro antes de cambiarlo o desactivarlo.', 1;

            SET @Detalle = CONCAT_WS(N'; ',
                CASE WHEN @NombreActual COLLATE Latin1_General_BIN <> @NombreCompleto COLLATE Latin1_General_BIN THEN CONCAT(N'Nombre: ', @NombreActual, N' -> ', @NombreCompleto) END,
                CASE WHEN @RolActual    <> @Rol            THEN CONCAT(N'Rol: ', @RolActual, N' -> ', @Rol) END,
                CASE WHEN @ActivoActual <> @Activo         THEN CONCAT(N'Activo: ', @ActivoActual, N' -> ', @Activo) END);

            IF NULLIF(@Detalle, N'') IS NULL
            BEGIN
                COMMIT TRANSACTION;
                SELECT @UsuarioID AS ID, 'SIN CAMBIOS' AS Accion, CONCAT(N'El usuario ', @NombreUsuario, N' no tenía cambios.') AS Mensaje;
                RETURN;
            END;

            UPDATE dbo.Usuarios SET NombreCompleto = @NombreCompleto, Rol = @Rol, Activo = @Activo
            WHERE UsuarioID = @UsuarioID;
            SET @Accion = 'MODIFICACION';
        END;

        INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
        VALUES ('USUARIO', @NombreUsuario, @Accion, @Detalle, @Responsable);

        COMMIT TRANSACTION;
        SELECT @UsuarioID AS ID, @Accion AS Accion, CONCAT(N'Usuario ', @NombreUsuario, N' guardado. ', @Detalle) AS Mensaje;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- 6. Áreas
CREATE OR ALTER PROCEDURE dbo.usp_GuardarArea
    @AreaID      INT = NULL,
    @Nombre      NVARCHAR(100),
    @Activo      BIT = 1,
    @Responsable NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @NombreActual NVARCHAR(50), @ActivoActual BIT, @Existencia DECIMAL(18,4),
            @Accion VARCHAR(12), @Detalle NVARCHAR(1000), @msg NVARCHAR(400);

    SET @Nombre = dbo.fn_LimpiarTexto(@Nombre);
    SET @Activo = ISNULL(@Activo, 1);

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @Nombre IS NULL OR LEN(@Nombre) > 50
        THROW 50090, N'El nombre del área está vacío o excede 50 caracteres.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Sin acentos ni mayúsculas: "Almacen" y "ALMACÉN" se consideran la misma área
        IF EXISTS (SELECT 1 FROM dbo.Areas WITH (UPDLOCK, HOLDLOCK)
                   WHERE Nombre COLLATE Modern_Spanish_CI_AI = @Nombre COLLATE Modern_Spanish_CI_AI
                     AND AreaID <> ISNULL(@AreaID, -1))
        BEGIN
            SET @msg = CONCAT(N'Ya existe un área llamada "', @Nombre, N'" (se comparan sin acentos).');
            THROW 50091, @msg, 1;
        END;

        IF @AreaID IS NULL
        BEGIN
            INSERT INTO dbo.Areas (Nombre, Activo) VALUES (@Nombre, @Activo);
            SELECT @AreaID = SCOPE_IDENTITY(), @Accion = 'ALTA', @Detalle = N'Nueva área';
        END
        ELSE
        BEGIN
            SELECT @NombreActual = Nombre, @ActivoActual = Activo
            FROM dbo.Areas WITH (UPDLOCK, HOLDLOCK) WHERE AreaID = @AreaID;
            IF @NombreActual IS NULL
                THROW 50092, N'El área no existe.', 1;

            IF @ActivoActual = 1 AND @Activo = 0
            BEGIN
                SELECT @Existencia = ISNULL(SUM(e.Cantidad), 0)
                FROM dbo.Existencias e JOIN dbo.Secciones s ON s.SeccionID = e.SeccionID
                WHERE s.AreaID = @AreaID;
                IF @Existencia > 0
                BEGIN
                    SET @msg = CONCAT(N'El área tiene ', FORMAT(@Existencia, N'0.####'),
                                      N' unidades en existencia. Ajuste sus secciones a 0 antes de desactivarla.');
                    THROW 50093, @msg, 1;
                END;
            END;

            SET @Detalle = CONCAT_WS(N'; ',
                CASE WHEN @NombreActual COLLATE Latin1_General_BIN <> @Nombre COLLATE Latin1_General_BIN
                     THEN CONCAT(N'Nombre: ', @NombreActual, N' -> ', @Nombre) END,
                CASE WHEN @ActivoActual <> @Activo THEN CONCAT(N'Activo: ', @ActivoActual, N' -> ', @Activo) END);

            IF NULLIF(@Detalle, N'') IS NULL
            BEGIN
                COMMIT TRANSACTION;
                SELECT @AreaID AS ID, 'SIN CAMBIOS' AS Accion, CONCAT(N'El área ', @Nombre, N' no tenía cambios.') AS Mensaje;
                RETURN;
            END;

            UPDATE dbo.Areas SET Nombre = @Nombre, Activo = @Activo WHERE AreaID = @AreaID;
            SET @Accion = 'MODIFICACION';
        END;

        INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
        VALUES ('AREA', @Nombre, @Accion, @Detalle, @Responsable);

        COMMIT TRANSACTION;
        SELECT @AreaID AS ID, @Accion AS Accion, CONCAT(N'Área ', @Nombre, N' guardada. ', @Detalle) AS Mensaje;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- 7. Secciones
CREATE OR ALTER PROCEDURE dbo.usp_GuardarSeccion
    @SeccionID   INT = NULL,
    @AreaID      INT,
    @Nombre      NVARCHAR(100),
    @Activo      BIT = 1,
    @Responsable NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @Area NVARCHAR(50), @AreaActiva BIT, @AreaActual INT, @NombreActual NVARCHAR(50),
            @ActivoActual BIT, @Existencia DECIMAL(18,4), @Accion VARCHAR(12),
            @Detalle NVARCHAR(1000), @msg NVARCHAR(400);

    SET @Nombre = dbo.fn_LimpiarTexto(@Nombre);
    SET @Activo = ISNULL(@Activo, 1);

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @Nombre IS NULL OR LEN(@Nombre) > 50
        THROW 50100, N'El nombre de la sección está vacío o excede 50 caracteres.', 1;

    SELECT @Area = Nombre, @AreaActiva = Activo FROM dbo.Areas WHERE AreaID = @AreaID;
    IF @Area IS NULL
        THROW 50101, N'Seleccione un área existente.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF EXISTS (SELECT 1 FROM dbo.Secciones WITH (UPDLOCK, HOLDLOCK)
                   WHERE AreaID = @AreaID
                     AND Nombre COLLATE Modern_Spanish_CI_AI = @Nombre COLLATE Modern_Spanish_CI_AI
                     AND SeccionID <> ISNULL(@SeccionID, -1))
        BEGIN
            SET @msg = CONCAT(N'Ya existe la sección "', @Nombre, N'" en ', @Area, N' (se comparan sin acentos).');
            THROW 50102, @msg, 1;
        END;

        IF @SeccionID IS NULL
        BEGIN
            IF @AreaActiva = 0
                THROW 50103, N'El área está inactiva: actívela antes de agregarle secciones.', 1;
            INSERT INTO dbo.Secciones (AreaID, Nombre, Activo) VALUES (@AreaID, @Nombre, @Activo);
            SELECT @SeccionID = SCOPE_IDENTITY(), @Accion = 'ALTA', @Detalle = N'Nueva sección';
        END
        ELSE
        BEGIN
            SELECT @AreaActual = AreaID, @NombreActual = Nombre, @ActivoActual = Activo
            FROM dbo.Secciones WITH (UPDLOCK, HOLDLOCK) WHERE SeccionID = @SeccionID;
            IF @AreaActual IS NULL
                THROW 50104, N'La sección no existe.', 1;
            IF @AreaActual <> @AreaID
                THROW 50105, N'Una sección no puede cambiar de área: cree una nueva en el área correcta.', 1;

            IF @ActivoActual = 1 AND @Activo = 0
            BEGIN
                SELECT @Existencia = ISNULL(SUM(Cantidad), 0) FROM dbo.Existencias WHERE SeccionID = @SeccionID;
                IF @Existencia > 0
                BEGIN
                    SET @msg = CONCAT(N'La sección tiene ', FORMAT(@Existencia, N'0.####'),
                                      N' unidades en existencia. Ajústela a 0 antes de desactivarla.');
                    THROW 50106, @msg, 1;
                END;
            END;

            SET @Detalle = CONCAT_WS(N'; ',
                CASE WHEN @NombreActual COLLATE Latin1_General_BIN <> @Nombre COLLATE Latin1_General_BIN
                     THEN CONCAT(N'Nombre: ', @NombreActual, N' -> ', @Nombre) END,
                CASE WHEN @ActivoActual <> @Activo THEN CONCAT(N'Activo: ', @ActivoActual, N' -> ', @Activo) END);

            IF NULLIF(@Detalle, N'') IS NULL
            BEGIN
                COMMIT TRANSACTION;
                SELECT @SeccionID AS ID, 'SIN CAMBIOS' AS Accion, CONCAT(N'La sección ', @Nombre, N' no tenía cambios.') AS Mensaje;
                RETURN;
            END;

            UPDATE dbo.Secciones SET Nombre = @Nombre, Activo = @Activo WHERE SeccionID = @SeccionID;
            SET @Accion = 'MODIFICACION';
        END;

        INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
        VALUES ('SECCION', CONCAT(@Area, N' / ', @Nombre), @Accion, @Detalle, @Responsable);

        COMMIT TRANSACTION;
        SELECT @SeccionID AS ID, @Accion AS Accion, CONCAT(N'Sección ', @Area, N' / ', @Nombre, N' guardada. ', @Detalle) AS Mensaje;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- 8. Seguridad: rol para quien administra catálogos
IF DATABASE_PRINCIPAL_ID(N'rol_administracion') IS NULL
    CREATE ROLE rol_administracion AUTHORIZATION dbo;
GO
GRANT SELECT  ON SCHEMA::dbo                TO rol_administracion;
GRANT EXECUTE ON dbo.usp_GuardarProducto    TO rol_administracion;
GRANT EXECUTE ON dbo.usp_GuardarUnidad      TO rol_administracion;
GRANT EXECUTE ON dbo.usp_GuardarUsuario     TO rol_administracion;
GRANT EXECUTE ON dbo.usp_GuardarArea        TO rol_administracion;
GRANT EXECUTE ON dbo.usp_GuardarSeccion     TO rol_administracion;
GRANT EXECUTE ON dbo.fn_ClaveBusqueda       TO rol_administracion;
GRANT EXECUTE ON dbo.fn_NormalizarCodigo    TO rol_administracion;
GRANT EXECUTE ON dbo.usp_BuscarProductos    TO rol_administracion;
GRANT EXECUTE ON dbo.fn_UsuarioSesion       TO rol_administracion;
GRANT EXECUTE ON dbo.fn_UsuarioSesion       TO rol_captura;
GO

-- 9. Verificación
SET XACT_ABORT OFF;
DECLARE @Pruebas TABLE (Num INT, Prueba NVARCHAR(80), Resultado NVARCHAR(400));
DECLARE @r TABLE (ID INT, Accion VARCHAR(12), Mensaje NVARCHAR(1000));

BEGIN TRY
    EXEC dbo.usp_GuardarArea @Nombre = N'ALMACEN', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas VALUES (1, N'Área duplicada sin acento', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (1, N'Área duplicada sin acento', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_GuardarUsuario @NombreUsuario = N'José Pérez', @NombreCompleto = N'José', @Rol = 'CAPTURISTA', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas VALUES (2, N'Usuario con espacio y acento', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (2, N'Usuario con espacio y acento', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_GuardarProducto @Codigo = N'X1', @Nombre = N'X', @Responsable = N'frazo';
    INSERT INTO @Pruebas VALUES (3, N'Responsable con rol capturista', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (3, N'Responsable con rol capturista', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_GuardarUsuario @NombreUsuario = N'rtrujeque', @NombreCompleto = N'Raziel Trujeque',
                                @Rol = 'ADMINISTRADOR', @Activo = 0, @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas VALUES (4, N'Desactivar al único administrador', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (4, N'Desactivar al único administrador', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO @r EXEC dbo.usp_GuardarArea @Nombre = N'Bodega Norte', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas SELECT 5, N'Alta de área', Mensaje FROM @r;  DELETE FROM @r;

    DECLARE @NuevaArea INT = (SELECT AreaID FROM dbo.Areas WHERE Nombre = N'Bodega Norte');
    INSERT INTO @r EXEC dbo.usp_GuardarSeccion @AreaID = @NuevaArea, @Nombre = N'Pasillo 1', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas SELECT 6, N'Alta de sección', Mensaje FROM @r;  DELETE FROM @r;

    INSERT INTO @r EXEC dbo.usp_GuardarUsuario @NombreUsuario = N'prueba.cap', @NombreCompleto = N'Capturista de Prueba',
                                               @Rol = 'CAPTURISTA', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas SELECT 7, N'Alta de capturista', Mensaje FROM @r;  DELETE FROM @r;

    INSERT INTO @r EXEC dbo.usp_GuardarProducto @Codigo = N'PRUEBA-ADM', @Nombre = N'Producto de prueba administración',
                                                @UnidadMedida = N'PIEZA', @Precio1 = 10, @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas SELECT 8, N'Alta de producto', Mensaje FROM @r;  DELETE FROM @r;

    INSERT INTO @r EXEC dbo.usp_GuardarProducto @Codigo = N'PRUEBA-ADM', @Nombre = N'Producto de prueba administración',
                                                @UnidadMedida = N'PIEZA', @Precio1 = 12.5, @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas SELECT 9, N'Cambio de precio', Mensaje FROM @r;  DELETE FROM @r;

    INSERT INTO @Pruebas SELECT 10, N'Renglones de auditoría (deben ser 5)', CAST(COUNT(*) AS NVARCHAR(10))
    FROM dbo.AuditoriaCatalogos WHERE Fecha >= DATEADD(MINUTE, -1, SYSDATETIME()) AND Responsable = N'rtrujeque';

    ROLLBACK TRANSACTION;          -- nada de la prueba queda guardado
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (99, N'ERROR INESPERADO', ERROR_MESSAGE());
END CATCH;

SELECT Num, Prueba, Resultado FROM @Pruebas ORDER BY Num;
SELECT (SELECT COUNT(*) FROM dbo.Areas WHERE Nombre = N'Bodega Norte')     AS AreaPruebaQuedo,
       (SELECT COUNT(*) FROM dbo.Productos WHERE Codigo = N'PRUEBA-ADM')   AS ProductoPruebaQuedo;   -- ambos 0
GO
