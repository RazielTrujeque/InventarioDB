# Funciones comunes de las rutinas ETL (variante A)

$Script:Config = @{
    Servidor      = 'localhost'
    BaseDatos     = 'InventarioDB'
    # Carpeta raíz del ETL; se puede cambiar con la variable de entorno INVENTARIOETL_RAIZ
    Raiz          = $(if ($env:INVENTARIOETL_RAIZ) { $env:INVENTARIOETL_RAIZ } else { 'C:\InventarioETL' })
    FuenteEventos = 'InventarioETL'
}

# En PowerShell 7 hay que registrar las páginas de código para leer archivos ANSI (1252)
if ($PSVersionTable.PSEdition -eq 'Core') {
    [System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance)
}

function Get-EtlRuta {
    param([string]$Subcarpeta)
    Join-Path $Script:Config.Raiz $Subcarpeta
}

# -
function Write-EtlLog {
    param(
        [string]$Rutina,
        [string]$Mensaje,
        [ValidateSet('INFO', 'AVISO', 'ERROR')][string]$Nivel = 'INFO'
    )
    $linea = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Nivel, $Mensaje
    Write-Host $linea
    try {
        $carpeta = Get-EtlRuta 'Logs'
        if (-not (Test-Path $carpeta)) { New-Item -ItemType Directory -Path $carpeta -Force | Out-Null }
        $archivo = Join-Path $carpeta ('{0}_{1:yyyyMMdd}.log' -f $Rutina, (Get-Date))
        Add-Content -Path $archivo -Value $linea -Encoding UTF8
    } catch { }
}

function Write-EtlEvento {
    param(
        [string]$Mensaje,
        [ValidateSet('Information', 'Warning', 'Error')][string]$Tipo = 'Information',
        [int]$IdEvento = 1000
    )
    # La fuente InventarioETL la crea Instalar_ETL.ps1; si no existe, solo se omite el evento
    try {
        Write-EventLog -LogName Application -Source $Script:Config.FuenteEventos `
                       -EventId $IdEvento -EntryType $Tipo -Message $Mensaje -ErrorAction Stop
    } catch { }
}

# -
function New-EtlConexion {
    # Las rutinas programadas usan la cuenta de Windows (svc_etl). La aplicación, después
    $cadena = $Script:EtlCadenaConexion
    if (-not $cadena) {
        $cadena = 'Server={0};Database={1};Integrated Security=True;Application Name=InventarioETL' -f `
                  $Script:Config.Servidor, $Script:Config.BaseDatos
    }
    $conexion = New-Object System.Data.SqlClient.SqlConnection $cadena
    $conexion.Open()
    return $conexion
}

# Ejecuta un procedimiento almacenado.
function Invoke-EtlProcedimiento {
    param(
        [System.Data.SqlClient.SqlConnection]$Conexion,
        [string]$Procedimiento,
        [hashtable]$Parametros = @{},
        [hashtable]$Salidas = @{},
        [int]$Timeout = 600
    )
    $comando = $Conexion.CreateCommand()
    $comando.CommandType = [System.Data.CommandType]::StoredProcedure
    $comando.CommandText = $Procedimiento
    $comando.CommandTimeout = $Timeout

    foreach ($nombre in $Parametros.Keys) {
        $valor = $Parametros[$nombre]
        if ($null -eq $valor) { $valor = [DBNull]::Value }
        [void]$comando.Parameters.AddWithValue("@$nombre", $valor)
    }
    foreach ($nombre in $Salidas.Keys) {
        $p = $comando.Parameters.Add("@$nombre", $Salidas[$nombre])
        $p.Direction = [System.Data.ParameterDirection]::Output
        if ($Salidas[$nombre] -eq [System.Data.SqlDbType]::NVarChar) { $p.Size = 4000 }
        if ($Salidas[$nombre] -eq [System.Data.SqlDbType]::VarChar)  { $p.Size = 8000 }
    }

    $tabla = New-Object System.Data.DataTable
    $adaptador = New-Object System.Data.SqlClient.SqlDataAdapter $comando
    [void]$adaptador.Fill($tabla)

    $resultado = @{ Tabla = $tabla }
    foreach ($nombre in $Salidas.Keys) { $resultado[$nombre] = $comando.Parameters["@$nombre"].Value }
    return $resultado
}

# Ejecuta una consulta SELECT con parámetros y devuelve una DataTable
function Invoke-EtlConsulta {
    param(
        [System.Data.SqlClient.SqlConnection]$Conexion,
        [string]$Sql,
        [hashtable]$Parametros = @{},
        [int]$Timeout = 600
    )
    $comando = $Conexion.CreateCommand()
    $comando.CommandText = $Sql
    $comando.CommandTimeout = $Timeout
    foreach ($nombre in $Parametros.Keys) {
        $valor = $Parametros[$nombre]
        if ($null -eq $valor) { $valor = [DBNull]::Value }
        [void]$comando.Parameters.AddWithValue("@$nombre", $valor)
    }
    $tabla = New-Object System.Data.DataTable
    $adaptador = New-Object System.Data.SqlClient.SqlDataAdapter $comando
    [void]$adaptador.Fill($tabla)
    return ,$tabla
}

# Abre un lote para una rutina que no procesa archivos (rutinas 3 y 4)
function Start-EtlLote {
    param([System.Data.SqlClient.SqlConnection]$Conexion, [string]$Rutina)
    $r = Invoke-EtlProcedimiento $Conexion 'dbo.usp_IniciarLote' `
            @{ Rutina = $Rutina; Variante = 'A'; NombreArchivo = $null; HashArchivo = $null } `
            @{ LoteCargaID = [System.Data.SqlDbType]::Int; YaProcesado = [System.Data.SqlDbType]::Bit }
    return [int]$r.LoteCargaID
}

# Exporta una DataTable a CSV (UTF-8 con BOM para que Excel respete los acentos).
function Export-EtlCsv {
    param([System.Data.DataTable]$Tabla, [string]$Ruta)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $columnas = @($Tabla.Columns | ForEach-Object { $_.ColumnName })
    $lineas = New-Object System.Collections.Generic.List[string]
    $lineas.Add((($columnas | ForEach-Object { '"' + $_ + '"' }) -join ','))
    foreach ($fila in $Tabla.Rows) {
        $valores = foreach ($c in $columnas) {
            $v = $fila[$c]
            if ($v -is [DBNull])                          { $t = '' }
            elseif ($v -is [datetime])                    { $t = $v.ToString('yyyy-MM-dd HH:mm:ss', $inv) }
            elseif ($v -is [System.IFormattable])         { $t = $v.ToString($null, $inv) }
            else                                          { $t = [string]$v }
            '"' + $t.Replace('"', '""') + '"'
        }
        $lineas.Add(($valores -join ','))
    }
    [System.IO.File]::WriteAllLines($Ruta, $lineas.ToArray(), (New-Object System.Text.UTF8Encoding($true)))
}

# Copia una DataTable a una tabla de preparación con SqlBulkCopy (carga masiva)
function Write-EtlPreparacion {
    param(
        [System.Data.SqlClient.SqlConnection]$Conexion,
        [System.Data.DataTable]$Datos,
        [string]$Tabla
    )
    $copia = New-Object System.Data.SqlClient.SqlBulkCopy(
                 $Conexion, [System.Data.SqlClient.SqlBulkCopyOptions]::CheckConstraints, $null)
    $copia.DestinationTableName = $Tabla
    $copia.BatchSize = 5000
    $copia.BulkCopyTimeout = 600
    foreach ($columna in $Datos.Columns) {
        [void]$copia.ColumnMappings.Add($columna.ColumnName, $columna.ColumnName)
    }
    $copia.WriteToServer($Datos)
    $copia.Close()
}

# -
function Read-EtlLineas {
    param([string]$Ruta)
    $bytes = [System.IO.File]::ReadAllBytes($Ruta)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $texto = [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $texto = [System.Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2)
    } else {
        try {
            $utf8Estricto = New-Object System.Text.UTF8Encoding($false, $true)
            $texto = $utf8Estricto.GetString($bytes)
        } catch {
            $texto = [System.Text.Encoding]::GetEncoding(1252).GetString($bytes)
        }
    }
    return ,($texto -split "\r?\n")
}

# 'Código del producto' -> 'codigodelproducto' (sin acentos, espacios ni signos)
function ConvertTo-EtlClave {
    param([string]$Texto)
    if ($null -eq $Texto) { return '' }
    $normal = $Texto.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $normal.ToCharArray()) {
        $categoria = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c)
        if ($categoria -ne [System.Globalization.UnicodeCategory]::NonSpacingMark -and [char]::IsLetterOrDigit($c)) {
            [void]$sb.Append([char]::ToLowerInvariant($c))
        }
    }
    return $sb.ToString()
}

# Mueve el archivo procesado a otra carpeta, con fecha y hora al inicio del nombre
function Move-EtlArchivo {
    param([System.IO.FileInfo]$Archivo, [string]$Subcarpeta, [string]$Prefijo = '')
    $destino = Get-EtlRuta $Subcarpeta
    if (-not (Test-Path $destino)) { New-Item -ItemType Directory -Path $destino -Force | Out-Null }
    $nombre = '{0:yyyyMMdd_HHmmss}_{1}{2}' -f (Get-Date), $Prefijo, $Archivo.Name
    Move-Item -LiteralPath $Archivo.FullName -Destination (Join-Path $destino $nombre) -Force
    return $nombre
}

# -
$Script:FormatoCatalogo = @{
    Tabla        = 'dbo.stg_Productos'
    Columnas     = @('Codigo', 'Nombre', 'Impuesto1', 'Precio1', 'Estatus', 'CostoEstandar', 'FechaAlta', 'Unidad')
    Obligatorias = @('Codigo', 'Nombre')
    Anchos       = @{ Codigo = 100; Nombre = 400; Impuesto1 = 100; Precio1 = 100; Estatus = 100
                      CostoEstandar = 100; FechaAlta = 100; Unidad = 100 }
    Mapa         = @{
        'codigodelproducto' = 'Codigo';        'codigo'         = 'Codigo'
        'nombredelproducto' = 'Nombre';        'nombre'         = 'Nombre'
        'impuesto1'         = 'Impuesto1';     'iva'            = 'Impuesto1'
        'precio1'           = 'Precio1'
        'estatus'           = 'Estatus';       'status'         = 'Estatus'
        'costoestandar'     = 'CostoEstandar'
        'fechadealta'       = 'FechaAlta';     'fechaalta'      = 'FechaAlta'
        'unidad'            = 'Unidad';        'unidaddemedida' = 'Unidad'
    }
}

$Script:FormatoConteos = @{
    Tabla        = 'dbo.stg_Conteos'
    Columnas     = @('Codigo', 'Area', 'Seccion', 'Cantidad', 'Usuario', 'FechaConteo', 'Tipo', 'Motivo')
    Obligatorias = @('Codigo', 'Cantidad')
    Anchos       = @{ Codigo = 100; Area = 100; Seccion = 100; Cantidad = 100; Usuario = 100
                      FechaConteo = 100; Tipo = 100; Motivo = 400 }
    Mapa         = @{
        'codigo'      = 'Codigo';       'codigodelproducto' = 'Codigo'
        'area'        = 'Area'
        'seccion'     = 'Seccion'
        'cantidad'    = 'Cantidad'
        'usuario'     = 'Usuario';      'capturista'        = 'Usuario'
        'fechaconteo' = 'FechaConteo';  'fechadeconteo'     = 'FechaConteo';  'fecha' = 'FechaConteo'
        'tipo'        = 'Tipo';         'tipodemovimiento'  = 'Tipo'
        'motivo'      = 'Motivo'
    }
}

# Convierte las líneas de un archivo separado por tabuladores en una DataTable con la forma
function ConvertFrom-EtlArchivo {
    param([string[]]$Lineas, [hashtable]$Formato, [string]$NombreArchivo, [int]$LoteCargaID)

    $tabla = New-Object System.Data.DataTable
    foreach ($c in $Formato.Columnas) { [void]$tabla.Columns.Add($c, [string]) }
    [void]$tabla.Columns.Add('NombreArchivo', [string])
    [void]$tabla.Columns.Add('LoteCargaID', [int])
    [void]$tabla.Columns.Add('FilaOrigen', [int])

    $primera = 0
    while ($primera -lt $Lineas.Count -and [string]::IsNullOrWhiteSpace($Lineas[$primera])) { $primera++ }
    if ($primera -ge $Lineas.Count) { return ,$tabla }

    # ¿La primera línea es encabezado? (al menos dos columnas reconocidas)
    $indices = @{}
    $campos = $Lineas[$primera] -split "`t"
    for ($i = 0; $i -lt $campos.Count; $i++) {
        $clave = ConvertTo-EtlClave $campos[$i]
        if ($Formato.Mapa.ContainsKey($clave) -and -not $indices.ContainsKey($Formato.Mapa[$clave])) {
            $indices[$Formato.Mapa[$clave]] = $i
        }
    }
    if ($indices.Count -ge 2) {
        foreach ($o in $Formato.Obligatorias) {
            if (-not $indices.ContainsKey($o)) { throw "El encabezado del archivo no tiene la columna $o." }
        }
        $inicio = $primera + 1
    } else {
        $indices = @{}
        for ($i = 0; $i -lt $Formato.Columnas.Count; $i++) { $indices[$Formato.Columnas[$i]] = $i }
        $inicio = $primera
    }

    for ($n = $inicio; $n -lt $Lineas.Count; $n++) {
        $linea = $Lineas[$n]
        if ([string]::IsNullOrWhiteSpace($linea)) { continue }
        $campos = $linea -split "`t"
        $fila = $tabla.NewRow()
        foreach ($columna in $Formato.Columnas) {
            $valor = $null
            if ($indices.ContainsKey($columna) -and $indices[$columna] -lt $campos.Count) {
                $valor = $campos[$indices[$columna]]
                if ($valor.Length -gt $Formato.Anchos[$columna]) { $valor = $valor.Substring(0, $Formato.Anchos[$columna]) }
            }
            if ($null -eq $valor) { $fila[$columna] = [DBNull]::Value } else { $fila[$columna] = $valor }
        }
        $fila['NombreArchivo'] = $NombreArchivo
        $fila['LoteCargaID']   = $LoteCargaID
        $fila['FilaOrigen']    = $n + 1          # número de línea en el archivo
        $tabla.Rows.Add($fila)
    }
    return ,$tabla
}

# Muestra en pantalla cómo se interpretó un archivo (modo -SoloRevisar)
function Show-EtlRevision {
    param([System.Data.DataTable]$Datos, [string]$NombreArchivo, [string[]]$Columnas)
    Write-Host ("`n{0}: {1} filas de datos" -f $NombreArchivo, $Datos.Rows.Count)
    $Datos | ForEach-Object {
        $fila = $_
        $o = [ordered]@{ Fila = $fila.FilaOrigen }
        foreach ($c in $Columnas) { $o[$c] = "$($fila[$c])".Trim() }
        [pscustomobject]$o
    } | Format-Table -AutoSize | Out-String -Width 220 | Write-Host
}

# -
function Invoke-EtlCargaArchivos {
    param(
        [string]$Rutina,
        [string]$Titulo,
        [string]$CarpetaEntrada,
        [hashtable]$Formato,
        [string]$Procedimiento,
        [scriptblock]$Resumen,
        [int]$IdEvento = 1000,
        [switch]$SoloRevisar
    )
    $entrada = Get-EtlRuta $CarpetaEntrada
    $archivos = @(Get-ChildItem -Path $entrada -Filter '*.txt' -File -ErrorAction SilentlyContinue |
                  Sort-Object LastWriteTime)
    if ($archivos.Count -eq 0) {
        Write-EtlLog $Rutina "No hay archivos por procesar en $entrada."
        return 0
    }

    if ($SoloRevisar) {
        foreach ($archivo in $archivos) {
            $datos = ConvertFrom-EtlArchivo -Lineas (Read-EtlLineas $archivo.FullName) -Formato $Formato `
                                            -NombreArchivo $archivo.Name -LoteCargaID 0
            Show-EtlRevision $datos $archivo.Name $Formato.Columnas
        }
        return 0
    }

    try {
        $conexion = New-EtlConexion
    } catch {
        $err = Get-EtlMensajeError $_
        Write-EtlLog $Rutina "No se pudo conectar a SQL Server: $err" 'ERROR'
        Write-EtlEvento "$($Titulo): no se pudo conectar a SQL Server. $err" 'Error' ($IdEvento + 1)
        return 1
    }

    $codigoSalida = 0
    try {
        foreach ($archivo in $archivos) {
            $lote = $null
            try {
                Write-EtlLog $Rutina "Procesando $($archivo.Name)"
                $hash = (Get-FileHash -LiteralPath $archivo.FullName -Algorithm SHA256).Hash

                # 1) Abrir el lote (o detectar que el archivo ya se cargó)
                $r = Invoke-EtlProcedimiento $conexion 'dbo.usp_IniciarLote' `
                        @{ Rutina = $Rutina; Variante = 'A'; NombreArchivo = $archivo.Name; HashArchivo = $hash } `
                        @{ LoteCargaID = [System.Data.SqlDbType]::Int; YaProcesado = [System.Data.SqlDbType]::Bit }
                $lote = [int]$r.LoteCargaID

                if ($r.YaProcesado) {
                    $movido = Move-EtlArchivo $archivo 'Procesados' 'OMITIDO_'
                    $msg = "Lote $lote OMITIDO: $($archivo.Name) ya se había cargado (mismo nombre y contenido). Se movió a Procesados\$movido."
                    Write-EtlLog $Rutina $msg 'AVISO'
                    Write-EtlEvento "$($Titulo): $msg" 'Warning' ($IdEvento + 2)
                    continue
                }

                # 2) Leer y copiar sin transformar a la tabla de preparación
                $datos = ConvertFrom-EtlArchivo -Lineas (Read-EtlLineas $archivo.FullName) -Formato $Formato `
                                                -NombreArchivo $archivo.Name -LoteCargaID $lote
                Write-EtlLog $Rutina "Lote $($lote): $($datos.Rows.Count) filas leídas; copiando a $($Formato.Tabla)"
                if ($datos.Rows.Count -gt 0) {
                    Write-EtlPreparacion -Conexion $conexion -Datos $datos -Tabla $Formato.Tabla
                }

                # 3) Validar y cargar en SQL Server
                $res = Invoke-EtlProcedimiento $conexion $Procedimiento @{ LoteCargaID = $lote }
                $f = $res.Tabla.Rows[0]
                $msg = (& $Resumen $f) + " ($($archivo.Name))"

                if ($f.Estado -eq 'FALLIDO') {
                    Move-EtlArchivo $archivo 'Errores' | Out-Null
                    Write-EtlLog $Rutina $msg 'ERROR'
                    Write-EtlEvento "$($Titulo): $msg" 'Error' ($IdEvento + 3)
                    $codigoSalida = 1
                } else {
                    Move-EtlArchivo $archivo 'Procesados' | Out-Null
                    $tipo = 'Information'; $nivel = 'INFO'
                    if ($f.Estado -eq 'CON RECHAZOS') {
                        $tipo = 'Warning'; $nivel = 'AVISO'
                        $msg += ' Revise dbo.vw_Rechazos.'
                    }
                    Write-EtlLog $Rutina $msg $nivel
                    Write-EtlEvento "$($Titulo): $msg" $tipo $IdEvento
                }
            } catch {
                $err = Get-EtlMensajeError $_
                Write-EtlLog $Rutina "Error con $($archivo.Name): $err" 'ERROR'
                Write-EtlEvento "$($Titulo): error con $($archivo.Name). $err" 'Error' ($IdEvento + 3)
                if ($lote) {
                    try {
                        Invoke-EtlProcedimiento $conexion 'dbo.usp_FinalizarLote' `
                            @{ LoteCargaID = $lote; Estado = 'FALLIDO'; Mensaje = $err } | Out-Null
                    } catch { }
                }
                if (Test-Path -LiteralPath $archivo.FullName) { Move-EtlArchivo $archivo 'Errores' | Out-Null }
                $codigoSalida = 1
            }
        }
    } finally {
        $conexion.Close()
    }
    return $codigoSalida
}


# Mensaje legible de una excepción (incluye el error de SQL Server)
function Get-EtlMensajeError {
    param($Registro)
    $e = $Registro.Exception
    while ($e.InnerException) { $e = $e.InnerException }
    return $e.Message
}
