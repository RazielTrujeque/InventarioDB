-- Actividad 6, Rutina 2: Ingesta de conteos y ajustes
USE InventarioDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarConteos
    @LoteCargaID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;   -- un error de una fila se atiende en su CATCH sin cancelar el archivo

    DECLARE @Leidas     INT = 0,
            @Cargadas   INT = 0,
            @Rechazadas INT = 0,
            @Conteos    INT = 0,
            @Ajustes    INT = 0,
            @Estado     VARCHAR(15),
            @Mensaje    NVARCHAR(MAX),
            @Error      NVARCHAR(4000);

    DECLARE @Fila INT, @Codigo NVARCHAR(100), @Area NVARCHAR(50), @Seccion NVARCHAR(50),
            @Cantidad DECIMAL(18,4), @Usuario NVARCHAR(30), @FechaConteo DATE,
            @Tipo NVARCHAR(10), @Motivo NVARCHAR(200), @Datos NVARCHAR(MAX);

    IF NOT EXISTS (SELECT 1 FROM dbo.BitacoraETL WHERE LoteCargaID = @LoteCargaID AND Estado = 'EN PROCESO')
        THROW 50031, N'El lote no existe o ya fue cerrado.', 1;

    BEGIN TRY
        /* 1) Limpieza y conversión ------------------------------------------------ */
        SELECT  s.StgID,
                s.FilaOrigen,
                -- El código se normaliza IGUAL que en el catálogo (rutina 1): fn_LimpiarTexto
                -- juntaba espacios internos dobles y esos productos ya no se encontraban
                -- (hallazgo de la comparación A/B de la actividad 7)
                Codigo      = dbo.fn_NormalizarCodigo(s.Codigo),
                Area       = dbo.fn_LimpiarTexto(s.Area),
                Seccion     = dbo.fn_LimpiarTexto(s.Seccion),
                CantidadTxt = dbo.fn_LimpiarTexto(s.Cantidad),
                Cantidad    = dbo.fn_TextoADecimal(s.Cantidad),
                Usuario     = dbo.fn_LimpiarTexto(s.Usuario),
                FechaTxt    = dbo.fn_LimpiarTexto(s.FechaConteo),
                FechaConteo = dbo.fn_TextoAFecha(s.FechaConteo),
                Tipo        = UPPER(dbo.fn_LimpiarTexto(s.Tipo)),
                Motivo      = dbo.fn_LimpiarTexto(s.Motivo),
                DatosFila   = CONCAT_WS(N' | ',
                                 ISNULL(dbo.fn_LimpiarTexto(s.Codigo), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.Area), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.Seccion), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.Cantidad), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.Usuario), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.FechaConteo), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.Tipo), N''),
                                 ISNULL(dbo.fn_LimpiarTexto(s.Motivo), N'')),
                Causa       = CAST(NULL AS NVARCHAR(400))
        INTO #c
        FROM dbo.stg_Conteos s
        WHERE s.LoteCargaID = @LoteCargaID;

        SET @Leidas = @@ROWCOUNT;

        -- Errores de formato (las reglas de negocio las revisa usp_RegistrarMovimiento)
        UPDATE c
        SET Causa = NULLIF(CONCAT_WS(N'; ',
                CASE WHEN c.Codigo IS NULL                         THEN N'Código vacío' END,
                CASE WHEN c.Area IS NULL OR c.Seccion IS NULL      THEN N'Área o sección vacía' END,
                CASE WHEN LEN(c.Area) > 50 OR LEN(c.Seccion) > 50  THEN N'Área o sección mayor a 50 caracteres' END,
                CASE WHEN c.CantidadTxt IS NULL                    THEN N'Cantidad vacía'
                     WHEN c.Cantidad IS NULL                       THEN N'Cantidad no es un número' END,
                CASE WHEN c.Usuario IS NULL                        THEN N'Usuario vacío'
                     WHEN LEN(c.Usuario) > 30                      THEN N'Usuario mayor a 30 caracteres' END,
                CASE WHEN c.FechaTxt IS NOT NULL AND c.FechaConteo IS NULL
                                                                   THEN N'Fecha de conteo inválida (se espera aaaa-mm-dd)' END,
                CASE WHEN c.Tipo IS NULL OR c.Tipo NOT IN (N'CONTEO', N'AJUSTE')
                                                                   THEN N'Tipo debe ser CONTEO o AJUSTE' END,
                CASE WHEN LEN(c.Motivo) > 200                      THEN N'Motivo mayor a 200 caracteres' END
            ), N'')
        FROM #c c;

        /* 2) y 3) Registro fila por fila dentro de una sola transacción ------------ */
        BEGIN TRANSACTION;

        INSERT INTO dbo.Rechazos (LoteCargaID, Origen, FilaOrigen, DatosFila, CausaRechazo)
        SELECT @LoteCargaID, 'CONTEOS', FilaOrigen, DatosFila, Causa
        FROM #c
        WHERE Causa IS NOT NULL;

        SET @Rechazadas = @@ROWCOUNT;

        DECLARE filas CURSOR LOCAL FAST_FORWARD FOR
            SELECT FilaOrigen, Codigo, Area, Seccion, Cantidad, Usuario, FechaConteo, Tipo, Motivo, DatosFila
            FROM #c
            WHERE Causa IS NULL
            ORDER BY FilaOrigen, StgID;

        OPEN filas;
        FETCH NEXT FROM filas INTO @Fila, @Codigo, @Area, @Seccion, @Cantidad, @Usuario,
                                   @FechaConteo, @Tipo, @Motivo, @Datos;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            BEGIN TRY
                EXEC dbo.usp_RegistrarMovimiento
                     @Codigo      = @Codigo,
                     @Area        = @Area,
                     @Seccion     = @Seccion,
                     @Tipo        = @Tipo,
                     @Cantidad    = @Cantidad,
                     @Usuario     = @Usuario,
                     @FechaConteo = @FechaConteo,
                     @Motivo      = @Motivo,
                     @LoteCargaID = @LoteCargaID;
                SET @Cargadas += 1;
            END TRY
            BEGIN CATCH
                -- Si la transacción quedó inservible, se cancela todo el archivo
                IF XACT_STATE() = -1 THROW;
                INSERT INTO dbo.Rechazos (LoteCargaID, Origen, FilaOrigen, DatosFila, CausaRechazo)
                VALUES (@LoteCargaID, 'CONTEOS', @Fila, @Datos, LEFT(ERROR_MESSAGE(), 400));
                SET @Rechazadas += 1;
            END CATCH;

            FETCH NEXT FROM filas INTO @Fila, @Codigo, @Area, @Seccion, @Cantidad, @Usuario,
                                       @FechaConteo, @Tipo, @Motivo, @Datos;
        END;
        CLOSE filas;
        DEALLOCATE filas;

        COMMIT TRANSACTION;

        /* 4) Cierre del lote ------------------------------------------------------- */
        SELECT @Conteos = COUNT(CASE WHEN TipoMovimiento = 'CONTEO' THEN 1 END),
               @Ajustes = COUNT(CASE WHEN TipoMovimiento = 'AJUSTE' THEN 1 END)
        FROM dbo.Movimientos
        WHERE LoteCargaID = @LoteCargaID;

        SET @Estado = CASE WHEN @Leidas = 0     THEN 'FALLIDO'
                           WHEN @Rechazadas > 0 THEN 'CON RECHAZOS'
                           ELSE 'EXITOSO' END;
        SET @Mensaje = CASE WHEN @Leidas = 0 THEN N'El archivo no tiene filas de datos.'
                            ELSE CONCAT(N'Movimientos registrados: ', @Cargadas, N' (conteos: ', @Conteos,
                                        N', ajustes: ', @Ajustes, N'); rechazados: ', @Rechazadas, N'.') END;

        EXEC dbo.usp_FinalizarLote @LoteCargaID, @Estado, @Mensaje, @Leidas, @Cargadas, @Rechazadas;

        SELECT @LoteCargaID AS LoteCargaID, @Estado AS Estado, @Leidas AS Leidas, @Cargadas AS Cargadas,
               @Conteos AS Conteos, @Ajustes AS Ajustes, @Rechazadas AS Rechazadas;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF CURSOR_STATUS('local', 'filas') >= -1
        BEGIN
            IF CURSOR_STATUS('local', 'filas') >= 0 CLOSE filas;
            DEALLOCATE filas;
        END;
        SET @Error = CONCAT(N'No se cargó ningún movimiento del archivo. ', ERROR_MESSAGE());
        EXEC dbo.usp_FinalizarLote @LoteCargaID, 'FALLIDO', @Error, @Leidas, 0, NULL;
        THROW;
    END CATCH;
END;
GO

-- rol_captura: lo que necesita la interfaz de captura en los equipos de los
IF DATABASE_PRINCIPAL_ID(N'rol_captura') IS NULL CREATE ROLE rol_captura AUTHORIZATION dbo;
GO
GRANT SELECT  ON dbo.Productos               TO rol_captura;
GRANT SELECT  ON dbo.UnidadesMedida          TO rol_captura;
GRANT SELECT  ON dbo.Areas                   TO rol_captura;
GRANT SELECT  ON dbo.Secciones               TO rol_captura;
GRANT SELECT  ON dbo.Usuarios                TO rol_captura;
GRANT SELECT  ON dbo.BitacoraETL             TO rol_captura;
GRANT SELECT  ON dbo.vw_ExistenciaPorSeccion TO rol_captura;
GRANT SELECT  ON dbo.vw_ExistenciaTotal      TO rol_captura;
GRANT SELECT  ON dbo.vw_HistorialMovimientos TO rol_captura;
GRANT SELECT  ON dbo.vw_ProductosSinConteo   TO rol_captura;
GRANT SELECT  ON dbo.vw_Rechazos             TO rol_captura;
GRANT EXECUTE ON dbo.fn_NormalizarCodigo     TO rol_captura;
GO

-- Verificación
SELECT name AS Objeto, type_desc AS Tipo FROM sys.objects WHERE name = N'usp_CargarConteos'
UNION ALL
SELECT name, type_desc FROM sys.database_principals WHERE name = N'rol_captura';
GO
