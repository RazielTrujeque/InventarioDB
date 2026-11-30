-- Paso 1: Crear la base de datos
USE master;
GO

-- Si la base ya existe, se detiene el script para no borrar datos por error.
IF DB_ID(N'InventarioDB') IS NOT NULL
BEGIN
    RAISERROR(N'InventarioDB ya existe. Ejecute 99_eliminar_base_datos.sql si desea recrearla.', 16, 1);
    SET NOEXEC ON;   -- los lotes siguientes no se ejecutan
END
GO

-- Se crea con las rutas por defecto de la instancia (las que se dejaron en la instalación)
CREATE DATABASE InventarioDB
    COLLATE Modern_Spanish_CI_AS;   -- español, sin distinguir mayúsculas, con acentos
GO

ALTER DATABASE InventarioDB SET RECOVERY SIMPLE;   -- la rutina 4 hace respaldos completos y diferenciales
ALTER DATABASE InventarioDB SET PAGE_VERIFY CHECKSUM;
ALTER DATABASE InventarioDB SET QUERY_STORE = ON;   -- historial de consultas (útil para comparar variantes ETL)
GO

-- El dueño de la base es sa, así no depende de la cuenta personal del administrador
ALTER AUTHORIZATION ON DATABASE::InventarioDB TO sa;
GO

SET NOEXEC OFF;
GO

-- Verificación
SELECT name            AS BaseDeDatos,
       collation_name  AS Intercalacion,
       recovery_model_desc AS ModeloRecuperacion,
       is_query_store_on   AS QueryStore,
       create_date     AS FechaCreacion
FROM sys.databases
WHERE name = N'InventarioDB';
GO
