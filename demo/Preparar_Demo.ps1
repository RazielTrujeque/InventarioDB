# Demostración del coloquio
# Uso: .\Preparar_Demo.ps1
#      .\Preparar_Demo.ps1 -Ejecutar
param([switch]$Ejecutar, [string]$Raiz = 'C:\InventarioETL')
$ErrorActionPreference = 'Stop'

function Get-Dato([string]$Sql) {
    $cn = New-Object System.Data.SqlClient.SqlConnection 'Server=localhost;Database=InventarioDB;Integrated Security=True;TrustServerCertificate=True'
    $da = New-Object System.Data.SqlClient.SqlDataAdapter($Sql, $cn)
    $t = New-Object System.Data.DataTable
    [void]$da.Fill($t)
    return $t
}

$productos = Get-Dato @'
SELECT TOP (2) p.Codigo, p.Nombre
FROM dbo.Productos p
WHERE p.Activo = 1 AND p.Codigo NOT LIKE N'%  %' AND p.Codigo NOT LIKE N'% %'
ORDER BY p.ProductoID;
'@
$seccion = (Get-Dato @'
SELECT TOP (1) a.Nombre AS Area, s.Nombre AS Seccion
FROM dbo.Secciones s JOIN dbo.Areas a ON a.AreaID = s.AreaID
WHERE s.Activo = 1 AND a.Activo = 1 ORDER BY s.SeccionID;
'@).Rows[0]
$usuario = (Get-Dato "SELECT TOP (1) NombreUsuario FROM dbo.Usuarios WHERE Activo = 1 AND Rol = 'CAPTURISTA' ORDER BY UsuarioID;").Rows[0].NombreUsuario
if ($productos.Rows.Count -lt 2 -or -not $seccion -or -not $usuario) { throw 'Faltan productos, secciones o capturistas activos en la base.' }

$p1 = $productos.Rows[0].Codigo; $p2 = $productos.Rows[1].Codigo
$a = $seccion.Area; $s = $seccion.Seccion; $hoy = (Get-Date).ToString('yyyy-MM-dd')
$filas = @(
    "Codigo`tArea`tSeccion`tCantidad`tUsuario`tFechaConteo`tTipo`tMotivo",
    "$p1`t$a`t$s`t10`t$usuario`t$hoy`tCONTEO`t",                            # válida
    "$p2`t$a`t$s`t5`t$usuario`t$hoy`tCONTEO`t",                             # válida
    "$p1`t$a`t$s`t2`t$usuario`t$hoy`tAJUSTE`tReacomodo para la demostración", # válida
    "ZZDEMO999`t$a`t$s`t4`t$usuario`t$hoy`tCONTEO`t",                       # error: producto no existe
    "$p2`t$a`t$s`tdiez`t$usuario`t$hoy`tCONTEO`t",                          # error: cantidad no es número
    "$p1`t$a`t$s`t-3`t$usuario`t$hoy`tAJUSTE`t"                             # error: ajuste sin motivo
)
$nombre = 'comparacion_demo_{0:yyyyMMdd_HHmmss}.txt' -f (Get-Date)
$destino = Join-Path $Raiz "Entrada\Conteos\$nombre"
[System.IO.File]::WriteAllLines($destino, $filas, (New-Object System.Text.UTF8Encoding($true)))

Write-Host "Archivo de la demostración: $destino" -ForegroundColor Green
Write-Host "  6 filas: 3 válidas y 3 con errores (producto inexistente, cantidad 'diez', ajuste sin motivo)"
Write-Host "  Producto para el historial: $p1  ($($productos.Rows[0].Nombre))"
if ($Ejecutar) {
    Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName 'R2 - Ingesta de conteos'
    Write-Host 'Rutina 2 iniciada. En unos segundos ejecute demo_coloquio.sql en SSMS.' -ForegroundColor Cyan
}
