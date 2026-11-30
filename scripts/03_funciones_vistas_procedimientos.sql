-- Paso 3: Funciones de limpieza, vistas de consulta y
USE InventarioDB;
GO

-- 3.1 Funciones de limpieza (las usan los procedimientos y el ETL)

-- Quita tabuladores y saltos de línea, recorta y deja un solo espacio entre palabras.
CREATE OR ALTER FUNCTION dbo.fn_LimpiarTexto (@Texto NVARCHAR(4000))
RETURNS NVARCHAR(4000)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @t NVARCHAR(4000) =
        LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(@Texto,
              NCHAR(9), N' '), NCHAR(160), N' '), NCHAR(13), N''), NCHAR(10), N'')));
    WHILE CHARINDEX(N'  ', @t) > 0
        SET @t = REPLACE(@t, N'  ', N' ');
    RETURN NULLIF(@t, N'');
END;
GO

-- Regla de la sección 6: mayúsculas, sin espacios sobrantes y sin guiones/asteriscos al final.
CREATE OR ALTER FUNCTION dbo.fn_NormalizarCodigo (@Codigo NVARCHAR(4000))
RETURNS NVARCHAR(4000)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @c NVARCHAR(4000) =
        UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(@Codigo,
              NCHAR(9), N''), NCHAR(160), N''), NCHAR(13), N''), NCHAR(10), N''))));
    WHILE RIGHT(@c, 1) IN (N'-', N'*')
        SET @c = RTRIM(LEFT(@c, LEN(@c) - 1));
    RETURN NULLIF(@c, N'');
END;
GO

-- Convierte texto a número: '  16.00 ' -> 16.00 ; '1,250.98' -> 1250.98 ; texto inválido -> NULL
CREATE OR ALTER FUNCTION dbo.fn_TextoADecimal (@Texto NVARCHAR(4000))
RETURNS DECIMAL(18,4)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @t NVARCHAR(4000) =
        REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(@Texto,
                N',', N''), N'$', N''), N' ', N''), NCHAR(9), N''), NCHAR(160), N'');
    RETURN TRY_CONVERT(DECIMAL(18,4), NULLIF(@t, N''));
END;
GO

-- Convierte texto a fecha. Acepta dd/mm/aaaa (catálogo) y aaaa-mm-dd (conteos);
CREATE OR ALTER FUNCTION dbo.fn_TextoAFecha (@Texto NVARCHAR(4000))
RETURNS DATE
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @t NVARCHAR(4000) = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(@Texto, NCHAR(9), N' '), NCHAR(160), N' '))), N'');
    IF @t IS NULL
        RETURN NULL;                          -- vacío = sin fecha (CONVERT de '' daría 1900-01-01)
    IF CHARINDEX(N' ', @t) > 0
        SET @t = LEFT(@t, CHARINDEX(N' ', @t) - 1);
    IF @t LIKE N'[0-9][0-9][0-9][0-9]-[0-9]%'
        RETURN TRY_CONVERT(DATE, @t, 23);     -- aaaa-mm-dd
    RETURN TRY_CONVERT(DATE, @t, 103);        -- dd/mm/aaaa
END;
GO

-- 3.2 Vistas de consulta (requerimiento 5 y reportes de la rutina 3)

-- Existencia actual por producto, área y sección
CREATE OR ALTER VIEW dbo.vw_ExistenciaPorSeccion
AS
SELECT p.Codigo,
       p.Nombre        AS Producto,
       p.UnidadMedida,
       a.Nombre        AS Area,
       s.Nombre        AS Seccion,
       e.Cantidad,
       e.FechaUltimaActualizacion
FROM dbo.Existencias e
JOIN dbo.Productos  p ON p.ProductoID = e.ProductoID
JOIN dbo.Secciones  s ON s.SeccionID  = e.SeccionID
JOIN dbo.Areas      a ON a.AreaID     = s.AreaID;
GO

-- Existencia total por producto (suma de sus secciones). Los productos sin conteo aparecen con 0.
CREATE OR ALTER VIEW dbo.vw_ExistenciaTotal
AS
SELECT p.ProductoID,
       p.Codigo,
       p.Nombre                                  AS Producto,
       p.UnidadMedida,
       p.CostoEstandar,
       ISNULL(SUM(e.Cantidad), 0)                AS ExistenciaTotal,
       ISNULL(SUM(e.Cantidad), 0) * p.CostoEstandar AS ValorInventario,
       COUNT(e.SeccionID)                        AS SeccionesRegistradas,
       MAX(e.FechaUltimaActualizacion)           AS UltimaActualizacion
FROM dbo.Productos p
LEFT JOIN dbo.Existencias e ON e.ProductoID = p.ProductoID
WHERE p.Activo = 1
GROUP BY p.ProductoID, p.Codigo, p.Nombre, p.UnidadMedida, p.CostoEstandar;
GO

-- Historial completo. LEFT JOIN a Secciones/Areas para incluir el movimiento de ALTA (sin sección).
CREATE OR ALTER VIEW dbo.vw_HistorialMovimientos
AS
SELECT m.MovimientoID,
       p.Codigo,
       p.Nombre            AS Producto,
       a.Nombre            AS Area,
       s.Nombre            AS Seccion,
       m.TipoMovimiento,
       m.CantidadAnterior,
       m.Diferencia,
       m.CantidadNueva,
       SUM(m.Diferencia) OVER (PARTITION BY m.ProductoID
                               ORDER BY m.MovimientoID
                               ROWS UNBOUNDED PRECEDING) AS ExistenciaTotalProducto,
       m.Motivo,
       u.NombreUsuario     AS Usuario,
       m.FechaConteo,
       m.FechaHoraMovimiento,
       m.LoteCargaID
FROM dbo.Movimientos m
JOIN dbo.Productos      p ON p.ProductoID = m.ProductoID
JOIN dbo.Usuarios       u ON u.UsuarioID  = m.UsuarioID
LEFT JOIN dbo.Secciones s ON s.SeccionID  = m.SeccionID
LEFT JOIN dbo.Areas     a ON a.AreaID     = s.AreaID;
GO

-- Productos activos que nunca se han contado (reporte de la rutina 3)
CREATE OR ALTER VIEW dbo.vw_ProductosSinConteo
AS
SELECT p.Codigo, p.Nombre AS Producto, p.UnidadMedida, p.FechaAlta
FROM dbo.Productos p
WHERE p.Activo = 1
  AND NOT EXISTS (SELECT 1 FROM dbo.Movimientos m
                  WHERE m.ProductoID = p.ProductoID AND m.TipoMovimiento = 'CONTEO');
GO

-- Rechazos con el archivo y la rutina que los generó
CREATE OR ALTER VIEW dbo.vw_Rechazos
AS
SELECT r.RechazoID, r.LoteCargaID, b.Rutina, b.NombreArchivo,
       r.Origen, r.FilaOrigen, r.DatosFila, r.CausaRechazo, r.FechaRegistro
FROM dbo.Rechazos r
JOIN dbo.BitacoraETL b ON b.LoteCargaID = r.LoteCargaID;
GO

-- 3.3 usp_AltaProducto: da de alta un producto con existencia 0 y su movimiento ALTA
CREATE OR ALTER PROCEDURE dbo.usp_AltaProducto
    @Codigo        NVARCHAR(100),
    @Nombre        NVARCHAR(400),
    @UnidadMedida  NVARCHAR(100) = NULL,      -- el catálogo exportado no la trae: queda SIN UNIDAD
    @CostoEstandar DECIMAL(18,4) = 0,
    @Precio1       DECIMAL(18,4) = 0,
    @Impuesto1     DECIMAL(5,2)  = 0,         -- % de IVA (8 o 16)
    @Activo        BIT           = 1,         -- Estatus del sistema administrativo (1 = activo)
    @FechaAltaOrigen DATE        = NULL,      -- Fecha de alta en el sistema administrativo
    @Usuario       NVARCHAR(30)  = N'sistema_etl',
    @LoteCargaID   INT           = NULL,
    @ProductoID    INT           = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CodigoNorm     NVARCHAR(4000) = dbo.fn_NormalizarCodigo(@Codigo),
            @CodigoOriginal NVARCHAR(4000) = dbo.fn_LimpiarTexto(@Codigo),
            @UsuarioID      INT,
            @TranLocal      BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END,
            @msg            NVARCHAR(400);

    SET @Nombre       = dbo.fn_LimpiarTexto(@Nombre);
    SET @UnidadMedida = ISNULL(UPPER(dbo.fn_LimpiarTexto(@UnidadMedida)), N'SIN UNIDAD');
    SET @CostoEstandar = ISNULL(@CostoEstandar, 0);
    SET @Precio1       = ISNULL(@Precio1, 0);
    SET @Impuesto1     = ISNULL(@Impuesto1, 0);
    SET @Activo        = ISNULL(@Activo, 1);

    -- Validaciones
    IF @CodigoNorm IS NULL
        THROW 50020, N'El código está vacío.', 1;
    IF LEN(@CodigoOriginal) > 30
        THROW 50021, N'El código excede 30 caracteres.', 1;
    IF @Nombre IS NULL OR LEN(@Nombre) > 150
        THROW 50022, N'El nombre está vacío o excede 150 caracteres.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Productos WHERE Codigo = @CodigoNorm)
    BEGIN
        SET @msg = CONCAT(N'El producto ', @CodigoNorm, N' ya existe.');
        THROW 50023, @msg, 1;
    END;
    IF NOT EXISTS (SELECT 1 FROM dbo.UnidadesMedida WHERE UnidadMedida = @UnidadMedida)
    BEGIN
        SET @msg = CONCAT(N'Unidad de medida no registrada: ', @UnidadMedida);
        THROW 50024, @msg, 1;
    END;
    IF @CostoEstandar < 0 OR @Precio1 < 0
        THROW 50025, N'El costo y el precio no pueden ser negativos.', 1;
    IF @Impuesto1 < 0 OR @Impuesto1 > 100
        THROW 50026, N'El impuesto debe estar entre 0 y 100.', 1;
    IF @FechaAltaOrigen > CONVERT(DATE, SYSDATETIME())
        THROW 50027, N'La fecha de alta no puede ser futura.', 1;

    SELECT @UsuarioID = UsuarioID FROM dbo.Usuarios
    WHERE NombreUsuario = dbo.fn_LimpiarTexto(@Usuario) AND Activo = 1;
    IF @UsuarioID IS NULL
        THROW 50013, N'El usuario no existe o está inactivo.', 1;

    BEGIN TRY
        IF @TranLocal = 1 BEGIN BEGIN TRANSACTION; END
        ELSE BEGIN SAVE TRANSACTION sp_AltaProducto; END;

        INSERT INTO dbo.Productos (Codigo, CodigoOriginal, Nombre, UnidadMedida, Impuesto1,
                                   CostoEstandar, Precio1, Activo, FechaAltaOrigen, UsuarioAltaID)
        VALUES (@CodigoNorm, @CodigoOriginal, @Nombre, @UnidadMedida, @Impuesto1,
                @CostoEstandar, @Precio1, @Activo, @FechaAltaOrigen, @UsuarioID);

        SET @ProductoID = SCOPE_IDENTITY();

        INSERT INTO dbo.Movimientos (ProductoID, SeccionID, TipoMovimiento, CantidadAnterior,
                                     CantidadNueva, Diferencia, Motivo, UsuarioID, LoteCargaID)
        VALUES (@ProductoID, NULL, 'ALTA', 0, 0, 0, N'Alta de producto', @UsuarioID, @LoteCargaID);

        IF @TranLocal = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
        BEGIN
            IF @TranLocal = 1 ROLLBACK TRANSACTION;
            ELSE ROLLBACK TRANSACTION sp_AltaProducto;
        END;
        THROW;
    END CATCH;
END;
GO

-- 3.4 usp_RegistrarMovimiento: registra un CONTEO o un AJUSTE en una sección
CREATE OR ALTER PROCEDURE dbo.usp_RegistrarMovimiento
    @Codigo       NVARCHAR(100),
    @Area         NVARCHAR(50),
    @Seccion      NVARCHAR(50),
    @Tipo         NVARCHAR(10),
    @Cantidad     DECIMAL(18,4),
    @Usuario      NVARCHAR(30),
    @FechaConteo  DATE          = NULL,
    @Motivo       NVARCHAR(200) = NULL,
    @LoteCargaID  INT           = NULL,
    @MovimientoID BIGINT        = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CodigoNorm       NVARCHAR(4000) = dbo.fn_NormalizarCodigo(@Codigo),
            @ProductoID       INT,
            @SeccionID        INT,
            @UsuarioID        INT,
            @PermiteDecimales BIT,
            @Anterior         DECIMAL(18,4),
            @Nueva            DECIMAL(18,4),
            @Hoy              DATE = CONVERT(DATE, SYSDATETIME()),
            @TranLocal        BIT  = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END,
            @msg              NVARCHAR(400);

    SET @Tipo        = UPPER(dbo.fn_LimpiarTexto(@Tipo));
    SET @Motivo      = dbo.fn_LimpiarTexto(@Motivo);
    SET @FechaConteo = ISNULL(@FechaConteo, @Hoy);

    -- Validaciones de negocio (sección 6 del caso de estudio)
    IF @Tipo IS NULL OR @Tipo NOT IN (N'CONTEO', N'AJUSTE')
        THROW 50010, N'Tipo inválido: use CONTEO o AJUSTE.', 1;

    SELECT @ProductoID = p.ProductoID, @PermiteDecimales = um.PermiteDecimales
    FROM dbo.Productos p
    JOIN dbo.UnidadesMedida um ON um.UnidadMedida = p.UnidadMedida
    WHERE p.Codigo = @CodigoNorm AND p.Activo = 1;
    IF @ProductoID IS NULL
    BEGIN
        SET @msg = CONCAT(N'El producto ', ISNULL(@CodigoNorm, N'(vacío)'), N' no existe o está inactivo.');
        THROW 50011, @msg, 1;
    END;

    SELECT @SeccionID = s.SeccionID
    FROM dbo.Secciones s
    JOIN dbo.Areas a ON a.AreaID = s.AreaID
    -- Sin distinguir acentos ni mayúsculas: 'Almacen', 'ALMACÉN' y 'Almacén' son la misma área
    WHERE a.Nombre = dbo.fn_LimpiarTexto(@Area)    COLLATE Modern_Spanish_CI_AI
      AND s.Nombre = dbo.fn_LimpiarTexto(@Seccion) COLLATE Modern_Spanish_CI_AI
      AND a.Activo = 1 AND s.Activo = 1;
    IF @SeccionID IS NULL
    BEGIN
        SET @msg = CONCAT(N'La sección "', @Seccion, N'" no existe o no pertenece al área "', @Area, N'".');
        THROW 50012, @msg, 1;
    END;

    SELECT @UsuarioID = UsuarioID FROM dbo.Usuarios
    WHERE NombreUsuario = dbo.fn_LimpiarTexto(@Usuario) AND Activo = 1;
    IF @UsuarioID IS NULL
        THROW 50013, N'El usuario no existe o está inactivo.', 1;

    IF @Cantidad IS NULL
        THROW 50014, N'La cantidad está vacía.', 1;
    IF @Tipo = N'CONTEO' AND @Cantidad < 0
        THROW 50014, N'La cantidad de un CONTEO debe ser mayor o igual a 0.', 1;
    IF @Tipo = N'AJUSTE' AND @Cantidad = 0
        THROW 50015, N'Un AJUSTE debe tener una diferencia distinta de 0.', 1;
    IF @Tipo = N'AJUSTE' AND @Motivo IS NULL
        THROW 50015, N'Todo AJUSTE debe incluir un motivo.', 1;
    IF @PermiteDecimales = 0 AND @Cantidad <> ROUND(@Cantidad, 0)
        THROW 50016, N'Los productos con unidad PIEZA solo admiten cantidades enteras.', 1;
    IF @FechaConteo > @Hoy
        THROW 50017, N'La fecha del conteo no puede ser futura.', 1;

    BEGIN TRY
        IF @TranLocal = 1 BEGIN BEGIN TRANSACTION; END
        ELSE BEGIN SAVE TRANSACTION sp_RegMov; END;

        -- Existencia actual de la sección, bloqueada hasta terminar (evita que dos cargas se pisen)
        SELECT @Anterior = Cantidad
        FROM dbo.Existencias WITH (UPDLOCK, HOLDLOCK)
        WHERE ProductoID = @ProductoID AND SeccionID = @SeccionID;

        SET @Anterior = ISNULL(@Anterior, 0);
        SET @Nueva    = @Anterior + @Cantidad;

        IF @Nueva < 0
        BEGIN
            SET @msg = CONCAT(N'El ajuste dejaría la sección en ', @Nueva, N'. La existencia no puede ser negativa.');
            THROW 50018, @msg, 1;
        END;

        -- 1) Historial
        INSERT INTO dbo.Movimientos (ProductoID, SeccionID, TipoMovimiento, CantidadAnterior,
                                     CantidadNueva, Diferencia, Motivo, UsuarioID,
                                     FechaConteo, LoteCargaID)
        VALUES (@ProductoID, @SeccionID, @Tipo, @Anterior,
                @Nueva, @Cantidad, @Motivo, @UsuarioID,
                @FechaConteo, @LoteCargaID);

        SET @MovimientoID = SCOPE_IDENTITY();

        -- 2) Estado actual
        MERGE dbo.Existencias AS destino
        USING (SELECT @ProductoID AS ProductoID, @SeccionID AS SeccionID) AS origen
           ON destino.ProductoID = origen.ProductoID
          AND destino.SeccionID  = origen.SeccionID
        WHEN MATCHED THEN
            UPDATE SET Cantidad = @Nueva,
                       FechaUltimaActualizacion = SYSDATETIME()
        WHEN NOT MATCHED THEN
            INSERT (ProductoID, SeccionID, Cantidad, FechaUltimaActualizacion)
            VALUES (origen.ProductoID, origen.SeccionID, @Nueva, SYSDATETIME());

        IF @TranLocal = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
        BEGIN
            IF @TranLocal = 1 ROLLBACK TRANSACTION;
            ELSE ROLLBACK TRANSACTION sp_RegMov;
        END;
        THROW;
    END CATCH;
END;
GO

-- Verificación: objetos programables creados
SELECT name AS Objeto, type_desc AS Tipo, create_date AS Creado
FROM sys.objects
WHERE type IN ('FN', 'V', 'P', 'TR')
ORDER BY type_desc, name;
GO
