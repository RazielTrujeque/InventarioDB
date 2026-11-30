# Rutina 4: Respaldo y mantenimiento (variante A)
# Uso: .\R4_RespaldoMantenimiento.ps1
#      .\R4_RespaldoMantenimiento.ps1 -Tipo Diferencial
param(
    [ValidateSet('Auto', 'Completo', 'Diferencial')][string]$Tipo = 'Auto',
    [int]$DiasArchivo = 30,      # TXT procesados y reportes más viejos se comprimen
    [int]$DiasRespaldos = 28,    # respaldos más viejos se borran
    [int]$DiasLogs = 90          # logs más viejos se borran
)

. "$PSScriptRoot\ETL_Comun.ps1"

$Rutina = 'R4-RESPALDO'
$lote = $null
$partes = @()
$falloRespaldo = $false

try {
    $conexion = New-EtlConexion
} catch {
    $err = Get-EtlMensajeError $_
    Write-EtlLog $Rutina "No se pudo conectar a SQL Server: $err" 'ERROR'
    Write-EtlEvento "Rutina 4: no se pudo conectar a SQL Server. $err" 'Error' 4001
    exit 1
}

try {
    $lote = Start-EtlLote $conexion $Rutina

    # 1) Respaldo ------------------------------------------------------------------
    try {
        $carpetaRespaldos = Get-EtlRuta 'Respaldos'
        $r = Invoke-EtlProcedimiento $conexion 'dbo.usp_RespaldarBase' `
                @{ Tipo = $Tipo.ToUpper(); Carpeta = $carpetaRespaldos } `
                @{ Archivo = [System.Data.SqlDbType]::NVarChar; TipoUsado = [System.Data.SqlDbType]::VarChar } `
                -Timeout 3600
        $archivo = [string]$r.Archivo
        if (-not (Test-Path -LiteralPath $archivo)) { throw "No se encontró el archivo de respaldo $archivo." }
        $mb = [math]::Round((Get-Item -LiteralPath $archivo).Length / 1MB, 2)
        $partes += "Respaldo $($r.TipoUsado): $(Split-Path $archivo -Leaf) ($mb MB)"

        $viejos = @(Get-ChildItem -Path $carpetaRespaldos -Filter '*.bak' -File |
                    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$DiasRespaldos) })
        $viejos | Remove-Item -Force
        if ($viejos.Count -gt 0) { $partes += "$($viejos.Count) respaldos de más de $DiasRespaldos días borrados" }
    } catch {
        $falloRespaldo = $true
        $partes += "Respaldo FALLIDO: $(Get-EtlMensajeError $_)"
    }

    # 2) Limpieza de preparación y lotes abandonados --------------------------------
    $m = (Invoke-EtlProcedimiento $conexion 'dbo.usp_MantenimientoETL').Tabla.Rows[0]
    $partes += "Preparación: $($m.FilasCatalogo) filas de catálogo y $($m.FilasConteos) de conteos eliminadas; lotes abandonados cerrados: $($m.LotesAbandonados)"

    # 3) Archivo de TXT procesados y reportes viejos ------------------------------
    $limite = (Get-Date).AddDays(-$DiasArchivo)
    $carpetaArchivo = Get-EtlRuta 'Archivo'
    New-Item -ItemType Directory -Path $carpetaArchivo -Force | Out-Null

    $txtViejos = @(Get-ChildItem -Path (Get-EtlRuta 'Procesados') -File -ErrorAction SilentlyContinue |
                   Where-Object { $_.LastWriteTime -lt $limite })
    foreach ($grupo in ($txtViejos | Group-Object { $_.LastWriteTime.ToString('yyyy-MM') })) {
        $zip = Join-Path $carpetaArchivo "Procesados_$($grupo.Name).zip"
        Compress-Archive -Path ($grupo.Group | ForEach-Object { $_.FullName }) -DestinationPath $zip -Update
        $grupo.Group | Remove-Item -Force
    }

    $repViejos = @(Get-ChildItem -Path (Get-EtlRuta 'Reportes') -Directory -ErrorAction SilentlyContinue |
                   Where-Object { $_.LastWriteTime -lt $limite })
    foreach ($d in $repViejos) {
        Compress-Archive -Path $d.FullName -DestinationPath (Join-Path $carpetaArchivo "Reportes_$($d.Name).zip") -Update
        Remove-Item -LiteralPath $d.FullName -Recurse -Force
    }

    $logsViejos = @(Get-ChildItem -Path (Get-EtlRuta 'Logs') -Filter '*.log' -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$DiasLogs) })
    $logsViejos | Remove-Item -Force
    $partes += "Archivados: $($txtViejos.Count) TXT procesados y $($repViejos.Count) carpetas de reportes; $($logsViejos.Count) logs borrados"

    # 4) Revisión de la bitácora --------------------------------------------------
    $revision = (Invoke-EtlProcedimiento $conexion 'dbo.usp_RevisarBitacora' @{ Dias = 7 }).Tabla
    $fallidos = @($revision.Rows | Where-Object { $_.Estado -eq 'FALLIDO' })
    $conRechazos = @($revision.Rows | Where-Object { $_.Estado -eq 'CON RECHAZOS' })
    $reporte = Join-Path (Get-EtlRuta 'Reportes') ("revision_bitacora_{0:yyyyMMdd}.csv" -f (Get-Date))
    Export-EtlCsv -Tabla $revision -Ruta $reporte
    $partes += "Bitácora últimos 7 días: $($fallidos.Count) lotes fallidos y $($conRechazos.Count) con rechazos ($(Split-Path $reporte -Leaf))"
    if ($fallidos.Count -gt 0) {
        $lista = ($fallidos | ForEach-Object { "lote $($_.LoteCargaID) $($_.Rutina): $($_.Mensaje)" }) -join "`r`n"
        Write-EtlEvento "Rutina 4: hay $($fallidos.Count) lotes FALLIDOS en los últimos 7 días.`r`n$lista" 'Warning' 4004
    }

    # Cierre --------------------------------------------------------------------
    $estado = if ($falloRespaldo) { 'FALLIDO' } else { 'EXITOSO' }
    $msg = ($partes -join '. ') + '.'
    Invoke-EtlProcedimiento $conexion 'dbo.usp_FinalizarLote' @{ LoteCargaID = $lote; Estado = $estado; Mensaje = $msg } | Out-Null
    if ($falloRespaldo) {
        Write-EtlLog $Rutina "Lote $lote FALLIDO. $msg" 'ERROR'
        Write-EtlEvento "Rutina 4: lote $lote FALLIDO. $msg" 'Error' 4003
        $codigo = 1
    } else {
        Write-EtlLog $Rutina "Lote $lote EXITOSO. $msg"
        Write-EtlEvento "Rutina 4: lote $lote EXITOSO. $msg" 'Information' 4000
        $codigo = 0
    }
} catch {
    $err = Get-EtlMensajeError $_
    Write-EtlLog $Rutina "Error en el mantenimiento: $err" 'ERROR'
    Write-EtlEvento "Rutina 4: error en el mantenimiento. $err" 'Error' 4003
    if ($lote) {
        $msg = (($partes + "Error: $err") -join '. ')
        try { Invoke-EtlProcedimiento $conexion 'dbo.usp_FinalizarLote' @{ LoteCargaID = $lote; Estado = 'FALLIDO'; Mensaje = $msg } | Out-Null } catch { }
    }
    $codigo = 1
} finally {
    $conexion.Close()
}
exit $codigo
