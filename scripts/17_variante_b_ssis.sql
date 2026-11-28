-- Actividad 7, Variante B del ETL (SSIS): objetos de apoyo
USE InventarioDB;
GO

-- 1. Clave de nombres para los Lookups de SSIS
CREATE OR ALTER FUNCTION dbo.fn_ClaveNombreB (@Texto NVARCHAR(4000))
RETURNS NVARCHAR(4000)
WITH SCHEMABINDING
AS
BEGIN
    RETURN UPPER(TRANSLATE(dbo.fn_LimpiarTexto(@Texto),
                           N'áéíóúüàèìòùÁÉÍÓÚÜÀÈÌÒÙ',
                           N'aeiouuaeiouAEIOUUAEIOU'));
END;
GO

-- 2. Vistas de referencia de los tres Lookups (modo de caché completa)
CREATE OR ALTER VIEW dbo.vw_LookupProductosB
AS
SELECT CAST(p.Codigo AS NVARCHAR(100)) AS CodigoClave,
       p.ProductoID,
       um.PermiteDecimales
FROM dbo.Productos p
JOIN dbo.UnidadesMedida um ON um.UnidadMedida = p.UnidadMedida
WHERE p.Activo = 1;
GO

CREATE OR ALTER VIEW dbo.vw_LookupSeccionesB
AS
SELECT CAST(dbo.fn_ClaveNombreB(a.Nombre) AS NVARCHAR(100)) AS AreaClave,
       CAST(dbo.fn_ClaveNombreB(s.Nombre) AS NVARCHAR(100)) AS SeccionClave,
       s.SeccionID
FROM dbo.Secciones s
JOIN dbo.Areas a ON a.AreaID = s.AreaID
WHERE a.Activo = 1 AND s.Activo = 1;
GO

CREATE OR ALTER VIEW dbo.vw_LookupUsuariosB
AS
SELECT CAST(LOWER(u.NombreUsuario) AS NVARCHAR(100)) AS UsuarioClave,
       u.UsuarioID
FROM dbo.Usuarios u
WHERE u.Activo = 1;
GO

-- 3. Filas que pasaron todas las validaciones del flujo de datos
IF OBJECT_ID(N'dbo.stg_ConteosValidosB', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.stg_ConteosValidosB (
        StgID       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_ConteosValidosB PRIMARY KEY,
        LoteCargaID INT            NOT NULL,
        FilaOrigen  INT            NOT NULL,
        ProductoID  INT            NOT NULL,
        SeccionID   INT            NOT NULL,
        UsuarioID   INT            NOT NULL,
        Tipo        NVARCHAR(10)   NOT NULL,
        Cantidad    DECIMAL(18,4)  NOT NULL,
        FechaConteo DATE           NULL,
        Motivo      NVARCHAR(200)  NULL,
        DatosFila   NVARCHAR(4000) NULL
    );
    CREATE INDEX IX_stg_ConteosValidosB_Lote ON dbo.stg_ConteosValidosB (LoteCargaID, FilaOrigen);
END;
GO

-- 4. Aplicación de los movimientos válidos (última tarea del paquete)
CREATE OR ALTER PROCEDURE dbo.usp_AplicarConteosB
    @LoteCargaID     INT,
    @FilasLeidas     INT,
    @RechazadasFlujo INT = NULL        -- solo informativo: las cuenta el paquete con Row Count
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;   -- un error de una fila se atiende en su CATCH sin cancelar el archivo

    DECLARE @Cargadas INT = 0, @Rechazadas INT = 0, @Conteos INT = 0, @Ajustes INT = 0,
            @Estado VARCHAR(15), @Mensaje NVARCHAR(MAX), @Error NVARCHAR(4000);
    DECLARE @Fila INT, @Codigo NVARCHAR(30), @Area NVARCHAR(50), @Seccion NVARCHAR(50),
            @Cantidad DECIMAL(18,4), @Usuario NVARCHAR(30), @FechaConteo DATE,
            @Tipo NVARCHAR(10), @Motivo NVARCHAR(200), @Datos NVARCHAR(4000);

    IF NOT EXISTS (SELECT 1 FROM dbo.BitacoraETL WHERE LoteCargaID = @LoteCargaID AND Estado = 'EN PROCESO' AND Variante = 'B')
        THROW 50160, N'El lote no existe, ya fue cerrado o no es de la variante B.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE filas CURSOR LOCAL FAST_FORWARD FOR
            SELECT v.FilaOrigen, p.Codigo, a.Nombre, s.Nombre, v.Cantidad, u.NombreUsuario,
                   v.FechaConteo, v.Tipo, v.Motivo, v.DatosFila
            FROM dbo.stg_ConteosValidosB v
            JOIN dbo.Productos p ON p.ProductoID = v.ProductoID
            JOIN dbo.Secciones s ON s.SeccionID  = v.SeccionID
            JOIN dbo.Areas     a ON a.AreaID     = s.AreaID
            JOIN dbo.Usuarios  u ON u.UsuarioID  = v.UsuarioID
            WHERE v.LoteCargaID = @LoteCargaID
            ORDER BY v.FilaOrigen, v.StgID;

        OPEN filas;
        FETCH NEXT FROM filas INTO @Fila, @Codigo, @Area, @Seccion, @Cantidad, @Usuario,
                                   @FechaConteo, @Tipo, @Motivo, @Datos;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            BEGIN TRY
                EXEC dbo.usp_RegistrarMovimiento
                     @Codigo = @Codigo, @Area = @Area, @Seccion = @Seccion, @Tipo = @Tipo,
                     @Cantidad = @Cantidad, @Usuario = @Usuario, @FechaConteo = @FechaConteo,
                     @Motivo = @Motivo, @LoteCargaID = @LoteCargaID;
                SET @Cargadas += 1;
            END TRY
            BEGIN CATCH
                IF XACT_STATE() = -1 THROW;          -- transacción inservible: se cancela todo
                INSERT INTO dbo.Rechazos (LoteCargaID, Origen, FilaOrigen, DatosFila, CausaRechazo)
                VALUES (@LoteCargaID, 'CONTEOS', @Fila, @Datos, LEFT(ERROR_MESSAGE(), 400));
            END CATCH;
            FETCH NEXT FROM filas INTO @Fila, @Codigo, @Area, @Seccion, @Cantidad, @Usuario,
                                       @FechaConteo, @Tipo, @Motivo, @Datos;
        END;
        CLOSE filas;
        DEALLOCATE filas;

        DELETE FROM dbo.stg_ConteosValidosB WHERE LoteCargaID = @LoteCargaID;
        COMMIT TRANSACTION;

        -- Rechazos del flujo de datos (SSIS) + los de este paso
        SELECT @Rechazadas = COUNT(*) FROM dbo.Rechazos WHERE LoteCargaID = @LoteCargaID;
        SELECT @Conteos = COUNT(CASE WHEN TipoMovimiento = 'CONTEO' THEN 1 END),
               @Ajustes = COUNT(CASE WHEN TipoMovimiento = 'AJUSTE' THEN 1 END)
        FROM dbo.Movimientos WHERE LoteCargaID = @LoteCargaID;

        SET @Estado = CASE WHEN @FilasLeidas = 0 THEN 'FALLIDO'
                           WHEN @Rechazadas > 0  THEN 'CON RECHAZOS'
                           ELSE 'EXITOSO' END;
        SET @Mensaje = CASE WHEN @FilasLeidas = 0 THEN N'El archivo no tiene filas de datos.'
                            ELSE CONCAT(N'Movimientos registrados: ', @Cargadas, N' (conteos: ', @Conteos,
                                        N', ajustes: ', @Ajustes, N'); rechazados: ', @Rechazadas,
                                        N'. Variante B (SSIS).') END;

        EXEC dbo.usp_FinalizarLote @LoteCargaID, @Estado, @Mensaje, @FilasLeidas, @Cargadas, @Rechazadas;

        SELECT @LoteCargaID AS LoteCargaID, @Estado AS Estado, @FilasLeidas AS Leidas, @Cargadas AS Cargadas,
               @Conteos AS Conteos, @Ajustes AS Ajustes, @Rechazadas AS Rechazadas;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF CURSOR_STATUS('local', 'filas') >= -1
        BEGIN
            IF CURSOR_STATUS('local', 'filas') >= 0 CLOSE filas;
            DEALLOCATE filas;
        END;
        DELETE FROM dbo.stg_ConteosValidosB WHERE LoteCargaID = @LoteCargaID;
        SET @Error = CONCAT(N'No se cargó ningún movimiento del archivo. ', ERROR_MESSAGE());
        EXEC dbo.usp_FinalizarLote @LoteCargaID, 'FALLIDO', @Error, @FilasLeidas, 0, NULL;
        THROW;
    END CATCH;
END;
GO

-- 5. Cierre de un lote B cuando falla el paquete (rama de error del flujo)
CREATE OR ALTER PROCEDURE dbo.usp_FallarLoteB
    @LoteCargaID INT,
    @Mensaje     NVARCHAR(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.BitacoraETL WHERE LoteCargaID = @LoteCargaID AND Estado = 'EN PROCESO')
        RETURN;
    DELETE FROM dbo.stg_ConteosValidosB WHERE LoteCargaID = @LoteCargaID;
    DECLARE @m NVARCHAR(MAX) = CONCAT(N'No se cargó ningún movimiento del archivo (falló el paquete SSIS). ',
                                      ISNULL(@Mensaje, N'Revise el historial del trabajo del Agente.'));
    EXEC dbo.usp_FinalizarLote @LoteCargaID, 'FALLIDO', @m, NULL, 0, NULL;
END;
GO

-- 6. Permisos: el paquete corre como svc_etl (rol_etl). rol_etl ya tiene
GRANT INSERT ON dbo.stg_ConteosValidosB TO rol_etl;
GO

-- 7. Verificación (lo que se registra se deshace al final)
SELECT AreaClave, SeccionClave, SeccionID FROM dbo.vw_LookupSeccionesB ORDER BY AreaClave, SeccionClave;
SELECT UsuarioClave, UsuarioID FROM dbo.vw_LookupUsuariosB ORDER BY UsuarioClave;
SELECT dbo.fn_ClaveNombreB(N'  almacén ') AS Almacen, dbo.fn_ClaveNombreB(N'Estante   a1') AS Estante,
       dbo.fn_ClaveNombreB(N'Año') AS ConservaLaEnie;                   -- ALMACEN, ESTANTE A1, AÑO

-- 7.2 Simulación de un lote B: 3 filas leídas, 1 rechazada por el flujo, 1 válida y
SET XACT_ABORT OFF;
DECLARE @Lote INT, @Ya BIT,
            @ProductoID INT = (SELECT TOP (1) ProductoID FROM dbo.vw_LookupProductosB WHERE PermiteDecimales = 1 ORDER BY ProductoID),
            @SeccionID INT  = (SELECT TOP (1) SeccionID FROM dbo.vw_LookupSeccionesB ORDER BY SeccionID),
            @UsuarioID INT  = (SELECT UsuarioID FROM dbo.Usuarios WHERE NombreUsuario = N'frazo');

-- En una base recién reconstruida todavía no hay productos: la simulación se omite
IF @ProductoID IS NULL OR @SeccionID IS NULL OR @UsuarioID IS NULL
    PRINT N'7.2 omitida: aún no hay productos con decimales, secciones o el usuario frazo (base sin catálogo).';
ELSE
BEGIN
    BEGIN TRANSACTION;


    EXEC dbo.usp_IniciarLote @Rutina = N'R2-CONTEOS', @Variante = 'B', @NombreArchivo = N'prueba_script17.txt',
                             @HashArchivo = '0000000000000000000000000000000000000000000000000000000000000017',
                             @LoteCargaID = @Lote OUTPUT, @YaProcesado = @Ya OUTPUT;

    INSERT INTO dbo.Rechazos (LoteCargaID, Origen, FilaOrigen, DatosFila, CausaRechazo)       -- lo que haría el flujo
    VALUES (@Lote, 'CONTEOS', 2, N'XYZ | Almacén | Estante A1 | 5 | frazo |  | CONTEO | ', N'El producto XYZ no existe o está inactivo.');
    INSERT INTO dbo.stg_ConteosValidosB (LoteCargaID, FilaOrigen, ProductoID, SeccionID, UsuarioID, Tipo, Cantidad, FechaConteo, Motivo, DatosFila)
    VALUES (@Lote, 3, @ProductoID, @SeccionID, @UsuarioID, N'CONTEO', 7, NULL, NULL, N'(fila 3 de prueba)'),
           (@Lote, 4, @ProductoID, @SeccionID, @UsuarioID, N'AJUSTE', -999999, NULL, N'Prueba', N'(fila 4 de prueba)');

    EXEC dbo.usp_AplicarConteosB @LoteCargaID = @Lote, @FilasLeidas = 3, @RechazadasFlujo = 1;
    -- Esperado: Estado CON RECHAZOS, Leidas 3, Cargadas 1, Conteos 1, Ajustes 0, Rechazadas 2

    SELECT FilaOrigen, CausaRechazo FROM dbo.Rechazos WHERE LoteCargaID = @Lote ORDER BY FilaOrigen;
    SELECT Variante, Estado, FilasLeidas, FilasCargadas, FilasRechazadas, Mensaje FROM dbo.BitacoraETL WHERE LoteCargaID = @Lote;
    ROLLBACK TRANSACTION;           -- nada de la prueba queda guardado
END;

SELECT COUNT(*) AS FilasPendientesB FROM dbo.stg_ConteosValidosB;      -- 0
GO
