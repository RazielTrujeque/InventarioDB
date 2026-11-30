-- Actividad 6, Rutinas 3 y 4
USE InventarioDB;
GO

-- Rutina 3
CREATE OR ALTER PROCEDURE dbo.usp_ReporteMovimientosDia
    @Fecha DATE
AS
BEGIN
    SET NOCOUNT ON;
    SELECT MovimientoID, Codigo, Producto, Area, Seccion, TipoMovimiento,
           CantidadAnterior, Diferencia, CantidadNueva, ExistenciaTotalProducto,
           Motivo, Usuario, FechaConteo, FechaHoraMovimiento, LoteCargaID
    FROM dbo.vw_HistorialMovimientos
    WHERE FechaHoraMovimiento >= @Fecha
      AND FechaHoraMovimiento <  DATEADD(DAY, 1, @Fecha)
    ORDER BY MovimientoID;
END;
GO

-- Rutina 4
CREATE OR ALTER PROCEDURE dbo.usp_RespaldarBase
    @Tipo        VARCHAR(12)   = 'AUTO',     -- AUTO, COMPLETO o DIFERENCIAL
    @Carpeta     NVARCHAR(260),
    @Archivo     NVARCHAR(400) = NULL OUTPUT,
    @TipoUsado   VARCHAR(12)   = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    -- AUTO: diferencial si hubo un respaldo completo exitoso en los últimos 6 días; si no, completo
    SET @TipoUsado = UPPER(@Tipo);
    IF @TipoUsado = 'AUTO'
        SET @TipoUsado = CASE WHEN EXISTS (
                                  SELECT 1 FROM dbo.BitacoraETL
                                  WHERE Rutina = N'R4-RESPALDO' AND Estado = 'EXITOSO'
                                    AND Mensaje LIKE N'Respaldo COMPLETO%'
                                    AND Inicio >= DATEADD(DAY, -6, SYSDATETIME()))
                              THEN 'DIFERENCIAL' ELSE 'COMPLETO' END;
    IF @TipoUsado NOT IN ('COMPLETO', 'DIFERENCIAL')
        THROW 50040, N'Tipo de respaldo inválido: use AUTO, COMPLETO o DIFERENCIAL.', 1;

    SET @Archivo = CONCAT(@Carpeta, CASE WHEN RIGHT(@Carpeta, 1) = N'\' THEN N'' ELSE N'\' END,
                          N'InventarioDB_', @TipoUsado, N'_', FORMAT(SYSDATETIME(), 'yyyyMMdd_HHmmss'), N'.bak');

    -- La edición Express no admite respaldos comprimidos (EngineEdition = 4): ahí se respalda sin COMPRESSION
    DECLARE @Nombre NVARCHAR(128) = CASE @TipoUsado WHEN 'COMPLETO' THEN N'InventarioDB - respaldo completo (rutina 4)'
                                                     ELSE N'InventarioDB - respaldo diferencial (rutina 4)' END,
            @sql    NVARCHAR(MAX) = N'BACKUP DATABASE InventarioDB TO DISK = @Archivo WITH '
                                  + CASE @TipoUsado WHEN 'DIFERENCIAL' THEN N'DIFFERENTIAL, ' ELSE N'' END
                                  + N'INIT, CHECKSUM, '
                                  + CASE WHEN CAST(SERVERPROPERTY('EngineEdition') AS INT) = 4 THEN N'' ELSE N'COMPRESSION, ' END
                                  + N'NAME = @Nombre;';
    EXEC sys.sp_executesql @sql, N'@Archivo NVARCHAR(400), @Nombre NVARCHAR(128)', @Archivo = @Archivo, @Nombre = @Nombre;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_MantenimientoETL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Catalogo INT, @Conteos INT, @Abandonados INT;

    -- Lotes que se quedaron "EN PROCESO" más de un día (la rutina se interrumpió)
    UPDATE dbo.BitacoraETL
    SET Estado = 'FALLIDO', Fin = SYSDATETIME(),
        Mensaje = CONCAT(ISNULL(Mensaje + N' ', N''), N'Cerrado por la rutina 4: el lote quedó abandonado en proceso.')
    WHERE Estado = 'EN PROCESO' AND Inicio < DATEADD(DAY, -1, SYSDATETIME());
    SET @Abandonados = @@ROWCOUNT;

    -- Preparación: se borran las filas de lotes ya cerrados (los rechazos guardan su fila original)
    DELETE s FROM dbo.stg_Productos s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.BitacoraETL b
                      WHERE b.LoteCargaID = s.LoteCargaID AND b.Estado = 'EN PROCESO');
    SET @Catalogo = @@ROWCOUNT;

    DELETE s FROM dbo.stg_Conteos s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.BitacoraETL b
                      WHERE b.LoteCargaID = s.LoteCargaID AND b.Estado = 'EN PROCESO');
    SET @Conteos = @@ROWCOUNT;

    SELECT @Catalogo AS FilasCatalogo, @Conteos AS FilasConteos, @Abandonados AS LotesAbandonados;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RevisarBitacora
    @Dias INT = 7
AS
BEGIN
    SET NOCOUNT ON;
    SELECT LoteCargaID, Rutina, Variante, NombreArchivo, Estado, FilasLeidas, FilasCargadas,
           FilasRechazadas, Mensaje, Inicio, Fin
    FROM dbo.BitacoraETL
    WHERE Inicio >= DATEADD(DAY, -@Dias, SYSDATETIME())
      AND Estado IN ('FALLIDO', 'CON RECHAZOS', 'OMITIDO')
    ORDER BY LoteCargaID;
END;
GO

-- Permiso de respaldo para la cuenta del ETL
IF IS_ROLEMEMBER(N'db_backupoperator', N'svc_etl') = 0
    ALTER ROLE db_backupoperator ADD MEMBER svc_etl;
GO

-- Verificación
SELECT name AS Procedimiento, create_date AS Creado
FROM sys.procedures
WHERE name IN (N'usp_ReporteMovimientosDia', N'usp_RespaldarBase', N'usp_MantenimientoETL', N'usp_RevisarBitacora')
ORDER BY name;

SELECT IS_ROLEMEMBER(N'db_backupoperator', N'svc_etl') AS SvcEtlPuedeRespaldar;
GO
