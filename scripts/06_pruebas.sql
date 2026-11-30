-- Paso 6: Pruebas de la base de datos
USE InventarioDB;
GO
-- Ajuste previo: las tablas de preparación necesitan espacio para los campos rellenados con espacios
ALTER TABLE dbo.stg_Productos ALTER COLUMN Impuesto1     NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Productos ALTER COLUMN Precio1       NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Productos ALTER COLUMN Estatus       NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Productos ALTER COLUMN CostoEstandar NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Productos ALTER COLUMN FechaAlta     NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Conteos   ALTER COLUMN Cantidad      NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Conteos   ALTER COLUMN FechaConteo   NVARCHAR(100) NULL;
ALTER TABLE dbo.stg_Conteos   ALTER COLUMN Tipo          NVARCHAR(100) NULL;
GO
SET XACT_ABORT OFF;   -- para que un error controlado no cancele toda la prueba
SET NOCOUNT ON;
GO

-- PARTE A - Flujo normal y reglas de validación
DECLARE @Pruebas TABLE (Num INT, Prueba NVARCHAR(120), Esperado NVARCHAR(10),
                        Resultado NVARCHAR(30), Mensaje NVARCHAR(400));
DECLARE @Hoy    DATE = CONVERT(DATE, SYSDATETIME()),
        @Manana DATE = DATEADD(DAY, 1, CONVERT(DATE, SYSDATETIME()));

BEGIN TRANSACTION;

-- A.0 Catálogo con el formato real del sistema administrativo (campos con espacios de relleno).
INSERT INTO dbo.stg_Productos (Codigo, Nombre, Impuesto1, Precio1, Estatus, CostoEstandar, FechaAlta, NombreArchivo, FilaOrigen)
VALUES
 (N'000001                           ', N'CARGA Y DESCARGA DE MARCANCIAS  ( MANIOBRAS)                   ',
  N'                                8.00', N'                                0.00', N'                                   1',
  N'                                0.00', N'29/05/2025              ', N'prueba_catalogo.txt', 2),
 (N'0000010                          ', N'ASLANTE CRAF R-11   23" X 70.6  ( 135.06                       ',
  N'                               16.00', N'                                0.00', N'                                   1',
  N'                                0.00', N'11/06/2025              ', N'prueba_catalogo.txt', 3),
 (N'0000011                          ', N'ASLANTE R-11  24" X 70.6  (256p2)                              ',
  N'                                8.00', N'                                0.00', N'                                   1',
  N'                                0.00', N'02/07/2025              ', N'prueba_catalogo.txt', 4),
 (N'000006                           ', N'JGO DE EMPAQUES  94504-10028                                   ',
  N'                                8.00', N'                                0.00', N'                                   1',
  NULL, NULL, N'prueba_catalogo.txt', 5),                                    -- fila incompleta
 (N'0000099', N'PRODUCTO DADO DE BAJA (PRUEBA)', N'16.00', N'0.00', N'0', N'0.00', N'01/01/2025',
  N'prueba_catalogo.txt', 6);                                                -- Estatus 0 = inactivo

SELECT FilaOrigen,
       dbo.fn_NormalizarCodigo(Codigo)        AS Codigo,
       dbo.fn_LimpiarTexto(Nombre)            AS Nombre,
       dbo.fn_TextoADecimal(Impuesto1)        AS Impuesto1,
       dbo.fn_TextoADecimal(Precio1)          AS Precio1,
       CASE WHEN dbo.fn_LimpiarTexto(Estatus) = N'1' THEN 1 ELSE 0 END AS Activo,
       ISNULL(dbo.fn_TextoADecimal(CostoEstandar), 0) AS CostoEstandar,
       dbo.fn_TextoAFecha(FechaAlta)          AS FechaAltaOrigen
FROM dbo.stg_Productos
WHERE NombreArchivo = N'prueba_catalogo.txt'
ORDER BY FilaOrigen;

-- A.1 Alta de cada fila convertida (existencia inicial 0 + movimiento ALTA)
DECLARE @cCodigo NVARCHAR(100), @cNombre NVARCHAR(400), @cImpuesto DECIMAL(5,2), @cPrecio DECIMAL(18,4),
        @cActivo BIT, @cCosto DECIMAL(18,4), @cFecha DATE;
DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT Codigo, Nombre, dbo.fn_TextoADecimal(Impuesto1), dbo.fn_TextoADecimal(Precio1),
           CASE WHEN dbo.fn_LimpiarTexto(Estatus) = N'1' THEN 1 ELSE 0 END,
           dbo.fn_TextoADecimal(CostoEstandar), dbo.fn_TextoAFecha(FechaAlta)
    FROM dbo.stg_Productos
    WHERE NombreArchivo = N'prueba_catalogo.txt'
    ORDER BY FilaOrigen;
OPEN cur;
FETCH NEXT FROM cur INTO @cCodigo, @cNombre, @cImpuesto, @cPrecio, @cActivo, @cCosto, @cFecha;
WHILE @@FETCH_STATUS = 0
BEGIN
    EXEC dbo.usp_AltaProducto @Codigo = @cCodigo, @Nombre = @cNombre, @Impuesto1 = @cImpuesto,
         @Precio1 = @cPrecio, @Activo = @cActivo, @CostoEstandar = @cCosto, @FechaAltaOrigen = @cFecha;
    FETCH NEXT FROM cur INTO @cCodigo, @cNombre, @cImpuesto, @cPrecio, @cActivo, @cCosto, @cFecha;
END;
CLOSE cur;
DEALLOCATE cur;

-- Productos del ejemplo de la sección 3 (con unidad de medida conocida)
EXEC dbo.usp_AltaProducto @Codigo = N'B448M',    @Nombre = N'BARROTE 4x4x8 MEXICANO  ( 3 1/2 x 3 1/2 )', @UnidadMedida = N'PIEZA',        @CostoEstandar = 52;
EXEC dbo.usp_AltaProducto @Codigo = N'28',       @Nombre = N'P2 VIGA DOUGLAS FIR',                       @UnidadMedida = N'PIE CUADRADO', @CostoEstandar = 10.45;
EXEC dbo.usp_AltaProducto @Codigo = N'63--',     @Nombre = N'TRIPLAY PINO 5/8 B *C BRAZIL',              @UnidadMedida = N'PIEZA',        @CostoEstandar = 250.98;
EXEC dbo.usp_AltaProducto @Codigo = N'215',      @Nombre = N'TARUGO BIRCH 3/8" X 48"',                   @UnidadMedida = N'PIEZA',        @CostoEstandar = 7.22;
EXEC dbo.usp_AltaProducto @Codigo = N'1376****', @Nombre = N'LIJA DISCO 5 01376',                        @UnidadMedida = N'PIEZA',        @CostoEstandar = 5.48;

-- A.2 Ejemplo de acumulación del caso de estudio (B448M): 50 + 50 - 2 = 98
EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'CONTEO', 50, N'frazo', @Hoy;
EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante B1', N'CONTEO', 50, N'ljimenez', @Hoy;
EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'AJUSTE', -2, N'frazo', @Hoy, N'Dos piezas dañadas';

-- A.3 Otros casos válidos
EXEC dbo.usp_RegistrarMovimiento N'63--', N'Patio', N'Rack 1', N'CONTEO', 10,     N'frazo', @Hoy;  -- código con guiones
EXEC dbo.usp_RegistrarMovimiento N'28',   N'Patio', N'Rack 3', N'CONTEO', 120.5,  N'ljimenez', @Hoy;  -- pie cuadrado con decimales
EXEC dbo.usp_RegistrarMovimiento N'28',   N'Patio', N'Rack 3', N'AJUSTE', -20.25, N'ljimenez', @Hoy, N'Merma por humedad';
INSERT @Pruebas VALUES (0, N'Altas del catálogo real, conteos y ajustes válidos', N'ACEPTA', N'OK', N'Ver historial y existencias');

-- A.4 Casos inválidos: cada uno debe ser RECHAZADO
BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'CONTEO', -5, N'frazo', @Hoy;
    INSERT @Pruebas VALUES (1, N'Conteo con cantidad negativa', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (1, N'Conteo con cantidad negativa', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'AJUSTE', -1, N'frazo', @Hoy, NULL;
    INSERT @Pruebas VALUES (2, N'Ajuste sin motivo', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (2, N'Ajuste sin motivo', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'AJUSTE', -60, N'frazo', @Hoy, N'Prueba';
    INSERT @Pruebas VALUES (3, N'Ajuste que deja la sección en negativo (48 - 60)', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (3, N'Ajuste que deja la sección en negativo (48 - 60)', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Patio', N'Estante A1', N'CONTEO', 5, N'frazo', @Hoy;
    INSERT @Pruebas VALUES (4, N'Sección que no pertenece al área', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (4, N'Sección que no pertenece al área', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'CONTEO', 5, N'pgomez', @Hoy;
    INSERT @Pruebas VALUES (5, N'Usuario inexistente', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (5, N'Usuario inexistente', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'ZZZ999', N'Almacén', N'Estante A1', N'CONTEO', 5, N'frazo', @Hoy;
    INSERT @Pruebas VALUES (6, N'Código de producto inexistente', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (6, N'Código de producto inexistente', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'CONTEO', 1.5, N'frazo', @Hoy;
    INSERT @Pruebas VALUES (7, N'Decimales en un producto por PIEZA', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (7, N'Decimales en un producto por PIEZA', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'B448M', N'Almacén', N'Estante A1', N'CONTEO', 5, N'frazo', @Manana;
    INSERT @Pruebas VALUES (8, N'Fecha de conteo futura', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (8, N'Fecha de conteo futura', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

BEGIN TRY
    EXEC dbo.usp_AltaProducto N'63', N'TRIPLAY DUPLICADO', N'PIEZA', 1, 0;
    INSERT @Pruebas VALUES (9, N'Alta de un código que ya existe (63 = 63--)', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (9, N'Alta de un código que ya existe (63 = 63--)', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

-- Inserción directa saltándose el procedimiento: la restricción CHECK de la tabla la detiene
BEGIN TRY
    INSERT INTO dbo.Movimientos (ProductoID, SeccionID, TipoMovimiento, CantidadAnterior,
                                 CantidadNueva, Diferencia, Motivo, UsuarioID)
    SELECT p.ProductoID, s.SeccionID, 'AJUSTE', 48, 47, -1, NULL, u.UsuarioID
    FROM dbo.Productos p, dbo.Secciones s, dbo.Usuarios u
    WHERE p.Codigo = N'B448M' AND s.Nombre = N'Estante A1' AND u.NombreUsuario = N'frazo';
    INSERT @Pruebas VALUES (10, N'INSERT directo de un ajuste sin motivo', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (10, N'INSERT directo de un ajuste sin motivo', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

-- Ceros a la izquierda: 000001 y 0000010 deben existir como productos distintos
INSERT @Pruebas
SELECT 11, N'Ceros a la izquierda conservados (000001 y 0000010)', N'ACEPTA',
       CASE WHEN COUNT(*) = 2 THEN N'OK' ELSE N'FALLÓ' END, STRING_AGG(Codigo, N', ')
FROM dbo.Productos WHERE Codigo IN (N'000001', N'0000010');

-- Fila incompleta (sin costo ni fecha): se da de alta con costo 0 y fecha vacía
INSERT @Pruebas
SELECT 12, N'Fila sin costo ni fecha (000006)', N'ACEPTA',
       CASE WHEN COUNT(*) = 1 THEN N'OK' ELSE N'FALLÓ' END, N'Costo 0, FechaAltaOrigen NULL'
FROM dbo.Productos WHERE Codigo = N'000006' AND CostoEstandar = 0 AND FechaAltaOrigen IS NULL;

BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'0000099', N'Almacén', N'Estante A1', N'CONTEO', 5, N'frazo', @Hoy;
    INSERT @Pruebas VALUES (13, N'Conteo de un producto con Estatus 0 (inactivo)', N'RECHAZO', N'FALLÓ: se aceptó', NULL);
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (13, N'Conteo de un producto con Estatus 0 (inactivo)', N'RECHAZO', N'OK', ERROR_MESSAGE());
END CATCH;

-- Área y sección escritas sin acento y en otro formato de mayúsculas: deben reconocerse
BEGIN TRY
    EXEC dbo.usp_RegistrarMovimiento N'215', N'ALMACEN', N'estante b2', N'CONTEO', 3, N'frazo', @Hoy;
    INSERT @Pruebas VALUES (14, N'Área sin acento y en mayúsculas (ALMACEN / estante b2)', N'ACEPTA', N'OK', N'Se registró en Almacén / Estante B2');
END TRY
BEGIN CATCH
    INSERT @Pruebas VALUES (14, N'Área sin acento y en mayúsculas (ALMACEN / estante b2)', N'ACEPTA', N'FALLÓ: se rechazó', ERROR_MESSAGE());
END CATCH;

-- A.5 Resultados (antes de revertir)
SELECT Num, Prueba, Esperado, Resultado, Mensaje FROM @Pruebas ORDER BY Num;

SELECT Codigo, Area, Seccion, TipoMovimiento, CantidadAnterior, Diferencia, CantidadNueva,
       ExistenciaTotalProducto, Motivo, Usuario, FechaHoraMovimiento
FROM dbo.vw_HistorialMovimientos
WHERE Codigo = N'B448M'
ORDER BY MovimientoID;

SELECT * FROM dbo.vw_ExistenciaPorSeccion ORDER BY Codigo, Area, Seccion;
SELECT Codigo, Producto, UnidadMedida, ExistenciaTotal, ValorInventario, SeccionesRegistradas
FROM dbo.vw_ExistenciaTotal ORDER BY Codigo;
SELECT * FROM dbo.vw_ProductosSinConteo ORDER BY Codigo;
SELECT Codigo, CodigoOriginal, Nombre, UnidadMedida, Impuesto1, CostoEstandar, Activo, FechaAltaOrigen
FROM dbo.Productos ORDER BY Codigo;

ROLLBACK TRANSACTION;   -- se deshace todo: la base queda limpia
GO

-- PARTE B - El historial no se puede modificar ni borrar (disparadores)
DECLARE @Pid INT, @Msg NVARCHAR(400);
DECLARE @Resultados TABLE (Prueba NVARCHAR(80), Resultado NVARCHAR(30), Mensaje NVARCHAR(400));

-- B.1 UPDATE sobre Movimientos
BEGIN TRANSACTION;
EXEC dbo.usp_AltaProducto @Codigo = N'PRUEBA01', @Nombre = N'Producto de prueba', @UnidadMedida = N'PIEZA',
     @Usuario = N'rtrujeque', @ProductoID = @Pid OUTPUT;
BEGIN TRY
    UPDATE dbo.Movimientos SET Motivo = N'alterado' WHERE ProductoID = @Pid;
    INSERT @Resultados VALUES (N'UPDATE sobre el historial', N'FALLÓ: se permitió', NULL);
END TRY
BEGIN CATCH
    SET @Msg = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;   -- el disparador deja la transacción no confirmable
    INSERT @Resultados VALUES (N'UPDATE sobre el historial', N'OK: bloqueado', @Msg);
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

-- B.2 DELETE sobre Movimientos
BEGIN TRANSACTION;
EXEC dbo.usp_AltaProducto @Codigo = N'PRUEBA01', @Nombre = N'Producto de prueba', @UnidadMedida = N'PIEZA',
     @Usuario = N'rtrujeque', @ProductoID = @Pid OUTPUT;
BEGIN TRY
    DELETE FROM dbo.Movimientos WHERE ProductoID = @Pid;
    INSERT @Resultados VALUES (N'DELETE sobre el historial', N'FALLÓ: se permitió', NULL);
END TRY
BEGIN CATCH
    SET @Msg = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;   -- el disparador deja la transacción no confirmable
    INSERT @Resultados VALUES (N'DELETE sobre el historial', N'OK: bloqueado', @Msg);
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

-- B.3 INSERT directo con decimales en un producto por PIEZA
BEGIN TRANSACTION;
EXEC dbo.usp_AltaProducto @Codigo = N'PRUEBA01', @Nombre = N'Producto de prueba', @UnidadMedida = N'PIEZA',
     @Usuario = N'rtrujeque', @ProductoID = @Pid OUTPUT;
BEGIN TRY
    INSERT INTO dbo.Movimientos (ProductoID, SeccionID, TipoMovimiento, CantidadAnterior,
                                 CantidadNueva, Diferencia, UsuarioID)
    SELECT TOP (1) @Pid, s.SeccionID, 'CONTEO', 0, 1.5, 1.5, u.UsuarioID
    FROM dbo.Secciones s
    CROSS JOIN dbo.Usuarios u
    WHERE u.NombreUsuario = N'rtrujeque'
    ORDER BY s.SeccionID;
    INSERT @Resultados VALUES (N'INSERT directo de 1.5 piezas', N'FALLÓ: se permitió', NULL);
END TRY
BEGIN CATCH
    SET @Msg = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;   -- el disparador deja la transacción no confirmable
    INSERT @Resultados VALUES (N'INSERT directo de 1.5 piezas', N'OK: bloqueado', @Msg);
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

SELECT * FROM @Resultados;
GO

-- Comprobación final: la base quedó vacía (los catálogos se conservan)
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
SELECT (SELECT COUNT(*) FROM dbo.Productos)   AS Productos,
       (SELECT COUNT(*) FROM dbo.Movimientos) AS Movimientos,
       (SELECT COUNT(*) FROM dbo.Existencias) AS Existencias,
       (SELECT COUNT(*) FROM dbo.Usuarios)    AS Usuarios,
       (SELECT COUNT(*) FROM dbo.Secciones)   AS Secciones;
GO
