# Rutina 2: Ingesta de conteos y ajustes (variante A)
# Uso: .\R2_CargarConteos.ps1
#      .\R2_CargarConteos.ps1 -SoloRevisar
param([switch]$SoloRevisar)

. "$PSScriptRoot\ETL_Comun.ps1"

$resumen = {
    param($f)
    'Lote {0} {1}: {2} leídas, {3} movimientos registrados ({4} conteos, {5} ajustes), {6} rechazadas.' -f `
        $f.LoteCargaID, $f.Estado, $f.Leidas, $f.Cargadas, $f.Conteos, $f.Ajustes, $f.Rechazadas
}

$codigo = Invoke-EtlCargaArchivos -Rutina 'R2-CONTEOS' -Titulo 'Rutina 2' `
            -CarpetaEntrada 'Entrada\Conteos' -Formato $FormatoConteos `
            -Procedimiento 'dbo.usp_CargarConteos' -Resumen $resumen -IdEvento 2000 `
            -SoloRevisar:$SoloRevisar
exit $codigo
