#Requires -RunAsAdministrator
# Actividad 7: ejecutar y medir las variantes A y B del ETL
# Uso: .\Comparar_Variantes.ps1
#      .\Comparar_Variantes.ps1 -Tamanos 100 -Repeticiones 1
#      .\Comparar_Variantes.ps1 -Variantes A
param(
    [int[]]$Tamanos = @(100, 1000, 10000),
    [int]$Repeticiones = 3,
    [ValidateSet('A', 'B')][string[]]$Variantes = @('A', 'B'),
    [int]$EsperaMaximaSeg = 900
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ETL_Comun.ps1"

$TareaA = 'R2 - Ingesta de conteos'
$TrabajoB = 'InventarioETL - R2 Variante B (SSIS)'
$archivos = Get-EtlRuta 'Comparacion\Archivos'
$resultados = Get-EtlRuta 'Comparacion\Resultados'
New-Item -ItemType Directory -Force -Path $resultados | Out-Null
$entrada = @{ A = (Get-EtlRuta 'Entrada\Conteos'); B = (Get-EtlRuta 'Entrada\ConteosB') }

function Invoke-Sql([string]$Sql, [hashtable]$Parametros = @{}) {
    $cn = New-EtlConexion
    try {
        $cmd = $cn.CreateCommand(); $cmd.CommandText = $Sql; $cmd.CommandTimeout = 120
        foreach ($k in $Parametros.Keys) { [void]$cmd.Parameters.AddWithValue("@$k", $Parametros[$k]) }
        $t = New-Object System.Data.DataTable
        [void](New-Object System.Data.SqlClient.SqlDataAdapter $cmd).Fill($t)
        return ,$t
    } finally { $cn.Close() }
}

# Revisiones previas
foreach ($v in $Variantes) {
    $pendientes = @(Get-ChildItem $entrada[$v] -Filter *.txt -File -ErrorAction SilentlyContinue)
    if ($pendientes.Count -gt 0) {
        throw "La carpeta $($entrada[$v]) tiene $($pendientes.Count) archivo(s) pendiente(s). Muévalos antes de comparar: se procesarían junto con la prueba y alterarían los tiempos."
    }
}
if ($Variantes -contains 'B') {
    $job = Invoke-Sql 'SELECT COUNT(*) AS n FROM msdb.dbo.sysjobs WHERE name = @j' @{ j = $TrabajoB }
    if ($job.Rows[0].n -eq 0) { throw "No existe el trabajo '$TrabajoB'. Ejecute 17b_trabajo_agente_ssis.sql." }
}
foreach ($n in $Tamanos) {
    if (-not (Test-Path (Join-Path $archivos "comparacion_$n.txt"))) { throw "Falta comparacion_$n.txt. Ejecute Generar_PruebasComparacion.ps1." }
}

function Wait-Lote([string]$Nombre, [datetime]$Desde) {
    $limite = (Get-Date).AddSeconds($EsperaMaximaSeg)
    while ((Get-Date) -lt $limite) {
        $t = Invoke-Sql @'
SELECT TOP (1) LoteCargaID, Variante, Estado, FilasLeidas, FilasCargadas, FilasRechazadas, DuracionMs, Fin
FROM dbo.BitacoraETL
WHERE NombreArchivo = @n AND Inicio >= @d AND Estado <> 'EN PROCESO'
ORDER BY LoteCargaID DESC
'@ @{ n = $Nombre; d = $Desde.AddSeconds(-2) }
        if ($t.Rows.Count -gt 0) {
            if ($t.Rows[0].Estado -in 'OMITIDO', 'FALLIDO') {
                throw "El lote $($t.Rows[0].LoteCargaID) de $Nombre terminó como $($t.Rows[0].Estado). Revise BitacoraETL."
            }
            return $t.Rows[0]
        }
        Start-Sleep -Milliseconds 250
    }
    throw "El lote de $Nombre no terminó en $EsperaMaximaSeg segundos."
}

$detalle = New-Object System.Collections.Generic.List[object]
# Sello de la corrida en el nombre: cada corrida usa nombres nuevos, así el
$corrida = Get-Date -Format 'MMddHHmmss'
foreach ($n in $Tamanos) {
    $esperado = @{}
    Import-Csv (Join-Path $archivos "comparacion_$($n)_esperado.csv") -Delimiter ';' |
        ForEach-Object { $esperado[[int]$_.Fila] = $_ }
    $debenRechazarse = @($esperado.Values | Where-Object Esperado -eq 'RECHAZAR').Count

    for ($k = 1; $k -le $Repeticiones; $k++) {
        # Se alterna el orden en cada repetición (A-B, B-A...) para no favorecer a ninguna
        $orden = @($Variantes)
        if ($k % 2 -eq 0) { [array]::Reverse($orden) }
        foreach ($v in $orden) {
            $nombre = "comparacion_$($v)_$($n)_r$($k)_$corrida.txt"
            Write-Host ("[{0}] Variante {1}, {2,6} filas, repetición {3}..." -f (Get-Date -Format HH:mm:ss), $v, $n, $k) -NoNewline
            Copy-Item (Join-Path $archivos "comparacion_$n.txt") (Join-Path $entrada[$v] $nombre) -Force
            $inicio = Get-Date
            $reloj = [System.Diagnostics.Stopwatch]::StartNew()
            if ($v -eq 'A') {
                Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName $TareaA
            } else {
                [void](Invoke-Sql 'EXEC msdb.dbo.sp_start_job @job_name = @j' @{ j = $TrabajoB })
            }
            $lote = Wait-Lote $nombre $inicio
            $reloj.Stop()

            $rech = Invoke-Sql 'SELECT DISTINCT FilaOrigen FROM dbo.Rechazos WHERE LoteCargaID = @l' @{ l = [int]$lote.LoteCargaID }
            $filas = @($rech.Rows | ForEach-Object { [int]$_.FilaOrigen })
            $vp = @($filas | Where-Object { $esperado[$_].Esperado -eq 'RECHAZAR' }).Count
            $fp = @($filas | Where-Object { $esperado[$_].Esperado -ne 'RECHAZAR' }).Count
            $fn = $debenRechazarse - $vp
            $omitidas = @($esperado.Keys | Where-Object { $esperado[$_].Esperado -eq 'RECHAZAR' -and $filas -notcontains $_ } |
                          ForEach-Object { $esperado[$_].Categoria } | Sort-Object -Unique) -join ', '

            $detalle.Add([pscustomobject]@{
                Variante = $v; Filas = $n; Repeticion = $k; Lote = [int]$lote.LoteCargaID; Estado = [string]$lote.Estado
                Leidas = [int]$lote.FilasLeidas; Cargadas = [int]$lote.FilasCargadas; Rechazadas = [int]$lote.FilasRechazadas
                TiempoTotalMs = [int]$reloj.ElapsedMilliseconds; DuracionBitacoraMs = [int]$lote.DuracionMs
                ErroresSembrados = $debenRechazarse; Detectados = $vp; NoDetectados = $fn; RechazosDeMas = $fp
                CategoriasNoDetectadas = $omitidas
            })
            Write-Host (" lote {0} {1}: {2:N0} ms total, {3:N0} ms en la base; detectados {4}/{5}, de más {6}" -f `
                $lote.LoteCargaID, $lote.Estado, $reloj.ElapsedMilliseconds, $lote.DuracionMs, $vp, $debenRechazarse, $fp)
            Start-Sleep -Seconds 2
        }
    }
}

$sello = Get-Date -Format 'yyyyMMdd_HHmm'
$archivoDetalle = Join-Path $resultados "comparacion_detalle_$sello.csv"
$detalle | Export-Csv $archivoDetalle -NoTypeInformation -Encoding UTF8 -Delimiter ';'

$resumen = $detalle | Group-Object Variante, Filas | ForEach-Object {
    $g = $_.Group
    [pscustomobject]@{
        Variante = $g[0].Variante; Filas = $g[0].Filas; Repeticiones = $g.Count
        TotalPromedioMs = [int]($g | Measure-Object TiempoTotalMs -Average).Average
        TotalMinMs = ($g | Measure-Object TiempoTotalMs -Minimum).Minimum
        TotalMaxMs = ($g | Measure-Object TiempoTotalMs -Maximum).Maximum
        BasePromedioMs = [int]($g | Measure-Object DuracionBitacoraMs -Average).Average
        FilasPorSegundo = [int]($g[0].Filas / (($g | Measure-Object TiempoTotalMs -Average).Average / 1000))
        ErroresSembrados = $g[0].ErroresSembrados
        Detectados = $g[0].Detectados; NoDetectados = $g[0].NoDetectados; RechazosDeMas = $g[0].RechazosDeMas
    }
} | Sort-Object Filas, Variante
$archivoResumen = Join-Path $resultados "comparacion_resumen_$sello.csv"
$resumen | Export-Csv $archivoResumen -NoTypeInformation -Encoding UTF8 -Delimiter ';'

Write-Host "`n=== RESUMEN ===" -ForegroundColor Cyan
$resumen | Format-Table Variante, Filas, Repeticiones, TotalPromedioMs, TotalMinMs, TotalMaxMs, BasePromedioMs, FilasPorSegundo,
                        ErroresSembrados, Detectados, NoDetectados, RechazosDeMas -AutoSize
Write-Host "Detalle: $archivoDetalle"
Write-Host "Resumen: $archivoResumen"
Write-Host "`nAl terminar, para quitar los movimientos de prueba del inventario: 18_limpiar_comparacion.sql" -ForegroundColor Yellow
