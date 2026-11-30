-- Filtro de la pestaña Consulta con el mismo motor del buscador
USE InventarioDB;
GO

-- Función de tabla en línea: SQL Server la integra en la consulta que la usa.
CREATE OR ALTER FUNCTION dbo.fn_PalabrasBusqueda (@Texto NVARCHAR(200))
RETURNS TABLE
AS
RETURN
    SELECT DISTINCT k.Clave
    FROM STRING_SPLIT(ISNULL(@Texto, N''), N' ') s
    CROSS APPLY (SELECT dbo.fn_ClaveBusqueda(s.value) AS Clave) k
    WHERE k.Clave <> N'';
GO

GRANT SELECT  ON dbo.fn_PalabrasBusqueda TO rol_captura;
GRANT SELECT  ON dbo.fn_PalabrasBusqueda TO rol_consulta;
GRANT EXECUTE ON dbo.fn_ClaveBusqueda    TO rol_captura;
GRANT EXECUTE ON dbo.fn_ClaveBusqueda    TO rol_consulta;
GO

-- Verificación 1: palabras que genera un filtro
SELECT Clave FROM dbo.fn_PalabrasBusqueda(N'Gris  lona 10X14');

-- Verificación 2: el mismo filtro que usa la interfaz sobre Existencia total
DECLARE @f NVARCHAR(200) = N'gris lona';
SELECT TOP (20) v.Codigo, v.Producto, v.ExistenciaTotal
FROM dbo.vw_ExistenciaTotal v
WHERE NOT EXISTS (SELECT 1 FROM dbo.fn_PalabrasBusqueda(@f) w
                  WHERE CHARINDEX(w.Clave, CONCAT_WS(N'|', dbo.fn_ClaveBusqueda(v.Codigo),
                                                           dbo.fn_ClaveBusqueda(v.Producto))) = 0)
ORDER BY v.Producto;

-- Verificación 3: sin filtro (NULL) deben salir todos los productos activos
DECLARE @sinFiltro NVARCHAR(200) = NULL;
SELECT COUNT(*) AS ProductosSinFiltro
FROM dbo.vw_ExistenciaTotal v
WHERE NOT EXISTS (SELECT 1 FROM dbo.fn_PalabrasBusqueda(@sinFiltro) w
                  WHERE CHARINDEX(w.Clave, dbo.fn_ClaveBusqueda(v.Producto)) = 0);
GO
