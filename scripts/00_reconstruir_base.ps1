# Actividad 8: reconstruir InventarioDB sin SSMS (alternativa a 00_reconstruir_base.sql)
# Ejecuta los mismos scripts, en el mismo orden, en la instancia indicada (por defecto localhost = MSSQLSERVER).
# Se detiene en el primer error. No usa contrasenas: entra con su usuario de Windows.
#
# Uso (PowerShell, desde la carpeta scripts):
#    .\00_reconstruir_base.ps1
param(
    [string]$Servidor = 'localhost',
    [string]$InstanciaEsperada = 'MSSQLSERVER',
    [string]$Carpeta = $PSScriptRoot
)
$ErrorActionPreference = 'Stop'

$scripts = '01_crear_base_datos.sql', '02_crear_tablas.sql', '03_funciones_vistas_procedimientos.sql',
           '04_datos_iniciales.sql', '05b_seguridad.sql', '07_etl_lotes.sql', '08_rutina1_catalogo.sql',
           '10_rutina2_conteos.sql', '11_rutinas3y4.sql', '12_buscador_productos.sql', '13_filtro_consultas.sql',
           '14_administracion.sql', '15_acceso_red.sql', '16_costos_reportes.sql', '17_variante_b_ssis.sql'

# 1. Que existan todos los archivos
$faltan = @($scripts | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Carpeta $_)) })
if ($faltan.Count -gt 0) { throw "Faltan en ${Carpeta}: $($faltan -join ', ')" }

# 2. Conexion y comprobaciones de seguridad
$cadena = "Server=$Servidor;Database=master;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;Application Name=Reconstruir_InventarioDB"
$cn = New-Object System.Data.SqlClient.SqlConnection $cadena
$cn.add_InfoMessage({ param($s, $e) foreach ($m in $e.Errors) { Write-Host "    $($m.Message)" -ForegroundColor DarkGray } })
$cn.Open()
$cmd = $cn.CreateCommand()
$cmd.CommandTimeout = 600

$cmd.CommandText = 'SELECT @@SERVICENAME'
$instancia = [string]$cmd.ExecuteScalar()
if ($instancia -ne $InstanciaEsperada) {
    $cn.Close()
    throw "Conectado a la instancia '$instancia', no a '$InstanciaEsperada'. No se ejecuto nada."
}
$cmd.CommandText = "SELECT DB_ID(N'InventarioDB')"
if (-not [Convert]::IsDBNull($cmd.ExecuteScalar())) {
    $cn.Close()
    throw 'InventarioDB ya existe en esta instancia. No se ejecuto nada (use 99_eliminar_base_datos.sql si desea recrearla).'
}
Write-Host "Instancia: $Servidor ($instancia)" -ForegroundColor Cyan

# 3. Ejecutar cada script, lote por lote (separados por GO)
$separador = New-Object System.Text.RegularExpressions.Regex('^\s*GO\s*(?:--.*)?$',
    ([System.Text.RegularExpressions.RegexOptions]::Multiline -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase))
foreach ($s in $scripts) {
    Write-Host "==== $s" -ForegroundColor Cyan
    $texto = [System.IO.File]::ReadAllText((Join-Path $Carpeta $s), [System.Text.Encoding]::UTF8)
    $lotes = $separador.Split($texto)
    $n = 0
    foreach ($lote in $lotes) {
        if ($null -eq $lote -or $lote.Trim() -eq '' -or $lote -match '^\s*--[^\r\n]*$') { continue }
        $n++
        $cmd.CommandText = $lote
        try {
            [void]$cmd.ExecuteNonQuery()
        } catch {
            $linea = ($lote.Trim() -split "`r?`n")[0]
            Write-Host "`nERROR en $s, lote $n (empieza con: $linea)" -ForegroundColor Red
            Write-Host $_.Exception.InnerException.Message -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Red
            $cn.Close()
            exit 1
        }
    }
}
$cn.Close()
Write-Host "`n==== Reconstruccion terminada. Ejecute 19_verificar_instalacion.sql en SSMS (sin modo SQLCMD)." -ForegroundColor Green
