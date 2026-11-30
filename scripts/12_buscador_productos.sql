-- Buscador de productos para la interfaz de captura
USE InventarioDB;
GO

-- Sin ciclos: solo TRANSLATE/REPLACE, para que SQL Server pueda integrarla en la consulta
CREATE OR ALTER FUNCTION dbo.fn_ClaveBusqueda (@Texto NVARCHAR(400))
RETURNS NVARCHAR(400)
WITH SCHEMABINDING
AS
BEGIN
    RETURN UPPER(REPLACE(TRANSLATE(ISNULL(@Texto, N''),
                 N'ÁÉÍÓÚÜÑáéíóúüñ-./"''(),*´#+_:;°' + NCHAR(9) + NCHAR(160),
                 N'AEIOUUNaeiouun                  '),
           N' ', N''));
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_BuscarProductos
    @Texto  NVARCHAR(200),
    @Maximo INT = 100
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Limpio NVARCHAR(200) = LTRIM(RTRIM(ISNULL(@Texto, N'')));
    DECLARE @CodigoNorm NVARCHAR(4000) = dbo.fn_NormalizarCodigo(@Limpio);
    IF @Limpio = N'' RETURN;

    -- Cada palabra escrita, ya convertida a clave
    DECLARE @Palabras TABLE (Clave NVARCHAR(400) PRIMARY KEY);
    INSERT INTO @Palabras (Clave)
    SELECT DISTINCT dbo.fn_ClaveBusqueda(value)
    FROM STRING_SPLIT(@Limpio, N' ')
    WHERE dbo.fn_ClaveBusqueda(value) <> N'';

    DECLARE @Primera NVARCHAR(400) =
        (SELECT TOP (1) dbo.fn_ClaveBusqueda(value) FROM STRING_SPLIT(@Limpio, N' ')
         WHERE dbo.fn_ClaveBusqueda(value) <> N'');

    SELECT TOP (@Maximo)
           p.Codigo,
           p.Nombre,
           p.UnidadMedida AS Unidad,
           ISNULL(e.Existencia, 0) AS Existencia
    FROM dbo.Productos p
    CROSS APPLY (SELECT dbo.fn_ClaveBusqueda(p.Codigo) + N'|' + dbo.fn_ClaveBusqueda(p.Nombre) AS Clave) k
    LEFT JOIN (SELECT ProductoID, SUM(Cantidad) AS Existencia
               FROM dbo.Existencias GROUP BY ProductoID) e ON e.ProductoID = p.ProductoID
    WHERE p.Activo = 1
      AND NOT EXISTS (SELECT 1 FROM @Palabras w
                      WHERE CHARINDEX(w.Clave, k.Clave) = 0)       -- todas las palabras deben aparecer
    ORDER BY CASE WHEN p.Codigo = @CodigoNorm                                   THEN 0
                  WHEN p.Codigo LIKE @CodigoNorm + N'%'                         THEN 1
                  WHEN dbo.fn_ClaveBusqueda(p.Nombre) LIKE @Primera + N'%'      THEN 2
                  ELSE 3 END,
             p.Nombre;
END;
GO

GRANT EXECUTE ON dbo.usp_BuscarProductos TO rol_captura;
GO

-- Verificación: las tres formas de escribir la medida dan la misma clave
SELECT dbo.fn_ClaveBusqueda(N'LONA GRIS 8 x 10') AS Clave1,
       dbo.fn_ClaveBusqueda(N'lona gris 8X10')   AS Clave2,
       dbo.fn_ClaveBusqueda(N'Lona  Gris 8x10')  AS Clave3,
       dbo.fn_ClaveBusqueda(N'TARUGO BIRCH 3/8" X 48"') AS Clave4;

EXEC dbo.usp_BuscarProductos @Texto = N'tarugo 3/8';
EXEC dbo.usp_BuscarProductos @Texto = N'barrote 4 x 4';
GO
