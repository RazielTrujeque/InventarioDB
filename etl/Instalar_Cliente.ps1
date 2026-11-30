# Instalar la aplicación Inventario en otra PC de la red
param([Parameter(Mandatory = $true)][string]$Servidor)
$ErrorActionPreference = 'Stop'

# 1. Programa en %LOCALAPPDATA%\InventarioDB (si ya estaba, se actualiza)
$destino = Join-Path $env:LOCALAPPDATA 'InventarioDB'
$actualizacion = Test-Path (Join-Path $destino 'InventarioApp.ps1')
New-Item -ItemType Directory -Force -Path $destino | Out-Null
foreach ($archivo in 'InventarioApp.ps1', 'ETL_Comun.ps1') {
    $origen = Join-Path $PSScriptRoot $archivo
    if (-not (Test-Path $origen)) { throw "Falta $archivo junto a este instalador." }
    Copy-Item $origen $destino -Force
    Unblock-File (Join-Path $destino $archivo)          # quita la marca de "descargado de internet"
}
# Icono y lanzador (opcionales: sin ellos la aplicación funciona igual)
foreach ($archivo in 'Inventario.ico', 'Crear_Lanzador.ps1') {
    $origen = Join-Path $PSScriptRoot $archivo
    if (Test-Path $origen) {
        Copy-Item $origen $destino -Force
        Unblock-File (Join-Path $destino $archivo)
    }
}
if ($actualizacion) { Write-Host "Programa ACTUALIZADO en $destino" } else { Write-Host "Programa instalado en $destino" }

# 2. Configuración de conexión (sin contraseñas): %APPDATA%\InventarioDB\conexion.json
$carpetaCfg = Join-Path $env:APPDATA 'InventarioDB'
New-Item -ItemType Directory -Force -Path $carpetaCfg | Out-Null
$archivoCfg = Join-Path $carpetaCfg 'conexion.json'
$usuarioAnterior = ''
try { if (Test-Path $archivoCfg) { $usuarioAnterior = [string](Get-Content $archivoCfg -Raw | ConvertFrom-Json).Usuario } } catch { }
[ordered]@{ Servidor = $Servidor; Usuario = $usuarioAnterior; UsarWindows = $false } | ConvertTo-Json |
    Set-Content $archivoCfg -Encoding UTF8
Write-Host "Servidor configurado: $Servidor"

# 3. Acceso directo en el escritorio del usuario
#    Con Inventario.exe la aplicación abre sin la ventana negra de PowerShell
$lanzador = $null
$creador = Join-Path $destino 'Crear_Lanzador.ps1'
if (Test-Path $creador) { $lanzador = & $creador -Carpeta $destino }
$icono = Join-Path $destino 'Inventario.ico'
$wsh = New-Object -ComObject WScript.Shell
$acceso = $wsh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Inventario.lnk'))
if ($lanzador) {
    $acceso.TargetPath = $lanzador
    $acceso.Arguments = ''
} else {
    $acceso.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $acceso.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$destino\InventarioApp.ps1`""
}
$acceso.WorkingDirectory = $destino
$acceso.IconLocation = if (Test-Path $icono) { "$icono,0" } else { "$env:SystemRoot\System32\imageres.dll,165" }
$acceso.Description = 'Control de Inventario: captura de conteos y consulta'
$acceso.Save()
Write-Host 'Acceso directo "Inventario" creado en el escritorio.'

# 4. Prueba de red hasta SQL Server
Write-Host "`nProbando conexión con $Servidor en el puerto 1433..."
$prueba = Test-NetConnection -ComputerName $Servidor -Port 1433 -WarningAction SilentlyContinue
if ($prueba.TcpTestSucceeded) {
    Write-Host "OK: el servidor responde ($($prueba.RemoteAddress))." -ForegroundColor Green
} else {
    Write-Warning "No hubo respuesta de $Servidor en el puerto 1433. Revise:"
    Write-Host '  - que el servidor esté encendido y en la misma red;'
    Write-Host '  - que en el servidor se haya ejecutado 15a_preparar_servidor_red.ps1;'
    Write-Host '  - que la red del servidor esté como Privada;'
    Write-Host '  - si el nombre no se resuelve, vuelva a instalar usando la IP del servidor.'
}
