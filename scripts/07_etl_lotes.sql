-- Actividad 6: Procedimientos comunes de las rutinas ETL
USE InventarioDB;
GO

CREATE OR ALTER PROCEDURE dbo.usp_IniciarLote
    @Rutina        NVARCHAR(60),
    @Variante      CHAR(1)       = NULL,
    @NombreArchivo NVARCHAR(260) = NULL,
    @HashArchivo   CHAR(64)      = NULL,
    @LoteCargaID   INT           OUTPUT,
    @YaProcesado   BIT           OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @YaProcesado = 0;

    -- Mismo nombre y mismo contenido ya cargados con éxito: no se vuelve a cargar
    IF @HashArchivo IS NOT NULL
       AND EXISTS (SELECT 1 FROM dbo.BitacoraETL
                   WHERE NombreArchivo = @NombreArchivo
                     AND HashArchivo   = @HashArchivo
                     AND Estado IN ('EXITOSO', 'CON RECHAZOS'))
    BEGIN
        SET @YaProcesado = 1;
        INSERT INTO dbo.BitacoraETL (Rutina, Variante, NombreArchivo, HashArchivo, Fin, Estado, Mensaje)
        VALUES (@Rutina, @Variante, @NombreArchivo, @HashArchivo, SYSDATETIME(), 'OMITIDO',
                N'El archivo ya se había procesado (mismo nombre y contenido); no se cargó de nuevo.');
        SET @LoteCargaID = SCOPE_IDENTITY();
        RETURN;
    END;

    INSERT INTO dbo.BitacoraETL (Rutina, Variante, NombreArchivo, HashArchivo)
    VALUES (@Rutina, @Variante, @NombreArchivo, @HashArchivo);
    SET @LoteCargaID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_FinalizarLote
    @LoteCargaID     INT,
    @Estado          VARCHAR(15),
    @Mensaje         NVARCHAR(MAX) = NULL,
    @FilasLeidas     INT           = NULL,
    @FilasCargadas   INT           = NULL,
    @FilasRechazadas INT           = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.BitacoraETL
    SET Fin             = SYSDATETIME(),
        Estado          = @Estado,
        Mensaje         = ISNULL(@Mensaje, Mensaje),
        FilasLeidas     = ISNULL(@FilasLeidas, FilasLeidas),
        FilasCargadas   = ISNULL(@FilasCargadas, FilasCargadas),
        FilasRechazadas = ISNULL(@FilasRechazadas, FilasRechazadas)
    WHERE LoteCargaID = @LoteCargaID;
END;
GO

-- Verificación
SELECT name AS Procedimiento, create_date AS Creado
FROM sys.procedures
WHERE name IN (N'usp_IniciarLote', N'usp_FinalizarLote');
GO
