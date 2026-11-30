# Armar Inventario_Cliente.zip (instalador para las PCs de la red)
$ErrorActionPreference = 'Stop'
$repo   = Split-Path $PSScriptRoot -Parent
$tmp    = Join-Path $env:TEMP 'Inventario_Cliente'
$zip    = Join-Path $PSScriptRoot 'Inventario_Cliente.zip'
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $tmp | Out-Null
'InventarioApp.ps1', 'ETL_Comun.ps1', 'Instalar_Cliente.ps1', 'Crear_Lanzador.ps1', 'Inventario.ico' |
    ForEach-Object { Copy-Item (Join-Path $repo "etl\$_") $tmp }
'Instalar.cmd', 'Desinstalar.cmd', 'LEEME.txt' | ForEach-Object { Copy-Item (Join-Path $PSScriptRoot $_) $tmp }
Compress-Archive -Path $tmp -DestinationPath $zip -Force
Remove-Item $tmp -Recurse -Force
Write-Host "Listo: $zip" -ForegroundColor Green
