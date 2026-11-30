# Armar Inventario_Cliente.zip (instalador para las PCs de la red)
# Se ejecuta EN EL SERVIDOR: el zip queda apuntando a la IP de este servidor, así sirve igual en la matriz
# y en cada sucursal sin editar Instalar.cmd. Para otra dirección: .\Empaquetar_Cliente.ps1 -Servidor 192.168.x.x
param([string]$Servidor = '')
$ErrorActionPreference = 'Stop'
$repo   = Split-Path $PSScriptRoot -Parent
$tmp    = Join-Path $env:TEMP 'Inventario_Cliente'
$zip    = Join-Path $PSScriptRoot 'Inventario_Cliente.zip'

if (-not $Servidor) {
    # IP de la tarjeta de red que tiene puerta de enlace (la red del negocio)
    $Servidor = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
                ForEach-Object { $_.IPv4Address.IPAddress } | Select-Object -First 1
    if (-not $Servidor) { throw 'No se pudo detectar la IP de este servidor. Indíquela con -Servidor 192.168.x.x' }
}

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $tmp | Out-Null
'InventarioApp.ps1', 'ETL_Comun.ps1', 'Instalar_Cliente.ps1', 'Crear_Lanzador.ps1', 'Inventario.ico' |
    ForEach-Object { Copy-Item (Join-Path $repo "etl\$_") $tmp }
'Desinstalar.cmd', 'LEEME.txt' | ForEach-Object { Copy-Item (Join-Path $PSScriptRoot $_) $tmp }
# Instalar.cmd con la dirección de este servidor (el archivo del repositorio no se modifica)
$cmd = (Get-Content (Join-Path $PSScriptRoot 'Instalar.cmd')) -replace '^set SERVIDOR=.*$', "set SERVIDOR=$Servidor"
Set-Content -Path (Join-Path $tmp 'Instalar.cmd') -Value $cmd -Encoding Ascii
Compress-Archive -Path $tmp -DestinationPath $zip -Force
Remove-Item $tmp -Recurse -Force
Write-Host "Listo: $zip  (servidor $Servidor)" -ForegroundColor Green
