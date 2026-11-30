#Requires -RunAsAdministrator
# Aplica en el SERVIDOR la nueva interfaz de Control de Inventario.
# Antes: extraiga este zip sobre C:\InventarioDB_scripts (reemplazando archivos).
# No toca la base de datos, las tareas programadas ni CONTPAQi.
$ErrorActionPreference = 'Stop'
$repo    = 'C:\InventarioDB_scripts'
$scripts = 'C:\InventarioETL\Scripts'

# 1. Quitar la marca de "descargado de internet" y copiar los scripts nuevos (igual que el repositorio, para el DSC)
Get-ChildItem $repo -Recurse -File | Unblock-File
robocopy "$repo\etl" $scripts /E /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy falló (código $LASTEXITCODE)." }
Write-Host "Scripts actualizados en $scripts"

# 2. Lanzador Inventario.exe (abre sin la ventana negra) y acceso directo con el icono nuevo
$lanzador = & "$scripts\Crear_Lanzador.ps1" -Carpeta $scripts
$icono = Join-Path $scripts 'Inventario.ico'
$wsh = New-Object -ComObject WScript.Shell
$acceso = $wsh.CreateShortcut((Join-Path $env:PUBLIC 'Desktop\Inventario.lnk'))
if ($lanzador) {
    $acceso.TargetPath = $lanzador
    $acceso.Arguments = ''
} else {
    $acceso.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $acceso.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scripts\InventarioApp.ps1`""
}
$acceso.WorkingDirectory = $scripts
$acceso.IconLocation = if (Test-Path $icono) { "$icono,0" } else { "$env:SystemRoot\System32\imageres.dll,165" }
$acceso.Description = 'Control de Inventario: catálogo, captura de conteos y consulta'
$acceso.Save()
Write-Host 'Acceso directo "Inventario" actualizado en el escritorio.'

# 3. Instalador para las terminales (ya trae la IP de la sucursal)
& "$repo\cliente\Empaquetar_Cliente.ps1"

# 4. Comprobar la configuración DSC, si este servidor tiene una aplicada
try {
    $dsc = (Test-DscConfiguration -Detailed -ErrorAction Stop).InDesiredState
    Write-Host "`nDSC (debe decir True): $dsc"
} catch {
    Write-Host "`nDSC: este servidor no tiene configuración DSC aplicada (no afecta a la interfaz)." -ForegroundColor Yellow
}
