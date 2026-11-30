# Genera el catalogo de productos directamente desde la base de CONTPAQi Comercial (SOLO LECTURA)
# y lo deja como TXT en Entrada\Catalogo con las 7 columnas que espera la rutina 1:
#   Codigo del producto | Nombre del producto | Impuesto 1 | Precio 1 | Estatus | Costo estandar | Fecha de alta
#
# En CONTPAQi solo ejecuta un SELECT sobre admProductos: no escribe nada en sus bases.
# Por defecto solo toma los productos ACTIVOS (estatus 1). Con -IncluirInactivos toma tambien los inactivos,
# para que la rutina 1 registre las bajas hechas en CONTPAQi.
#
# Uso (PowerShell como administrador, desde la carpeta etl):
#    .\Exportar_Catalogo_CONTPAQi.ps1 -UsuarioSql sa            # pide la contrasena en pantalla (no se guarda)
#    .\Exportar_Catalogo_CONTPAQi.ps1 -UsuarioSql sa -Cargar    # ademas ejecuta la rutina 1
#    .\Exportar_Catalogo_CONTPAQi.ps1 -UsuarioSql sa -IncluirInactivos -Cargar   # activos e inactivos
#    .\Exportar_Catalogo_CONTPAQi.ps1                           # con la cuenta de Windows (debe tener lectura en la base)
param(
    [string]$Instancia = '.\COMPAC2025',
    [string]$BaseEmpresa = 'adJRSUCURSAL_2018',
    [string]$UsuarioSql = '',
    [string]$Destino = '',
    [switch]$Cargar,
    [switch]$IncluirInactivos
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ETL_Comun.ps1')
if (-not $Destino) { $Destino = Get-EtlRuta 'Entrada\Catalogo' }
if (-not (Test-Path $Destino)) { throw "No existe la carpeta $Destino." }

# 1. Leer de CONTPAQi
$cadena = "Server=$Instancia;Database=$BaseEmpresa;Encrypt=True;TrustServerCertificate=True;Connect Timeout=15;Application Name=InventarioDB_ExportarCatalogo;"
$cred = $null
if ($UsuarioSql) {
    $clave = Read-Host -AsSecureString "Contrasena de $UsuarioSql en $Instancia (no se guarda)"
    $clave.MakeReadOnly()
    $cred = New-Object System.Data.SqlClient.SqlCredential($UsuarioSql, $clave)
} else { $cadena += 'Integrated Security=True;' }

$sql = @"
SELECT p.CCODIGOPRODUCTO, p.CNOMBREPRODUCTO, p.CIMPUESTO1, p.CPRECIO1,
       p.CSTATUSPRODUCTO, p.CCOSTOESTANDAR, p.CFECHAALTAPRODUCTO
FROM dbo.admProductos p
WHERE LTRIM(RTRIM(p.CCODIGOPRODUCTO)) NOT IN (N'', N'(Ninguno)')
  AND (@IncluirInactivos = 1 OR p.CSTATUSPRODUCTO = 1)
ORDER BY p.CCODIGOPRODUCTO;
"@
$tabla = New-Object System.Data.DataTable
$cn = New-Object System.Data.SqlClient.SqlConnection $cadena
if ($cred) { $cn.Credential = $cred }
try {
    $cn.Open()
    $cmd = $cn.CreateCommand()
    $cmd.CommandText = $sql
    $cmd.CommandTimeout = 120
    [void]$cmd.Parameters.AddWithValue('@IncluirInactivos', [int][bool]$IncluirInactivos)
    $tabla.Load($cmd.ExecuteReader())
} finally { $cn.Close() }
$alcance = if ($IncluirInactivos) { "activos e inactivos" } else { "solo activos" }
Write-Host "Leidos de $Instancia / ${BaseEmpresa}: $($tabla.Rows.Count) productos ($alcance)" -ForegroundColor Cyan

# 2. Armar el TXT (tabuladores, encabezado, decimales con punto, fecha dd/mm/aaaa)
$inv = [System.Globalization.CultureInfo]::InvariantCulture
function Format-Num($v) { if ([Convert]::IsDBNull($v)) { '' } else { ([decimal]$v).ToString('0.####', $inv) } }
function Format-Texto($v) { if ([Convert]::IsDBNull($v)) { '' } else { ([string]$v -replace '[\t\r\n]', ' ').Trim() } }

# Misma limpieza que dbo.fn_NormalizarCodigo: sin tabuladores ni saltos, mayusculas, sin - ni * al final
function Get-CodigoNormal([string]$c) {
    $c = ($c -replace "[\t\r\n\u00A0]", '').Trim().ToUpperInvariant()
    while ($c.Length -gt 0 -and ($c.EndsWith('-') -or $c.EndsWith('*'))) { $c = $c.Substring(0, $c.Length - 1).TrimEnd() }
    return $c
}

$filas = foreach ($r in $tabla.Rows) {
    $fecha = ''
    if (-not [Convert]::IsDBNull($r.CFECHAALTAPRODUCTO)) {
        $d = [datetime]$r.CFECHAALTAPRODUCTO
        if ($d.Year -ge 1901) { $fecha = $d.ToString('dd/MM/yyyy', $inv) }    # 1899-12-30 = sin fecha en CONTPAQi
    }
    $codigo = Format-Texto $r.CCODIGOPRODUCTO
    [pscustomobject]@{
        Codigo  = $codigo
        Normal  = Get-CodigoNormal $codigo
        Nombre  = Format-Texto $r.CNOMBREPRODUCTO
        Iva     = Format-Num $r.CIMPUESTO1
        Precio  = Format-Num $r.CPRECIO1
        Estatus = if ([Convert]::IsDBNull($r.CSTATUSPRODUCTO)) { '' } else { [string][int]$r.CSTATUSPRODUCTO }
        Costo   = Format-Num $r.CCOSTOESTANDAR
        Fecha   = $fecha
    }
}

# CONTPAQi suele renombrar un producto reemplazado como "1810-" y darlo de baja. Al limpiar el codigo,
# "1810" y "1810-" quedan iguales y la rutina 1 rechazaria ambos. Si de los que chocan solo uno esta
# activo, se envia el activo y se omiten los inactivos. Los demas choques se envian para que la rutina 1
# los rechace y alguien los revise en CONTPAQi.
$omitidos = New-Object System.Collections.Generic.List[object]
$enviar = foreach ($g in ($filas | Group-Object Normal)) {
    $activosGrupo = @($g.Group | Where-Object { $_.Estatus -eq '1' })
    if ($g.Count -gt 1 -and $activosGrupo.Count -eq 1) {
        $activosGrupo[0]
        $g.Group | Where-Object { $_.Estatus -ne '1' } | ForEach-Object { $omitidos.Add($_) }
    } else {
        $g.Group
    }
}
$enviar = @($enviar | Sort-Object Codigo)

$lineas = New-Object System.Collections.Generic.List[string]
$lineas.Add(("Código del producto", "Nombre del producto", "Impuesto 1", "Precio 1", "Estatus", "Costo estándar", "Fecha de alta") -join "`t")
foreach ($f in $enviar) {
    $lineas.Add(($f.Codigo, $f.Nombre, $f.Iva, $f.Precio, $f.Estatus, $f.Costo, $f.Fecha) -join "`t")
}
$activos = @($enviar | Where-Object { $_.Estatus -eq '1' }).Count
$conCosto = @($enviar | Where-Object { $_.Costo -and $_.Costo -ne '0' }).Count

$nombre = 'Catalogo_CONTPAQi_{0:yyyyMMdd_HHmmss}.txt' -f (Get-Date)
$temporal = Join-Path $Destino ($nombre + '.tmp')
[System.IO.File]::WriteAllLines($temporal, $lineas.ToArray(), (New-Object System.Text.UTF8Encoding($true)))
Move-Item -LiteralPath $temporal -Destination (Join-Path $Destino $nombre) -Force   # la rutina 1 solo toma .txt completos

Write-Host "Archivo: $(Join-Path $Destino $nombre)" -ForegroundColor Green
Write-Host ("Productos enviados: {0}  (activos: {1}, inactivos: {2}, con costo: {3})" -f $enviar.Count, $activos, ($enviar.Count - $activos), $conCosto)
Write-EtlLog -Rutina 'EXPORTAR-CATALOGO' -Mensaje "Exportados $($enviar.Count) de $($tabla.Rows.Count) productos de $Instancia/$BaseEmpresa a $nombre"
if ($omitidos.Count -gt 0) {
    Write-Host "Omitidos $($omitidos.Count) inactivos que repiten el codigo de un producto activo:" -ForegroundColor Yellow
    foreach ($o in $omitidos) {
        Write-Host ("  {0,-12} {1}" -f $o.Codigo, $o.Nombre)
        Write-EtlLog -Rutina 'EXPORTAR-CATALOGO' -Mensaje "Omitido (inactivo, repite el codigo de un activo): $($o.Codigo) | $($o.Nombre)"
    }
}

# 3. Opcional: ejecutar la rutina 1 ahora
if ($Cargar) {
    $tarea = 'R1 - Carga del catalogo'
    Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName $tarea
    Write-Host "Rutina 1 iniciada; esperando a que termine..."
    Start-Sleep 3
    $limite = (Get-Date).AddMinutes(10)
    while ((Get-ScheduledTask -TaskPath '\InventarioETL\' -TaskName $tarea).State -eq 'Running' -and (Get-Date) -lt $limite) { Start-Sleep 3 }
    $info = Get-ScheduledTaskInfo -TaskPath '\InventarioETL\' -TaskName $tarea
    Write-Host "Rutina 1 terminada: resultado $($info.LastTaskResult) (0 = sin errores). Revise el lote en la aplicacion o con 09_verificar_rutinas.sql."
}
