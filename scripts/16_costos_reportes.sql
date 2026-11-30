-- Costos de inventario, inventario valorizado y reportes
USE InventarioDB;
GO

-- 1. Costo de inventario en Productos e historial de cambios
IF COL_LENGTH(N'dbo.Productos', N'CostoInventario') IS NULL
BEGIN
    ALTER TABLE dbo.Productos ADD
        CostoInventario      DECIMAL(18,4) NULL CONSTRAINT CK_Productos_CostoInventario CHECK (CostoInventario >= 0),
        FechaCostoInventario DATETIME2(0)  NULL;
END;
GO

IF OBJECT_ID(N'dbo.HistorialCostos', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.HistorialCostos (
        HistorialCostoID INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HistorialCostos PRIMARY KEY,
        ProductoID       INT           NOT NULL CONSTRAINT FK_HistorialCostos_Productos REFERENCES dbo.Productos (ProductoID),
        CostoAnterior    DECIMAL(18,4) NULL,       -- NULL = no tenía costo de inventario
        CostoNuevo       DECIMAL(18,4) NULL,       -- NULL = se quitó (vuelve a usarse el de CONTPAQi)
        Fecha            DATETIME2(0)  NOT NULL CONSTRAINT DF_HistorialCostos_Fecha DEFAULT (SYSDATETIME()),
        Origen           VARCHAR(12)   NOT NULL
            CONSTRAINT CK_HistorialCostos_Origen CHECK (Origen IN ('CAPTURA', 'IMPORTACION')),
        Motivo           NVARCHAR(200) NULL,
        Responsable      NVARCHAR(30)  NOT NULL,
        LoginWindows     NVARCHAR(128) NOT NULL CONSTRAINT DF_HistorialCostos_Login DEFAULT (ORIGINAL_LOGIN())
    );
    CREATE INDEX IX_HistorialCostos_Producto ON dbo.HistorialCostos (ProductoID, Fecha DESC);
    CREATE INDEX IX_HistorialCostos_Fecha    ON dbo.HistorialCostos (Fecha DESC);
END;
GO

-- 2. Vistas de inventario valorizado
CREATE OR ALTER VIEW dbo.vw_InventarioValorizado
AS
SELECT p.ProductoID,
       p.Codigo,
       p.Nombre                         AS Producto,
       p.UnidadMedida                   AS Unidad,
       p.Activo,
       ISNULL(e.Existencia, 0)          AS Existencia,
       p.CostoEstandar                  AS CostoCONTPAQi,
       p.CostoInventario,
       p.FechaCostoInventario,
       c.Costo,
       c.OrigenCosto,
       CAST(ISNULL(e.Existencia, 0) * c.Costo AS DECIMAL(18,2)) AS Valor
FROM dbo.Productos p
LEFT JOIN (SELECT ProductoID, SUM(Cantidad) AS Existencia
           FROM dbo.Existencias GROUP BY ProductoID) e ON e.ProductoID = p.ProductoID
CROSS APPLY (SELECT COALESCE(p.CostoInventario, NULLIF(p.CostoEstandar, 0), 0) AS Costo,
                    CASE WHEN p.CostoInventario IS NOT NULL THEN 'INVENTARIO'
                         WHEN p.CostoEstandar > 0          THEN 'CONTPAQi'
                         ELSE 'SIN COSTO' END                 AS OrigenCosto) c;
GO

-- Por ubicación (solo donde hay registro de existencia)
CREATE OR ALTER VIEW dbo.vw_ExistenciaValorizadaSeccion
AS
SELECT a.Nombre                         AS Area,
       s.Nombre                         AS Seccion,
       p.Codigo,
       p.Nombre                         AS Producto,
       p.UnidadMedida                   AS Unidad,
       p.Activo,
       e.Cantidad,
       c.Costo,
       c.OrigenCosto,
       CAST(e.Cantidad * c.Costo AS DECIMAL(18,2)) AS Valor,
       e.FechaUltimaActualizacion
FROM dbo.Existencias e
JOIN dbo.Productos p ON p.ProductoID = e.ProductoID
JOIN dbo.Secciones s ON s.SeccionID  = e.SeccionID
JOIN dbo.Areas     a ON a.AreaID     = s.AreaID
CROSS APPLY (SELECT COALESCE(p.CostoInventario, NULLIF(p.CostoEstandar, 0), 0) AS Costo,
                    CASE WHEN p.CostoInventario IS NOT NULL THEN 'INVENTARIO'
                         WHEN p.CostoEstandar > 0          THEN 'CONTPAQi'
                         ELSE 'SIN COSTO' END                 AS OrigenCosto) c;
GO

-- vw_ExistenciaTotal (sección 5) valúa ahora con el mismo costo. Se conservan sus
CREATE OR ALTER VIEW dbo.vw_ExistenciaTotal
AS
SELECT p.ProductoID,
       p.Codigo,
       p.Nombre                                  AS Producto,
       p.UnidadMedida,
       p.CostoEstandar,
       ISNULL(SUM(e.Cantidad), 0)                AS ExistenciaTotal,
       ISNULL(SUM(e.Cantidad), 0) * COALESCE(p.CostoInventario, NULLIF(p.CostoEstandar, 0), 0) AS ValorInventario,
       COUNT(e.SeccionID)                        AS SeccionesRegistradas,
       MAX(e.FechaUltimaActualizacion)           AS UltimaActualizacion,
       p.CostoInventario,
       COALESCE(p.CostoInventario, NULLIF(p.CostoEstandar, 0), 0) AS CostoValuacion
FROM dbo.Productos p
LEFT JOIN dbo.Existencias e ON e.ProductoID = p.ProductoID
WHERE p.Activo = 1
GROUP BY p.ProductoID, p.Codigo, p.Nombre, p.UnidadMedida, p.CostoEstandar, p.CostoInventario;
GO

-- 3. Captura e importación de costos
IF TYPE_ID(N'dbo.tt_Costos') IS NULL
    CREATE TYPE dbo.tt_Costos AS TABLE (
        Fila   INT           NOT NULL PRIMARY KEY,
        Codigo NVARCHAR(100) NULL,
        Costo  DECIMAL(18,4) NULL
    );
GO

CREATE OR ALTER PROCEDURE dbo.usp_GuardarCostos
    @Filas       dbo.tt_Costos READONLY,
    @SoloValidar BIT          = 0,
    @Origen      VARCHAR(12)  = 'CAPTURA',
    @Motivo      NVARCHAR(200) = NULL,
    @Responsable NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    DECLARE @Cambios INT, @msg NVARCHAR(400);
    DECLARE @r TABLE (
        Fila          INT           NOT NULL PRIMARY KEY,
        CodigoArchivo NVARCHAR(100) NULL,
        Codigo        NVARCHAR(30)  NULL,
        ProductoID    INT           NULL,
        Producto      NVARCHAR(150) NULL,
        CostoActual   DECIMAL(18,4) NULL,
        CostoNuevo    DECIMAL(18,4) NULL,
        Estado        NVARCHAR(15)  NULL
    );

    IF dbo.fn_ResponsableValido(@Responsable) = 0
        THROW 50060, N'El responsable debe ser un ADMINISTRADOR o SUPERVISOR activo.', 1;
    IF @Origen NOT IN ('CAPTURA', 'IMPORTACION')
        THROW 50150, N'Origen no válido (CAPTURA o IMPORTACION).', 1;
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), N'');

    INSERT INTO @r (Fila, CodigoArchivo, Codigo, CostoNuevo)
    SELECT Fila, Codigo, LEFT(dbo.fn_NormalizarCodigo(Codigo), 30), Costo FROM @Filas;

    UPDATE r SET ProductoID = p.ProductoID, Producto = p.Nombre, CostoActual = p.CostoInventario
    FROM @r r JOIN dbo.Productos p ON p.Codigo = r.Codigo;

    UPDATE r SET Estado =
        CASE WHEN r.Codigo IS NULL     THEN N'SIN CÓDIGO'
             WHEN r.ProductoID IS NULL THEN N'NO EXISTE'
             WHEN r.CostoNuevo < 0     THEN N'COSTO NEGATIVO'
             WHEN EXISTS (SELECT 1 FROM @r d WHERE d.Codigo = r.Codigo AND d.Fila <> r.Fila) THEN N'REPETIDO'
             WHEN r.CostoActual = r.CostoNuevo OR (r.CostoActual IS NULL AND r.CostoNuevo IS NULL) THEN N'SIN CAMBIO'
             ELSE N'CAMBIA' END
    FROM @r r;

    IF @SoloValidar = 0
    BEGIN
        IF EXISTS (SELECT 1 FROM @r WHERE Estado NOT IN (N'CAMBIA', N'SIN CAMBIO'))
        BEGIN
            SELECT @msg = CONCAT(COUNT(*), N' renglones con error (', STRING_AGG(CONCAT(CodigoArchivo, N': ', Estado), N', '),
                                 N'). No se guardó nada.')
            FROM (SELECT TOP (10) CodigoArchivo, Estado FROM @r
                  WHERE Estado NOT IN (N'CAMBIA', N'SIN CAMBIO') ORDER BY Fila) x;
            THROW 50151, @msg, 1;
        END;

        BEGIN TRY
            BEGIN TRANSACTION;

            UPDATE p
            SET CostoInventario = r.CostoNuevo,
                FechaCostoInventario = SYSDATETIME(),
                FechaUltimaModificacion = SYSDATETIME()
            FROM dbo.Productos p
            JOIN @r r ON r.ProductoID = p.ProductoID
            WHERE r.Estado = N'CAMBIA';

            INSERT INTO dbo.HistorialCostos (ProductoID, CostoAnterior, CostoNuevo, Origen, Motivo, Responsable)
            SELECT ProductoID, CostoActual, CostoNuevo, @Origen, @Motivo, @Responsable
            FROM @r WHERE Estado = N'CAMBIA';
            SET @Cambios = @@ROWCOUNT;

            IF @Cambios > 0
                INSERT INTO dbo.AuditoriaCatalogos (Catalogo, Clave, Accion, Detalle, Responsable)
                VALUES ('PRODUCTO', N'(costos de inventario)', 'MODIFICACION',
                        CONCAT(@Cambios, N' costos de inventario actualizados por ', LOWER(@Origen),
                               CASE WHEN @Motivo IS NOT NULL THEN N'. Motivo: ' + @Motivo END),
                        @Responsable);

            COMMIT TRANSACTION;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END CATCH;

        UPDATE @r SET Estado = N'GUARDADO' WHERE Estado = N'CAMBIA';
    END;

    SELECT Fila, CodigoArchivo AS Codigo, Producto, CostoActual, CostoNuevo, Estado
    FROM @r ORDER BY Fila;
END;
GO

-- 4. Permisos: costos y reportes valorizados son de supervisor y administrador
GRANT EXECUTE ON dbo.usp_GuardarCostos               TO rol_administracion;
GRANT EXECUTE ON TYPE::dbo.tt_Costos                 TO rol_administracion;
GRANT SELECT  ON dbo.vw_InventarioValorizado         TO rol_consulta;
GRANT SELECT  ON dbo.vw_ExistenciaValorizadaSeccion  TO rol_consulta;
GO

-- 5. Verificación (las pruebas que guardan se deshacen al final)
SET XACT_ABORT OFF;
DECLARE @p dbo.tt_Costos;                    -- cada variable de tabla va en su propio DECLARE
DECLARE @Pruebas TABLE (Num INT, Prueba NVARCHAR(80), Resultado NVARCHAR(400));
DECLARE @res TABLE (Fila INT, Codigo NVARCHAR(100), Producto NVARCHAR(150), CostoActual DECIMAL(18,4),
                    CostoNuevo DECIMAL(18,4), Estado NVARCHAR(15));
DECLARE @Codigo NVARCHAR(30) = (SELECT TOP (1) Codigo FROM dbo.Productos WHERE Activo = 1 ORDER BY ProductoID);

INSERT INTO @p VALUES (1, @Codigo, 123.45), (2, N'NO-EXISTE-XYZ', 10), (3, @Codigo, 99), (4, NULL, 5);
INSERT INTO @res EXEC dbo.usp_GuardarCostos @Filas = @p, @SoloValidar = 1, @Responsable = N'rtrujeque';
INSERT INTO @Pruebas SELECT 1, CONCAT(N'Validar fila ', Fila, N' (', ISNULL(Codigo, N'vacío'), N')'), Estado FROM @res;
-- Esperado: filas 1 y 3 REPETIDO, fila 2 NO EXISTE, fila 4 SIN CÓDIGO

BEGIN TRY
    EXEC dbo.usp_GuardarCostos @Filas = @p, @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas VALUES (2, N'Guardar con errores', N'NO SE RECHAZÓ');
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (2, N'Guardar con errores', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    BEGIN TRANSACTION;
    DELETE FROM @p; DELETE FROM @res;
    INSERT INTO @p VALUES (1, @Codigo, 123.45);
    INSERT INTO @res EXEC dbo.usp_GuardarCostos @Filas = @p, @Motivo = N'Prueba', @Responsable = N'rtrujeque';
    INSERT INTO @Pruebas SELECT 3, N'Guardar costo válido', Estado FROM @res;
    INSERT INTO @Pruebas SELECT 4, N'Valuación usa el costo de inventario', CONCAT(OrigenCosto, N' ', Costo)
    FROM dbo.vw_InventarioValorizado WHERE Codigo = @Codigo;
    INSERT INTO @Pruebas SELECT 5, N'Renglones en HistorialCostos', CAST(COUNT(*) AS NVARCHAR(10))
    FROM dbo.HistorialCostos h JOIN dbo.Productos p ON p.ProductoID = h.ProductoID
    WHERE p.Codigo = @Codigo AND h.Motivo = N'Prueba';
    ROLLBACK TRANSACTION;                 -- nada de la prueba queda guardado
END TRY BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO @Pruebas VALUES (99, N'ERROR INESPERADO', ERROR_MESSAGE());
END CATCH;

SELECT Num, Prueba, Resultado FROM @Pruebas ORDER BY Num, Prueba;

-- Inventario valorizado actual
SELECT COUNT(*)                                                        AS Productos,
       SUM(CASE WHEN Existencia <> 0 THEN 1 ELSE 0 END)                AS ConExistencia,
       SUM(CASE WHEN Existencia <> 0 AND OrigenCosto = 'SIN COSTO' THEN 1 ELSE 0 END) AS ConExistenciaSinCosto,
       SUM(Valor)                                                      AS ValorTotalInventario
FROM dbo.vw_InventarioValorizado
WHERE Activo = 1;
GO
