-- Paso 2: Crear tablas, restricciones, disparadores e índices
USE InventarioDB;
GO

-- 2.1 Catálogos

-- Unidades de medida. PermiteDecimales controla la regla "PIEZA solo enteros".
CREATE TABLE dbo.UnidadesMedida (
    UnidadMedida      NVARCHAR(30) NOT NULL CONSTRAINT PK_UnidadesMedida PRIMARY KEY,
    PermiteDecimales  BIT          NOT NULL CONSTRAINT DF_UnidadesMedida_Dec DEFAULT (0)
);
GO

CREATE TABLE dbo.Areas (
    AreaID   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Areas PRIMARY KEY,
    Nombre   NVARCHAR(50)      NOT NULL CONSTRAINT UQ_Areas_Nombre UNIQUE,
    Activo   BIT               NOT NULL CONSTRAINT DF_Areas_Activo DEFAULT (1)
);
GO

CREATE TABLE dbo.Secciones (
    SeccionID INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Secciones PRIMARY KEY,
    AreaID    INT               NOT NULL CONSTRAINT FK_Secciones_Areas REFERENCES dbo.Areas (AreaID),
    Nombre    NVARCHAR(50)      NOT NULL,
    Activo    BIT               NOT NULL CONSTRAINT DF_Secciones_Activo DEFAULT (1),
    -- el mismo nombre de sección puede repetirse en áreas distintas, no dentro de la misma
    CONSTRAINT UQ_Secciones_Area_Nombre UNIQUE (AreaID, Nombre)
);
GO

CREATE TABLE dbo.Usuarios (
    UsuarioID      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Usuarios PRIMARY KEY,
    NombreUsuario  NVARCHAR(30)      NOT NULL CONSTRAINT UQ_Usuarios_NombreUsuario UNIQUE,
    NombreCompleto NVARCHAR(100)     NOT NULL,
    Rol            VARCHAR(15)       NOT NULL
        CONSTRAINT CK_Usuarios_Rol CHECK (Rol IN ('ADMINISTRADOR', 'SUPERVISOR', 'CAPTURISTA', 'SISTEMA')),
    Activo         BIT               NOT NULL CONSTRAINT DF_Usuarios_Activo DEFAULT (1),
    FechaAlta      DATETIME2(0)      NOT NULL CONSTRAINT DF_Usuarios_FechaAlta DEFAULT (SYSDATETIME())
);
GO

-- 2.2 Productos (catálogo extraído del sistema administrativo)
CREATE TABLE dbo.Productos (
    ProductoID      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Productos PRIMARY KEY,
    Codigo          NVARCHAR(30)      NOT NULL CONSTRAINT UQ_Productos_Codigo UNIQUE,  -- normalizado; conserva ceros a la izquierda
    CodigoOriginal  NVARCHAR(30)      NOT NULL,                                        -- tal como llegó (63--)
    Nombre          NVARCHAR(150)     NOT NULL,
    -- El catálogo exportado no trae unidad: el producto entra como SIN UNIDAD y se completa después
    UnidadMedida    NVARCHAR(30)      NOT NULL CONSTRAINT DF_Productos_Unidad DEFAULT (N'SIN UNIDAD')
        CONSTRAINT FK_Productos_UnidadesMedida REFERENCES dbo.UnidadesMedida (UnidadMedida),
    Impuesto1       DECIMAL(5,2)      NOT NULL CONSTRAINT DF_Productos_Impuesto DEFAULT (0),  -- % de IVA (8 o 16)
    CostoEstandar   DECIMAL(18,4)     NOT NULL CONSTRAINT DF_Productos_Costo  DEFAULT (0),
    Precio1         DECIMAL(18,4)     NOT NULL CONSTRAINT DF_Productos_Precio DEFAULT (0),
    Activo          BIT               NOT NULL CONSTRAINT DF_Productos_Activo DEFAULT (1),    -- Estatus 1 = activo
    FechaAltaOrigen DATE              NULL,      -- "Fecha de alta" en el sistema administrativo
    FechaAlta       DATETIME2(0)      NOT NULL CONSTRAINT DF_Productos_FechaAlta DEFAULT (SYSDATETIME()),  -- alta en InventarioDB
    UsuarioAltaID   INT               NOT NULL CONSTRAINT FK_Productos_Usuarios REFERENCES dbo.Usuarios (UsuarioID),
    FechaUltimaModificacion DATETIME2(0) NULL,
    CONSTRAINT CK_Productos_Codigo   CHECK (LEN(Codigo) > 0),
    CONSTRAINT CK_Productos_Impuesto CHECK (Impuesto1 BETWEEN 0 AND 100),
    CONSTRAINT CK_Productos_Costo    CHECK (CostoEstandar >= 0),
    CONSTRAINT CK_Productos_Precio   CHECK (Precio1 >= 0)
);
GO

-- 2.3 Existencias (estado actual por producto y sección)
CREATE TABLE dbo.Existencias (
    ProductoID  INT           NOT NULL CONSTRAINT FK_Existencias_Productos  REFERENCES dbo.Productos (ProductoID),
    SeccionID   INT           NOT NULL CONSTRAINT FK_Existencias_Secciones REFERENCES dbo.Secciones (SeccionID),
    Cantidad    DECIMAL(18,4) NOT NULL CONSTRAINT DF_Existencias_Cantidad DEFAULT (0),
    FechaUltimaActualizacion DATETIME2(0) NOT NULL CONSTRAINT DF_Existencias_Fecha DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_Existencias PRIMARY KEY (ProductoID, SeccionID),
    CONSTRAINT CK_Existencias_NoNegativa CHECK (Cantidad >= 0)
);
GO

-- 2.4 BitacoraETL (una fila por ejecución de cada rutina = un lote)
CREATE TABLE dbo.BitacoraETL (
    LoteCargaID     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_BitacoraETL PRIMARY KEY,
    Rutina          NVARCHAR(60)      NOT NULL,           -- R1-CATALOGO, R2-CONTEOS, R3-REPORTE, R4-RESPALDO
    Variante        CHAR(1)           NULL
        CONSTRAINT CK_Bitacora_Variante CHECK (Variante IN ('A', 'B')),   -- A = PowerShell/T-SQL, B = SSIS
    NombreArchivo   NVARCHAR(260)     NULL,
    HashArchivo     CHAR(64)          NULL,               -- SHA-256 del archivo (Get-FileHash)
    Inicio          DATETIME2(3)      NOT NULL CONSTRAINT DF_Bitacora_Inicio DEFAULT (SYSDATETIME()),
    Fin             DATETIME2(3)      NULL,
    DuracionMs      AS (DATEDIFF(MILLISECOND, Inicio, Fin)),   -- para comparar variantes (actividad 7)
    FilasLeidas     INT               NOT NULL CONSTRAINT DF_Bitacora_Leidas     DEFAULT (0),
    FilasCargadas   INT               NOT NULL CONSTRAINT DF_Bitacora_Cargadas   DEFAULT (0),
    FilasRechazadas INT               NOT NULL CONSTRAINT DF_Bitacora_Rechazadas DEFAULT (0),
    Estado          VARCHAR(15)       NOT NULL CONSTRAINT DF_Bitacora_Estado DEFAULT ('EN PROCESO')
        CONSTRAINT CK_Bitacora_Estado CHECK (Estado IN ('EN PROCESO', 'EXITOSO', 'CON RECHAZOS', 'FALLIDO', 'OMITIDO')),
    Mensaje         NVARCHAR(MAX)     NULL,
    EjecutadoPor    NVARCHAR(128)     NOT NULL CONSTRAINT DF_Bitacora_Usuario DEFAULT (ORIGINAL_LOGIN())
);
GO

-- Un archivo (mismo nombre y mismo contenido) solo puede cargarse con éxito una vez.
CREATE UNIQUE INDEX UX_Bitacora_ArchivoProcesado
    ON dbo.BitacoraETL (NombreArchivo, HashArchivo)
    WHERE HashArchivo IS NOT NULL AND Estado IN ('EXITOSO', 'CON RECHAZOS');
GO

-- 2.5 Movimientos (historial: solo se agregan filas)
CREATE TABLE dbo.Movimientos (
    MovimientoID      BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Movimientos PRIMARY KEY,
    ProductoID        INT           NOT NULL CONSTRAINT FK_Movimientos_Productos  REFERENCES dbo.Productos (ProductoID),
    SeccionID         INT           NULL     CONSTRAINT FK_Movimientos_Secciones REFERENCES dbo.Secciones (SeccionID),
    TipoMovimiento    VARCHAR(10)   NOT NULL,
    CantidadAnterior  DECIMAL(18,4) NOT NULL,
    CantidadNueva     DECIMAL(18,4) NOT NULL,
    Diferencia        DECIMAL(18,4) NOT NULL,
    Motivo            NVARCHAR(200) NULL,
    UsuarioID         INT           NOT NULL CONSTRAINT FK_Movimientos_Usuarios REFERENCES dbo.Usuarios (UsuarioID),
    FechaConteo       DATE          NULL,     -- fecha que viene en el archivo
    FechaHoraMovimiento DATETIME2(3) NOT NULL CONSTRAINT DF_Movimientos_Fecha DEFAULT (SYSDATETIME()),
    LoteCargaID       INT           NULL     CONSTRAINT FK_Movimientos_Bitacora REFERENCES dbo.BitacoraETL (LoteCargaID),

    CONSTRAINT CK_Mov_Tipo        CHECK (TipoMovimiento IN ('ALTA', 'CONTEO', 'AJUSTE')),
    -- ALTA no tiene sección; CONTEO y AJUSTE siempre tienen sección
    CONSTRAINT CK_Mov_Seccion     CHECK ((TipoMovimiento = 'ALTA' AND SeccionID IS NULL)
                                      OR (TipoMovimiento <> 'ALTA' AND SeccionID IS NOT NULL)),
    -- la existencia inicial de un producto es 0
    CONSTRAINT CK_Mov_Alta        CHECK (TipoMovimiento <> 'ALTA'
                                      OR (CantidadAnterior = 0 AND CantidadNueva = 0 AND Diferencia = 0)),
    -- las cuentas siempre cuadran: nueva = anterior + diferencia
    CONSTRAINT CK_Mov_Cuadre      CHECK (CantidadNueva = CantidadAnterior + Diferencia),
    CONSTRAINT CK_Mov_NoNegativa  CHECK (CantidadAnterior >= 0 AND CantidadNueva >= 0),
    -- un conteo suma lo contado (>= 0); un ajuste debe mover algo y llevar motivo
    CONSTRAINT CK_Mov_Conteo      CHECK (TipoMovimiento <> 'CONTEO' OR Diferencia >= 0),
    CONSTRAINT CK_Mov_Ajuste      CHECK (TipoMovimiento <> 'AJUSTE'
                                      OR (Diferencia <> 0 AND LEN(LTRIM(ISNULL(Motivo, N''))) > 0)),
    -- la fecha del conteo no puede ser futura
    CONSTRAINT CK_Mov_FechaConteo CHECK (FechaConteo <= CONVERT(DATE, FechaHoraMovimiento))
);
GO

-- Protección del historial: nadie (ni el administrador) puede modificar o borrar movimientos.
CREATE TRIGGER dbo.trg_Movimientos_SoloAgregar
ON dbo.Movimientos
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50001,
      N'El historial de Movimientos no se puede modificar ni borrar. Registre un AJUSTE.', 1;
END;
GO

-- Regla de unidad: los productos en PIEZA solo admiten cantidades enteras.
CREATE TRIGGER dbo.trg_Movimientos_ValidaUnidad
ON dbo.Movimientos
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.Productos      p ON p.ProductoID   = i.ProductoID
        JOIN dbo.UnidadesMedida u ON u.UnidadMedida = p.UnidadMedida
        WHERE u.PermiteDecimales = 0
          AND (i.Diferencia <> ROUND(i.Diferencia, 0) OR i.CantidadNueva <> ROUND(i.CantidadNueva, 0))
    )
        THROW 50002, N'Los productos con unidad PIEZA solo admiten cantidades enteras.', 1;
END;
GO

-- 2.6 Tablas de preparación (staging): reciben los archivos SIN transformar.
CREATE TABLE dbo.stg_Productos (
    StgID          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_Productos PRIMARY KEY,
    -- Columnas del catálogo exportado (TXT separado por tabuladores o Excel)
    Codigo         NVARCHAR(100) NULL,     -- "Código del producto" (texto: 000001 <> 1)
    Nombre         NVARCHAR(400) NULL,     -- "Nombre del producto"
    Impuesto1      NVARCHAR(100) NULL,     -- "Impuesto 1"
    Precio1        NVARCHAR(100) NULL,     -- "Precio 1"
    Estatus        NVARCHAR(100) NULL,     -- "Estatus" (1 = activo)
    CostoEstandar  NVARCHAR(100) NULL,     -- "Costo estándar"
    FechaAlta      NVARCHAR(100) NULL,     -- "Fecha de alta" (dd/mm/aaaa)
    Unidad         NVARCHAR(100) NULL,     -- opcional: solo si el archivo trae la unidad
    NombreArchivo  NVARCHAR(260) NULL,
    LoteCargaID    INT           NULL,
    FilaOrigen     INT           NULL      -- número de línea en el archivo
);
GO

CREATE TABLE dbo.stg_Conteos (
    StgID          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_Conteos PRIMARY KEY,
    Codigo         NVARCHAR(100) NULL,
    Area           NVARCHAR(100) NULL,
    Seccion        NVARCHAR(100) NULL,
    Cantidad       NVARCHAR(100) NULL,
    Usuario        NVARCHAR(100) NULL,
    FechaConteo    NVARCHAR(100) NULL,
    Tipo           NVARCHAR(100) NULL,
    Motivo         NVARCHAR(400) NULL,
    NombreArchivo  NVARCHAR(260) NULL,
    LoteCargaID    INT           NULL,
    FilaOrigen     INT           NULL
);
GO

-- 2.7 Rechazos (filas que no pasaron la validación, con su causa)
CREATE TABLE dbo.Rechazos (
    RechazoID      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Rechazos PRIMARY KEY,
    LoteCargaID    INT            NOT NULL CONSTRAINT FK_Rechazos_Bitacora REFERENCES dbo.BitacoraETL (LoteCargaID),
    Origen         VARCHAR(10)    NOT NULL
        CONSTRAINT CK_Rechazos_Origen CHECK (Origen IN ('CATALOGO', 'CONTEOS')),
    FilaOrigen     INT            NULL,
    DatosFila      NVARCHAR(MAX)  NULL,     -- la fila tal como llegó, para revisarla
    CausaRechazo   NVARCHAR(400)  NOT NULL,
    FechaRegistro  DATETIME2(0)   NOT NULL CONSTRAINT DF_Rechazos_Fecha DEFAULT (SYSDATETIME())
);
GO

-- 2.8 Índices para las consultas y reportes esperados
CREATE INDEX IX_Movimientos_Producto_Fecha
    ON dbo.Movimientos (ProductoID, FechaHoraMovimiento)
    INCLUDE (SeccionID, TipoMovimiento, CantidadAnterior, CantidadNueva, Diferencia, UsuarioID);
-- Movimientos del día (rutina 3)
CREATE INDEX IX_Movimientos_Fecha ON dbo.Movimientos (FechaHoraMovimiento);
-- Movimientos de un lote (trazabilidad)
CREATE INDEX IX_Movimientos_Lote  ON dbo.Movimientos (LoteCargaID) WHERE LoteCargaID IS NOT NULL;
-- Existencia por sección
CREATE INDEX IX_Existencias_Seccion ON dbo.Existencias (SeccionID) INCLUDE (Cantidad);
-- Preparación y rechazos por lote
CREATE INDEX IX_stg_Productos_Lote ON dbo.stg_Productos (LoteCargaID);
CREATE INDEX IX_stg_Conteos_Lote   ON dbo.stg_Conteos (LoteCargaID);
CREATE INDEX IX_Rechazos_Lote      ON dbo.Rechazos (LoteCargaID);
GO

-- Verificación: tablas creadas y número de columnas
SELECT t.name AS Tabla, COUNT(c.column_id) AS Columnas
FROM sys.tables t
JOIN sys.columns c ON c.object_id = t.object_id
GROUP BY t.name
ORDER BY t.name;
GO
