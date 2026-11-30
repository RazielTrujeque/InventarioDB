-- Paso 4: Datos iniciales de los catálogos
USE InventarioDB;
GO

-- 4.1 Unidades de medida. SIN UNIDAD es para los productos del catálogo que aún no tienen unidad asignada.
MERGE dbo.UnidadesMedida AS d
USING (VALUES (N'PIEZA', 0),
              (N'PIE CUADRADO', 1),
              (N'SIN UNIDAD', 1)) AS o (UnidadMedida, PermiteDecimales)
   ON d.UnidadMedida = o.UnidadMedida
WHEN MATCHED THEN UPDATE SET PermiteDecimales = o.PermiteDecimales
WHEN NOT MATCHED THEN INSERT (UnidadMedida, PermiteDecimales) VALUES (o.UnidadMedida, o.PermiteDecimales);
GO

-- 4.2 Áreas
MERGE dbo.Areas AS d
USING (VALUES (N'Almacén'),
              (N'Patio')) AS o (Nombre)
   ON d.Nombre = o.Nombre
WHEN NOT MATCHED THEN INSERT (Nombre) VALUES (o.Nombre);
GO

-- 4.3 Secciones (cada una pertenece a un área)
MERGE dbo.Secciones AS d
USING (
    SELECT a.AreaID, v.Seccion
    FROM (VALUES (N'Almacén', N'Estante A1'),
                 (N'Almacén', N'Estante A2'),
                 (N'Almacén', N'Estante B1'),
                 (N'Almacén', N'Estante B2'),
                 (N'Patio',   N'Rack 1'),
                 (N'Patio',   N'Rack 2'),
                 (N'Patio',   N'Rack 3')) AS v (Area, Seccion)
    JOIN dbo.Areas a ON a.Nombre = v.Area
) AS o
   ON d.AreaID = o.AreaID AND d.Nombre = o.Seccion
WHEN NOT MATCHED THEN INSERT (AreaID, Nombre) VALUES (o.AreaID, o.Seccion);
GO

-- 4.4 Usuarios. sistema_etl es quien registra las ALTAS automáticas de la rutina 1.
MERGE dbo.Usuarios AS d
USING (VALUES (N'sistema_etl', N'Proceso automático ETL',        'SISTEMA'),
              (N'rtrujeque',   N'José Raziel Trujeque Castor',   'ADMINISTRADOR'),
              (N'frazo',       N'Fernando Razo',                 'CAPTURISTA'),
              (N'ljimenez',    N'Luis Jimenez',                  'CAPTURISTA')) AS o (NombreUsuario, NombreCompleto, Rol)
   ON d.NombreUsuario = o.NombreUsuario
WHEN MATCHED THEN UPDATE SET NombreCompleto = o.NombreCompleto, Rol = o.Rol
WHEN NOT MATCHED THEN INSERT (NombreUsuario, NombreCompleto, Rol) VALUES (o.NombreUsuario, o.NombreCompleto, o.Rol);
GO

-- Verificación
SELECT * FROM dbo.UnidadesMedida;

SELECT a.Nombre AS Area, s.SeccionID, s.Nombre AS Seccion
FROM dbo.Secciones s JOIN dbo.Areas a ON a.AreaID = s.AreaID
ORDER BY a.Nombre, s.Nombre;

SELECT UsuarioID, NombreUsuario, NombreCompleto, Rol, Activo FROM dbo.Usuarios;
GO
