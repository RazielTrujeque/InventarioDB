-- Actividad 8: reconstruir la base COMPLETA con un solo script
-- Ejecutar en SSMS con Consulta > Modo SQLCMD.
:setvar Carpeta "C:\InventarioDB_scripts\scripts"
-- Instancia donde se crea la base. localhost = instancia predeterminada (MSSQLSERVER) de este equipo.
-- Así se ejecuta ahí aunque la ventana de SSMS esté conectada a otra instancia (por ejemplo, la de CONTPAQi).
:setvar Servidor "localhost"
:on error exit
:connect $(Servidor)
IF @@SERVICENAME <> N'MSSQLSERVER' AND N'$(Servidor)' = N'localhost'
    RAISERROR(N'Conectado a una instancia inesperada; revise la variable Servidor.', 16, 1);
GO

PRINT N'==== 01 Base de datos';
:r "$(Carpeta)\01_crear_base_datos.sql"
PRINT N'==== 02 Tablas';
:r "$(Carpeta)\02_crear_tablas.sql"
PRINT N'==== 03 Funciones, vistas y procedimientos';
:r "$(Carpeta)\03_funciones_vistas_procedimientos.sql"
PRINT N'==== 04 Datos iniciales';
:r "$(Carpeta)\04_datos_iniciales.sql"
PRINT N'==== 05b Seguridad';
:r "$(Carpeta)\05b_seguridad.sql"
PRINT N'==== 07 Lotes del ETL';
:r "$(Carpeta)\07_etl_lotes.sql"
PRINT N'==== 08 Rutina 1';
:r "$(Carpeta)\08_rutina1_catalogo.sql"
PRINT N'==== 10 Rutina 2';
:r "$(Carpeta)\10_rutina2_conteos.sql"
PRINT N'==== 11 Rutinas 3 y 4';
:r "$(Carpeta)\11_rutinas3y4.sql"
PRINT N'==== 12 Buscador';
:r "$(Carpeta)\12_buscador_productos.sql"
PRINT N'==== 13 Filtro de consultas';
:r "$(Carpeta)\13_filtro_consultas.sql"
PRINT N'==== 14 Administración';
:r "$(Carpeta)\14_administracion.sql"
PRINT N'==== 15 Acceso desde la red';
:r "$(Carpeta)\15_acceso_red.sql"
PRINT N'==== 16 Costos y reportes';
:r "$(Carpeta)\16_costos_reportes.sql"
PRINT N'==== 17 Variante B (SSIS)';
:r "$(Carpeta)\17_variante_b_ssis.sql"
GO
PRINT N'==== Reconstrucción terminada. Ejecute 19_verificar_instalacion.sql (sin modo SQLCMD).';
GO
