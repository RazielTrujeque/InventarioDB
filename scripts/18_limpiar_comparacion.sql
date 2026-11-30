-- Actividad 7: quitar del inventario las pruebas de comparación
-- Primero ejecútelo con @Ejecutar = 0 (vista previa); después con 1.
USE InventarioDB;
GO
SET XACT_ABORT ON;

DECLARE @Ejecutar BIT = 0;          -- 0 = solo mostrar, 1 = borrar

DECLARE @Lotes TABLE (LoteCargaID INT PRIMARY KEY);
INSERT INTO @Lotes
SELECT LoteCargaID FROM dbo.BitacoraETL WHERE NombreArchivo LIKE N'comparacion[_]%';

SELECT COUNT(*) AS Lotes,
       (SELECT COUNT(*) FROM dbo.Movimientos m JOIN @Lotes l ON l.LoteCargaID = m.LoteCargaID) AS Movimientos,
       (SELECT COUNT(*) FROM dbo.Rechazos r    JOIN @Lotes l ON l.LoteCargaID = r.LoteCargaID) AS Rechazos,
       (SELECT COUNT(DISTINCT CONCAT(m.ProductoID, N'-', m.SeccionID))
        FROM dbo.Movimientos m JOIN @Lotes l ON l.LoteCargaID = m.LoteCargaID
        WHERE m.SeccionID IS NOT NULL)                                         AS ExistenciasAfectadas
FROM @Lotes;

IF @Ejecutar = 0
BEGIN
    PRINT N'Vista previa: no se borró nada. Cambie @Ejecutar a 1 para borrar.';
    RETURN;
END;

DECLARE @Afectados TABLE (ProductoID INT, SeccionID INT, PRIMARY KEY (ProductoID, SeccionID));
INSERT INTO @Afectados
SELECT DISTINCT m.ProductoID, m.SeccionID
FROM dbo.Movimientos m JOIN @Lotes l ON l.LoteCargaID = m.LoteCargaID
WHERE m.SeccionID IS NOT NULL;

BEGIN TRANSACTION;

    -- El historial es inmutable: el disparador se apaga solo durante este borrado
    DISABLE TRIGGER trg_Movimientos_SoloAgregar ON dbo.Movimientos;
    DELETE m FROM dbo.Movimientos m JOIN @Lotes l ON l.LoteCargaID = m.LoteCargaID;
    ENABLE TRIGGER trg_Movimientos_SoloAgregar ON dbo.Movimientos;

    -- Existencia = suma de diferencias de los movimientos que quedan
    UPDATE e
    SET Cantidad = r.Total, FechaUltimaActualizacion = SYSDATETIME()
    FROM dbo.Existencias e
    JOIN @Afectados a ON a.ProductoID = e.ProductoID AND a.SeccionID = e.SeccionID
    CROSS APPLY (SELECT ISNULL(SUM(m.Diferencia), 0) AS Total
                 FROM dbo.Movimientos m
                 WHERE m.ProductoID = e.ProductoID AND m.SeccionID = e.SeccionID) r;

    -- Si ya no queda ningún movimiento de ese producto en esa sección, se quita el renglón
    DELETE e
    FROM dbo.Existencias e
    JOIN @Afectados a ON a.ProductoID = e.ProductoID AND a.SeccionID = e.SeccionID
    WHERE NOT EXISTS (SELECT 1 FROM dbo.Movimientos m
                      WHERE m.ProductoID = e.ProductoID AND m.SeccionID = e.SeccionID);

    DELETE r FROM dbo.Rechazos r            JOIN @Lotes l ON l.LoteCargaID = r.LoteCargaID;
    DELETE s FROM dbo.stg_Conteos s         JOIN @Lotes l ON l.LoteCargaID = s.LoteCargaID;
    IF OBJECT_ID(N'dbo.stg_ConteosValidosB', N'U') IS NOT NULL
        DELETE s FROM dbo.stg_ConteosValidosB s JOIN @Lotes l ON l.LoteCargaID = s.LoteCargaID;

    UPDATE b
    SET Mensaje = CONCAT(b.Mensaje, N' [Prueba de comparación: movimientos y rechazos eliminados el ',
                         FORMAT(SYSDATETIME(), 'dd/MM/yyyy HH:mm'), N'.]')
    FROM dbo.BitacoraETL b JOIN @Lotes l ON l.LoteCargaID = b.LoteCargaID
    WHERE b.Mensaje NOT LIKE N'%movimientos y rechazos eliminados%';

COMMIT TRANSACTION;

-- Verificación: no quedan movimientos de prueba y el disparador está activo
SELECT (SELECT COUNT(*) FROM dbo.Movimientos m JOIN @Lotes l ON l.LoteCargaID = m.LoteCargaID) AS MovimientosDePrueba,   -- 0
       (SELECT is_disabled FROM sys.triggers WHERE name = N'trg_Movimientos_SoloAgregar')          AS DisparadorDesactivado, -- 0
       (SELECT COUNT(*) FROM dbo.Existencias e
        WHERE e.Cantidad <> (SELECT ISNULL(SUM(m.Diferencia), 0) FROM dbo.Movimientos m
                             WHERE m.ProductoID = e.ProductoID AND m.SeccionID = e.SeccionID)) AS ExistenciasDescuadradas;  -- 0
GO
