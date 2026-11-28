# Actividad 8: crear el repositorio Git del proyecto
# Uso: .\Iniciar_Repositorio.ps1
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'No se encontró git. Instale Git for Windows y abra una ventana nueva de PowerShell.' }
if (Test-Path '.git') {
    # Ya existía: se guardan los cambios nuevos y la etiqueta actividad-8 pasa a esta versión
    $ErrorActionPreference = 'Continue'
    git add -A
    git commit -q -m 'Actividad 8: versión final para la entrega'
    git tag -f -a actividad-8 -m 'Actividad 8: reproducibilidad (versión final)' | Out-Null
    git log --oneline --decorate
    Write-Host 'Repositorio actualizado.' -ForegroundColor Green
    return
}

$nombre = Read-Host 'Su nombre para los commits (ej. José Raziel Trujeque Castor)'
$correo = Read-Host 'Su correo para los commits'

# git escribe avisos normales en la salida de error: no deben detener el script
$ErrorActionPreference = 'Continue'
git init -b main | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'git init falló.' }
git config user.name  $nombre
git config user.email $correo
git config core.autocrlf true       # los scripts se guardan igual sin importar el editor

function Save-Actividad([string]$Mensaje, [string]$Etiqueta, [string[]]$Rutas) {
    $existentes = @($Rutas | Where-Object { Test-Path $_ })
    if ($existentes.Count -eq 0) { return }
    git add -- $existentes
    git commit -q -m $Mensaje
    if ($LASTEXITCODE -ne 0) { throw "Falló el commit: $Mensaje" }
    if ($Etiqueta) { git tag -a $Etiqueta -m $Mensaje }
    Write-Host "  $Mensaje" -ForegroundColor Green
}

Write-Host 'Creando el historial por actividad...'
Save-Actividad 'Actividad 5: base de datos InventarioDB (tablas, funciones, procedimientos, seguridad y pruebas)' 'actividad-5' @(
    '.gitignore', 'scripts\01_crear_base_datos.sql', 'scripts\02_crear_tablas.sql', 'scripts\03_funciones_vistas_procedimientos.sql',
    'scripts\04_datos_iniciales.sql', 'scripts\05a_crear_cuenta_windows.ps1', 'scripts\05b_seguridad.sql', 'scripts\06_pruebas.sql',
    'scripts\98_reiniciar_datos.sql', 'scripts\99_eliminar_base_datos.sql')
Save-Actividad 'Actividad 6: cuatro rutinas automatizadas (variante A: PowerShell y T-SQL) e interfaz de captura' 'actividad-6' @(
    'scripts\07_etl_lotes.sql', 'scripts\08_rutina1_catalogo.sql', 'scripts\09_verificar_rutinas.sql', 'scripts\10_rutina2_conteos.sql',
    'scripts\11_rutinas3y4.sql', 'scripts\12_buscador_productos.sql', 'etl\ETL_Comun.ps1', 'etl\Instalar_ETL.ps1',
    'etl\R1_CargarCatalogo.ps1', 'etl\R2_CargarConteos.ps1', 'etl\R3_Reportes.ps1', 'etl\R4_RespaldoMantenimiento.ps1',
    'etl\InventarioApp.ps1', 'pruebas')
Save-Actividad 'Interfaz: filtros, administración, acceso desde la red con login por persona, reportes y costos' $null @(
    'scripts\13_filtro_consultas.sql', 'scripts\14_administracion.sql', 'scripts\15_acceso_red.sql',
    'scripts\15a_preparar_servidor_red.ps1', 'scripts\16_costos_reportes.sql', 'etl\Instalar_Cliente.ps1', 'cliente')
Save-Actividad 'Actividad 7: variante B (SSIS) y comparación de variantes' 'actividad-7' @(
    'scripts\17_variante_b_ssis.sql', 'scripts\17b_trabajo_agente_ssis.sql', 'scripts\18_limpiar_comparacion.sql',
    'etl\Preparar_VarianteB.ps1', 'etl\Generar_PruebasComparacion.ps1', 'etl\Comparar_Variantes.ps1', 'ssis')
Save-Actividad 'Actividad 8: reproducibilidad (reconstrucción, verificación, DSC y documentación)' 'actividad-8' @('.')

Write-Host ''
git log --oneline --decorate
Write-Host ''
git status --short
Write-Host "Repositorio listo en $PSScriptRoot" -ForegroundColor Green
