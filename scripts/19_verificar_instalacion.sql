-- Actividad 8: verificar que la instalación está completa
USE InventarioDB;
GO
DROP TABLE IF EXISTS #Objetos, #Indices;   -- por si quedó de una ejecución anterior
GO
SET NOCOUNT ON;

/* 1. Objetos esperados ------------------------------------------------------ */
DECLARE @Esperados TABLE (Script NVARCHAR(3), Tipo NVARCHAR(20), Nombre NVARCHAR(128));
INSERT INTO @Esperados (Script, Tipo, Nombre) VALUES
    (N'02', N'Tabla', N'dbo.UnidadesMedida'),
    (N'02', N'Tabla', N'dbo.Areas'),
    (N'02', N'Tabla', N'dbo.Secciones'),
    (N'02', N'Tabla', N'dbo.Usuarios'),
    (N'02', N'Tabla', N'dbo.Productos'),
    (N'02', N'Tabla', N'dbo.Existencias'),
    (N'02', N'Tabla', N'dbo.BitacoraETL'),
    (N'02', N'Índice', N'UX_Bitacora_ArchivoProcesado'),
    (N'02', N'Tabla', N'dbo.Movimientos'),
    (N'02', N'Disparador', N'dbo.trg_Movimientos_SoloAgregar'),
    (N'02', N'Disparador', N'dbo.trg_Movimientos_ValidaUnidad'),
    (N'02', N'Tabla', N'dbo.stg_Productos'),
    (N'02', N'Tabla', N'dbo.stg_Conteos'),
    (N'02', N'Tabla', N'dbo.Rechazos'),
    (N'02', N'Índice', N'IX_Movimientos_Producto_Fecha'),
    (N'02', N'Índice', N'IX_Movimientos_Fecha'),
    (N'02', N'Índice', N'IX_Movimientos_Lote'),
    (N'02', N'Índice', N'IX_Existencias_Seccion'),
    (N'02', N'Índice', N'IX_stg_Productos_Lote'),
    (N'02', N'Índice', N'IX_stg_Conteos_Lote'),
    (N'02', N'Índice', N'IX_Rechazos_Lote'),
    (N'03', N'Función', N'dbo.fn_LimpiarTexto'),
    (N'03', N'Función', N'dbo.fn_NormalizarCodigo'),
    (N'03', N'Función', N'dbo.fn_TextoADecimal'),
    (N'03', N'Función', N'dbo.fn_TextoAFecha'),
    (N'03', N'Vista', N'dbo.vw_ExistenciaPorSeccion'),
    (N'03', N'Vista', N'dbo.vw_ExistenciaTotal'),
    (N'03', N'Vista', N'dbo.vw_HistorialMovimientos'),
    (N'03', N'Vista', N'dbo.vw_ProductosSinConteo'),
    (N'03', N'Vista', N'dbo.vw_Rechazos'),
    (N'03', N'Procedimiento', N'dbo.usp_AltaProducto'),
    (N'03', N'Procedimiento', N'dbo.usp_RegistrarMovimiento'),
    (N'05b', N'Rol', N'rol_etl'),
    (N'05b', N'Rol', N'rol_consulta'),
    (N'07', N'Procedimiento', N'dbo.usp_IniciarLote'),
    (N'07', N'Procedimiento', N'dbo.usp_FinalizarLote'),
    (N'08', N'Procedimiento', N'dbo.usp_CargarCatalogo'),
    (N'10', N'Procedimiento', N'dbo.usp_CargarConteos'),
    (N'10', N'Rol', N'rol_captura'),
    (N'11', N'Procedimiento', N'dbo.usp_ReporteMovimientosDia'),
    (N'11', N'Procedimiento', N'dbo.usp_RespaldarBase'),
    (N'11', N'Procedimiento', N'dbo.usp_MantenimientoETL'),
    (N'11', N'Procedimiento', N'dbo.usp_RevisarBitacora'),
    (N'12', N'Función', N'dbo.fn_ClaveBusqueda'),
    (N'12', N'Procedimiento', N'dbo.usp_BuscarProductos'),
    (N'13', N'Función', N'dbo.fn_PalabrasBusqueda'),
    (N'14', N'Tabla', N'dbo.AuditoriaCatalogos'),
    (N'14', N'Índice', N'IX_Auditoria_Fecha'),
    (N'14', N'Tabla', N'dbo.AccesosRed'),
    (N'14', N'Función', N'dbo.fn_UsuarioSesion'),
    (N'14', N'Función', N'dbo.fn_ResponsableValido'),
    (N'14', N'Procedimiento', N'dbo.usp_GuardarProducto'),
    (N'14', N'Procedimiento', N'dbo.usp_GuardarUnidad'),
    (N'14', N'Procedimiento', N'dbo.usp_GuardarUsuario'),
    (N'14', N'Procedimiento', N'dbo.usp_GuardarArea'),
    (N'14', N'Procedimiento', N'dbo.usp_GuardarSeccion'),
    (N'14', N'Rol', N'rol_administracion'),
    (N'15', N'Tipo de tabla', N'dbo.tt_Conteos'),
    (N'15', N'Tipo de tabla', N'dbo.tt_Productos'),
    (N'15', N'Procedimiento', N'dbo.usp_RecibirConteos'),
    (N'15', N'Procedimiento', N'dbo.usp_RecibirCatalogo'),
    (N'15', N'Procedimiento', N'dbo.usp_CambiarMiContrasena'),
    (N'15', N'Procedimiento', N'dbo.usp_GuardarAcceso'),
    (N'16', N'Tabla', N'dbo.HistorialCostos'),
    (N'16', N'Índice', N'IX_HistorialCostos_Producto'),
    (N'16', N'Índice', N'IX_HistorialCostos_Fecha'),
    (N'16', N'Vista', N'dbo.vw_InventarioValorizado'),
    (N'16', N'Vista', N'dbo.vw_ExistenciaValorizadaSeccion'),
    (N'16', N'Tipo de tabla', N'dbo.tt_Costos'),
    (N'16', N'Procedimiento', N'dbo.usp_GuardarCostos'),
    (N'17', N'Función', N'dbo.fn_ClaveNombreB'),
    (N'17', N'Vista', N'dbo.vw_LookupProductosB'),
    (N'17', N'Vista', N'dbo.vw_LookupSeccionesB'),
    (N'17', N'Vista', N'dbo.vw_LookupUsuariosB'),
    (N'17', N'Tabla', N'dbo.stg_ConteosValidosB'),
    (N'17', N'Índice', N'IX_stg_ConteosValidosB_Lote'),
    (N'17', N'Procedimiento', N'dbo.usp_AplicarConteosB'),
    (N'17', N'Procedimiento', N'dbo.usp_FallarLoteB');

SELECT e.Script, e.Tipo, e.Nombre,
       CASE WHEN CASE e.Tipo
                    WHEN N'Rol'           THEN DATABASE_PRINCIPAL_ID(e.Nombre)
                    WHEN N'Tipo de tabla' THEN TYPE_ID(e.Nombre)
                    WHEN N'Índice'        THEN (SELECT TOP (1) i.index_id FROM sys.indexes i WHERE i.name = e.Nombre)
                    ELSE OBJECT_ID(e.Nombre) END IS NOT NULL
            THEN 'OK' ELSE 'FALTA' END AS Estado
INTO #Objetos
FROM @Esperados e;

SELECT Estado, COUNT(*) AS Objetos FROM #Objetos GROUP BY Estado;      -- debe salir solo OK
SELECT Script, Tipo, Nombre FROM #Objetos WHERE Estado = 'FALTA' ORDER BY Script, Nombre;  -- debe salir vacío

/* 2. Objetos que ningún script crea (cambios hechos a mano) ------------------- */
SELECT SCHEMA_NAME(o.schema_id) + N'.' + o.name AS ObjetoNoDocumentado, o.type_desc AS Tipo, o.create_date AS Creado
FROM sys.objects o
WHERE o.is_ms_shipped = 0
  AND o.type IN ('U', 'V', 'P', 'FN', 'IF', 'TF', 'TR')
  AND SCHEMA_NAME(o.schema_id) + N'.' + o.name NOT IN (SELECT Nombre FROM @Esperados)
ORDER BY o.name;                                                       -- debe salir vacío

/* 3. Seguridad, Agente y datos iniciales ------------------------------------- */
DECLARE @svc sysname = CAST(SERVERPROPERTY('MachineName') AS sysname) + N'\svc_etl';
-- 1 = se instaló la variante B (SSIS y Agente). En Express no existe el Agente, así que vale 0.
-- Si instala solo la variante A en otra edición, cámbielo a 0.
DECLARE @ConVarianteB BIT = CASE WHEN CAST(SERVERPROPERTY('EngineEdition') AS INT) = 4 THEN 0 ELSE 1 END;
SELECT Revision,
       CASE WHEN Aplica = 0 THEN 'NO APLICA (solo variante A)' WHEN Cumple = 1 THEN 'OK' ELSE 'FALTA' END AS Estado
FROM (SELECT Revision, Cumple,
             CASE WHEN Revision IN (N'Credencial cred_svc_etl', N'Proxy Proxy_ETL con subsistema SSIS',
                                    N'Trabajo del Agente de la variante B') THEN @ConVarianteB ELSE 1 END AS Aplica
      FROM (VALUES
    (N'Login de Windows ' + @svc,                       CASE WHEN SUSER_ID(@svc) IS NOT NULL THEN 1 ELSE 0 END),
    (N'Usuario svc_etl en el rol rol_etl',               IS_ROLEMEMBER(N'rol_etl', N'svc_etl')),
    (N'Modo de autenticación mixto',                     CASE WHEN SERVERPROPERTY('IsIntegratedSecurityOnly') = 0 THEN 1 ELSE 0 END),
    (N'Disparador trg_Movimientos_SoloAgregar activo',   CASE WHEN EXISTS (SELECT 1 FROM sys.triggers WHERE name = N'trg_Movimientos_SoloAgregar' AND is_disabled = 0) THEN 1 ELSE 0 END),
    (N'usp_GuardarAcceso firmado con certificado',       CASE WHEN EXISTS (SELECT 1 FROM sys.crypt_properties WHERE major_id = OBJECT_ID(N'dbo.usp_GuardarAcceso')) THEN 1 ELSE 0 END),
    (N'Login del certificado con ALTER ANY LOGIN',       CASE WHEN EXISTS (SELECT 1 FROM sys.server_permissions p JOIN sys.server_principals s ON s.principal_id = p.grantee_principal_id
                                                                          WHERE s.name = N'login_InventarioAccesos' AND p.permission_name = N'ALTER ANY LOGIN') THEN 1 ELSE 0 END),
    (N'Credencial cred_svc_etl',                         CASE WHEN EXISTS (SELECT 1 FROM sys.credentials WHERE name = N'cred_svc_etl') THEN 1 ELSE 0 END),
    (N'Proxy Proxy_ETL con subsistema SSIS',             CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysproxies p JOIN msdb.dbo.sysproxysubsystem ps ON ps.proxy_id = p.proxy_id
                                                                          JOIN msdb.dbo.syssubsystems s ON s.subsystem_id = ps.subsystem_id
                                                                          WHERE p.name = N'Proxy_ETL' AND s.subsystem = N'SSIS') THEN 1 ELSE 0 END),
    (N'Trabajo del Agente de la variante B',             CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'InventarioETL - R2 Variante B (SSIS)' AND enabled = 1) THEN 1 ELSE 0 END),
    (N'Unidades de medida (3)',                          CASE WHEN (SELECT COUNT(*) FROM dbo.UnidadesMedida) >= 3 THEN 1 ELSE 0 END),
    (N'Áreas y secciones iniciales',                     CASE WHEN (SELECT COUNT(*) FROM dbo.Secciones) >= 7 THEN 1 ELSE 0 END),
    (N'Usuario sistema_etl y un ADMINISTRADOR activo',   CASE WHEN EXISTS (SELECT 1 FROM dbo.Usuarios WHERE NombreUsuario = N'sistema_etl')
                                                               AND EXISTS (SELECT 1 FROM dbo.Usuarios WHERE Rol = 'ADMINISTRADOR' AND Activo = 1) THEN 1 ELSE 0 END)
) AS r0 (Revision, Cumple)) AS r;

/* 4. Huella de la estructura ------------------------------------------------- */
-- Se usan solo definiciones y columnas (no nombres generados por el sistema ni fechas)
DECLARE @Modulos NVARCHAR(MAX), @Columnas NVARCHAR(MAX), @Indices NVARCHAR(MAX);

SELECT @Modulos = STRING_AGG(CAST(SCHEMA_NAME(o.schema_id) + N'.' + o.name + N':' +
                             REPLACE(REPLACE(m.definition, NCHAR(13), N''), NCHAR(10), N'') AS NVARCHAR(MAX)), N'|')
                  WITHIN GROUP (ORDER BY SCHEMA_NAME(o.schema_id), o.name)
FROM sys.sql_modules m JOIN sys.objects o ON o.object_id = m.object_id
WHERE o.is_ms_shipped = 0;

SELECT @Columnas = STRING_AGG(CAST(CONCAT(OBJECT_SCHEMA_NAME(c.object_id), N'.', OBJECT_NAME(c.object_id), N'.', c.name, N':',
                              TYPE_NAME(c.user_type_id), N'(', c.max_length, N',', c.precision, N',', c.scale, N')',
                              IIF(c.is_nullable = 1, N'N', N'NN'), IIF(c.is_identity = 1, N'I', N''),
                              IIF(c.is_computed = 1, N'C', N'')) AS NVARCHAR(MAX)), N'|')
                  WITHIN GROUP (ORDER BY OBJECT_SCHEMA_NAME(c.object_id), OBJECT_NAME(c.object_id), c.column_id)
FROM sys.columns c JOIN sys.objects o ON o.object_id = c.object_id
WHERE o.type = 'U' AND o.is_ms_shipped = 0;

SELECT OBJECT_NAME(i.object_id) COLLATE DATABASE_DEFAULT AS Tabla,
       i.name COLLATE DATABASE_DEFAULT AS Indice,
       i.type_desc COLLATE DATABASE_DEFAULT AS Tipo,          -- type_desc usa la intercalación interna de SQL Server
       i.is_unique AS Unico,
       ISNULL(i.filter_definition, N'') COLLATE DATABASE_DEFAULT AS Filtro,
       (SELECT STRING_AGG(CONCAT(COL_NAME(ic.object_id, ic.column_id), IIF(ic.is_included_column = 1, N'+', N'')), N',')
               WITHIN GROUP (ORDER BY ic.is_included_column, ic.key_ordinal, ic.column_id)
        FROM sys.index_columns ic WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id) COLLATE DATABASE_DEFAULT AS Columnas
INTO #Indices
FROM sys.indexes i JOIN sys.objects o ON o.object_id = i.object_id
WHERE o.type = 'U' AND o.is_ms_shipped = 0 AND i.type > 0 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0;

SELECT @Indices = STRING_AGG(CAST(CONCAT(Tabla, N'.', Indice, N':', Tipo, IIF(Unico = 1, N' UNIQUE', N''), N' ',
                                         Filtro, N' (', Columnas, N')') AS NVARCHAR(MAX)), N'|')
                  WITHIN GROUP (ORDER BY Tabla, Indice)
FROM #Indices;

SELECT Parte, Elementos, CONVERT(CHAR(64), HASHBYTES('SHA2_256', Texto), 2) AS HuellaSHA256
FROM (VALUES
    (N'1. Vistas, funciones, procedimientos y disparadores',
        (SELECT COUNT(*) FROM sys.sql_modules m JOIN sys.objects o ON o.object_id = m.object_id WHERE o.is_ms_shipped = 0), @Modulos),
    (N'2. Columnas de las tablas',
        (SELECT COUNT(*) FROM sys.columns c JOIN sys.objects o ON o.object_id = c.object_id WHERE o.type = 'U' AND o.is_ms_shipped = 0), @Columnas),
    (N'3. Índices', (SELECT COUNT(*) FROM #Indices), @Indices),
    (N'TOTAL (estructura completa)', NULL, CONCAT(@Modulos, N'#', @Columnas, N'#', @Indices))
) AS h (Parte, Elementos, Texto);

DROP TABLE #Objetos, #Indices;
GO
