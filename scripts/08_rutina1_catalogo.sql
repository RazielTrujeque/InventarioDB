-- Actividad 6, Rutina 1: Carga y sincronización del catálogo
USE InventarioDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarCatalogo
    @LoteCargaID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @UsuarioETL   INT,
            @Hoy          DATE = CONVERT(DATE, SYSDATETIME()),
            @Leidas       INT = 0,
            @Rechazadas   INT = 0,
            @Validas      INT = 0,
            @Nuevos       INT = 0,
            @Actualizados INT = 0,
            @SinCambios   INT = 0,
            @Estado       VARCHAR(15),
            @Mensaje      NVARCHAR(MAX),
            @Error        NVARCHAR(4000);

    DECLARE @Cambios TABLE (Accion NVARCHAR(10), ProductoID INT);

    -- El lote debe estar abierto (se revisa antes del TRY para no alterar un lote ya cerrado)
    IF NOT EXISTS (SELECT 1 FROM dbo.BitacoraETL WHERE LoteCargaID = @LoteCargaID AND Estado = 'EN PROCESO')
        THROW 50031, N'El lote no existe o ya fue cerrado.', 1;

    BEGIN TRY
        SELECT @UsuarioETL = UsuarioID FROM dbo.Usuarios WHERE NombreUsuario = N'sistema_etl';
        IF @UsuarioETL IS NULL
            THROW 50030, N'No existe el usuario sistema_etl (ejecute 04_datos_iniciales.sql).', 1;

        /* 1) Limpieza y conversión ------------------------------------------------ */
        SELECT  s.StgID,
                s.FilaOrigen,
                CodigoOriginal = dbo.fn_LimpiarTexto(s.Codigo),
                Codigo         = dbo.fn_NormalizarCodigo(s.Codigo),
                Nombre         = dbo.fn_LimpiarTexto(s.Nombre),
                ImpuestoTxt    = dbo.fn_LimpiarTexto(s.Impuesto1),
                Impuesto1      = dbo.fn_TextoADecimal(s.Impuesto1),
                PrecioTxt      = dbo.fn_LimpiarTexto(s.Precio1),
                Precio1        = dbo.fn_TextoADecimal(s.Precio1),
                EstatusTxt     = dbo.fn_LimpiarTexto(s.Estatus),
                CostoTxt       = dbo.fn_LimpiarTexto(s.CostoEstandar),
                CostoEstandar  = dbo.fn_TextoADecimal(s.CostoEstandar),
                FechaTxt       = dbo.fn_LimpiarTexto(s.FechaAlta),
                FechaAlta      = dbo.fn_TextoAFecha(s.FechaAlta),
                Unidad         = UPPER(dbo.fn_LimpiarTexto(s.Unidad)),
                DatosFila      = CONCAT_WS(N' | ',
                                    ISNULL(dbo.fn_LimpiarTexto(s.Codigo), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.Nombre), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.Impuesto1), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.Precio1), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.Estatus), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.CostoEstandar), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.FechaAlta), N''),
                                    ISNULL(dbo.fn_LimpiarTexto(s.Unidad), N'')),
                Causa          = CAST(NULL AS NVARCHAR(400))
        INTO #c
        FROM dbo.stg_Productos s
        WHERE s.LoteCargaID = @LoteCargaID;

        SET @Leidas = @@ROWCOUNT;

        /* 2) Validación: se juntan todas las causas de cada fila ------------------- */
        UPDATE c
        SET Causa = NULLIF(CONCAT_WS(N'; ',
                CASE WHEN c.Codigo IS NULL              THEN N'Código vacío' END,
                CASE WHEN LEN(c.CodigoOriginal) > 30    THEN N'Código mayor a 30 caracteres' END,
                CASE WHEN c.Nombre IS NULL              THEN N'Nombre vacío' END,
                CASE WHEN LEN(c.Nombre) > 150           THEN N'Nombre mayor a 150 caracteres' END,
                CASE WHEN c.ImpuestoTxt IS NOT NULL AND c.Impuesto1 IS NULL THEN N'Impuesto 1 no es un número'
                     WHEN c.Impuesto1 < 0 OR c.Impuesto1 > 100            THEN N'Impuesto 1 fuera del rango 0 a 100' END,
                CASE WHEN c.PrecioTxt IS NOT NULL AND c.Precio1 IS NULL     THEN N'Precio 1 no es un número'
                     WHEN c.Precio1 < 0                                     THEN N'Precio 1 negativo' END,
                CASE WHEN c.CostoTxt IS NOT NULL AND c.CostoEstandar IS NULL THEN N'Costo estándar no es un número'
                     WHEN c.CostoEstandar < 0                                THEN N'Costo estándar negativo' END,
                CASE WHEN c.FechaTxt IS NOT NULL AND c.FechaAlta IS NULL    THEN N'Fecha de alta inválida (se espera dd/mm/aaaa)'
                     WHEN c.FechaAlta > @Hoy                                THEN N'Fecha de alta futura' END,
                CASE WHEN c.Unidad IS NOT NULL
                      AND NOT EXISTS (SELECT 1 FROM dbo.UnidadesMedida u
                                      WHERE u.UnidadMedida = c.Unidad COLLATE DATABASE_DEFAULT)
                                                                            THEN N'Unidad de medida no registrada' END
            ), N'')
        FROM #c c;

        -- Códigos repetidos dentro del mismo archivo (entre filas que pasaron lo anterior).
        -- Si dos códigos distintos quedan iguales tras la limpieza (63-- y 63), se rechazan ambos.
        WITH Repetidos AS (
            SELECT Codigo,
                   COUNT(DISTINCT CodigoOriginal)       AS Originales,
                   STRING_AGG(CodigoOriginal, N', ')    AS Lista
            FROM #c
            WHERE Causa IS NULL
            GROUP BY Codigo
            HAVING COUNT(*) > 1
        )
        UPDATE c
        SET Causa = CASE WHEN r.Originales > 1
                         THEN LEFT(CONCAT(N'Códigos distintos quedan iguales tras la limpieza: ', r.Lista), 400)
                         ELSE N'Código repetido en el archivo' END
        FROM #c c
        JOIN Repetidos r ON r.Codigo = c.Codigo
        WHERE c.Causa IS NULL;

        SELECT @Rechazadas = COUNT(*) FROM #c WHERE Causa IS NOT NULL;

        -- Filas válidas, ya con sus valores por defecto
        SELECT Codigo, CodigoOriginal, Nombre,
               Impuesto1     = CAST(CASE WHEN Impuesto1 BETWEEN 0 AND 100 THEN Impuesto1 ELSE 0 END AS DECIMAL(5,2)),
               Precio1       = ISNULL(Precio1, 0),
               CostoEstandar = ISNULL(CostoEstandar, 0),
               Activo        = CAST(CASE WHEN EstatusTxt IS NULL OR EstatusTxt = N'1' THEN 1 ELSE 0 END AS BIT),
               FechaAlta,
               Unidad
        INTO #v
        FROM #c
        WHERE Causa IS NULL;

        SET @Validas = @@ROWCOUNT;

        /* 3) y 4) Carga en una sola transacción ------------------------------------ */
        BEGIN TRANSACTION;

        INSERT INTO dbo.Rechazos (LoteCargaID, Origen, FilaOrigen, DatosFila, CausaRechazo)
        SELECT @LoteCargaID, 'CATALOGO', FilaOrigen, DatosFila, Causa
        FROM #c
        WHERE Causa IS NOT NULL;

        MERGE dbo.Productos WITH (HOLDLOCK) AS d
        USING #v AS o
           ON d.Codigo = o.Codigo COLLATE DATABASE_DEFAULT
        WHEN MATCHED AND EXISTS (
                SELECT o.CodigoOriginal, o.Nombre, o.Impuesto1, o.Precio1, o.CostoEstandar, o.Activo,
                       ISNULL(o.FechaAlta, d.FechaAltaOrigen), ISNULL(o.Unidad, d.UnidadMedida)
                EXCEPT
                SELECT d.CodigoOriginal, d.Nombre, d.Impuesto1, d.Precio1, d.CostoEstandar, d.Activo,
                       d.FechaAltaOrigen, d.UnidadMedida)
            THEN UPDATE SET
                CodigoOriginal          = o.CodigoOriginal,
                Nombre                  = o.Nombre,
                Impuesto1               = o.Impuesto1,
                Precio1                 = o.Precio1,
                CostoEstandar           = o.CostoEstandar,
                Activo                  = o.Activo,
                FechaAltaOrigen         = ISNULL(o.FechaAlta, d.FechaAltaOrigen),
                UnidadMedida            = ISNULL(o.Unidad, d.UnidadMedida),
                FechaUltimaModificacion = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET
            THEN INSERT (Codigo, CodigoOriginal, Nombre, UnidadMedida, Impuesto1,
                         CostoEstandar, Precio1, Activo, FechaAltaOrigen, UsuarioAltaID)
                 VALUES (o.Codigo, o.CodigoOriginal, o.Nombre, ISNULL(o.Unidad, N'SIN UNIDAD'), o.Impuesto1,
                         o.CostoEstandar, o.Precio1, o.Activo, o.FechaAlta, @UsuarioETL)
        OUTPUT $action, inserted.ProductoID INTO @Cambios (Accion, ProductoID);

        -- Movimiento de ALTA (existencia inicial 0) para cada producto nuevo
        INSERT INTO dbo.Movimientos (ProductoID, SeccionID, TipoMovimiento, CantidadAnterior,
                                     CantidadNueva, Diferencia, Motivo, UsuarioID, LoteCargaID)
        SELECT ProductoID, NULL, 'ALTA', 0, 0, 0, N'Alta de producto (rutina 1)', @UsuarioETL, @LoteCargaID
        FROM @Cambios
        WHERE Accion = N'INSERT';

        COMMIT TRANSACTION;

        /* 5) Cierre del lote ------------------------------------------------------- */
        SELECT @Nuevos       = COUNT(CASE WHEN Accion = N'INSERT' THEN 1 END),
               @Actualizados = COUNT(CASE WHEN Accion = N'UPDATE' THEN 1 END)
        FROM @Cambios;
        SET @SinCambios = @Validas - @Nuevos - @Actualizados;

        SET @Estado = CASE WHEN @Leidas = 0     THEN 'FALLIDO'
                           WHEN @Rechazadas > 0 THEN 'CON RECHAZOS'
                           ELSE 'EXITOSO' END;
        SET @Mensaje = CASE WHEN @Leidas = 0 THEN N'El archivo no tiene filas de datos.'
                            ELSE CONCAT(N'Nuevos: ', @Nuevos, N'; actualizados: ', @Actualizados,
                                        N'; sin cambios: ', @SinCambios, N'; rechazados: ', @Rechazadas, N'.') END;

        EXEC dbo.usp_FinalizarLote @LoteCargaID, @Estado, @Mensaje, @Leidas, @Validas, @Rechazadas;

        SELECT @LoteCargaID AS LoteCargaID, @Estado AS Estado, @Leidas AS Leidas, @Nuevos AS Nuevos,
               @Actualizados AS Actualizados, @SinCambios AS SinCambios, @Rechazadas AS Rechazadas;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @Error = ERROR_MESSAGE();
        EXEC dbo.usp_FinalizarLote @LoteCargaID, 'FALLIDO', @Error, @Leidas, 0, NULL;
        THROW;
    END CATCH;
END;
GO

-- Verificación
SELECT name AS Procedimiento, create_date AS Creado
FROM sys.procedures
WHERE name = N'usp_CargarCatalogo';
GO
