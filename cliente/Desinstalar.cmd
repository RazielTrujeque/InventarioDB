@echo off
title Desinstalar Inventario
echo.
echo  Se quitara la aplicacion Inventario de este usuario de Windows.
echo  Se conservan las copias de conteos y reportes en Documentos\Inventario.
echo.
choice /M " Desea continuar"
if errorlevel 2 goto fin
powershell -NoProfile -ExecutionPolicy Bypass -Command "Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $env:LOCALAPPDATA 'InventarioDB'), (Join-Path $env:APPDATA 'InventarioDB'); Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Inventario.lnk')"
echo.
echo  Listo: la aplicacion se quito de esta PC.
:fin
echo.
pause
