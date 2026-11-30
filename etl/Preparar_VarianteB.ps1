#Requires -RunAsAdministrator
# Actividad 7: preparar el servidor para la variante B (SSIS)
# Uso: .\Preparar_VarianteB.ps1
#      .\Preparar_VarianteB.ps1 -Paquete "C:\Users\Raziel\source\repos\InventarioSSIS\InventarioSSIS\R2_Conteos_B.dtsx"
param([string]$Paquete)
$ErrorActionPreference = 'Stop'
$raiz = if ($env:INVENTARIOETL_RAIZ) { $env:INVENTARIOETL_RAIZ } else { 'C:\InventarioETL' }
$cuenta = "$env:COMPUTERNAME\svc_etl"

foreach ($c in 'Entrada\ConteosB', 'SSIS', 'Comparacion\Archivos', 'Comparacion\Resultados', 'Procesados', 'Errores') {
    $ruta = Join-Path $raiz $c
    New-Item -ItemType Directory -Force -Path $ruta | Out-Null
    & icacls $ruta /grant "$($cuenta):(OI)(CI)M" /Q | Out-Null
    Write-Host "Carpeta lista: $ruta"
}

$diseno = Join-Path $raiz 'SSIS\diseno_conteos.txt'
$lineas = @(
    "Codigo`tArea`tSeccion`tCantidad`tUsuario`tFechaConteo`tTipo`tMotivo",
    "B448M`tAlmacén`tEstante A1`t50`tfrazo`t2026-11-17`tCONTEO`t",
    "B448M`tAlmacén`tEstante A1`t-2`tfrazo`t2026-11-17`tAJUSTE`tMerma por humedad"
)
[System.IO.File]::WriteAllLines($diseno, $lineas, (New-Object System.Text.UTF8Encoding($true)))
Write-Host "Archivo de diseño: $diseno"

if ($Paquete) {
    if (-not (Test-Path -LiteralPath $Paquete)) { throw "No existe el paquete $Paquete" }
    $destino = Join-Path $raiz 'SSIS\R2_Conteos_B.dtsx'
    Copy-Item -LiteralPath $Paquete -Destination $destino -Force
    Write-Host "Paquete publicado en $destino" -ForegroundColor Green
}

$dtexec = Get-ChildItem 'C:\Program Files\Microsoft SQL Server\*\DTS\Binn\DTExec.exe' -ErrorAction SilentlyContinue |
          Sort-Object FullName -Descending | Select-Object -First 1
if ($dtexec) { Write-Host "DTExec: $($dtexec.FullName)" } else { Write-Warning 'No se encontró DTExec.exe: falta instalar Integration Services en el servidor.' }
$agente = Get-Service SQLSERVERAGENT -ErrorAction SilentlyContinue
if (-not $agente) { Write-Warning 'No se encontró el servicio SQLSERVERAGENT.' }
elseif ($agente.Status -ne 'Running') {
    Write-Warning "El Agente de SQL Server está $($agente.Status). Para iniciarlo y dejarlo automático:"
    Write-Host '  Set-Service SQLSERVERAGENT -StartupType Automatic; Start-Service SQLSERVERAGENT' -ForegroundColor Yellow
} else { Write-Host 'Agente de SQL Server: en ejecución.' }
