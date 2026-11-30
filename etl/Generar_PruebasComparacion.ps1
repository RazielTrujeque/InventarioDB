# Actividad 7: generar archivos de conteos para comparar variantes
# Uso: .\Generar_PruebasComparacion.ps1 -Tamanos 100,1000,10000 -PorcentajeErrores 10
param(
    [int[]]$Tamanos = @(100, 1000, 10000),
    [int]$PorcentajeErrores = 10,
    [int]$Semilla = 2026,
    [string]$Carpeta
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ETL_Comun.ps1"
if (-not $Carpeta) { $Carpeta = Get-EtlRuta 'Comparacion\Archivos' }
New-Item -ItemType Directory -Force -Path $Carpeta | Out-Null

function Get-Tabla([string]$Sql) {
    $cn = New-EtlConexion
    try {
        $cmd = $cn.CreateCommand(); $cmd.CommandText = $Sql; $cmd.CommandTimeout = 120
        $t = New-Object System.Data.DataTable
        [void](New-Object System.Data.SqlClient.SqlDataAdapter $cmd).Fill($t)
        return ,$t
    } finally { $cn.Close() }
}

# Datos reales de la base
$productos = Get-Tabla @'
SELECT p.Codigo, um.PermiteDecimales
FROM dbo.Productos p JOIN dbo.UnidadesMedida um ON um.UnidadMedida = p.UnidadMedida
WHERE p.Activo = 1 ORDER BY p.ProductoID
'@
$inactivos = Get-Tabla 'SELECT TOP (50) Codigo FROM dbo.Productos WHERE Activo = 0 ORDER BY ProductoID'
$secciones = Get-Tabla @'
SELECT a.Nombre AS Area, s.Nombre AS Seccion
FROM dbo.Secciones s JOIN dbo.Areas a ON a.AreaID = s.AreaID
WHERE a.Activo = 1 AND s.Activo = 1 ORDER BY a.Nombre, s.Nombre
'@
$usuarios = Get-Tabla "SELECT NombreUsuario FROM dbo.Usuarios WHERE Activo = 1 AND Rol = 'CAPTURISTA' ORDER BY NombreUsuario"
if ($usuarios.Rows.Count -eq 0) { $usuarios = Get-Tabla "SELECT NombreUsuario FROM dbo.Usuarios WHERE Activo = 1 AND Rol <> 'SISTEMA'" }
if ($productos.Rows.Count -eq 0 -or $secciones.Rows.Count -eq 0 -or $usuarios.Rows.Count -eq 0) {
    throw 'Faltan productos activos, secciones activas o capturistas en la base.'
}
$piezas = @($productos.Rows | Where-Object { -not $_.PermiteDecimales })
$decimales = @($productos.Rows | Where-Object { $_.PermiteDecimales })
$areas = @($secciones.Rows | ForEach-Object { $_.Area } | Sort-Object -Unique)

# Categorías de error sembradas (las que no aplican a esta base se omiten)
$categorias = [System.Collections.Generic.List[string]]@(
    'E01 Código inexistente', 'E02 Área inexistente', 'E04 Usuario inexistente', 'E05 Cantidad no numérica',
    'E06 Conteo negativo', 'E07 Ajuste sin motivo', 'E08 Tipo inválido', 'E09 Fecha futura',
    'E10 Fecha inválida', 'E11 Código vacío', 'E12 Ajuste deja existencia negativa')
if ($areas.Count -ge 2) { $categorias.Add('E03 Sección de otra área') }
if ($piezas.Count -gt 0) { $categorias.Add('E13 Decimales en PIEZA') }
if ($inactivos.Rows.Count -gt 0) { $categorias.Add('E14 Producto inactivo') }

$hoy = (Get-Date).Date
$utf8 = New-Object System.Text.UTF8Encoding($true)
$rnd = New-Object System.Random($Semilla)
function Elegir($lista) { $lista[$rnd.Next($lista.Count)] }
function Quitar-Acentos([string]$t) {
    $con = 'áéíóúÁÉÍÓÚ'; $sin = 'aeiouAEIOU'
    -join ($t.ToCharArray() | ForEach-Object { $i = $con.IndexOf($_); if ($i -ge 0) { $sin[$i] } else { $_ } })
}

foreach ($n in $Tamanos) {
    $nErrores = [int][Math]::Round($n * $PorcentajeErrores / 100.0)
    # Posiciones de los errores: aleatorias pero fijas por la semilla
    $posiciones = New-Object System.Collections.Generic.HashSet[int]
    while ($posiciones.Count -lt $nErrores) { [void]$posiciones.Add($rnd.Next($n)) }

    $lineas = New-Object System.Collections.Generic.List[string]
    $manifiesto = New-Object System.Collections.Generic.List[string]
    $lineas.Add("Codigo`tArea`tSeccion`tCantidad`tUsuario`tFechaConteo`tTipo`tMotivo")
    $manifiesto.Add('Fila;Esperado;Categoria')
    $k = 0
    for ($i = 0; $i -lt $n; $i++) {
        $p = Elegir $productos.Rows
        $s = Elegir $secciones.Rows
        $codigo = [string]$p.Codigo; $area = [string]$s.Area; $seccion = [string]$s.Seccion
        $usuario = [string](Elegir $usuarios.Rows).NombreUsuario
        $fecha = $hoy.ToString('yyyy-MM-dd'); $tipo = 'CONTEO'; $motivo = ''
        $cantidad = [string]$rnd.Next(1, 101)
        if ($p.PermiteDecimales -and $rnd.Next(4) -eq 0) { $cantidad = ($rnd.Next(1, 1000) / 4.0).ToString([Globalization.CultureInfo]::InvariantCulture) }
        $esperado = 'ACEPTAR'; $categoria = 'V Conteo'

        if ($posiciones.Contains($i)) {
            $categoria = $categorias[$k % $categorias.Count]; $k++
            $esperado = 'RECHAZAR'
            switch ($categoria.Substring(0, 3)) {
                'E01' { $codigo = 'ZZNOEXISTE' + $rnd.Next(100000, 999999) }
                'E02' { $area = 'Bodega Fantasma' }
                'E03' { $otra = $areas | Where-Object { $_ -ne $area } | Select-Object -First 1; $area = $otra }
                'E04' { $usuario = 'usuario.inexistente' }
                'E05' { $cantidad = 'diez' }
                'E06' { $cantidad = '-' + $rnd.Next(1, 50) }
                'E07' { $tipo = 'AJUSTE'; $cantidad = [string]$rnd.Next(1, 20); $motivo = '' }
                'E08' { $tipo = 'CONTAR' }
                'E09' { $fecha = $hoy.AddDays(30).ToString('yyyy-MM-dd') }
                'E10' { $fecha = '31/02/2026' }
                'E11' { $codigo = '' }
                'E12' { $tipo = 'AJUSTE'; $cantidad = '-999999'; $motivo = 'Prueba de existencia negativa' }
                'E13' { $codigo = [string](Elegir $piezas).Codigo; $cantidad = '2.5' }
                'E14' { $codigo = [string](Elegir $inactivos.Rows).Codigo }
            }
        } else {
            $r = $rnd.Next(10)
            if ($r -eq 0) {
                # Ruido que DEBE aceptarse (mide falsos rechazos)
                $categoria = 'V Ruido aceptable'
                switch ($rnd.Next(5)) {
                    0 { $codigo = $codigo.ToLower() + '--' }
                    1 { $codigo = '  ' + $codigo + '  ' }
                    2 { $area = (Quitar-Acentos $area).ToUpper() }
                    3 { $usuario = $usuario.ToUpper() }
                    4 { $fecha = $hoy.ToString('dd/MM/yyyy') }
                }
            } elseif ($r -eq 1) {
                $categoria = 'V Ajuste positivo'; $tipo = 'AJUSTE'; $cantidad = [string]$rnd.Next(1, 20); $motivo = 'Reacomodo de mercancía'
            }
        }
        $lineas.Add(($codigo, $area, $seccion, $cantidad, $usuario, $fecha, $tipo, $motivo) -join "`t")
        $manifiesto.Add("$($i + 2);$esperado;$categoria")         # fila 1 = encabezado
    }
    $archivo = Join-Path $Carpeta "comparacion_$n.txt"
    [System.IO.File]::WriteAllLines($archivo, $lineas.ToArray(), $utf8)
    [System.IO.File]::WriteAllLines((Join-Path $Carpeta "comparacion_$($n)_esperado.csv"), $manifiesto.ToArray(), $utf8)
    Write-Host ("{0,6} filas -> {1}  ({2} con error sembrado, {3} categorías)" -f $n, $archivo, $nErrores, $categorias.Count)
}
Write-Host "`nCategorías sembradas:"; $categorias | ForEach-Object { Write-Host "  $_" }
