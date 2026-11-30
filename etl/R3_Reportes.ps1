# Rutina 3: Reporte de historial y diferencias (variante A)
# Uso: .\R3_Reportes.ps1
#      .\R3_Reportes.ps1 -Fecha 2026-11-17
param([datetime]$Fecha = (Get-Date).Date)

. "$PSScriptRoot\ETL_Comun.ps1"

$Rutina = 'R3-REPORTES'
$dia = $Fecha.Date
$sufijo = $dia.ToString('yyyyMMdd')
$carpeta = Join-Path (Get-EtlRuta 'Reportes') $dia.ToString('yyyy-MM-dd')
$lote = $null

try {
    $conexion = New-EtlConexion
} catch {
    $err = Get-EtlMensajeError $_
    Write-EtlLog $Rutina "No se pudo conectar a SQL Server: $err" 'ERROR'
    Write-EtlEvento "Rutina 3: no se pudo conectar a SQL Server. $err" 'Error' 3001
    exit 1
}

try {
    $lote = Start-EtlLote $conexion $Rutina
    New-Item -ItemType Directory -Path $carpeta -Force | Out-Null

    $reportes = [ordered]@{
        "movimientos_$sufijo.csv" = @{
            Sql = 'EXEC dbo.usp_ReporteMovimientosDia @Fecha = @f'; Parametros = @{ f = $dia } }
        "existencia_por_seccion_$sufijo.csv" = @{
            Sql = 'SELECT Codigo, Producto, UnidadMedida, Area, Seccion, Cantidad, FechaUltimaActualizacion
                   FROM dbo.vw_ExistenciaPorSeccion ORDER BY Area, Seccion, Codigo'; Parametros = @{} }
        "existencia_total_$sufijo.csv" = @{
            Sql = 'SELECT Codigo, Producto, UnidadMedida, ExistenciaTotal, CostoEstandar, ValorInventario,
                          SeccionesRegistradas, UltimaActualizacion
                   FROM dbo.vw_ExistenciaTotal ORDER BY Codigo'; Parametros = @{} }
        "productos_sin_conteo_$sufijo.csv" = @{
            Sql = 'SELECT Codigo, Producto, UnidadMedida, FechaAlta
                   FROM dbo.vw_ProductosSinConteo ORDER BY Codigo'; Parametros = @{} }
    }

    $detalle = @()
    $total = 0
    foreach ($nombre in $reportes.Keys) {
        $r = $reportes[$nombre]
        $tabla = Invoke-EtlConsulta $conexion $r.Sql $r.Parametros
        Export-EtlCsv -Tabla $tabla -Ruta (Join-Path $carpeta $nombre)
        $detalle += "$nombre ($($tabla.Rows.Count) filas)"
        $total += $tabla.Rows.Count
    }

    $msg = "Reportes del $($dia.ToString('yyyy-MM-dd')) en $($carpeta): " + ($detalle -join ', ') + '.'
    Invoke-EtlProcedimiento $conexion 'dbo.usp_FinalizarLote' `
        @{ LoteCargaID = $lote; Estado = 'EXITOSO'; Mensaje = $msg; FilasLeidas = $total; FilasCargadas = $total; FilasRechazadas = 0 } | Out-Null
    Write-EtlLog $Rutina "Lote $($lote) EXITOSO. $msg"
    Write-EtlEvento "Rutina 3: lote $lote EXITOSO. $msg" 'Information' 3000
    $codigo = 0
} catch {
    $err = Get-EtlMensajeError $_
    Write-EtlLog $Rutina "Error al generar los reportes: $err" 'ERROR'
    Write-EtlEvento "Rutina 3: error al generar los reportes. $err" 'Error' 3003
    if ($lote) {
        try { Invoke-EtlProcedimiento $conexion 'dbo.usp_FinalizarLote' @{ LoteCargaID = $lote; Estado = 'FALLIDO'; Mensaje = $err } | Out-Null } catch { }
    }
    $codigo = 1
} finally {
    $conexion.Close()
}
exit $codigo
