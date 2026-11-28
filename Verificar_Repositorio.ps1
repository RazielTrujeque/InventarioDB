# Actividad 8: verificar el repositorio en cualquier equipo
# Uso: .\Verificar_Repositorio.ps1
#      .\Verificar_Repositorio.ps1 -Comparar
param([switch]$Comparar)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$raiz = (Get-Location).Path
$manifiesto = Join-Path $raiz 'MANIFIESTO_SHA256.txt'
function Get-Relativa([string]$Ruta) { $Ruta.Substring($raiz.Length + 1) }
$archivos = @(Get-ChildItem -Recurse -File | Where-Object {
    $_.FullName -notmatch '\\\.git\\' -and $_.FullName -notmatch '\\(bin|obj|\.vs)\\' -and
    $_.Name -ne 'MANIFIESTO_SHA256.txt' })

# 1. Sintaxis de PowerShell
Write-Host "`n== 1. Sintaxis de los scripts de PowerShell" -ForegroundColor Cyan
$sintaxis = foreach ($f in ($archivos | Where-Object Extension -eq '.ps1' | Sort-Object FullName)) {
    $tokens = $null; $errores = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errores)
    [pscustomobject]@{
        Script  = Get-Relativa $f.FullName
        Lineas  = (Get-Content -LiteralPath $f.FullName).Count
        Estado  = if ($errores.Count -eq 0) { 'OK' }
                  elseif ($errores[0].Message -match 'DSC') { 'OK (las palabras de DSC se validan en el servidor)' }
                  else { "ERROR: línea $($errores[0].Extent.StartLineNumber) $($errores[0].Message)" }
    }
}
$sintaxis | Format-Table -AutoSize | Out-Host
$malos = @($sintaxis | Where-Object { $_.Estado -notlike 'OK*' }).Count

# 2. Archivos que deben existir
Write-Host "== 2. Archivos que usan la reconstrucción y la guía de instalación" -ForegroundColor Cyan
$requeridos = New-Object System.Collections.Generic.List[string]
foreach ($l in (Get-Content (Join-Path $raiz 'scripts\00_reconstruir_base.sql'))) {
    if ($l -match '^:r\s+"\$\(Carpeta\)\\(.+?)"') { $requeridos.Add("scripts\$($Matches[1])") }
}
'scripts\05a_crear_cuenta_windows.ps1', 'scripts\15a_preparar_servidor_red.ps1', 'scripts\17b_trabajo_agente_ssis.sql',
'scripts\19_verificar_instalacion.sql', 'scripts\20a_respaldar_y_borrar.sql', 'scripts\20b_comparar_con_original.sql',
'scripts\20c_restaurar_original.sql', 'etl\Instalar_ETL.ps1', 'etl\Preparar_VarianteB.ps1',
'dsc\InventarioServidor_DSC.ps1', 'cliente\Empaquetar_Cliente.ps1', 'README.md' | ForEach-Object { $requeridos.Add($_) }
$faltan = @($requeridos | Where-Object { -not (Test-Path (Join-Path $raiz $_)) })
Write-Host ("{0} archivos requeridos, {1} presentes, {2} faltan" -f $requeridos.Count, ($requeridos.Count - $faltan.Count), $faltan.Count)
$faltan | ForEach-Object { Write-Host "  FALTA: $_" -ForegroundColor Red }
$paquete = Get-ChildItem (Join-Path $raiz 'ssis') -Filter 'R2_Conteos_B.dtsx' -Recurse -ErrorAction SilentlyContinue |
           Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } | Select-Object -First 1
if ($paquete) { Write-Host "Paquete SSIS: $(Get-Relativa $paquete.FullName)" }
else          { Write-Host 'Paquete SSIS: no está en esta copia (el proyecto de Visual Studio vive en el servidor, ssis\InventarioSSIS)' -ForegroundColor Yellow }

# 3. Manifiesto SHA-256
Write-Host "`n== 3. Huellas SHA-256 de los archivos" -ForegroundColor Cyan
$huellas = $archivos | Sort-Object FullName | ForEach-Object {
    [pscustomobject]@{ Ruta = Get-Relativa $_.FullName; Huella = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }
}
if ($Comparar) {
    if (-not (Test-Path $manifiesto)) { throw 'No existe MANIFIESTO_SHA256.txt para comparar.' }
    $guardado = @{}
    Get-Content $manifiesto | Where-Object { $_ -match '^[0-9A-F]{64}  ' } | ForEach-Object { $guardado[$_.Substring(66)] = $_.Substring(0, 64) }
    $iguales = @($huellas | Where-Object { $guardado[$_.Ruta] -eq $_.Huella }).Count
    $distintos = @($huellas | Where-Object { $guardado.ContainsKey($_.Ruta) -and $guardado[$_.Ruta] -ne $_.Huella })
    $nuevos = @($huellas | Where-Object { -not $guardado.ContainsKey($_.Ruta) })
    Write-Host "$iguales archivos idénticos al manifiesto, $($distintos.Count) distintos, $($nuevos.Count) que el manifiesto no tenía"
    $distintos | ForEach-Object { Write-Host "  DISTINTO: $($_.Ruta)" -ForegroundColor Yellow }
} else {
    $lineas = @("# InventarioDB - huellas SHA-256 de los archivos del repositorio",
                "# Generado el $(Get-Date -Format 'yyyy-MM-dd HH:mm') en $env:COMPUTERNAME",
                "# Comprobar en otro equipo: .\Verificar_Repositorio.ps1 -Comparar")
    $lineas += $huellas | ForEach-Object { "$($_.Huella)  $($_.Ruta)" }
    [System.IO.File]::WriteAllLines($manifiesto, $lineas, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "$($huellas.Count) archivos con su huella en MANIFIESTO_SHA256.txt"
}

# Resumen
Write-Host ''
if ($malos -eq 0 -and $faltan.Count -eq 0) {
    Write-Host "REPOSITORIO COMPLETO: $($sintaxis.Count) scripts de PowerShell sin errores de sintaxis y los $($requeridos.Count) archivos requeridos presentes." -ForegroundColor Green
} else {
    Write-Host "REVISAR: $malos script(s) con errores de sintaxis y $($faltan.Count) archivo(s) faltantes." -ForegroundColor Yellow
}
