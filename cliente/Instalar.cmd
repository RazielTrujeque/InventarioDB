@echo off
setlocal
rem ==========================================================================
rem  Instalar o actualizar la aplicacion Inventario en esta PC (doble clic).
rem  Empaquetar_Cliente.ps1 pone aqui la IP del servidor donde se arma el zip:
set SERVIDOR=192.168.1.145
rem ==========================================================================
title Instalar Inventario
cd /d "%~dp0"
if not exist "%~dp0Instalar_Cliente.ps1" (
    echo.
    echo  Primero descomprima el ZIP: clic derecho ^> "Extraer todo..."
    echo  y luego de doble clic en Instalar.cmd dentro de la carpeta extraida.
    echo.
    pause
    exit /b 1
)
echo.
echo  Instalando la aplicacion Inventario  (servidor %SERVIDOR%)
echo  ---------------------------------------------------------
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Instalar_Cliente.ps1" -Servidor %SERVIDOR%
if errorlevel 1 (
    echo.
    echo  *** La instalacion NO termino. Tome una foto de esta ventana y enviela a sistemas. ***
) else (
    echo.
    echo  Listo. Abra el icono "Inventario" del escritorio e inicie sesion
    echo  con el usuario y contrasena que le dio el administrador.
)
echo.
pause
