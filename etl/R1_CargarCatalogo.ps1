# Rutina 1: Carga y sincronización del catálogo (variante A)
# Uso: .\R1_CargarCatalogo.ps1
#      .\R1_CargarCatalogo.ps1 -SoloRevisar
param([switch]$SoloRevisar)

. "$PSScriptRoot\ETL_Comun.ps1"

$resumen = {
    param($f)
    'Lote {0} {1}: {2} leídas, {3} nuevas, {4} actualizadas, {5} sin cambios, {6} rechazadas.' -f `
        $f.LoteCargaID, $f.Estado, $f.Leidas, $f.Nuevos, $f.Actualizados, $f.SinCambios, $f.Rechazadas
}

$codigo = Invoke-EtlCargaArchivos -Rutina 'R1-CATALOGO' -Titulo 'Rutina 1' `
            -CarpetaEntrada 'Entrada\Catalogo' -Formato $FormatoCatalogo `
            -Procedimiento 'dbo.usp_CargarCatalogo' -Resumen $resumen -IdEvento 1000 `
            -SoloRevisar:$SoloRevisar
exit $codigo
