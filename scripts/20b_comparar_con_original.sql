-- Actividad 8, prueba de reconstrucción, PASO 2 de 3
USE master;
GO
DECLARE @Archivo NVARCHAR(260) = N'C:\InventarioETL\Respaldos\InventarioDB_antes_reproducibilidad.bak';

IF DB_ID(N'InventarioDB_Original') IS NULL
BEGIN
    -- Nombres lógicos de los archivos del respaldo (msdb los guarda al respaldar);
    DECLARE @Datos NVARCHAR(260) = CAST(SERVERPROPERTY('InstanceDefaultDataPath') AS NVARCHAR(260)),
            @Log   NVARCHAR(260) = CAST(SERVERPROPERTY('InstanceDefaultLogPath') AS NVARCHAR(260)),
            @Mover NVARCHAR(MAX);
    SELECT @Mover = STRING_AGG(CAST(N'MOVE N''' + f.logical_name + N''' TO N''' + IIF(f.file_type = 'L', @Log, @Datos)
                               + N'InventarioDB_Original_' + f.logical_name + IIF(f.file_type = 'L', N'.ldf', N'.mdf') + N'''' AS NVARCHAR(MAX)), N', ')
    FROM msdb.dbo.backupfile f
    WHERE f.backup_set_id = (SELECT MAX(b.backup_set_id)
                             FROM msdb.dbo.backupset b JOIN msdb.dbo.backupmediafamily mf ON mf.media_set_id = b.media_set_id
                             WHERE b.database_name = N'InventarioDB' AND mf.physical_device_name = @Archivo);
    IF @Mover IS NULL THROW 50801, N'No se encontró en msdb el respaldo del paso 1 (20a_respaldar_y_borrar.sql).', 1;

    EXEC (N'RESTORE DATABASE InventarioDB_Original FROM DISK = N''' + @Archivo + N''' WITH ' + @Mover + N', CHECKSUM, RECOVERY;');
    PRINT N'Copia de la base original restaurada como InventarioDB_Original.';
END;
GO

/* Firma de cada objeto en las dos bases ------------------------------------- */
SELECT CAST(N'Módulo' AS NVARCHAR(20)) AS Clase, CAST(SCHEMA_NAME(o.schema_id) + N'.' + o.name AS NVARCHAR(400)) AS Objeto,
       CAST(HASHBYTES('SHA2_256', REPLACE(REPLACE(m.definition, NCHAR(13), N''), NCHAR(10), N'')) AS VARBINARY(32)) AS Firma
INTO #Reconstruida
FROM InventarioDB.sys.sql_modules m JOIN InventarioDB.sys.objects o ON o.object_id = m.object_id
WHERE o.is_ms_shipped = 0;

INSERT INTO #Reconstruida
SELECT N'Columna', SCHEMA_NAME(o.schema_id) + N'.' + o.name + N'.' + c.name,
       HASHBYTES('SHA2_256', CONCAT(TYPE_NAME(c.user_type_id), N'(', c.max_length, N',', c.precision, N',', c.scale, N')',
                 c.is_nullable, c.is_identity, c.is_computed,
                 ROW_NUMBER() OVER (PARTITION BY c.object_id ORDER BY c.column_id)))
FROM InventarioDB.sys.columns c JOIN InventarioDB.sys.objects o ON o.object_id = c.object_id
WHERE o.type = 'U' AND o.is_ms_shipped = 0;

INSERT INTO #Reconstruida
SELECT N'Índice', o.name + N'.' + i.name,
       HASHBYTES('SHA2_256', CONCAT(i.type_desc, i.is_unique, i.filter_definition,
                 (SELECT STRING_AGG(CONCAT(ic.key_ordinal, ic.is_included_column, cc.name), N',') WITHIN GROUP (ORDER BY ic.index_column_id)
                  FROM InventarioDB.sys.index_columns ic
                  JOIN InventarioDB.sys.columns cc ON cc.object_id = ic.object_id AND cc.column_id = ic.column_id
                  WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id)))
FROM InventarioDB.sys.indexes i JOIN InventarioDB.sys.objects o ON o.object_id = i.object_id
WHERE o.type = 'U' AND o.is_ms_shipped = 0 AND i.type > 0 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0;

SELECT CAST(N'Módulo' AS NVARCHAR(20)) AS Clase, CAST(SCHEMA_NAME(o.schema_id) + N'.' + o.name AS NVARCHAR(400)) AS Objeto,
       CAST(HASHBYTES('SHA2_256', REPLACE(REPLACE(m.definition, NCHAR(13), N''), NCHAR(10), N'')) AS VARBINARY(32)) AS Firma
INTO #Original
FROM InventarioDB_Original.sys.sql_modules m JOIN InventarioDB_Original.sys.objects o ON o.object_id = m.object_id
WHERE o.is_ms_shipped = 0;

INSERT INTO #Original
SELECT N'Columna', SCHEMA_NAME(o.schema_id) + N'.' + o.name + N'.' + c.name,
       HASHBYTES('SHA2_256', CONCAT(TYPE_NAME(c.user_type_id), N'(', c.max_length, N',', c.precision, N',', c.scale, N')',
                 c.is_nullable, c.is_identity, c.is_computed,
                 ROW_NUMBER() OVER (PARTITION BY c.object_id ORDER BY c.column_id)))
FROM InventarioDB_Original.sys.columns c JOIN InventarioDB_Original.sys.objects o ON o.object_id = c.object_id
WHERE o.type = 'U' AND o.is_ms_shipped = 0;

INSERT INTO #Original
SELECT N'Índice', o.name + N'.' + i.name,
       HASHBYTES('SHA2_256', CONCAT(i.type_desc, i.is_unique, i.filter_definition,
                 (SELECT STRING_AGG(CONCAT(ic.key_ordinal, ic.is_included_column, cc.name), N',') WITHIN GROUP (ORDER BY ic.index_column_id)
                  FROM InventarioDB_Original.sys.index_columns ic
                  JOIN InventarioDB_Original.sys.columns cc ON cc.object_id = ic.object_id AND cc.column_id = ic.column_id
                  WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id)))
FROM InventarioDB_Original.sys.indexes i JOIN InventarioDB_Original.sys.objects o ON o.object_id = i.object_id
WHERE o.type = 'U' AND o.is_ms_shipped = 0 AND i.type > 0 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0;

/* Comparación ------------------------------------------------------------- */
SELECT COALESCE(r.Clase, o.Clase) AS Clase, COALESCE(r.Objeto, o.Objeto) AS Objeto,
       CASE WHEN o.Objeto IS NULL THEN 'SOLO EN LA RECONSTRUIDA'
            WHEN r.Objeto IS NULL THEN 'SOLO EN LA ORIGINAL'
            WHEN r.Firma = o.Firma THEN 'IGUAL'
            ELSE 'DIFERENTE' END AS Resultado
INTO #Comparacion
FROM #Reconstruida r
FULL JOIN #Original o ON o.Clase = r.Clase AND o.Objeto = r.Objeto;

-- Resumen: lo ideal es que todo salga IGUAL
SELECT Clase, Resultado, COUNT(*) AS Objetos
FROM #Comparacion GROUP BY Clase, Resultado ORDER BY Clase, Resultado;

-- Detalle de lo que no es igual (debe salir vacío)
SELECT Clase, Objeto, Resultado FROM #Comparacion WHERE Resultado <> 'IGUAL' ORDER BY Clase, Objeto;

-- Datos: la reconstruida solo tiene los catálogos iniciales; la original, los datos reales
SELECT N'Original' AS Base, (SELECT COUNT(*) FROM InventarioDB_Original.dbo.Productos) AS Productos,
       (SELECT COUNT(*) FROM InventarioDB_Original.dbo.Movimientos) AS Movimientos,
       (SELECT COUNT(*) FROM InventarioDB_Original.dbo.Usuarios) AS Usuarios,
       (SELECT COUNT(*) FROM InventarioDB_Original.dbo.Secciones) AS Secciones
UNION ALL
SELECT N'Reconstruida', (SELECT COUNT(*) FROM InventarioDB.dbo.Productos), (SELECT COUNT(*) FROM InventarioDB.dbo.Movimientos),
       (SELECT COUNT(*) FROM InventarioDB.dbo.Usuarios), (SELECT COUNT(*) FROM InventarioDB.dbo.Secciones);

DROP TABLE #Reconstruida, #Original, #Comparacion;
GO
