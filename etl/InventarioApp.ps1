# Interfaz de captura y consulta (Windows Forms, sin instalar nada)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

. "$PSScriptRoot\ETL_Comun.ps1"

# Apariencia: colores de la aplicación e icono (si falta el .ico, se usa el de Windows)
$Script:Tema = @{
    Primario       = [System.Drawing.Color]::FromArgb(31, 78, 140)
    PrimarioOscuro = [System.Drawing.Color]::FromArgb(22, 58, 107)
    Texto          = [System.Drawing.Color]::FromArgb(33, 37, 41)
    TextoSuave     = [System.Drawing.Color]::FromArgb(108, 117, 125)
    Borde          = [System.Drawing.Color]::FromArgb(200, 208, 220)
    Linea          = [System.Drawing.Color]::FromArgb(228, 232, 238)
    Encabezado     = [System.Drawing.Color]::FromArgb(234, 239, 246)
    Seleccion      = [System.Drawing.Color]::FromArgb(205, 224, 247)
    Hover          = [System.Drawing.Color]::FromArgb(232, 240, 250)
    Deshabilitado  = [System.Drawing.Color]::FromArgb(226, 229, 234)
}
$Script:NombreApp = 'Control de Inventario'
$Script:RutaIcono = Join-Path $PSScriptRoot 'Inventario.ico'
$Script:IconoApp = $null
try { if (Test-Path $Script:RutaIcono) { $Script:IconoApp = New-Object System.Drawing.Icon $Script:RutaIcono } } catch { }

$Inv = [System.Globalization.CultureInfo]::InvariantCulture
$Script:ArchivoCatalogo = $null
$Script:Producto = $null

# -
function Invoke-AppConsulta {
    param([string]$Sql, [hashtable]$Parametros = @{})
    $cn = New-EtlConexion
    try {
        $cmd = $cn.CreateCommand()
        $cmd.CommandText = $Sql
        $cmd.CommandTimeout = 60
        foreach ($k in $Parametros.Keys) {
            $v = $Parametros[$k]
            if ($null -eq $v) { $v = [DBNull]::Value }
            [void]$cmd.Parameters.AddWithValue("@$k", $v)
        }
        $t = New-Object System.Data.DataTable
        $da = New-Object System.Data.SqlClient.SqlDataAdapter $cmd
        [void]$da.Fill($t)
        return ,$t
    } finally {
        $cn.Close()
    }
}

function Show-Mensaje {
    param([string]$Texto, [string]$Icono = 'Information')
    [void][System.Windows.Forms.MessageBox]::Show($Texto, 'Inventario', 'OK', $Icono)
}

function New-Etiqueta {
    param([string]$Texto, [int]$X, [int]$Y, [int]$Ancho = 110)
    $c = New-Object System.Windows.Forms.Label
    $c.Text = $Texto
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($Ancho, 22)
    $c.TextAlign = 'MiddleLeft'
    return $c
}

function New-Boton {
    param([string]$Texto, [int]$X, [int]$Y, [int]$Ancho = 160, [int]$Alto = 30)
    $c = New-Object System.Windows.Forms.Button
    $c.Text = $Texto
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($Ancho, $Alto)
    $c.FlatStyle = 'Flat'
    $c.UseVisualStyleBackColor = $false
    $c.BackColor = [System.Drawing.Color]::White
    $c.FlatAppearance.BorderColor = $Script:Tema.Borde
    $c.FlatAppearance.MouseOverBackColor = $Script:Tema.Hover
    $c.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $c
}

# Botón de la acción principal (azul); se ve gris mientras está deshabilitado
function Set-BotonPrincipal {
    param($Boton)
    $Boton.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
    $Boton.FlatAppearance.MouseOverBackColor = $Script:Tema.PrimarioOscuro
    $Boton.FlatAppearance.MouseDownBackColor = $Script:Tema.PrimarioOscuro
    Update-BotonPrincipal $Boton
    $Boton.Add_EnabledChanged({ Update-BotonPrincipal $this })
}

function Update-BotonPrincipal {
    param($Boton)
    if ($Boton.Enabled) {
        $Boton.BackColor = $Script:Tema.Primario
        $Boton.ForeColor = [System.Drawing.Color]::White
        $Boton.FlatAppearance.BorderColor = $Script:Tema.Primario
    } else {
        $Boton.BackColor = $Script:Tema.Deshabilitado
        $Boton.ForeColor = [System.Drawing.Color]::Gray
        $Boton.FlatAppearance.BorderColor = $Script:Tema.Borde
    }
}

function New-Texto {
    param([int]$X, [int]$Y, [int]$Ancho = 200)
    $c = New-Object System.Windows.Forms.TextBox
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($Ancho, 24)
    return $c
}

function New-Lista {
    param([int]$X, [int]$Y, [int]$Ancho = 220)
    $c = New-Object System.Windows.Forms.ComboBox
    $c.DropDownStyle = 'DropDownList'
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($Ancho, 24)
    return $c
}

function New-Rejilla {
    param([int]$X = 0, [int]$Y = 0, [int]$Ancho = 100, [int]$Alto = 100, [switch]$Llenar,
          [string]$Ancha, [string[]]$Ocultas = @())
    $g = New-Object System.Windows.Forms.DataGridView
    $g.Location = New-Object System.Drawing.Point($X, $Y)
    $g.Size = New-Object System.Drawing.Size($Ancho, $Alto)
    if ($Llenar) { $g.Dock = 'Fill' }      # ocupa todo el espacio libre de la pestaña
    $g.ReadOnly = $true
    $g.AllowUserToAddRows = $false
    $g.AllowUserToDeleteRows = $false
    $g.AllowUserToResizeRows = $false
    $g.SelectionMode = 'FullRowSelect'
    $g.MultiSelect = $false
    $g.RowHeadersVisible = $false
    $g.AutoSizeColumnsMode = 'DisplayedCells'
    $g.BackgroundColor = [System.Drawing.Color]::White
    $g.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
    $g.BorderStyle = 'None'
    $g.CellBorderStyle = 'SingleHorizontal'
    $g.GridColor = $Script:Tema.Linea
    $g.EnableHeadersVisualStyles = $false
    $g.ColumnHeadersBorderStyle = 'Single'
    $g.ColumnHeadersHeightSizeMode = 'DisableResizing'
    $g.ColumnHeadersHeight = 30
    $g.ColumnHeadersDefaultCellStyle.BackColor = $Script:Tema.Encabezado
    $g.ColumnHeadersDefaultCellStyle.ForeColor = $Script:Tema.Texto
    $g.ColumnHeadersDefaultCellStyle.SelectionBackColor = $Script:Tema.Encabezado
    $g.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
    $g.DefaultCellStyle.SelectionBackColor = $Script:Tema.Seleccion
    $g.DefaultCellStyle.SelectionForeColor = $Script:Tema.Texto
    $g.RowTemplate.Height = 26
    $g.Tag = @{ Ancha = $Ancha; Ocultas = $Ocultas }
    $g.Add_DataBindingComplete({ Set-FormatoRejilla $this })
    return $g
}

# Formato común de las rejillas: números alineados a la derecha y sin ceros de más,
function Set-FormatoRejilla {
    param($Rejilla)
    $cfg = $Rejilla.Tag
    foreach ($c in $Rejilla.Columns) {
        if ($cfg.Ocultas -contains $c.Name) { $c.Visible = $false; continue }
        if ($c.ValueType -eq [decimal] -or $c.ValueType -eq [double]) {
            $c.DefaultCellStyle.Format = '#,0.####'
            $c.DefaultCellStyle.Alignment = 'MiddleRight'
        } elseif ($c.ValueType -eq [int] -or $c.ValueType -eq [long]) {
            $c.DefaultCellStyle.Alignment = 'MiddleRight'
        }
    }
    if ($cfg.Ancha -and $Rejilla.Columns.Contains($cfg.Ancha)) {
        $Rejilla.Columns[$cfg.Ancha].AutoSizeMode = 'Fill'
        $Rejilla.Columns[$cfg.Ancha].MinimumWidth = 220
    }
}

# Panel fijo arriba o abajo de una pestaña (los controles se colocan dentro con coordenadas)
function New-Panel {
    param([string]$Lado, [int]$Alto)
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = $Lado
    $p.Height = $Alto
    return $p
}

# Acomoda en un contenedor: la rejilla que llena el centro y los paneles de los lados.
function Add-Pestana {
    param($Pagina, $Rejilla, $Arriba, $Abajo, $Derecha)
    $Pagina.Controls.Add($Rejilla)
    if ($Derecha) { $Pagina.Controls.Add($Derecha) }
    if ($Arriba)  { $Pagina.Controls.Add($Arriba) }
    if ($Abajo)   { $Pagina.Controls.Add($Abajo) }
    $Rejilla.BringToFront()
}

function New-Casilla {
    param([string]$Texto, [int]$X, [int]$Y, [int]$Ancho = 160)
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $Texto
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($Ancho, 22)
    return $c
}

# Etiqueta de varias líneas para mensajes de resultado o notas de ayuda
function New-Mensaje {
    param([int]$X, [int]$Y, [int]$Ancho = 370, [int]$Alto = 60, [string]$Texto = '', [switch]$Nota)
    $c = New-Object System.Windows.Forms.Label
    $c.AutoSize = $false
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($Ancho, $Alto)
    $c.Text = $Texto
    if ($Nota) { $c.ForeColor = [System.Drawing.Color]::Gray }
    return $c
}

# Panel de formulario a la derecha de una lista; el título queda en .Tag para cambiarlo
function New-PanelFormulario {
    param([string]$Titulo, [int]$Ancho = 400)
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Right'
    $p.Width = $Ancho
    $p.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
    $t = New-Etiqueta $Titulo 12 10 ($Ancho - 24)
    $t.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    $p.Controls.Add($t)
    $p.Tag = $t
    return $p
}

function Add-Campo {
    param($Panel, [string]$Texto, $Control, [int]$Y, [int]$X = 12, [int]$AnchoEtiqueta = 118)
    $Panel.Controls.Add((New-Etiqueta $Texto $X $Y $AnchoEtiqueta))
    $Control.Location = New-Object System.Drawing.Point(($X + $AnchoEtiqueta + 5), $Y)
    $Panel.Controls.Add($Control)
}

function Format-Numero {
    param($Valor)
    if ($null -eq $Valor -or $Valor -is [DBNull]) { return '' }
    return ([decimal]$Valor).ToString('0.####', $Inv)
}

function Confirm-App {
    param([string]$Texto)
    return ([System.Windows.Forms.MessageBox]::Show($Texto, 'Inventario', 'YesNo', 'Question') -eq 'Yes')
}

# Mensaje legible de un error: el de SQL Server si lo hay, sin el texto de PowerShell
function Get-AppMensajeError {
    param($Registro)
    $e = $Registro.Exception
    while ($e) {
        if ($e -is [System.Data.SqlClient.SqlException]) { return $e.Message }
        $e = $e.InnerException
    }
    return $Registro.Exception.Message
}

# Selecciona en una rejilla el renglón cuyo campo tiene el valor indicado
function Select-FilaPorValor {
    param($Rejilla, [string]$Columna, $Valor)
    if ($null -eq $Valor) { return $null }
    foreach ($f in $Rejilla.Rows) {
        if ("$($f.Cells[$Columna].Value)" -eq "$Valor") {
            $visible = $Rejilla.Columns | Where-Object Visible | Select-Object -First 1
            if ($visible) { $Rejilla.CurrentCell = $f.Cells[$visible.Index] }
            return $f
        }
    }
    return $null
}

# Temporizador para buscar mientras se escribe: ejecuta la acción 0.4 s después de la última tecla
function New-TemporizadorBusqueda {
    param([scriptblock]$Accion)
    $t = New-Object System.Windows.Forms.Timer
    $t.Interval = 400
    $t.Tag = $Accion
    $t.Add_Tick({ $this.Stop(); & $this.Tag })
    return $t
}

# Prepara lo escrito en un buscador: "8 x 10" -> "8X10" y "5 / 8" -> "5/8",
function ConvertTo-TextoBusqueda {
    param([string]$Texto)
    $t = $Texto.Trim()
    $t = [regex]::Replace($t, '(\d)\s*[xX×\*]\s*(?=\d)', '$1X')
    $t = [regex]::Replace($t, '(\d)\s*/\s*(?=\d)', '$1/')
    return $t
}

# Condición SQL del filtro por palabras: todas las palabras de @f deben aparecer
function Get-CondicionFiltro {
    param([string[]]$Columnas)
    $claves = ($Columnas | ForEach-Object { "dbo.fn_ClaveBusqueda($_)" }) -join ', '
    return "NOT EXISTS (SELECT 1 FROM dbo.fn_PalabrasBusqueda(@f) w WHERE CHARINDEX(w.Clave, CONCAT_WS(N'|', $claves)) = 0)"
}

# Convierte la cantidad escrita (acepta 1.5 o 1,5) a decimal
function ConvertTo-Cantidad {
    param([string]$Texto)
    $t = $Texto.Trim()
    if ($t -match ',' -and $t -notmatch '\.') { $t = $t.Replace(',', '.') } else { $t = $t.Replace(',', '') }
    $v = [decimal]0
    if ([decimal]::TryParse($t, [System.Globalization.NumberStyles]::Number, $Inv, [ref]$v)) { return $v }
    return $null
}

# Ejecuta la tarea programada de una rutina y espera su resultado en BitacoraETL
function Start-AppRutina {
    param([string]$Tarea, [string]$NombreArchivo)
    $desde = (Get-Date).AddSeconds(-5)
    try {
        Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName $Tarea -ErrorAction Stop | Out-Null
    } catch {
        return "El archivo $NombreArchivo quedó en la carpeta de entrada, pero no se pudo iniciar la tarea '$Tarea' " +
               "($(Get-AppMensajeError $_)). Se procesará en la siguiente ejecución programada."
    }
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        for ($i = 0; $i -lt 180; $i++) {           # hasta 90 segundos
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 500
            $t = Invoke-AppConsulta -Sql @'
SELECT TOP (1) LoteCargaID, Estado, Mensaje
FROM dbo.BitacoraETL
WHERE NombreArchivo = @n AND Inicio >= @desde AND Estado <> 'EN PROCESO'
ORDER BY LoteCargaID DESC
'@ -Parametros @{ n = $NombreArchivo; desde = $desde }
            if ($t.Rows.Count -gt 0) {
                $r = $t.Rows[0]
                $texto = "Lote $($r.LoteCargaID): $($r.Estado). $($r.Mensaje)"
                if ($r.Estado -eq 'CON RECHAZOS') { $texto += "`r`nRevise los rechazos en la pestaña Consulta > Rechazos." }
                return $texto
            }
        }
        return "La rutina sigue en ejecución. Revise el resultado en la pestaña Consulta > Bitácora ETL."
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
}

# -
$Script:RutaApp = $PSCommandPath
$Script:ArchivoConexion = Join-Path $env:APPDATA 'InventarioDB\conexion.json'
$Script:EsServidor = Test-Path (Get-EtlRuta 'Entrada')     # ¿esta PC tiene las carpetas del ETL?
$Script:Sesion = $null
$Script:EnvioPendiente = $null                              # nombre del último envío de conteos que falló

function Read-AppConexion {
    $cfg = @{ Servidor = ''; Usuario = ''; UsarWindows = $false }
    if ($Script:EsServidor) { $cfg.Servidor = 'localhost'; $cfg.UsarWindows = $true }
    try {
        if (Test-Path $Script:ArchivoConexion) {
            $j = Get-Content $Script:ArchivoConexion -Raw | ConvertFrom-Json
            if ($j.Servidor) { $cfg.Servidor = [string]$j.Servidor }
            if ($j.Usuario) { $cfg.Usuario = [string]$j.Usuario }
            $cfg.UsarWindows = [bool]$j.UsarWindows
        }
    } catch { }
    return $cfg
}

function Save-AppConexion {
    param([string]$Servidor, [string]$Usuario, [bool]$UsarWindows)
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $Script:ArchivoConexion) | Out-Null
        [ordered]@{ Servidor = $Servidor; Usuario = $Usuario; UsarWindows = $UsarWindows } | ConvertTo-Json |
            Set-Content $Script:ArchivoConexion -Encoding UTF8
    } catch { }
}

function New-AppCadena {
    param([string]$Servidor, [string]$Usuario, [string]$Contrasena, [bool]$Windows)
    $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $b['Data Source'] = $Servidor
    $b['Initial Catalog'] = $Config.BaseDatos
    $b['Application Name'] = 'InventarioApp'
    $b['Connect Timeout'] = 8
    $b['Encrypt'] = $true                    # la comunicación por la red va cifrada
    $b['TrustServerCertificate'] = $true     # el servidor usa su certificado autofirmado
    if ($Windows) { $b['Integrated Security'] = $true }
    else {
        $b['User ID'] = 'inv.' + $Usuario
        $b['Password'] = $Contrasena
    }
    return $b.ConnectionString
}

# Traduce los errores de conexión más comunes a un mensaje para el usuario
function Get-AppMensajeConexion {
    param($Registro, [string]$Servidor)
    $e = $Registro.Exception
    while ($e -and -not ($e -is [System.Data.SqlClient.SqlException])) { $e = $e.InnerException }
    if (-not $e) { return (Get-AppMensajeError $Registro) }
    $n = $e.Number
    if ($n -eq 18456) { return 'Usuario o contraseña incorrectos.' }
    if ($n -eq 18470) { return 'La cuenta está deshabilitada. Pida al administrador que la active.' }
    if ($n -eq 18486) { return 'La cuenta se bloqueó por intentos fallidos. Pida al administrador una contraseña nueva.' }
    if ($n -in 18487, 18488) { return 'La contraseña expiró. Pida al administrador una nueva.' }
    if ($n -eq 4060) { return 'La cuenta no tiene acceso a la base InventarioDB.' }
    if ($n -in 208, 2812, 4121) { return 'Faltan los scripts 14 y 15 en el servidor (no existe fn_UsuarioSesion).' }
    if ($n -in -1, 2, 26, 40, 53, 258, 10060, 10061, 11001) {
        return 'No se pudo conectar con el servidor del inventario. Revise que esta PC esté conectada a la red del negocio y que el servidor esté encendido.'
    }
    return $e.Message
}

$formLogin = New-Object System.Windows.Forms.Form
$formLogin.Text = "$($Script:NombreApp) - Iniciar sesión"
$formLogin.FormBorderStyle = 'FixedDialog'
$formLogin.MaximizeBox = $false
$formLogin.MinimizeBox = $false
$formLogin.StartPosition = 'CenterScreen'
$formLogin.BackColor = [System.Drawing.Color]::White
$formLogin.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
if ($Script:IconoApp) { $formLogin.Icon = $Script:IconoApp }

# Encabezado: franja azul, icono, nombre y subtítulo
$panLoginEncabezado = New-Object System.Windows.Forms.Panel
$panLoginEncabezado.Dock = 'Top'
$panLoginEncabezado.Height = 84
$panLoginEncabezado.BackColor = [System.Drawing.Color]::White
$franjaLogin = New-Object System.Windows.Forms.Panel
$franjaLogin.Dock = 'Top'
$franjaLogin.Height = 5
$franjaLogin.BackColor = $Script:Tema.Primario
$panLoginEncabezado.Controls.Add($franjaLogin)
if ($Script:IconoApp) {
    $picLogin = New-Object System.Windows.Forms.PictureBox
    $picLogin.SizeMode = 'Zoom'
    $picLogin.Location = New-Object System.Drawing.Point(26, 20)
    $picLogin.Size = New-Object System.Drawing.Size(48, 48)
    try { $picLogin.Image = (New-Object System.Drawing.Icon($Script:RutaIcono, 48, 48)).ToBitmap() } catch { }
    $panLoginEncabezado.Controls.Add($picLogin)
}
$lblLoginTitulo = New-Object System.Windows.Forms.Label
$lblLoginTitulo.Text = $Script:NombreApp
$lblLoginTitulo.AutoSize = $true
$lblLoginTitulo.Location = New-Object System.Drawing.Point(86, 20)
$lblLoginTitulo.ForeColor = $Script:Tema.PrimarioOscuro
$lblLoginTitulo.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 15)
$lblLoginSubtitulo = New-Object System.Windows.Forms.Label
$lblLoginSubtitulo.Text = 'Inicie sesión con su usuario y contraseña'
$lblLoginSubtitulo.AutoSize = $true
$lblLoginSubtitulo.Location = New-Object System.Drawing.Point(88, 50)
$lblLoginSubtitulo.ForeColor = $Script:Tema.TextoSuave
$lineaLogin = New-Object System.Windows.Forms.Panel
$lineaLogin.Location = New-Object System.Drawing.Point(0, 83)
$lineaLogin.Size = New-Object System.Drawing.Size(600, 1)
$lineaLogin.BackColor = $Script:Tema.Linea
$panLoginEncabezado.Controls.AddRange(@($lblLoginTitulo, $lblLoginSubtitulo, $lineaLogin))

# Campos (la posición vertical la calcula Set-LoginDiseno)
$lblLoginServidor = New-Etiqueta 'Servidor:' 28 0 100
$txtLoginServidor = New-Texto 132 0 270
$chkLoginWindows = New-Casilla 'Usar mi cuenta de Windows' 132 0 270
$lblLoginUsuario = New-Etiqueta 'Usuario:' 28 0 100
$txtLoginUsuario = New-Texto 132 0 270
$lblLoginContrasena = New-Etiqueta 'Contraseña:' 28 0 100
$txtLoginContrasena = New-Texto 132 0 270
$txtLoginContrasena.UseSystemPasswordChar = $true
$lblLoginMsg = New-Mensaje 28 0 380 40
$lblLoginMsg.ForeColor = [System.Drawing.Color]::Firebrick
$btnLoginEntrar = New-Boton 'Entrar' 202 0 96 34
$btnLoginSalir = New-Boton 'Salir' 306 0 96 34
$btnLoginSalir.DialogResult = 'Cancel'
Set-BotonPrincipal $btnLoginEntrar
$lnkLoginServidor = New-Object System.Windows.Forms.LinkLabel
$lnkLoginServidor.AutoSize = $true
$lnkLoginServidor.Location = New-Object System.Drawing.Point(26, 0)
$lnkLoginServidor.LinkColor = $Script:Tema.TextoSuave
$lnkLoginServidor.ActiveLinkColor = $Script:Tema.Primario
$lnkLoginServidor.LinkBehavior = 'HoverUnderline'
$lnkLoginServidor.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
$formLogin.Controls.AddRange(@($panLoginEncabezado,
    $lblLoginServidor, $txtLoginServidor, $chkLoginWindows,
    $lblLoginUsuario, $txtLoginUsuario, $lblLoginContrasena, $txtLoginContrasena,
    $lblLoginMsg, $btnLoginEntrar, $btnLoginSalir, $lnkLoginServidor))
$formLogin.AcceptButton = $btnLoginEntrar
$formLogin.CancelButton = $btnLoginSalir

$cfgLogin = Read-AppConexion
$txtLoginServidor.Text = $cfgLogin.Servidor
$txtLoginUsuario.Text = $cfgLogin.Usuario
# La cuenta de Windows solo sirve en el servidor; en las demás PCs la opción ni se muestra
$chkLoginWindows.Visible = $Script:EsServidor
$chkLoginWindows.Checked = $Script:EsServidor -and $cfgLogin.UsarWindows
# El servidor (nombre o IP) queda oculto; solo se muestra si falta o si se pide con el enlace
$Script:LoginMostrarServidor = -not $cfgLogin.Servidor

function Set-LoginDiseno {
    $y = 104
    $lblLoginServidor.Visible = $Script:LoginMostrarServidor
    $txtLoginServidor.Visible = $Script:LoginMostrarServidor
    if ($Script:LoginMostrarServidor) { $lblLoginServidor.Top = $y + 1; $txtLoginServidor.Top = $y; $y += 38 }
    if ($Script:EsServidor) { $chkLoginWindows.Top = $y; $y += 32 }
    $lblLoginUsuario.Top = $y + 1; $txtLoginUsuario.Top = $y; $y += 38
    $lblLoginContrasena.Top = $y + 1; $txtLoginContrasena.Top = $y; $y += 40
    $lblLoginMsg.Top = $y; $y += 44
    $btnLoginEntrar.Top = $y; $btnLoginSalir.Top = $y
    $lnkLoginServidor.Top = $y + 9
    $lnkLoginServidor.Text = if ($Script:LoginMostrarServidor) { 'Ocultar conexión' } else { 'Configurar conexión' }
    $formLogin.ClientSize = New-Object System.Drawing.Size(430, ($y + 54))
}

function Update-LoginModo {
    $txtLoginUsuario.Enabled = -not $chkLoginWindows.Checked
    $txtLoginContrasena.Enabled = -not $chkLoginWindows.Checked
}
Set-LoginDiseno
Update-LoginModo
$chkLoginWindows.Add_CheckedChanged({ Update-LoginModo })
$lnkLoginServidor.Add_LinkClicked({
    $Script:LoginMostrarServidor = -not $Script:LoginMostrarServidor
    Set-LoginDiseno
    if ($Script:LoginMostrarServidor) { $txtLoginServidor.Focus() }
})
$formLogin.Add_Shown({
    if ($Script:LoginMostrarServidor -and -not $txtLoginServidor.Text) { $txtLoginServidor.Focus() }
    elseif ($chkLoginWindows.Checked) { $btnLoginEntrar.Focus() }
    elseif ($txtLoginUsuario.Text) { $txtLoginContrasena.Focus() }
    else { $txtLoginUsuario.Focus() }
})

$btnLoginEntrar.Add_Click({
    $servidor = $txtLoginServidor.Text.Trim()
    $windows = $chkLoginWindows.Checked
    $usuario = $txtLoginUsuario.Text.Trim().ToLower()
    $lblLoginMsg.ForeColor = [System.Drawing.Color]::Firebrick
    if (-not $servidor) {
        $Script:LoginMostrarServidor = $true; Set-LoginDiseno; $txtLoginServidor.Focus()
        $lblLoginMsg.Text = 'Escriba el nombre o la IP del servidor (se lo indica el administrador).'; return
    }
    if (-not $windows -and (-not $usuario -or -not $txtLoginContrasena.Text)) {
        $lblLoginMsg.Text = 'Escriba su usuario y contraseña.'; return
    }
    $lblLoginMsg.ForeColor = [System.Drawing.Color]::DimGray
    $lblLoginMsg.Text = 'Conectando…'
    $formLogin.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $Script:EtlCadenaConexion = New-AppCadena $servidor $usuario $txtLoginContrasena.Text $windows
        $t = Invoke-AppConsulta -Sql @'
SELECT s.Usuario, u.NombreCompleto, u.Rol, u.Activo
FROM (SELECT dbo.fn_UsuarioSesion() AS Usuario) s
LEFT JOIN dbo.Usuarios u ON u.NombreUsuario = s.Usuario
'@
        $r = $t.Rows[0]
        if ($windows) {
            $Script:Sesion = @{ Servidor = $servidor; Windows = $true; Usuario = $env:USERNAME
                                Nombre = "$env:USERDOMAIN\$env:USERNAME"; Rol = 'WINDOWS' }
        } else {
            if ($r.Usuario -is [DBNull]) { throw 'Este login no está ligado a un usuario de la aplicación.' }
            if (-not $r.Activo) { throw 'Su usuario está inactivo. Hable con el administrador.' }
            $Script:Sesion = @{ Servidor = $servidor; Windows = $false; Usuario = [string]$r.Usuario
                                Nombre = [string]$r.NombreCompleto; Rol = [string]$r.Rol }
        }
        Save-AppConexion $servidor $usuario $windows
        $formLogin.DialogResult = 'OK'
        $formLogin.Close()
    } catch {
        $Script:EtlCadenaConexion = $null
        $lblLoginMsg.ForeColor = [System.Drawing.Color]::Firebrick
        $lblLoginMsg.Text = Get-AppMensajeConexion $_ $servidor
        if (-not $windows) { $txtLoginContrasena.SelectAll(); $txtLoginContrasena.Focus() }
    } finally {
        $formLogin.Cursor = [System.Windows.Forms.Cursors]::Default
    }
})

if ($formLogin.ShowDialog() -ne 'OK' -or -not $Script:Sesion) { return }
$formLogin.Dispose()

# Desde otra PC (o con login de la aplicación) los archivos no se dejan en C:\InventarioETL:
$Script:ModoRed = (-not $Script:Sesion.Windows) -or (-not $Script:EsServidor)

# Envía un archivo ya leído (mismo lector del ETL) a usp_RecibirConteos o usp_RecibirCatalogo
function Invoke-AppRecibir {
    param([string]$Procedimiento, [string]$Tipo, [string[]]$Columnas, [System.Data.DataTable]$Datos,
          [string]$NombreArchivo, [string]$Ruta)
    $tvp = New-Object System.Data.DataTable
    [void]$tvp.Columns.Add('FilaOrigen', [int])
    foreach ($c in $Columnas) { [void]$tvp.Columns.Add($c, [string]) }       # mismo orden que el tipo tabla
    foreach ($f in $Datos.Rows) {
        $n = $tvp.NewRow()
        $n['FilaOrigen'] = $f['FilaOrigen']
        foreach ($c in $Columnas) { $n[$c] = $f[$c] }
        $tvp.Rows.Add($n)
    }
    $hash = (Get-FileHash -LiteralPath $Ruta -Algorithm SHA256).Hash         # igual que el ETL: detecta repetidos
    $cn = New-EtlConexion
    try {
        $cmd = $cn.CreateCommand()
        $cmd.CommandType = [System.Data.CommandType]::StoredProcedure
        $cmd.CommandText = $Procedimiento
        $cmd.CommandTimeout = 600
        [void]$cmd.Parameters.AddWithValue('@NombreArchivo', $NombreArchivo)
        [void]$cmd.Parameters.AddWithValue('@HashArchivo', $hash)
        $p = $cmd.Parameters.Add('@Filas', [System.Data.SqlDbType]::Structured)
        $p.TypeName = $Tipo
        $p.Value = $tvp
        $t = New-Object System.Data.DataTable
        $da = New-Object System.Data.SqlClient.SqlDataAdapter $cmd
        [void]$da.Fill($t)
        return $t.Rows[0]
    } finally {
        $cn.Close()
    }
}

# Mismo texto de resultado que muestra Start-AppRutina en el servidor
function Format-AppResultadoLote {
    param($Resumen)
    $lote = [int]$Resumen.LoteCargaID
    $b = Invoke-AppConsulta -Sql 'SELECT Estado, Mensaje FROM dbo.BitacoraETL WHERE LoteCargaID = @l' -Parametros @{ l = $lote }
    $texto = "Lote $($lote): $($b.Rows[0].Estado). $($b.Rows[0].Mensaje)"
    if ($b.Rows[0].Estado -eq 'CON RECHAZOS') { $texto += "`r`nRevise los rechazos en la pestaña Consulta > Rechazos." }
    return $texto
}

# Cambio de la propia contraseña (solo sesiones con login de la aplicación)
function Show-CambioContrasena {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Cambiar mi contraseña'
    if ($Script:IconoApp) { $f.Icon = $Script:IconoApp }
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.StartPosition = 'CenterParent'
    $f.ClientSize = New-Object System.Drawing.Size(380, 196)
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $actual = New-Texto 160 16 190;  $actual.UseSystemPasswordChar = $true
    $nueva = New-Texto 160 50 190;   $nueva.UseSystemPasswordChar = $true
    $repite = New-Texto 160 84 190;  $repite.UseSystemPasswordChar = $true
    $nota = New-Mensaje 16 114 350 34 -Nota -Texto 'Mínimo 8 caracteres; use mayúsculas, minúsculas y números.'
    $ok = New-Boton 'Cambiar' 160 152 95 30;    $ok.DialogResult = 'OK'
    $cancelar = New-Boton 'Cancelar' 265 152 95 30; $cancelar.DialogResult = 'Cancel'
    $f.Controls.AddRange(@((New-Etiqueta 'Contraseña actual:' 16 16 140), $actual,
                           (New-Etiqueta 'Contraseña nueva:' 16 50 140), $nueva,
                           (New-Etiqueta 'Confirmar nueva:' 16 84 140), $repite, $nota, $ok, $cancelar))
    $f.AcceptButton = $ok; $f.CancelButton = $cancelar
    try {
        while ($true) {
            if ($f.ShowDialog($form) -ne 'OK') { return }
            if ($nueva.Text -ne $repite.Text) { Show-Mensaje 'La confirmación no coincide con la contraseña nueva.' 'Warning'; continue }
            try {
                [void](Invoke-AppConsulta -Sql 'EXEC dbo.usp_CambiarMiContrasena @Actual = @a, @Nueva = @n' `
                                          -Parametros @{ a = $actual.Text; n = $nueva.Text })
                # Las conexiones siguientes deben usar la contraseña nueva
                $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder $Script:EtlCadenaConexion
                $b['Password'] = $nueva.Text
                $Script:EtlCadenaConexion = $b.ConnectionString
                Show-Mensaje 'Contraseña cambiada.'
                return
            } catch {
                Show-Mensaje (Get-AppMensajeError $_) 'Warning'
            }
        }
    } finally {
        $f.Dispose()
    }
}

# Un capturista solo captura a su nombre; el responsable de cambios siempre es quien inició sesión
function Set-AppSesionEnCombos {
    if ($Script:Sesion.Windows) { return }
    $yo = $Script:Sesion.Usuario
    if ($Script:Sesion.Rol -eq 'CAPTURISTA') {
        $cmbUsuario.SelectedValue = $yo
        $cmbUsuario.Enabled = $false
    }
    $cmbResponsable.SelectedValue = $yo
    $cmbResponsable.Enabled = $false
}

# -
$form = New-Object System.Windows.Forms.Form
$form.Text = "$($Script:NombreApp) - $($Script:Sesion.Nombre)"
if ($Script:IconoApp) { $form.Icon = $Script:IconoApp }
# Tamaño cómodo para capturar, sin pasarse de la pantalla
$areaPantalla = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Size = New-Object System.Drawing.Size([Math]::Min(1300, $areaPantalla.Width), [Math]::Min(880, $areaPantalla.Height))
$form.MinimumSize = New-Object System.Drawing.Size(1000, 680)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock = 'Fill'
$tabs.Padding = New-Object System.Drawing.Point(14, 5)      # pestañas más amplias
$tabCat = New-Object System.Windows.Forms.TabPage; $tabCat.Text = '1. Catálogo'
$tabCap = New-Object System.Windows.Forms.TabPage; $tabCap.Text = '2. Captura de conteos'
$tabCon = New-Object System.Windows.Forms.TabPage; $tabCon.Text = '3. Consulta'
$tabAdm = New-Object System.Windows.Forms.TabPage; $tabAdm.Text = '4. Administración'
$tabRep = New-Object System.Windows.Forms.TabPage; $tabRep.Text = '5. Reportes'
$tabCos = New-Object System.Windows.Forms.TabPage; $tabCos.Text = '6. Costos'
$tabs.TabPages.AddRange(@($tabCat, $tabCap, $tabCon, $tabAdm, $tabRep, $tabCos))

$barra = New-Object System.Windows.Forms.StatusStrip
$estado = New-Object System.Windows.Forms.ToolStripStatusLabel
$estado.Spring = $true                       # ocupa el espacio y deja el menú de cuenta a la derecha
$estado.TextAlign = 'MiddleLeft'
$menuCuenta = New-Object System.Windows.Forms.ToolStripDropDownButton
$menuCuenta.Text = "Mi cuenta: $($Script:Sesion.Usuario)"
$itemContrasena = $menuCuenta.DropDownItems.Add('Cambiar mi contraseña…')
$itemContrasena.Enabled = -not $Script:Sesion.Windows
$itemCerrar = $menuCuenta.DropDownItems.Add('Cerrar sesión')
[void]$barra.Items.Add($estado)
[void]$barra.Items.Add($menuCuenta)

# Banda superior con el nombre de la aplicación y quién está trabajando
$encabezado = New-Object System.Windows.Forms.Panel
$encabezado.Dock = 'Top'
$encabezado.Height = 48
$encabezado.BackColor = $Script:Tema.Primario
$lblEncTitulo = New-Object System.Windows.Forms.Label
$lblEncTitulo.Text = $Script:NombreApp
$lblEncTitulo.AutoSize = $true
$lblEncTitulo.Location = New-Object System.Drawing.Point(16, 11)
$lblEncTitulo.ForeColor = [System.Drawing.Color]::White
$lblEncTitulo.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 13)
$lblEncUsuario = New-Object System.Windows.Forms.Label
$lblEncUsuario.Dock = 'Right'
$lblEncUsuario.AutoSize = $false
$lblEncUsuario.Width = 460
$lblEncUsuario.TextAlign = 'MiddleRight'
$lblEncUsuario.Padding = New-Object System.Windows.Forms.Padding(0, 0, 18, 0)
$lblEncUsuario.ForeColor = [System.Drawing.Color]::FromArgb(214, 226, 242)
$rolVisible = if ($Script:Sesion.Windows) { 'Administrador' } else { (Get-Culture).TextInfo.ToTitleCase(([string]$Script:Sesion.Rol).ToLower()) }
$lblEncUsuario.Text = "$($Script:Sesion.Nombre)  ·  $rolVisible"
$encabezado.Controls.AddRange(@($lblEncTitulo, $lblEncUsuario))

$form.Controls.Add($tabs)
$form.Controls.Add($encabezado)
$form.Controls.Add($barra)
$tabs.BringToFront()                           # las pestañas llenan el espacio entre la banda y la barra

# -
$btnElegir = New-Boton 'Seleccionar archivo TXT…' 10 10 190
$lblArchivo = New-Etiqueta 'Ningún archivo seleccionado' 210 14 860
$gridCat = New-Rejilla -Llenar -Ancha 'Nombre'
$lblCatResumen = New-Etiqueta '' 10 6 1060
$btnCargarCat = New-Boton 'Cargar catálogo' 10 34 190 36
$btnCargarCat.Enabled = $false
$txtCatResultado = New-Object System.Windows.Forms.TextBox
$txtCatResultado.Multiline = $true
$txtCatResultado.ReadOnly = $true
$txtCatResultado.Location = New-Object System.Drawing.Point(210, 34)
$txtCatResultado.Size = New-Object System.Drawing.Size(860, 76)

$panCatArriba = New-Panel 'Top' 48
$panCatArriba.Controls.AddRange(@($btnElegir, $lblArchivo))
$panCatAbajo = New-Panel 'Bottom' 118
$panCatAbajo.Controls.AddRange(@($lblCatResumen, $btnCargarCat, $txtCatResultado))
Add-Pestana $tabCat $gridCat $panCatArriba $panCatAbajo

$btnElegir.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Filter = 'Archivos de texto (*.txt)|*.txt|Todos los archivos (*.*)|*.*'
    $dlg.Title = 'Catálogo exportado del sistema administrativo'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    try {
        $datos = ConvertFrom-EtlArchivo -Lineas (Read-EtlLineas $dlg.FileName) -Formato $FormatoCatalogo `
                                        -NombreArchivo (Split-Path $dlg.FileName -Leaf) -LoteCargaID 0
        $vista = New-Object System.Data.DataTable
        $cols = @('Linea') + $FormatoCatalogo.Columnas
        foreach ($c in $cols) { [void]$vista.Columns.Add($c, [string]) }
        foreach ($f in $datos.Rows) {
            $r = $vista.NewRow()
            $r['Linea'] = [string]$f['FilaOrigen']
            foreach ($c in $FormatoCatalogo.Columnas) { $r[$c] = "$($f[$c])".Trim() }
            $vista.Rows.Add($r)
        }
        $gridCat.DataSource = $vista
        $Script:ArchivoCatalogo = $dlg.FileName
        $Script:DatosCatalogo = $datos
        $lblArchivo.Text = $dlg.FileName
        $lblCatResumen.Text = "$($datos.Rows.Count) productos leídos. Revise que cada columna tenga el dato correcto y pulse 'Cargar catálogo'."
        $btnCargarCat.Enabled = ($datos.Rows.Count -gt 0)
        $txtCatResultado.Text = ''
    } catch {
        Show-Mensaje "No se pudo leer el archivo: $(Get-AppMensajeError $_)" 'Error'
    }
})

$btnCargarCat.Add_Click({
    if (-not $Script:ArchivoCatalogo) { return }
    try {
        $nombre = Split-Path $Script:ArchivoCatalogo -Leaf
        $btnCargarCat.Enabled = $false
        if ($Script:ModoRed) {
            # Desde otra PC: se envía lo leído y el servidor ejecuta la rutina 1 (usp_RecibirCatalogo)
            $txtCatResultado.Text = "Enviando $($Script:DatosCatalogo.Rows.Count) productos al servidor…"
            $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $r = Invoke-AppRecibir -Procedimiento 'dbo.usp_RecibirCatalogo' -Tipo 'dbo.tt_Productos' `
                                       -Columnas $FormatoCatalogo.Columnas -Datos $Script:DatosCatalogo `
                                       -NombreArchivo $nombre -Ruta $Script:ArchivoCatalogo
                $txtCatResultado.Text = Format-AppResultadoLote $r
            } finally {
                $form.Cursor = [System.Windows.Forms.Cursors]::Default
            }
        } else {
            Copy-Item -LiteralPath $Script:ArchivoCatalogo -Destination (Join-Path (Get-EtlRuta 'Entrada\Catalogo') $nombre) -Force
            $txtCatResultado.Text = 'Cargando… la rutina 1 está procesando el archivo.'
            $txtCatResultado.Text = Start-AppRutina 'R1 - Carga del catalogo' $nombre
        }
    } catch {
        Show-Mensaje "No se pudo cargar: $(Get-AppMensajeError $_)" 'Error'
    } finally {
        $btnCargarCat.Enabled = $true
    }
})

# -
$cmbUsuario = New-Lista 120 10 260
$dtpFecha = New-Object System.Windows.Forms.DateTimePicker
$dtpFecha.Format = 'Custom'
$dtpFecha.CustomFormat = 'dd/MM/yyyy'
$dtpFecha.Location = New-Object System.Drawing.Point(530, 10)
$dtpFecha.Size = New-Object System.Drawing.Size(130, 24)
$dtpFecha.Value = (Get-Date).Date
$dtpFecha.MaxDate = (Get-Date).Date.AddDays(1).AddSeconds(-1)

$cmbArea = New-Lista 120 42 260
$cmbSeccion = New-Lista 530 42 200

$panCapDatos = New-Panel 'Top' 76
$panCapDatos.Controls.AddRange(@(
    (New-Etiqueta 'Capturista:' 10 10), $cmbUsuario, (New-Etiqueta 'Fecha del conteo:' 400 10 125), $dtpFecha,
    (New-Etiqueta 'Área:' 10 42), $cmbArea, (New-Etiqueta 'Sección:' 400 42 125), $cmbSeccion
))

# Buscador
$txtBuscar = New-Texto 120 8 420
$txtBuscar.Font = New-Object System.Drawing.Font('Segoe UI', 10)
$btnBuscar = New-Boton 'Buscar' 550 6 100 30
$lblAyudaBuscar = New-Etiqueta 'Código o palabras del nombre (ej. "lona 8x10"). Flecha abajo para recorrer, Enter para elegir.' 660 11 600
$lblAyudaBuscar.ForeColor = [System.Drawing.Color]::Gray
$panBuscar = New-Panel 'Top' 44
$panBuscar.Controls.AddRange(@((New-Etiqueta 'Buscar producto:' 10 11), $txtBuscar, $btnBuscar, $lblAyudaBuscar))

$gridBuscar = New-Rejilla -Llenar -Ancha 'Nombre'
$gridBuscar.Font = New-Object System.Drawing.Font('Segoe UI', 10)
$gridBuscar.RowTemplate.Height = 28

# Renglón que se captura
$txtCodigo = New-Texto 120 8 160
$lblProducto = New-Etiqueta '' 290 8 760
$lblProducto.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)

$rbConteo = New-Object System.Windows.Forms.RadioButton
$rbConteo.Text = 'CONTEO (lo contado se suma)'
$rbConteo.Location = New-Object System.Drawing.Point(120, 40)
$rbConteo.Size = New-Object System.Drawing.Size(220, 22)
$rbConteo.Checked = $true
$rbAjuste = New-Object System.Windows.Forms.RadioButton
$rbAjuste.Text = 'AJUSTE (+ o -, con motivo)'
$rbAjuste.Location = New-Object System.Drawing.Point(350, 40)
$rbAjuste.Size = New-Object System.Drawing.Size(220, 22)

$txtCantidad = New-Texto 120 72 110
$txtMotivo = New-Texto 315 72 420
$txtMotivo.Enabled = $false
$btnAgregar = New-Boton 'Agregar a la lista' 750 68 180 32

$panEntrada = New-Panel 'Top' 110
$panEntrada.Controls.AddRange(@(
    (New-Etiqueta 'Código:' 10 8), $txtCodigo, $lblProducto,
    (New-Etiqueta 'Tipo:' 10 40), $rbConteo, $rbAjuste,
    (New-Etiqueta 'Cantidad:' 10 72), $txtCantidad, (New-Etiqueta 'Motivo:' 250 72 60), $txtMotivo,
    $btnAgregar
))

$gridPend = New-Rejilla -Llenar -Ancha 'Producto'
$btnQuitar = New-Boton 'Quitar renglón' 10 8 140 34
$btnGenerar = New-Boton 'Generar archivo de conteos' 160 8 220 34
$chkProcesar = New-Object System.Windows.Forms.CheckBox
$chkProcesar.Text = 'Procesar en cuanto se genere (rutina 2)'
$chkProcesar.Location = New-Object System.Drawing.Point(395, 14)
$chkProcesar.Size = New-Object System.Drawing.Size(280, 22)
$chkProcesar.Checked = $true
$lblCapEstado = New-Etiqueta '' 680 8 400
$lblCapEstado.Size = New-Object System.Drawing.Size(400, 36)
$panCapAbajo = New-Panel 'Bottom' 52
$panCapAbajo.Controls.AddRange(@($btnQuitar, $btnGenerar, $chkProcesar, $lblCapEstado))

$splitCap = New-Object System.Windows.Forms.SplitContainer
$splitCap.Dock = 'Fill'
$splitCap.Orientation = 'Horizontal'
$splitCap.SplitterWidth = 6
$splitCap.BackColor = [System.Drawing.Color]::Gainsboro          # la barra divisoria se ve gris
$splitCap.Panel1.BackColor = [System.Drawing.SystemColors]::Control
$splitCap.Panel2.BackColor = [System.Drawing.SystemColors]::Control
Add-Pestana $splitCap.Panel1 $gridBuscar $panBuscar $null
Add-Pestana $splitCap.Panel2 $gridPend $panEntrada $panCapAbajo
Add-Pestana $tabCap $splitCap $panCapDatos $null

# La división se ajusta cuando la pestaña ya tiene tamaño real (antes WinForms la rechaza)
$Script:DivisionLista = $false
function Set-DivisionCaptura {
    if ($Script:DivisionLista -or $splitCap.Height -lt 400) { return }
    try {
        $splitCap.Panel1MinSize = 140
        $splitCap.Panel2MinSize = 230
        $splitCap.SplitterDistance = [int]($splitCap.Height * 0.55)
        $Script:DivisionLista = $true
    } catch { }
}
$splitCap.Add_SizeChanged({ Set-DivisionCaptura })

# Renglones pendientes de generar
$tablaPend = New-Object System.Data.DataTable
foreach ($c in @('Codigo', 'Producto', 'Area', 'Seccion', 'Cantidad', 'Tipo', 'Motivo', 'Usuario', 'FechaConteo')) {
    [void]$tablaPend.Columns.Add($c, [string])
}
$gridPend.DataSource = $tablaPend

function Update-Secciones {
    $cmbSeccion.DataSource = $null
    if ($cmbArea.SelectedValue -isnot [int]) { return }
    $t = Invoke-AppConsulta -Sql 'SELECT Nombre FROM dbo.Secciones WHERE AreaID = @a AND Activo = 1 ORDER BY Nombre' `
                            -Parametros @{ a = [int]$cmbArea.SelectedValue }
    $cmbSeccion.DisplayMember = 'Nombre'
    $cmbSeccion.ValueMember = 'Nombre'
    $cmbSeccion.DataSource = $t
}

function Find-Producto {
    $Script:Producto = $null
    $lblProducto.ForeColor = [System.Drawing.Color]::Black
    $codigo = $txtCodigo.Text.Trim()
    if (-not $codigo) { $lblProducto.Text = ''; return }
    $t = Invoke-AppConsulta -Sql @'
SELECT p.Codigo, p.Nombre, p.UnidadMedida, u.PermiteDecimales, p.Activo
FROM dbo.Productos p
JOIN dbo.UnidadesMedida u ON u.UnidadMedida = p.UnidadMedida
WHERE p.Codigo = dbo.fn_NormalizarCodigo(@c)
'@ -Parametros @{ c = $codigo }
    if ($t.Rows.Count -eq 0) {
        $lblProducto.ForeColor = [System.Drawing.Color]::Firebrick
        $lblProducto.Text = 'No existe ese código en el catálogo.'
    } elseif (-not $t.Rows[0].Activo) {
        $lblProducto.ForeColor = [System.Drawing.Color]::Firebrick
        $lblProducto.Text = "$($t.Rows[0].Nombre) — producto INACTIVO, no admite conteos."
    } else {
        $Script:Producto = $t.Rows[0]
        $lblProducto.Text = "$($t.Rows[0].Nombre)   ($($t.Rows[0].UnidadMedida))"
    }
}

$cmbArea.Add_SelectedIndexChanged({ try { Update-Secciones } catch { } })

# Búsqueda: se lanza sola 0.3 s después de dejar de escribir (o con Enter / botón Buscar).
function Search-Productos {
    $texto = ConvertTo-TextoBusqueda $txtBuscar.Text
    if ($texto.Length -lt 2) { $gridBuscar.DataSource = $null; return }
    try {
        $gridBuscar.DataSource = Invoke-AppConsulta -Sql 'EXEC dbo.usp_BuscarProductos @Texto = @t' -Parametros @{ t = $texto }
    } catch {
        Show-Mensaje "Error al buscar: $(Get-AppMensajeError $_)" 'Error'
    }
}

function Select-ProductoBuscado {
    param([int]$Fila)
    if ($Fila -lt 0 -or $Fila -ge $gridBuscar.Rows.Count) { return }
    $txtCodigo.Text = [string]$gridBuscar.Rows[$Fila].Cells['Codigo'].Value
    try { Find-Producto } catch { }
    $txtCantidad.Focus()
}

$timerBuscar = New-Object System.Windows.Forms.Timer
$timerBuscar.Interval = 300
$timerBuscar.Add_Tick({ $timerBuscar.Stop(); Search-Productos })

$txtBuscar.Add_TextChanged({ $timerBuscar.Stop(); $timerBuscar.Start() })
$btnBuscar.Add_Click({ $timerBuscar.Stop(); Search-Productos })
$txtBuscar.Add_KeyDown({
    if ($_.KeyCode -eq 'Enter') {
        $_.SuppressKeyPress = $true
        $timerBuscar.Stop(); Search-Productos
        if ($gridBuscar.Rows.Count -eq 1) { Select-ProductoBuscado 0 }   # un solo resultado: se elige directo
    } elseif ($_.KeyCode -eq 'Down' -and $gridBuscar.Rows.Count -gt 0) {
        $_.SuppressKeyPress = $true
        $gridBuscar.Focus()                                               # flecha abajo: pasar a los resultados
    }
})

$gridBuscar.Add_CellDoubleClick({ Select-ProductoBuscado $_.RowIndex })
$gridBuscar.Add_CellClick({ Select-ProductoBuscado $_.RowIndex })
$gridBuscar.Add_KeyDown({
    if ($_.KeyCode -eq 'Enter' -and $gridBuscar.CurrentRow) {
        $_.SuppressKeyPress = $true
        Select-ProductoBuscado $gridBuscar.CurrentRow.Index
    }
})
$txtCodigo.Add_Leave({ try { Find-Producto } catch { } })
$txtCodigo.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { $_.SuppressKeyPress = $true; try { Find-Producto } catch { }; $txtCantidad.Focus() } })
$rbAjuste.Add_CheckedChanged({ $txtMotivo.Enabled = $rbAjuste.Checked; if (-not $rbAjuste.Checked) { $txtMotivo.Text = '' } })
$txtCantidad.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { $_.SuppressKeyPress = $true; $btnAgregar.PerformClick() } })

$btnAgregar.Add_Click({
    try {
        if (-not $cmbUsuario.SelectedValue) { Show-Mensaje 'Elija el capturista.' 'Warning'; return }
        if (-not $cmbArea.SelectedValue -or -not $cmbSeccion.SelectedValue) { Show-Mensaje 'Elija el área y la sección.' 'Warning'; return }
        Find-Producto
        if (-not $Script:Producto) { Show-Mensaje 'Seleccione un producto válido y activo.' 'Warning'; return }

        $cantidad = ConvertTo-Cantidad $txtCantidad.Text
        if ($null -eq $cantidad) { Show-Mensaje 'La cantidad no es un número.' 'Warning'; return }
        $tipo = if ($rbAjuste.Checked) { 'AJUSTE' } else { 'CONTEO' }
        $motivo = ($txtMotivo.Text -replace '[\t\r\n]+', ' ').Trim()

        if ($tipo -eq 'CONTEO' -and $cantidad -lt 0) { Show-Mensaje 'En un CONTEO la cantidad no puede ser negativa. Para restar use AJUSTE.' 'Warning'; return }
        if ($tipo -eq 'AJUSTE' -and $cantidad -eq 0) { Show-Mensaje 'Un AJUSTE debe ser distinto de 0.' 'Warning'; return }
        if ($tipo -eq 'AJUSTE' -and -not $motivo) { Show-Mensaje 'Todo AJUSTE debe llevar motivo.' 'Warning'; return }
        if (-not $Script:Producto.PermiteDecimales -and $cantidad -ne [decimal]::Truncate($cantidad)) {
            Show-Mensaje "El producto se maneja por $($Script:Producto.UnidadMedida): solo admite cantidades enteras." 'Warning'; return
        }

        $area = [string]$cmbArea.Text
        $seccion = [string]$cmbSeccion.SelectedValue
        $codigo = [string]$Script:Producto.Codigo

        # Un ajuste negativo no puede dejar la sección por debajo de 0 (existencia actual + lo pendiente)
        if ($tipo -eq 'AJUSTE' -and $cantidad -lt 0) {
            $t = Invoke-AppConsulta -Sql 'SELECT Cantidad FROM dbo.vw_ExistenciaPorSeccion WHERE Codigo = @c AND Area = @a AND Seccion = @s' `
                                    -Parametros @{ c = $codigo; a = $area; s = $seccion }
            $actual = [decimal]0
            if ($t.Rows.Count -gt 0) { $actual = [decimal]$t.Rows[0].Cantidad }
            foreach ($p in $tablaPend.Rows) {
                if ($p.Codigo -eq $codigo -and $p.Area -eq $area -and $p.Seccion -eq $seccion) {
                    $actual += [decimal]::Parse($p.Cantidad, $Inv)
                }
            }
            if ($actual + $cantidad -lt 0) {
                Show-Mensaje "La sección tiene $actual (incluyendo lo pendiente); el ajuste la dejaría en negativo." 'Warning'; return
            }
        }

        $r = $tablaPend.NewRow()
        $r['Codigo'] = $codigo
        $r['Producto'] = [string]$Script:Producto.Nombre
        $r['Area'] = $area
        $r['Seccion'] = $seccion
        $r['Cantidad'] = $cantidad.ToString($Inv)
        $r['Tipo'] = $tipo
        $r['Motivo'] = $motivo
        $r['Usuario'] = [string]$cmbUsuario.SelectedValue
        $r['FechaConteo'] = $dtpFecha.Value.ToString('yyyy-MM-dd')
        $tablaPend.Rows.Add($r)
        $Script:EnvioPendiente = $null

        $txtCodigo.Text = ''; $lblProducto.Text = ''; $txtCantidad.Text = ''; $txtMotivo.Text = ''
        $Script:Producto = $null
        $rbConteo.Checked = $true
        $lblCapEstado.Text = "$($tablaPend.Rows.Count) renglones en la lista."
        $txtBuscar.Focus(); $txtBuscar.SelectAll()
    } catch {
        Show-Mensaje "No se pudo agregar: $(Get-AppMensajeError $_)" 'Error'
    }
})

$btnQuitar.Add_Click({
    if ($gridPend.CurrentRow -and $gridPend.CurrentRow.DataBoundItem) {
        $tablaPend.Rows.Remove($gridPend.CurrentRow.DataBoundItem.Row)
        $Script:EnvioPendiente = $null
        $lblCapEstado.Text = "$($tablaPend.Rows.Count) renglones en la lista."
    }
})

$btnGenerar.Add_Click({
    if ($tablaPend.Rows.Count -eq 0) { Show-Mensaje 'No hay renglones para generar.' 'Warning'; return }
    # Si el envío anterior falló, se reintenta con el MISMO nombre: si el servidor sí lo había
    $nombre = $Script:EnvioPendiente
    if (-not $nombre) { $nombre = 'conteos_{0}_{1:yyyyMMdd_HHmmss}.txt' -f $cmbUsuario.SelectedValue, (Get-Date) }
    $lineas = New-Object System.Collections.Generic.List[string]
    $lineas.Add("Codigo`tArea`tSeccion`tCantidad`tUsuario`tFechaConteo`tTipo`tMotivo")
    foreach ($p in $tablaPend.Rows) {
        $lineas.Add(($p.Codigo, $p.Area, $p.Seccion, $p.Cantidad, $p.Usuario, $p.FechaConteo, $p.Tipo, $p.Motivo) -join "`t")
    }
    $total = $tablaPend.Rows.Count
    $utf8 = New-Object System.Text.UTF8Encoding($true)

    if ($Script:ModoRed) {
        try {
            # Copia local del archivo (respaldo y evidencia) y envío al servidor
            $carpeta = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Inventario\Conteos'
            New-Item -ItemType Directory -Force -Path $carpeta | Out-Null
            $ruta = Join-Path $carpeta $nombre
            [System.IO.File]::WriteAllLines($ruta, $lineas.ToArray(), $utf8)
            $datos = ConvertFrom-EtlArchivo -Lineas (Read-EtlLineas $ruta) -Formato $FormatoConteos `
                                            -NombreArchivo $nombre -LoteCargaID 0
            $lblCapEstado.Text = 'Enviando al servidor…'
            $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            [System.Windows.Forms.Application]::DoEvents()
            $r = Invoke-AppRecibir -Procedimiento 'dbo.usp_RecibirConteos' -Tipo 'dbo.tt_Conteos' `
                                   -Columnas $FormatoConteos.Columnas -Datos $datos -NombreArchivo $nombre -Ruta $ruta
            $Script:EnvioPendiente = $null
            $tablaPend.Clear()
            $lblCapEstado.Text = "Último envío: $nombre"
            Show-Mensaje ("Se enviaron $total renglones ($nombre).`r`nCopia guardada en $carpeta.`r`n`r`n" + (Format-AppResultadoLote $r))
        } catch {
            $Script:EnvioPendiente = $nombre
            $lblCapEstado.Text = 'El envío falló: los renglones siguen en la lista.'
            Show-Mensaje ("No se pudo enviar al servidor: $(Get-AppMensajeError $_)`r`n`r`n" +
                          'Los renglones siguen en la lista. Pulse otra vez el botón para reintentar.') 'Warning'
        } finally {
            $form.Cursor = [System.Windows.Forms.Cursors]::Default
        }
        return
    }

    try {
        $carpeta = Get-EtlRuta 'Entrada\Conteos'
        # Se escribe con otra extensión y luego se renombra, para que la rutina 2 nunca lea un archivo a medias
        $temporal = Join-Path $carpeta ([System.IO.Path]::ChangeExtension($nombre, '.tmp'))
        [System.IO.File]::WriteAllLines($temporal, $lineas.ToArray(), $utf8)
        Move-Item -LiteralPath $temporal -Destination (Join-Path $carpeta $nombre) -Force
        $Script:EnvioPendiente = $null
        $tablaPend.Clear()

        $mensaje = "Se generó $nombre con $total renglones en $carpeta."
        if ($chkProcesar.Checked) {
            $lblCapEstado.Text = 'Procesando con la rutina 2…'
            $mensaje += "`r`n`r`n" + (Start-AppRutina 'R2 - Ingesta de conteos' $nombre)
        } else {
            $mensaje += "`r`nSe procesará en la ejecución programada de la rutina 2."
        }
        $lblCapEstado.Text = "Último archivo: $nombre"
        Show-Mensaje $mensaje
    } catch {
        Show-Mensaje "No se pudo generar el archivo: $(Get-AppMensajeError $_)" 'Error'
    }
})

# -
$Consultas = [ordered]@{
    'Existencia total' = @{ Columnas = 'Codigo', 'Producto'; Sql = @'
SELECT Codigo, Producto, UnidadMedida, ExistenciaTotal, ValorInventario, SeccionesRegistradas, UltimaActualizacion
FROM dbo.vw_ExistenciaTotal
WHERE {FILTRO}
ORDER BY Codigo
'@ }
    'Existencia por sección' = @{ Columnas = 'Codigo', 'Producto', 'Area', 'Seccion'; Sql = @'
SELECT Codigo, Producto, Area, Seccion, Cantidad, UnidadMedida, FechaUltimaActualizacion
FROM dbo.vw_ExistenciaPorSeccion
WHERE {FILTRO}
ORDER BY Codigo, Area, Seccion
'@ }
    'Historial de movimientos' = @{ Columnas = 'Codigo', 'Producto', 'Area', 'Seccion', 'TipoMovimiento', 'Usuario', 'Motivo'; Sql = @'
SELECT TOP (1000) MovimientoID, Codigo, Producto, Area, Seccion, TipoMovimiento, CantidadAnterior, Diferencia,
       CantidadNueva, ExistenciaTotalProducto, Motivo, Usuario, FechaConteo, FechaHoraMovimiento, LoteCargaID
FROM dbo.vw_HistorialMovimientos
WHERE {FILTRO}
ORDER BY MovimientoID DESC
'@ }
    'Productos sin conteo' = @{ Columnas = 'Codigo', 'Producto'; Sql = @'
SELECT Codigo, Producto, UnidadMedida, FechaAlta
FROM dbo.vw_ProductosSinConteo
WHERE {FILTRO}
ORDER BY Codigo
'@ }
    'Bitácora ETL' = @{ Columnas = 'NombreArchivo', 'Rutina', 'Estado'; Sql = @'
SELECT TOP (200) LoteCargaID, Rutina, Variante, NombreArchivo, Estado, FilasLeidas, FilasCargadas,
       FilasRechazadas, DuracionMs, Mensaje, EjecutadoPor, Inicio, Fin
FROM dbo.BitacoraETL
WHERE {FILTRO}
ORDER BY LoteCargaID DESC
'@ }
    'Rechazos' = @{ Columnas = 'NombreArchivo', 'Rutina', 'CausaRechazo', 'DatosFila'; Sql = @'
SELECT TOP (500) RechazoID, LoteCargaID, Rutina, NombreArchivo, FilaOrigen, CausaRechazo, DatosFila, FechaRegistro
FROM dbo.vw_Rechazos
WHERE {FILTRO}
ORDER BY RechazoID DESC
'@ }
}

$cmbVer = New-Lista 60 10 220
foreach ($k in $Consultas.Keys) { [void]$cmbVer.Items.Add($k) }
$cmbVer.SelectedIndex = 0
$txtFiltro = New-Texto 350 10 300
$btnActualizar = New-Boton 'Actualizar' 660 8 120 28
$gridCon = New-Rejilla -Llenar -Ancha 'Producto'
$lblConResumen = New-Etiqueta '' 790 12 300
$panConArriba = New-Panel 'Top' 44
$panConArriba.Controls.AddRange(@((New-Etiqueta 'Ver:' 10 10 45), $cmbVer, (New-Etiqueta 'Filtro:' 295 10 50),
                                  $txtFiltro, $btnActualizar, $lblConResumen))
Add-Pestana $tabCon $gridCon $panConArriba $null

function Update-Consulta {
    try {
        $def = $Consultas[$cmbVer.SelectedItem]
        $sql = $def.Sql.Replace('{FILTRO}', (Get-CondicionFiltro $def.Columnas))
        $f = ConvertTo-TextoBusqueda $txtFiltro.Text
        $valor = $null
        if ($f) { $valor = $f }
        $t = Invoke-AppConsulta -Sql $sql -Parametros @{ f = $valor }
        $gridCon.DataSource = $t
        $lblConResumen.Text = "$($t.Rows.Count) filas"
    } catch {
        $lblConResumen.Text = ''
        Show-Mensaje "Error en la consulta: $(Get-AppMensajeError $_)" 'Error'
    }
}

# Igual que en Captura: el filtro se aplica solo 0.4 s después de dejar de escribir.
$timerFiltro = New-Object System.Windows.Forms.Timer
$timerFiltro.Interval = 400
$timerFiltro.Add_Tick({ $timerFiltro.Stop(); Update-Consulta })

$txtFiltro.Add_TextChanged({ $timerFiltro.Stop(); $timerFiltro.Start() })
$btnActualizar.Add_Click({ $timerFiltro.Stop(); Update-Consulta })
$cmbVer.Add_SelectedIndexChanged({ $timerFiltro.Stop(); Update-Consulta })
$txtFiltro.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { $_.SuppressKeyPress = $true; $timerFiltro.Stop(); Update-Consulta } })
$tabs.Add_SelectedIndexChanged({ if ($tabs.SelectedTab -eq $tabCon) { Update-Consulta } })

# -
$cmbResponsable = New-Lista 110 10 300
$lblAdmInfo = New-Etiqueta 'Cada cambio queda en "Historial de cambios" con el responsable y el usuario de Windows.' 425 10 660
$lblAdmInfo.ForeColor = [System.Drawing.Color]::Gray
$panAdmArriba = New-Panel 'Top' 42
$panAdmArriba.Controls.AddRange(@((New-Etiqueta 'Responsable:' 10 10 95), $cmbResponsable, $lblAdmInfo))

$tabsAdm = New-Object System.Windows.Forms.TabControl
$tabsAdm.Dock = 'Fill'
$admProd  = New-Object System.Windows.Forms.TabPage; $admProd.Text  = 'Productos'
$admUni   = New-Object System.Windows.Forms.TabPage; $admUni.Text   = 'Unidades de medida'
$admUsu   = New-Object System.Windows.Forms.TabPage; $admUsu.Text   = 'Usuarios y capturistas'
$admZonas = New-Object System.Windows.Forms.TabPage; $admZonas.Text = 'Áreas y secciones'
$admHist  = New-Object System.Windows.Forms.TabPage; $admHist.Text  = 'Historial de cambios'
$tabsAdm.TabPages.AddRange(@($admProd, $admUni, $admUsu, $admZonas, $admHist))
$tabAdm.Controls.Add($tabsAdm)
$tabAdm.Controls.Add($panAdmArriba)
$tabsAdm.BringToFront()

# Ejecuta un procedimiento de administración y muestra el resultado junto al formulario.
function Invoke-AppGuardar {
    param([string]$Sql, [hashtable]$Parametros, $Etiqueta)
    if (-not $cmbResponsable.SelectedValue) {
        Show-Mensaje 'Elija arriba el responsable del cambio.' 'Warning'
        return $null
    }
    $Parametros['resp'] = [string]$cmbResponsable.SelectedValue
    try {
        $t = Invoke-AppConsulta -Sql $Sql -Parametros $Parametros
        $r = $t.Rows[0]
        if ($r.Accion -eq 'SIN CAMBIOS') { $Etiqueta.ForeColor = [System.Drawing.Color]::DimGray }
        else { $Etiqueta.ForeColor = [System.Drawing.Color]::ForestGreen }
        $Etiqueta.Text = [string]$r.Mensaje
        return $r
    } catch {
        $m = Get-AppMensajeError $_
        $Etiqueta.ForeColor = [System.Drawing.Color]::Firebrick
        $Etiqueta.Text = $m
        Show-Mensaje $m 'Warning'
        return $null
    }
}

# Teclas que mueven la fila actual en una rejilla (para cargar el formulario con el teclado)
$TeclasNavegacion = @('Up', 'Down', 'PageUp', 'PageDown', 'Home', 'End')

# Productos
$txtAdmProdFiltro = New-Texto 70 9 320
$chkAdmSinUnidad = New-Casilla 'Solo SIN UNIDAD' 405 10 140
$chkAdmInactivos = New-Casilla 'Incluir inactivos' 550 10 140
$lblAdmProdTotal = New-Etiqueta '' 700 10 330
$panAdmProdArriba = New-Panel 'Top' 40
$panAdmProdArriba.Controls.AddRange(@((New-Etiqueta 'Buscar:' 10 10 60), $txtAdmProdFiltro, $chkAdmSinUnidad,
                                      $chkAdmInactivos, $lblAdmProdTotal))
$gridAdmProd = New-Rejilla -Llenar -Ancha 'Nombre'

$frmProd = New-PanelFormulario 'Producto nuevo'
$txtAdmCodigo = New-Texto 0 0 150
$txtAdmNombre = New-Texto 0 0 250
$cmbAdmUnidad = New-Lista 0 0 180
$cmbAdmIva = New-Object System.Windows.Forms.ComboBox
$cmbAdmIva.Size = New-Object System.Drawing.Size(80, 24)
[void]$cmbAdmIva.Items.AddRange(@('0', '8', '16'))
$txtAdmPrecio = New-Texto 0 0 110
$txtAdmCosto = New-Texto 0 0 110
$chkAdmActivo = New-Casilla 'Activo' 0 0 100
$lblAdmExistencia = New-Etiqueta '' 0 0 200
Add-Campo $frmProd 'Código:'         $txtAdmCodigo     44
Add-Campo $frmProd 'Nombre:'         $txtAdmNombre     76
Add-Campo $frmProd 'Unidad:'         $cmbAdmUnidad    108
Add-Campo $frmProd 'IVA %:'          $cmbAdmIva       140
Add-Campo $frmProd 'Precio 1:'       $txtAdmPrecio    172
Add-Campo $frmProd 'Costo CONTPAQi:' $txtAdmCosto     204
Add-Campo $frmProd 'Estatus:'        $chkAdmActivo    236
Add-Campo $frmProd 'Existencia:'     $lblAdmExistencia 264
$btnAdmProdNuevo = New-Boton 'Nuevo' 135 302 120 32
$btnAdmProdGuardar = New-Boton 'Guardar' 265 302 120 32
$lblAdmProdMsg = New-Mensaje 12 346 375 76
$lblAdmProdNota = New-Mensaje 12 428 375 90 -Nota -Texto ('Nombre, precio, costo, IVA y estatus se vuelven a tomar de CONTPAQi en cada carga ' +
    'del catálogo; la unidad de medida se conserva. Un producto que no existe en CONTPAQi queda tal como se captura aquí. ' +
    'El costo con que se valúa el inventario se captura en la pestaña 6. Costos.')
$frmProd.Controls.AddRange(@($btnAdmProdNuevo, $btnAdmProdGuardar, $lblAdmProdMsg, $lblAdmProdNota))
Add-Pestana $admProd $gridAdmProd $panAdmProdArriba $null $frmProd

function Update-AdmUnidadesLista {
    $sel = $cmbAdmUnidad.SelectedValue
    $cmbAdmUnidad.DisplayMember = 'UnidadMedida'
    $cmbAdmUnidad.ValueMember = 'UnidadMedida'
    $cmbAdmUnidad.DataSource = Invoke-AppConsulta -Sql 'SELECT UnidadMedida FROM dbo.UnidadesMedida ORDER BY UnidadMedida'
    if ($sel) { $cmbAdmUnidad.SelectedValue = $sel }
}

function Update-AdmProductos {
    try {
        $sql = @'
SELECT TOP (300) p.Codigo, p.Nombre, p.UnidadMedida AS Unidad, p.Impuesto1 AS IVA, p.Precio1,
       p.CostoEstandar, p.Activo, ISNULL(e.Existencia, 0) AS Existencia, p.FechaUltimaModificacion AS UltimoCambio
FROM dbo.Productos p
LEFT JOIN (SELECT ProductoID, SUM(Cantidad) AS Existencia FROM dbo.Existencias GROUP BY ProductoID) e
       ON e.ProductoID = p.ProductoID
WHERE {FILTRO}
  AND (@sinUnidad = 0 OR p.UnidadMedida = N'SIN UNIDAD')
  AND (@inactivos = 1 OR p.Activo = 1)
ORDER BY p.Nombre
'@
        $sql = $sql.Replace('{FILTRO}', (Get-CondicionFiltro 'p.Codigo', 'p.Nombre'))
        $f = ConvertTo-TextoBusqueda $txtAdmProdFiltro.Text
        $valor = $null
        if ($f) { $valor = $f }
        $t = Invoke-AppConsulta -Sql $sql -Parametros @{ f = $valor; sinUnidad = [int]$chkAdmSinUnidad.Checked
                                                         inactivos = [int]$chkAdmInactivos.Checked }
        $gridAdmProd.DataSource = $t
        if ($t.Rows.Count -ge 300) { $lblAdmProdTotal.Text = 'Se muestran los primeros 300: escriba para filtrar.' }
        else { $lblAdmProdTotal.Text = "$($t.Rows.Count) productos" }
    } catch {
        Show-Mensaje "Error al listar productos: $(Get-AppMensajeError $_)" 'Error'
    }
}

function Clear-AdmProducto {
    $frmProd.Tag.Text = 'Producto nuevo'
    $txtAdmCodigo.ReadOnly = $false
    $txtAdmCodigo.Text = ''; $txtAdmNombre.Text = ''
    $cmbAdmUnidad.SelectedValue = 'SIN UNIDAD'
    $cmbAdmIva.Text = '16'; $txtAdmPrecio.Text = '0'; $txtAdmCosto.Text = '0'
    $chkAdmActivo.Checked = $true
    $lblAdmExistencia.Text = ''
    $lblAdmProdMsg.Text = ''
    $txtAdmCodigo.Focus()
}

function Show-AdmProducto {
    param($Fila)
    if (-not $Fila) { return }
    $c = $Fila.Cells
    $frmProd.Tag.Text = 'Editar producto'
    $txtAdmCodigo.Text = [string]$c['Codigo'].Value
    $txtAdmCodigo.ReadOnly = $true                                 # el código no cambia
    $txtAdmNombre.Text = [string]$c['Nombre'].Value
    $cmbAdmUnidad.SelectedValue = [string]$c['Unidad'].Value
    $cmbAdmIva.Text = Format-Numero $c['IVA'].Value
    $txtAdmPrecio.Text = Format-Numero $c['Precio1'].Value
    $txtAdmCosto.Text = Format-Numero $c['CostoEstandar'].Value
    $chkAdmActivo.Checked = [bool]$c['Activo'].Value
    $lblAdmExistencia.Text = "$(Format-Numero $c['Existencia'].Value) en todas las secciones"
    $lblAdmProdMsg.Text = ''
}

$timerAdmProd = New-TemporizadorBusqueda { Update-AdmProductos }
$txtAdmProdFiltro.Add_TextChanged({ $timerAdmProd.Stop(); $timerAdmProd.Start() })
$chkAdmSinUnidad.Add_CheckedChanged({ Update-AdmProductos })
$chkAdmInactivos.Add_CheckedChanged({ Update-AdmProductos })
$gridAdmProd.Add_CellClick({ if ($_.RowIndex -ge 0) { Show-AdmProducto $gridAdmProd.Rows[$_.RowIndex] } })
$gridAdmProd.Add_KeyUp({ if ($TeclasNavegacion -contains [string]$_.KeyCode) { Show-AdmProducto $gridAdmProd.CurrentRow } })
$btnAdmProdNuevo.Add_Click({ Clear-AdmProducto })

$btnAdmProdGuardar.Add_Click({
    $codigo = $txtAdmCodigo.Text.Trim()
    $nombre = $txtAdmNombre.Text.Trim()
    if (-not $codigo -or -not $nombre) { Show-Mensaje 'Escriba el código y el nombre.' 'Warning'; return }
    $iva = ConvertTo-Cantidad $cmbAdmIva.Text
    $precio = ConvertTo-Cantidad ('0' + $txtAdmPrecio.Text.Trim())
    $costo = ConvertTo-Cantidad ('0' + $txtAdmCosto.Text.Trim())
    if ($null -eq $iva -or $null -eq $precio -or $null -eq $costo) {
        Show-Mensaje 'IVA, precio y costo deben ser números.' 'Warning'; return
    }
    # En modo "nuevo", avisar si el código ya existe antes de sobrescribirlo
    if (-not $txtAdmCodigo.ReadOnly) {
        try {
            $ex = Invoke-AppConsulta -Sql 'SELECT Nombre FROM dbo.Productos WHERE Codigo = dbo.fn_NormalizarCodigo(@c)' -Parametros @{ c = $codigo }
            if ($ex.Rows.Count -gt 0 -and -not (Confirm-App "El código ya existe: $($ex.Rows[0].Nombre).`r`n¿Desea modificar ese producto?")) { return }
        } catch { }
    }
    $r = Invoke-AppGuardar -Etiqueta $lblAdmProdMsg -Sql @'
EXEC dbo.usp_GuardarProducto @Codigo = @c, @Nombre = @n, @UnidadMedida = @u, @Impuesto1 = @i,
     @Precio1 = @p, @CostoEstandar = @k, @Activo = @a, @Responsable = @resp
'@ -Parametros @{ c = $codigo; n = $nombre; u = [string]$cmbAdmUnidad.SelectedValue; i = $iva
                 p = $precio; k = $costo; a = $chkAdmActivo.Checked }
    if (-not $r) { return }
    $frmProd.Tag.Text = 'Editar producto'
    $txtAdmCodigo.ReadOnly = $true
    if ($r.Accion -eq 'ALTA') { $txtAdmProdFiltro.Text = $codigo }   # muestra el producto recién creado
    else { Update-AdmProductos }
})

# Unidades de medida
$gridAdmUni = New-Rejilla -Llenar -Ancha 'Unidad'
$frmUni = New-PanelFormulario 'Unidad nueva'
$txtAdmUnidad = New-Texto 0 0 200
$chkAdmDecimales = New-Casilla 'Permite decimales' 0 0 200
Add-Campo $frmUni 'Unidad:'   $txtAdmUnidad    44
Add-Campo $frmUni 'Cantidad:' $chkAdmDecimales 76
$btnAdmUniNuevo = New-Boton 'Nueva' 135 114 120 32
$btnAdmUniGuardar = New-Boton 'Guardar' 265 114 120 32
$lblAdmUniMsg = New-Mensaje 12 158 375 60
$lblAdmUniNota = New-Mensaje 12 224 375 110 -Nota -Texto ('PIEZA solo admite cantidades enteras; PIE CUADRADO, METRO o KILO admiten decimales. ' +
    'El nombre de una unidad no se cambia después del alta porque los productos la usan. ' +
    'No se puede quitar "permite decimales" si hay existencias con fracción.')
$frmUni.Controls.AddRange(@($btnAdmUniNuevo, $btnAdmUniGuardar, $lblAdmUniMsg, $lblAdmUniNota))
Add-Pestana $admUni $gridAdmUni $null $null $frmUni

function Update-AdmUnidades {
    try {
        $gridAdmUni.DataSource = Invoke-AppConsulta -Sql @'
SELECT u.UnidadMedida AS Unidad, u.PermiteDecimales,
       (SELECT COUNT(*) FROM dbo.Productos p WHERE p.UnidadMedida = u.UnidadMedida) AS Productos
FROM dbo.UnidadesMedida u
ORDER BY u.UnidadMedida
'@
        Update-AdmUnidadesLista
    } catch {
        Show-Mensaje "Error al listar unidades: $(Get-AppMensajeError $_)" 'Error'
    }
}

function Clear-AdmUnidad {
    $frmUni.Tag.Text = 'Unidad nueva'
    $txtAdmUnidad.ReadOnly = $false; $txtAdmUnidad.Text = ''
    $chkAdmDecimales.Checked = $false
    $lblAdmUniMsg.Text = ''
    $txtAdmUnidad.Focus()
}

function Show-AdmUnidad {
    param($Fila)
    if (-not $Fila) { return }
    $frmUni.Tag.Text = 'Editar unidad'
    $txtAdmUnidad.Text = [string]$Fila.Cells['Unidad'].Value
    $txtAdmUnidad.ReadOnly = $true
    $chkAdmDecimales.Checked = [bool]$Fila.Cells['PermiteDecimales'].Value
    $lblAdmUniMsg.Text = ''
}

$gridAdmUni.Add_CellClick({ if ($_.RowIndex -ge 0) { Show-AdmUnidad $gridAdmUni.Rows[$_.RowIndex] } })
$gridAdmUni.Add_KeyUp({ if ($TeclasNavegacion -contains [string]$_.KeyCode) { Show-AdmUnidad $gridAdmUni.CurrentRow } })
$btnAdmUniNuevo.Add_Click({ Clear-AdmUnidad })
$btnAdmUniGuardar.Add_Click({
    if (-not $txtAdmUnidad.Text.Trim()) { Show-Mensaje 'Escriba el nombre de la unidad.' 'Warning'; return }
    $r = Invoke-AppGuardar -Etiqueta $lblAdmUniMsg `
        -Sql 'EXEC dbo.usp_GuardarUnidad @UnidadMedida = @u, @PermiteDecimales = @d, @Responsable = @resp' `
        -Parametros @{ u = $txtAdmUnidad.Text.Trim(); d = $chkAdmDecimales.Checked }
    if (-not $r) { return }
    $nombre = $txtAdmUnidad.Text.Trim().ToUpper()
    Update-AdmUnidades
    [void](Select-FilaPorValor $gridAdmUni 'Unidad' $nombre)
    $frmUni.Tag.Text = 'Editar unidad'; $txtAdmUnidad.ReadOnly = $true
})

# Usuarios y capturistas
$gridAdmUsu = New-Rejilla -Llenar -Ancha 'Nombre'
$frmUsu = New-PanelFormulario 'Usuario nuevo'
$txtAdmUsuario = New-Texto 0 0 160
$txtAdmNombreCompleto = New-Texto 0 0 250
$cmbAdmRol = New-Lista 0 0 160
[void]$cmbAdmRol.Items.AddRange(@('CAPTURISTA', 'SUPERVISOR', 'ADMINISTRADOR'))
$chkAdmUsuActivo = New-Casilla 'Activo' 0 0 100
Add-Campo $frmUsu 'Usuario:'         $txtAdmUsuario         44
Add-Campo $frmUsu 'Nombre completo:' $txtAdmNombreCompleto  76
Add-Campo $frmUsu 'Rol:'             $cmbAdmRol            108
Add-Campo $frmUsu 'Estatus:'         $chkAdmUsuActivo      140
$txtAdmUsuPwd = New-Texto 0 0 160;  $txtAdmUsuPwd.UseSystemPasswordChar = $true
$txtAdmUsuPwd2 = New-Texto 0 0 160; $txtAdmUsuPwd2.UseSystemPasswordChar = $true
$lblAdmUsuAcceso = New-Etiqueta '' 0 0 250
Add-Campo $frmUsu 'Contraseña red:'  $txtAdmUsuPwd         172
Add-Campo $frmUsu 'Confirmar:'       $txtAdmUsuPwd2        204
Add-Campo $frmUsu 'Acceso de red:'   $lblAdmUsuAcceso      236
$btnAdmUsuNuevo = New-Boton 'Nuevo' 135 272 120 32
$btnAdmUsuGuardar = New-Boton 'Guardar' 265 272 120 32
$lblAdmUsuMsg = New-Mensaje 12 314 375 76
$lblAdmUsuNota = New-Mensaje 12 394 375 150 -Nota -Texto ('Usuario en minúsculas, sin espacios ni acentos (ej. frazo). No se cambia después del alta ' +
    'porque aparece en los archivos de conteo y en el historial. ' +
    'CAPTURISTA solo captura; SUPERVISOR y ADMINISTRADOR pueden ser responsables de cambios. ' +
    'Contraseña de red: solo para quien entra desde otra PC; mínimo 8 caracteres con mayúsculas, minúsculas y números. ' +
    'Déjela vacía para no cambiarla. Solo un ADMINISTRADOR asigna contraseñas.')
$frmUsu.Controls.AddRange(@($btnAdmUsuNuevo, $btnAdmUsuGuardar, $lblAdmUsuMsg, $lblAdmUsuNota))
$Script:AdmUsuTieneAcceso = $false
$Script:AccesoRedInstalado = $false
Add-Pestana $admUsu $gridAdmUsu $null $null $frmUsu

function Update-AdmUsuarios {
    try {
        $gridAdmUsu.DataSource = Invoke-AppConsulta -Sql @'
SELECT u.NombreUsuario AS Usuario, u.NombreCompleto AS Nombre, u.Rol, u.Activo,
       CAST(CASE WHEN a.UsuarioID IS NULL THEN 0 ELSE 1 END AS BIT) AS AccesoRed, a.FechaCambioContrasena,
       u.FechaAlta AS Alta,
       (SELECT MAX(m.FechaHoraMovimiento) FROM dbo.Movimientos m WHERE m.UsuarioID = u.UsuarioID) AS UltimoMovimiento
FROM dbo.Usuarios u
LEFT JOIN dbo.AccesosRed a ON a.UsuarioID = u.UsuarioID
WHERE u.Rol <> 'SISTEMA'
ORDER BY u.Activo DESC, u.NombreCompleto
'@
    } catch {
        Show-Mensaje "Error al listar usuarios: $(Get-AppMensajeError $_)" 'Error'
    }
}

function Clear-AdmUsuario {
    $frmUsu.Tag.Text = 'Usuario nuevo'
    $txtAdmUsuario.ReadOnly = $false; $txtAdmUsuario.Text = ''
    $txtAdmNombreCompleto.Text = ''
    $cmbAdmRol.SelectedItem = 'CAPTURISTA'
    $chkAdmUsuActivo.Checked = $true
    $txtAdmUsuPwd.Text = ''; $txtAdmUsuPwd2.Text = ''
    $Script:AdmUsuTieneAcceso = $false
    $lblAdmUsuAcceso.Text = 'No (asigne contraseña para crearlo)'
    $lblAdmUsuMsg.Text = ''
    $txtAdmUsuario.Focus()
}

function Show-AdmUsuario {
    param($Fila)
    if (-not $Fila) { return }
    $frmUsu.Tag.Text = 'Editar usuario'
    $txtAdmUsuario.Text = [string]$Fila.Cells['Usuario'].Value
    $txtAdmUsuario.ReadOnly = $true
    $txtAdmNombreCompleto.Text = [string]$Fila.Cells['Nombre'].Value
    $cmbAdmRol.SelectedItem = [string]$Fila.Cells['Rol'].Value
    $chkAdmUsuActivo.Checked = [bool]$Fila.Cells['Activo'].Value
    $txtAdmUsuPwd.Text = ''; $txtAdmUsuPwd2.Text = ''
    $Script:AdmUsuTieneAcceso = [bool]$Fila.Cells['AccesoRed'].Value
    if ($Script:AdmUsuTieneAcceso) { $lblAdmUsuAcceso.Text = "Sí, login inv.$($Fila.Cells['Usuario'].Value)" }
    else { $lblAdmUsuAcceso.Text = 'No (asigne contraseña para crearlo)' }
    $lblAdmUsuMsg.Text = ''
}

$gridAdmUsu.Add_CellClick({ if ($_.RowIndex -ge 0) { Show-AdmUsuario $gridAdmUsu.Rows[$_.RowIndex] } })
$gridAdmUsu.Add_KeyUp({ if ($TeclasNavegacion -contains [string]$_.KeyCode) { Show-AdmUsuario $gridAdmUsu.CurrentRow } })
$btnAdmUsuNuevo.Add_Click({ Clear-AdmUsuario })
$btnAdmUsuGuardar.Add_Click({
    $usuario = $txtAdmUsuario.Text.Trim().ToLower()
    if (-not $usuario -or -not $txtAdmNombreCompleto.Text.Trim() -or -not $cmbAdmRol.SelectedItem) {
        Show-Mensaje 'Escriba usuario y nombre completo, y elija el rol.' 'Warning'; return
    }
    $contrasena = $txtAdmUsuPwd.Text
    if ($contrasena -or $txtAdmUsuPwd2.Text) {
        if ($contrasena -ne $txtAdmUsuPwd2.Text) { Show-Mensaje 'La confirmación no coincide con la contraseña.' 'Warning'; return }
        if ($contrasena.Length -lt 8) { Show-Mensaje 'La contraseña debe tener al menos 8 caracteres.' 'Warning'; return }
        if (-not $Script:AccesoRedInstalado) { Show-Mensaje 'Para asignar contraseñas falta ejecutar el script 15 en el servidor.' 'Warning'; return }
    }
    $r = Invoke-AppGuardar -Etiqueta $lblAdmUsuMsg `
        -Sql 'EXEC dbo.usp_GuardarUsuario @NombreUsuario = @u, @NombreCompleto = @n, @Rol = @r, @Activo = @a, @Responsable = @resp' `
        -Parametros @{ u = $usuario; n = $txtAdmNombreCompleto.Text.Trim(); r = [string]$cmbAdmRol.SelectedItem
                       a = $chkAdmUsuActivo.Checked }
    if (-not $r) { return }
    $mensaje = [string]$r.Mensaje

    # Acceso de red: se crea o cambia la contraseña, y siempre se sincroniza rol y estatus del login
    if ($Script:AccesoRedInstalado -and ($contrasena -or $Script:AdmUsuTieneAcceso)) {
        $valor = $null
        if ($contrasena) { $valor = $contrasena }
        $r2 = Invoke-AppGuardar -Etiqueta $lblAdmUsuMsg `
            -Sql 'EXEC dbo.usp_GuardarAcceso @NombreUsuario = @u, @Contrasena = @p, @Responsable = @resp' `
            -Parametros @{ u = $usuario; p = $valor }
        if ($r2) {
            $lblAdmUsuMsg.ForeColor = [System.Drawing.Color]::ForestGreen
            $lblAdmUsuMsg.Text = $mensaje + "`r`n" + [string]$r2.Mensaje
        }
    }
    $txtAdmUsuPwd.Text = ''; $txtAdmUsuPwd2.Text = ''
    $texto = $lblAdmUsuMsg.Text; $color = $lblAdmUsuMsg.ForeColor
    Update-AdmUsuarios
    Show-AdmUsuario (Select-FilaPorValor $gridAdmUsu 'Usuario' $usuario)
    $lblAdmUsuMsg.Text = $texto; $lblAdmUsuMsg.ForeColor = $color
    Update-CatalogosCaptura                         # nuevo capturista disponible en la pestaña 2
})

# Áreas y secciones
$Script:AdmAreaSel = $null       # área cuyas secciones se muestran
$Script:AdmAreaEdit = $null      # área que se edita (null = nueva)
$Script:AdmSeccionEdit = $null   # sección que se edita (null = nueva)

function New-Titulo {
    param([string]$Texto)
    $l = New-Object System.Windows.Forms.Label
    $l.Dock = 'Top'; $l.Height = 30
    $l.Text = $Texto
    $l.TextAlign = 'MiddleLeft'
    $l.Padding = New-Object System.Windows.Forms.Padding(8, 0, 0, 0)
    $l.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    return $l
}

$gridAreas = New-Rejilla -Llenar -Ancha 'Area' -Ocultas 'AreaID'
$lblAreasTitulo = New-Titulo 'Áreas'
$frmArea = New-Panel 'Bottom' 176
$frmArea.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
$lblAreaModo = New-Etiqueta 'Área nueva' 10 6 300
$lblAreaModo.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$txtAdmArea = New-Texto 0 0 240
$chkAdmAreaActiva = New-Casilla 'Activa' 0 0 100
Add-Campo $frmArea 'Nombre:'  $txtAdmArea       34 10 80
Add-Campo $frmArea 'Estatus:' $chkAdmAreaActiva 64 10 80
$btnAdmAreaNueva = New-Boton 'Nueva' 95 94 110 30
$btnAdmAreaGuardar = New-Boton 'Guardar' 215 94 110 30
$lblAdmAreaMsg = New-Mensaje 10 128 480 44
$frmArea.Controls.AddRange(@($lblAreaModo, $btnAdmAreaNueva, $btnAdmAreaGuardar, $lblAdmAreaMsg))
$panAreas = New-Object System.Windows.Forms.Panel; $panAreas.Dock = 'Fill'
Add-Pestana $panAreas $gridAreas $lblAreasTitulo $frmArea

$gridSecciones = New-Rejilla -Llenar -Ancha 'Seccion' -Ocultas 'SeccionID'
$lblSeccionesTitulo = New-Titulo 'Secciones: elija un área'
$frmSeccion = New-Panel 'Bottom' 176
$frmSeccion.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
$lblSeccionModo = New-Etiqueta 'Sección nueva' 10 6 400
$lblSeccionModo.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$txtAdmSeccion = New-Texto 0 0 240
$chkAdmSeccionActiva = New-Casilla 'Activa' 0 0 100
Add-Campo $frmSeccion 'Nombre:'  $txtAdmSeccion       34 10 80
Add-Campo $frmSeccion 'Estatus:' $chkAdmSeccionActiva 64 10 80
$btnAdmSeccionNueva = New-Boton 'Nueva' 95 94 110 30
$btnAdmSeccionGuardar = New-Boton 'Guardar' 215 94 110 30
$lblAdmSeccionMsg = New-Mensaje 10 128 480 44
$frmSeccion.Controls.AddRange(@($lblSeccionModo, $btnAdmSeccionNueva, $btnAdmSeccionGuardar, $lblAdmSeccionMsg))
$frmSeccion.Enabled = $false
$panSecciones = New-Object System.Windows.Forms.Panel; $panSecciones.Dock = 'Fill'
Add-Pestana $panSecciones $gridSecciones $lblSeccionesTitulo $frmSeccion

$tlZonas = New-Object System.Windows.Forms.TableLayoutPanel
$tlZonas.Dock = 'Fill'
$tlZonas.ColumnCount = 2
$tlZonas.RowCount = 1
[void]$tlZonas.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 50)))
[void]$tlZonas.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 50)))
[void]$tlZonas.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))
$tlZonas.Controls.Add($panAreas, 0, 0)
$tlZonas.Controls.Add($panSecciones, 1, 0)
$admZonas.Controls.Add($tlZonas)

function Update-AdmAreas {
    try {
        $gridAreas.DataSource = Invoke-AppConsulta -Sql @'
SELECT a.AreaID, a.Nombre AS Area, a.Activo,
       (SELECT COUNT(*) FROM dbo.Secciones s WHERE s.AreaID = a.AreaID AND s.Activo = 1) AS SeccionesActivas,
       (SELECT ISNULL(SUM(e.Cantidad), 0)
        FROM dbo.Existencias e JOIN dbo.Secciones s ON s.SeccionID = e.SeccionID
        WHERE s.AreaID = a.AreaID) AS Existencia
FROM dbo.Areas a
ORDER BY a.Activo DESC, a.Nombre
'@
        [void](Select-FilaPorValor $gridAreas 'AreaID' $Script:AdmAreaSel)
    } catch {
        Show-Mensaje "Error al listar áreas: $(Get-AppMensajeError $_)" 'Error'
    }
}

function Update-AdmSecciones {
    if ($null -eq $Script:AdmAreaSel) {
        $gridSecciones.DataSource = $null
        $lblSeccionesTitulo.Text = 'Secciones: elija un área'
        $frmSeccion.Enabled = $false
        return
    }
    try {
        $gridSecciones.DataSource = Invoke-AppConsulta -Parametros @{ a = [int]$Script:AdmAreaSel } -Sql @'
SELECT s.SeccionID, s.Nombre AS Seccion, s.Activo,
       (SELECT COUNT(*) FROM dbo.Existencias e WHERE e.SeccionID = s.SeccionID AND e.Cantidad > 0) AS ProductosConExistencia,
       (SELECT ISNULL(SUM(e.Cantidad), 0) FROM dbo.Existencias e WHERE e.SeccionID = s.SeccionID) AS Existencia
FROM dbo.Secciones s
WHERE s.AreaID = @a
ORDER BY s.Activo DESC, s.Nombre
'@
        [void](Select-FilaPorValor $gridSecciones 'SeccionID' $Script:AdmSeccionEdit)
        $frmSeccion.Enabled = $true
    } catch {
        Show-Mensaje "Error al listar secciones: $(Get-AppMensajeError $_)" 'Error'
    }
}

function Clear-AdmArea {
    $Script:AdmAreaEdit = $null
    $lblAreaModo.Text = 'Área nueva'
    $txtAdmArea.Text = ''; $chkAdmAreaActiva.Checked = $true; $lblAdmAreaMsg.Text = ''
    $txtAdmArea.Focus()
}

function Clear-AdmSeccion {
    $Script:AdmSeccionEdit = $null
    $lblSeccionModo.Text = "Sección nueva en $($lblSeccionesTitulo.Tag)"
    $txtAdmSeccion.Text = ''; $chkAdmSeccionActiva.Checked = $true; $lblAdmSeccionMsg.Text = ''
    $txtAdmSeccion.Focus()
}

function Show-AdmArea {
    param($Fila)
    if (-not $Fila) { return }
    $Script:AdmAreaSel = [int]$Fila.Cells['AreaID'].Value
    $Script:AdmAreaEdit = $Script:AdmAreaSel
    $nombre = [string]$Fila.Cells['Area'].Value
    $lblAreaModo.Text = 'Editar área'
    $txtAdmArea.Text = $nombre
    $chkAdmAreaActiva.Checked = [bool]$Fila.Cells['Activo'].Value
    $lblAdmAreaMsg.Text = ''
    $lblSeccionesTitulo.Text = "Secciones de: $nombre"
    $lblSeccionesTitulo.Tag = $nombre
    $Script:AdmSeccionEdit = $null
    Update-AdmSecciones
    Clear-AdmSeccion
    $gridAreas.Focus()
}

function Show-AdmSeccion {
    param($Fila)
    if (-not $Fila) { return }
    $Script:AdmSeccionEdit = [int]$Fila.Cells['SeccionID'].Value
    $lblSeccionModo.Text = "Editar sección de $($lblSeccionesTitulo.Tag)"
    $txtAdmSeccion.Text = [string]$Fila.Cells['Seccion'].Value
    $chkAdmSeccionActiva.Checked = [bool]$Fila.Cells['Activo'].Value
    $lblAdmSeccionMsg.Text = ''
}

$gridAreas.Add_CellClick({ if ($_.RowIndex -ge 0) { Show-AdmArea $gridAreas.Rows[$_.RowIndex] } })
$gridAreas.Add_KeyUp({ if ($TeclasNavegacion -contains [string]$_.KeyCode) { Show-AdmArea $gridAreas.CurrentRow } })
$gridSecciones.Add_CellClick({ if ($_.RowIndex -ge 0) { Show-AdmSeccion $gridSecciones.Rows[$_.RowIndex] } })
$gridSecciones.Add_KeyUp({ if ($TeclasNavegacion -contains [string]$_.KeyCode) { Show-AdmSeccion $gridSecciones.CurrentRow } })
$btnAdmAreaNueva.Add_Click({ Clear-AdmArea })
$btnAdmSeccionNueva.Add_Click({ Clear-AdmSeccion })

$btnAdmAreaGuardar.Add_Click({
    if (-not $txtAdmArea.Text.Trim()) { Show-Mensaje 'Escriba el nombre del área.' 'Warning'; return }
    $r = Invoke-AppGuardar -Etiqueta $lblAdmAreaMsg `
        -Sql 'EXEC dbo.usp_GuardarArea @AreaID = @id, @Nombre = @n, @Activo = @a, @Responsable = @resp' `
        -Parametros @{ id = $Script:AdmAreaEdit; n = $txtAdmArea.Text.Trim(); a = $chkAdmAreaActiva.Checked }
    if (-not $r) { return }
    $Script:AdmAreaSel = [int]$r.ID
    $Script:AdmAreaEdit = $Script:AdmAreaSel
    $mensaje = $lblAdmAreaMsg.Text
    Update-AdmAreas
    Show-AdmArea (Select-FilaPorValor $gridAreas 'AreaID' $Script:AdmAreaSel)
    $lblAdmAreaMsg.ForeColor = [System.Drawing.Color]::ForestGreen
    $lblAdmAreaMsg.Text = $mensaje
    Update-CatalogosCaptura
})

$btnAdmSeccionGuardar.Add_Click({
    if ($null -eq $Script:AdmAreaSel) { Show-Mensaje 'Elija primero el área.' 'Warning'; return }
    if (-not $txtAdmSeccion.Text.Trim()) { Show-Mensaje 'Escriba el nombre de la sección.' 'Warning'; return }
    $r = Invoke-AppGuardar -Etiqueta $lblAdmSeccionMsg `
        -Sql 'EXEC dbo.usp_GuardarSeccion @SeccionID = @id, @AreaID = @area, @Nombre = @n, @Activo = @a, @Responsable = @resp' `
        -Parametros @{ id = $Script:AdmSeccionEdit; area = [int]$Script:AdmAreaSel; n = $txtAdmSeccion.Text.Trim()
                       a = $chkAdmSeccionActiva.Checked }
    if (-not $r) { return }
    $Script:AdmSeccionEdit = [int]$r.ID
    $lblSeccionModo.Text = "Editar sección de $($lblSeccionesTitulo.Tag)"
    Update-AdmSecciones
    Update-AdmAreas                                 # actualiza el conteo de secciones activas
    Update-CatalogosCaptura
})

# Historial de cambios
$txtAdmHistFiltro = New-Texto 70 9 320
$btnAdmHistActualizar = New-Boton 'Actualizar' 400 7 110 28
$lblAdmHistTotal = New-Etiqueta '' 520 10 300
$panAdmHistArriba = New-Panel 'Top' 40
$panAdmHistArriba.Controls.AddRange(@((New-Etiqueta 'Buscar:' 10 10 60), $txtAdmHistFiltro, $btnAdmHistActualizar, $lblAdmHistTotal))
$gridAdmHist = New-Rejilla -Llenar -Ancha 'Detalle'
Add-Pestana $admHist $gridAdmHist $panAdmHistArriba $null

function Update-AdmHistorial {
    try {
        $sql = @'
SELECT TOP (500) Fecha, Catalogo, Clave, Accion, Detalle, Responsable, LoginWindows
FROM dbo.AuditoriaCatalogos
WHERE {FILTRO}
ORDER BY AuditoriaID DESC
'@
        $sql = $sql.Replace('{FILTRO}', (Get-CondicionFiltro 'Catalogo', 'Clave', 'Accion', 'Detalle', 'Responsable'))
        $f = ConvertTo-TextoBusqueda $txtAdmHistFiltro.Text
        $valor = $null
        if ($f) { $valor = $f }
        $t = Invoke-AppConsulta -Sql $sql -Parametros @{ f = $valor }
        $gridAdmHist.DataSource = $t
        $lblAdmHistTotal.Text = "$($t.Rows.Count) cambios"
    } catch {
        Show-Mensaje "Error al leer el historial: $(Get-AppMensajeError $_)" 'Error'
    }
}

$timerAdmHist = New-TemporizadorBusqueda { Update-AdmHistorial }
$txtAdmHistFiltro.Add_TextChanged({ $timerAdmHist.Stop(); $timerAdmHist.Start() })
$btnAdmHistActualizar.Add_Click({ Update-AdmHistorial })

# Cada subpestaña se carga al abrirla, para no consultar todo al iniciar
function Update-AdmPestana {
    $p = $tabsAdm.SelectedTab
    if     ($p -eq $admProd)  { if ($null -eq $cmbAdmUnidad.DataSource) { Update-AdmUnidadesLista; Clear-AdmProducto }; Update-AdmProductos }
    elseif ($p -eq $admUni)   { Update-AdmUnidades }
    elseif ($p -eq $admUsu)   { Update-AdmUsuarios }
    elseif ($p -eq $admZonas) { Update-AdmAreas; Update-AdmSecciones }
    elseif ($p -eq $admHist)  { Update-AdmHistorial }
}
$tabsAdm.Add_SelectedIndexChanged({ Update-AdmPestana })

# -
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function ConvertTo-ColumnaExcel {
    param([int]$Numero)
    $s = ''
    while ($Numero -gt 0) {
        $m = ($Numero - 1) % 26
        $s = [string][char](65 + $m) + $s
        $Numero = [int](($Numero - $m - 1) / 26)
    }
    return $s
}

function ConvertTo-TextoXml {
    param([string]$Texto)
    $t = [regex]::Replace($Texto, '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')     # caracteres que XML no admite
    return [System.Security.SecurityElement]::Escape($t)
}

# Tipo de dato de cada columna para darle formato
function Get-TipoColumna {
    param([System.Data.DataTable]$Tabla, [string]$Columna)
    $t = $Tabla.Columns[$Columna].DataType
    if ($t -eq [int] -or $t -eq [long] -or $t -eq [int16] -or $t -eq [byte]) { return 'entero' }
    if ($t -eq [decimal] -or $t -eq [double] -or $t -eq [single]) { return 'decimal' }
    if ($t -eq [bool]) { return 'bool' }
    if ($t -eq [datetime]) {
        foreach ($f in $Tabla.Rows) {
            $v = $f[$Columna]
            if ($v -isnot [DBNull] -and ([datetime]$v).TimeOfDay.Ticks -ne 0) { return 'fechahora' }
        }
        return 'fecha'
    }
    return 'texto'
}

function Export-AppXlsx {
    param([System.Data.DataTable]$Tabla, [string[]]$Columnas, [string]$Ruta, [string]$Titulo,
          [string]$Subtitulo, [string[]]$Totales = @())
    $nc = $Columnas.Count
    $ultimaCol = ConvertTo-ColumnaExcel $nc
    $filaEnc = 4
    $primera = 5
    $ultima = $filaEnc + $Tabla.Rows.Count
    $tipos = @{}; foreach ($c in $Columnas) { $tipos[$c] = Get-TipoColumna $Tabla $c }
    $estilo = @{ texto = 0; entero = 4; decimal = 5; fecha = 6; fechahora = 7; bool = 0 }
    $base = [datetime]'1899-12-30'

    # Ancho aproximado de cada columna (encabezado y primeros 300 renglones)
    $anchos = foreach ($c in $Columnas) {
        $max = $c.Length + 2
        $n = 0
        foreach ($f in $Tabla.Rows) {
            if ($n++ -ge 300) { break }
            $l = ("$($f[$c])").Length
            if ($l -gt $max) { $max = $l }
        }
        if ($tipos[$c] -in 'decimal', 'entero') { $max = [Math]::Max($max, 12) }
        if ($tipos[$c] -eq 'fechahora') { $max = 17 }
        [Math]::Min([Math]::Max($max + 1, 8), 60)
    }

    if (Test-Path -LiteralPath $Ruta) { Remove-Item -LiteralPath $Ruta -Force }
    $zip = [System.IO.Compression.ZipFile]::Open($Ruta, [System.IO.Compression.ZipArchiveMode]::Create)
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        $agregar = {
            param([string]$Nombre, [string]$Contenido)
            $w = New-Object System.IO.StreamWriter($zip.CreateEntry($Nombre).Open(), $utf8)
            try { $w.Write($Contenido) } finally { $w.Dispose() }
        }
        & $agregar '[Content_Types].xml' ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
            '<Default Extension="xml" ContentType="application/xml"/>' +
            '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
            '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
            '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' +
            '</Types>')
        & $agregar '_rels/.rels' ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>' +
            '</Relationships>')
        & $agregar 'xl/_rels/workbook.xml.rels' ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' +
            '</Relationships>')
        $rangoFiltro = "'Reporte'!`$A`$$($filaEnc):`$$ultimaCol`$$([Math]::Max($ultima, $filaEnc))"
        & $agregar 'xl/workbook.xml' ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ' +
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
            '<bookViews><workbookView/></bookViews>' +
            '<sheets><sheet name="Reporte" sheetId="1" r:id="rId1"/></sheets>' +
            '<definedNames>' +
            "<definedName name=`"_xlnm._FilterDatabase`" localSheetId=`"0`" hidden=`"1`">$rangoFiltro</definedName>" +
            "<definedName name=`"_xlnm.Print_Titles`" localSheetId=`"0`">'Reporte'!`$$($filaEnc):`$$($filaEnc)</definedName>" +
            '</definedNames><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>')
        & $agregar 'xl/styles.xml' ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
            '<numFmts count="2"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/><numFmt numFmtId="165" formatCode="dd/mm/yyyy hh:mm"/></numFmts>' +
            '<fonts count="4">' +
            '<font><sz val="10"/><name val="Calibri"/><family val="2"/></font>' +
            '<font><b/><sz val="14"/><name val="Calibri"/><family val="2"/></font>' +
            '<font><i/><sz val="9"/><color rgb="FF595959"/><name val="Calibri"/><family val="2"/></font>' +
            '<font><b/><sz val="10"/><name val="Calibri"/><family val="2"/></font></fonts>' +
            '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>' +
            '<fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/><bgColor indexed="64"/></patternFill></fill></fills>' +
            '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>' +
            '<border><left/><right/><top style="thin"><color auto="1"/></top><bottom style="thin"><color auto="1"/></bottom><diagonal/></border></borders>' +
            '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
            '<cellXfs count="10">' +
            '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +                                         # 0 texto
            '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +                           # 1 título
            '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +                           # 2 subtítulo
            '<xf numFmtId="0" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>' + # 3 encabezado
            '<xf numFmtId="3" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +                   # 4 entero
            '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +                   # 5 decimal
            '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +                 # 6 fecha
            '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +                 # 7 fecha y hora
            '<xf numFmtId="0" fontId="3" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1"/>' +           # 8 total (texto)
            '<xf numFmtId="4" fontId="3" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"/>' + # 9 total
            '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>')

        # Hoja: se escribe renglón por renglón (miles de filas sin armar un texto gigante)
        $w = New-Object System.IO.StreamWriter($zip.CreateEntry('xl/worksheets/sheet1.xml').Open(), $utf8)
        try {
            $filaTotal = $ultima + 1
            $dim = if ($Totales.Count -gt 0 -and $Tabla.Rows.Count -gt 0) { $filaTotal } else { [Math]::Max($ultima, $filaEnc) }
            $w.Write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
            $w.Write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ' +
                     'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
            $w.Write('<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>')
            $w.Write("<dimension ref=`"A1:$ultimaCol$dim`"/>")
            $w.Write("<sheetViews><sheetView workbookViewId=`"0`"><pane ySplit=`"$filaEnc`" topLeftCell=`"A$primera`" " +
                     "activePane=`"bottomLeft`" state=`"frozen`"/><selection pane=`"bottomLeft`" activeCell=`"A$primera`" sqref=`"A$primera`"/></sheetView></sheetViews>")
            $w.Write('<sheetFormatPr defaultRowHeight="13.8"/><cols>')
            for ($i = 0; $i -lt $nc; $i++) {
                $w.Write("<col min=`"$($i + 1)`" max=`"$($i + 1)`" width=`"$($anchos[$i])`" customWidth=`"1`"/>")
            }
            $w.Write('</cols><sheetData>')
            $w.Write("<row r=`"1`"><c r=`"A1`" t=`"inlineStr`" s=`"1`"><is><t>$(ConvertTo-TextoXml $Titulo)</t></is></c></row>")
            $w.Write("<row r=`"2`"><c r=`"A2`" t=`"inlineStr`" s=`"2`"><is><t xml:space=`"preserve`">$(ConvertTo-TextoXml $Subtitulo)</t></is></c></row>")
            $sb = New-Object System.Text.StringBuilder
            [void]$sb.Append("<row r=`"$filaEnc`">")
            for ($i = 0; $i -lt $nc; $i++) {
                [void]$sb.Append("<c r=`"$(ConvertTo-ColumnaExcel ($i + 1))$filaEnc`" t=`"inlineStr`" s=`"3`"><is><t>$(ConvertTo-TextoXml $Columnas[$i])</t></is></c>")
            }
            [void]$sb.Append('</row>')
            $w.Write($sb.ToString())

            $letras = for ($i = 1; $i -le $nc; $i++) { ConvertTo-ColumnaExcel $i }
            $r = $filaEnc
            foreach ($f in $Tabla.Rows) {
                $r++
                [void]$sb.Clear()
                [void]$sb.Append("<row r=`"$r`">")
                for ($i = 0; $i -lt $nc; $i++) {
                    $c = $Columnas[$i]; $v = $f[$c]
                    if ($v -is [DBNull] -or $null -eq $v) { continue }
                    $ref = "$($letras[$i])$r"; $tipo = $tipos[$c]
                    if ($tipo -in 'entero', 'decimal') {
                        [void]$sb.Append("<c r=`"$ref`" s=`"$($estilo[$tipo])`"><v>$(([decimal]$v).ToString($Inv))</v></c>")
                    } elseif ($tipo -in 'fecha', 'fechahora') {
                        [void]$sb.Append("<c r=`"$ref`" s=`"$($estilo[$tipo])`"><v>$((([datetime]$v) - $base).TotalDays.ToString('R', $Inv))</v></c>")
                    } else {
                        $texto = if ($tipo -eq 'bool') { if ([bool]$v) { 'Sí' } else { 'No' } } else { [string]$v }
                        [void]$sb.Append("<c r=`"$ref`" t=`"inlineStr`"><is><t xml:space=`"preserve`">$(ConvertTo-TextoXml $texto)</t></is></c>")
                    }
                }
                [void]$sb.Append('</row>')
                $w.Write($sb.ToString())
            }
            if ($Totales.Count -gt 0 -and $Tabla.Rows.Count -gt 0) {
                [void]$sb.Clear()
                [void]$sb.Append("<row r=`"$filaTotal`">")
                for ($i = 0; $i -lt $nc; $i++) {
                    $ref = "$($letras[$i])$filaTotal"
                    if ($i -eq 0) { [void]$sb.Append("<c r=`"$ref`" t=`"inlineStr`" s=`"8`"><is><t>TOTAL</t></is></c>") }
                    elseif ($Totales -contains $Columnas[$i]) {
                        [void]$sb.Append("<c r=`"$ref`" s=`"9`"><f>SUBTOTAL(9,$($letras[$i])$($primera):$($letras[$i])$ultima)</f></c>")
                    } else { [void]$sb.Append("<c r=`"$ref`" s=`"8`"/>") }
                }
                [void]$sb.Append('</row>')
                $w.Write($sb.ToString())
            }
            $w.Write('</sheetData>')
            $w.Write("<autoFilter ref=`"A$($filaEnc):$ultimaCol$([Math]::Max($ultima, $filaEnc))`"/>")
            $w.Write('<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.6" header="0.3" footer="0.3"/>')
            $w.Write('<pageSetup paperSize="1" orientation="landscape" fitToWidth="1" fitToHeight="0"/>')
            $w.Write('<headerFooter><oddFooter>&amp;L&amp;8InventarioDB&amp;R&amp;8Página &amp;P de &amp;N</oddFooter></headerFooter>')
            $w.Write('</worksheet>')
        } finally {
            $w.Dispose()
        }
    } finally {
        $zip.Dispose()
    }
}

# CSV con el separador de listas y el formato numérico de Windows, para que Excel
function Export-AppCsv {
    param([System.Data.DataTable]$Tabla, [string[]]$Columnas, [string]$Ruta, [string[]]$Totales = @())
    $cultura = [System.Globalization.CultureInfo]::CurrentCulture
    $sep = $cultura.TextInfo.ListSeparator
    $especiales = ($sep + "`"`r`n").ToCharArray()
    $tipos = @{}; foreach ($c in $Columnas) { $tipos[$c] = Get-TipoColumna $Tabla $c }
    $campo = {
        param([string]$s)
        if ($s.IndexOfAny($especiales) -ge 0) { return '"' + $s.Replace('"', '""') + '"' }
        return $s
    }
    $lineas = New-Object System.Collections.Generic.List[string]
    $lineas.Add((($Columnas | ForEach-Object { & $campo $_ }) -join $sep))
    foreach ($f in $Tabla.Rows) {
        $valores = foreach ($c in $Columnas) {
            $v = $f[$c]
            if ($v -is [DBNull] -or $null -eq $v) { '' ; continue }
            switch ($tipos[$c]) {
                'decimal'   { ([decimal]$v).ToString($cultura) }
                'entero'    { ([long]$v).ToString($cultura) }
                'fecha'     { ([datetime]$v).ToString('dd/MM/yyyy') }
                'fechahora' { ([datetime]$v).ToString('dd/MM/yyyy HH:mm') }
                'bool'      { if ([bool]$v) { 'Sí' } else { 'No' } }
                default     { & $campo ([string]$v) }
            }
        }
        $lineas.Add(($valores -join $sep))
    }
    if ($Totales.Count -gt 0 -and $Tabla.Rows.Count -gt 0) {
        $valores = for ($i = 0; $i -lt $Columnas.Count; $i++) {
            if ($i -eq 0) { 'TOTAL' }
            elseif ($Totales -contains $Columnas[$i]) {
                $suma = $Tabla.Compute("SUM([$($Columnas[$i])])", '')
                if ($suma -is [DBNull]) { '' } else { ([decimal]$suma).ToString($cultura) }
            }
            else { '' }
        }
        $lineas.Add(($valores -join $sep))
    }
    [System.IO.File]::WriteAllLines($Ruta, $lineas.ToArray(), (New-Object System.Text.UTF8Encoding($true)))
}

# Pide dónde guardar, exporta y ofrece abrir el archivo
function Save-AppReporte {
    param([System.Data.DataTable]$Tabla, [string[]]$Columnas, [string]$Titulo, [string]$Subtitulo,
          [string[]]$Totales = @(), [ValidateSet('xlsx', 'csv')][string]$Formato)
    if (-not $Tabla -or $Tabla.Rows.Count -eq 0) { Show-Mensaje 'No hay datos para exportar.' 'Warning'; return }
    $carpeta = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Inventario\Reportes'
    New-Item -ItemType Directory -Force -Path $carpeta | Out-Null
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.InitialDirectory = $carpeta
    $dlg.FileName = '{0} {1:yyyy-MM-dd HHmm}.{2}' -f ($Titulo -replace '[\\/:*?"<>|]', '-'), (Get-Date), $Formato
    if ($Formato -eq 'xlsx') { $dlg.Filter = 'Libro de Excel (*.xlsx)|*.xlsx' } else { $dlg.Filter = 'CSV para Excel (*.csv)|*.csv' }
    if ($dlg.ShowDialog() -ne 'OK') { return }
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        if ($Formato -eq 'xlsx') {
            Export-AppXlsx -Tabla $Tabla -Columnas $Columnas -Ruta $dlg.FileName -Titulo $Titulo -Subtitulo $Subtitulo -Totales $Totales
        } else {
            Export-AppCsv -Tabla $Tabla -Columnas $Columnas -Ruta $dlg.FileName -Totales $Totales
        }
    } catch {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        Show-Mensaje "No se pudo guardar (¿está abierto en Excel?): $(Get-AppMensajeError $_)" 'Error'
        return
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
    if (Confirm-App "Se guardó $($Tabla.Rows.Count) renglones en:`r`n$($dlg.FileName)`r`n`r`n¿Abrir el archivo?") {
        Start-Process -FilePath $dlg.FileName
    }
}

# Columnas visibles de una rejilla, en el orden en que se ven
function Get-ColumnasVisibles {
    param($Rejilla)
    return @($Rejilla.Columns | Where-Object Visible | Sort-Object DisplayIndex | ForEach-Object { $_.DataPropertyName })
}

function Format-Dinero {
    param($Valor)
    if ($null -eq $Valor -or $Valor -is [DBNull]) { $Valor = 0 }
    return '$' + ([decimal]$Valor).ToString('N2')
}

# -
$Reportes = [ordered]@{
    'Inventario valorizado por producto' = @{
        Usa = 'existencia', 'inactivos'; Totales = 'Existencia', 'Valor'; Ancha = 'Producto'
        Columnas = 'Codigo', 'Producto', 'Unidad', 'OrigenCosto'
        Sql = @'
SELECT Codigo, Producto, Unidad, Existencia, Costo, OrigenCosto, Valor
FROM dbo.vw_InventarioValorizado
WHERE {FILTRO} AND (@soloExist = 0 OR Existencia <> 0) AND (@inactivos = 1 OR Activo = 1)
ORDER BY Producto
'@ }
    'Inventario valorizado por ubicación' = @{
        Usa = 'ubicacion', 'existencia', 'inactivos'; Totales = 'Cantidad', 'Valor'; Ancha = 'Producto'
        Columnas = 'Codigo', 'Producto', 'Area', 'Seccion', 'OrigenCosto'
        Sql = @'
SELECT Area, Seccion, Codigo, Producto, Unidad, Cantidad, Costo, OrigenCosto, Valor
FROM dbo.vw_ExistenciaValorizadaSeccion
WHERE {FILTRO} AND (@area IS NULL OR Area = @area) AND (@seccion IS NULL OR Seccion = @seccion)
  AND (@soloExist = 0 OR Cantidad <> 0) AND (@inactivos = 1 OR Activo = 1)
ORDER BY Area, Seccion, Producto
'@ }
    'Resumen por área y sección' = @{
        Usa = 'ubicacion', 'inactivos'; Totales = 'Productos', 'Unidades', 'Valor', 'ProductosSinCosto'; Ancha = ''
        Columnas = 'Area', 'Seccion', 'Codigo', 'Producto'
        Sql = @'
SELECT Area, Seccion, COUNT(*) AS Productos, SUM(Cantidad) AS Unidades, SUM(Valor) AS Valor,
       SUM(CASE WHEN OrigenCosto = 'SIN COSTO' THEN 1 ELSE 0 END) AS ProductosSinCosto
FROM dbo.vw_ExistenciaValorizadaSeccion
WHERE Cantidad <> 0 AND {FILTRO} AND (@area IS NULL OR Area = @area) AND (@seccion IS NULL OR Seccion = @seccion)
  AND (@inactivos = 1 OR Activo = 1)
GROUP BY Area, Seccion
ORDER BY Area, Seccion
'@ }
    'Movimientos por fecha' = @{
        Usa = 'ubicacion', 'fechas', 'altas'; Totales = 'Diferencia'; Ancha = 'Producto'
        Columnas = 'Codigo', 'Producto', 'Area', 'Seccion', 'TipoMovimiento', 'Usuario', 'Motivo'
        Sql = @'
SELECT FechaHoraMovimiento AS Fecha, TipoMovimiento AS Tipo, Codigo, Producto, Area, Seccion,
       CantidadAnterior, Diferencia, CantidadNueva, Usuario, Motivo, LoteCargaID AS Lote
FROM dbo.vw_HistorialMovimientos
WHERE {FILTRO} AND FechaHoraMovimiento >= @desde AND FechaHoraMovimiento < DATEADD(DAY, 1, @hasta)
  AND (@area IS NULL OR Area = @area) AND (@seccion IS NULL OR Seccion = @seccion)
  AND (@altas = 1 OR TipoMovimiento <> 'ALTA')
ORDER BY FechaHoraMovimiento, MovimientoID
'@ }
    'Productos sin conteo' = @{
        Usa = @(); Totales = @(); Ancha = 'Producto'
        Columnas = 'Codigo', 'Producto'
        Sql = @'
SELECT Codigo, Producto, UnidadMedida AS Unidad, FechaAlta
FROM dbo.vw_ProductosSinConteo
WHERE {FILTRO}
ORDER BY Producto
'@ }
    'Catálogo de productos con costos' = @{
        Usa = @('inactivos'); Totales = @(); Ancha = 'Producto'
        Columnas = 'p.Codigo', 'p.Nombre'
        Sql = @'
SELECT p.Codigo, p.Nombre AS Producto, p.UnidadMedida AS Unidad, p.Impuesto1 AS IVA, p.Precio1,
       p.CostoEstandar AS CostoCONTPAQi, p.CostoInventario, p.Activo, p.FechaAltaOrigen AS AltaCONTPAQi
FROM dbo.Productos p
WHERE {FILTRO} AND (@inactivos = 1 OR p.Activo = 1)
ORDER BY p.Nombre
'@ }
    'Cambios de costo por fecha' = @{
        Usa = @('fechas'); Totales = @(); Ancha = 'Producto'
        Columnas = 'p.Codigo', 'p.Nombre', 'h.Origen', 'h.Motivo', 'h.Responsable'
        Sql = @'
SELECT h.Fecha, p.Codigo, p.Nombre AS Producto, h.CostoAnterior, h.CostoNuevo, h.Origen, h.Motivo, h.Responsable
FROM dbo.HistorialCostos h
JOIN dbo.Productos p ON p.ProductoID = h.ProductoID
WHERE {FILTRO} AND h.Fecha >= @desde AND h.Fecha < DATEADD(DAY, 1, @hasta)
ORDER BY h.Fecha DESC, h.HistorialCostoID DESC
'@ }
}

$cmbRep = New-Lista 70 10 290
foreach ($k in $Reportes.Keys) { [void]$cmbRep.Items.Add($k) }
$cmbRep.SelectedIndex = 0
$txtRepFiltro = New-Texto 430 10 300
$btnRepGenerar = New-Boton 'Generar' 740 8 110 28
$cmbRepArea = New-Lista 70 44 160
$cmbRepSeccion = New-Lista 300 44 160
$dtpRepDesde = New-Object System.Windows.Forms.DateTimePicker
$dtpRepDesde.Format = 'Short'; $dtpRepDesde.Location = New-Object System.Drawing.Point(530, 44); $dtpRepDesde.Width = 110
$dtpRepDesde.Value = (Get-Date -Day 1).Date                       # desde el día 1 del mes
$dtpRepHasta = New-Object System.Windows.Forms.DateTimePicker
$dtpRepHasta.Format = 'Short'; $dtpRepHasta.Location = New-Object System.Drawing.Point(700, 44); $dtpRepHasta.Width = 110
$chkRepExist = New-Casilla 'Solo con existencia' 830 46 150
$chkRepExist.Checked = $true
$chkRepAltas = New-Casilla 'Incluir altas de catálogo' 830 46 180
$chkRepInactivos = New-Casilla 'Incluir inactivos' 1015 46 140
$panRepArriba = New-Panel 'Top' 80
$panRepArriba.Controls.AddRange(@((New-Etiqueta 'Reporte:' 10 10 60), $cmbRep, (New-Etiqueta 'Buscar:' 375 10 55),
    $txtRepFiltro, $btnRepGenerar,
    (New-Etiqueta 'Área:' 10 44 60), $cmbRepArea, (New-Etiqueta 'Sección:' 240 44 60), $cmbRepSeccion,
    (New-Etiqueta 'Desde:' 475 44 55), $dtpRepDesde, (New-Etiqueta 'Hasta:' 650 44 50), $dtpRepHasta,
    $chkRepExist, $chkRepAltas, $chkRepInactivos))

$gridRep = New-Rejilla -Llenar
$btnRepExcel = New-Boton 'Exportar a Excel' 10 8 150 34
$btnRepCsv = New-Boton 'Exportar CSV' 170 8 130 34
$lblRepResumen = New-Etiqueta '' 315 14 900
$lblRepResumen.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$panRepAbajo = New-Panel 'Bottom' 50
$panRepAbajo.Controls.AddRange(@($btnRepExcel, $btnRepCsv, $lblRepResumen))
Add-Pestana $tabRep $gridRep $panRepArriba $panRepAbajo

$Script:RepTabla = $null
$Script:RepListo = $false

function Update-RepAreas {
    $areas = Invoke-AppConsulta -Sql 'SELECT Nombre FROM dbo.Areas ORDER BY Nombre'
    $cmbRepArea.Items.Clear(); [void]$cmbRepArea.Items.Add('(Todas)')
    foreach ($a in $areas.Rows) { [void]$cmbRepArea.Items.Add([string]$a.Nombre) }
    $cmbRepArea.SelectedIndex = 0
}

function Update-RepSecciones {
    $cmbRepSeccion.Items.Clear(); [void]$cmbRepSeccion.Items.Add('(Todas)')
    if ($cmbRepArea.SelectedIndex -gt 0) {
        $s = Invoke-AppConsulta -Sql @'
SELECT s.Nombre FROM dbo.Secciones s JOIN dbo.Areas a ON a.AreaID = s.AreaID
WHERE a.Nombre = @a ORDER BY s.Nombre
'@ -Parametros @{ a = [string]$cmbRepArea.SelectedItem }
        foreach ($x in $s.Rows) { [void]$cmbRepSeccion.Items.Add([string]$x.Nombre) }
    }
    $cmbRepSeccion.SelectedIndex = 0
}

# Activa solo los filtros que usa el reporte elegido
function Set-RepFiltros {
    $usa = @($Reportes[$cmbRep.SelectedItem].Usa)
    $cmbRepArea.Enabled = $usa -contains 'ubicacion'; $cmbRepSeccion.Enabled = $usa -contains 'ubicacion'
    $dtpRepDesde.Enabled = $usa -contains 'fechas'; $dtpRepHasta.Enabled = $usa -contains 'fechas'
    $chkRepExist.Visible = $usa -contains 'existencia'
    $chkRepAltas.Visible = $usa -contains 'altas'
    $chkRepInactivos.Enabled = $usa -contains 'inactivos'
}

# Texto de los filtros usados, para el encabezado del archivo exportado
function Get-RepDescripcion {
    $usa = @($Reportes[$cmbRep.SelectedItem].Usa)
    $partes = New-Object System.Collections.Generic.List[string]
    if ($txtRepFiltro.Text.Trim()) { $partes.Add("Búsqueda: `"$($txtRepFiltro.Text.Trim())`"") }
    if ($usa -contains 'ubicacion') { $partes.Add("Área: $($cmbRepArea.SelectedItem)"); $partes.Add("Sección: $($cmbRepSeccion.SelectedItem)") }
    if ($usa -contains 'fechas') { $partes.Add("Del $($dtpRepDesde.Value.ToString('dd/MM/yyyy')) al $($dtpRepHasta.Value.ToString('dd/MM/yyyy'))") }
    if ($usa -contains 'existencia' -and $chkRepExist.Checked) { $partes.Add('Solo con existencia') }
    if ($usa -contains 'inactivos' -and $chkRepInactivos.Checked) { $partes.Add('Incluye inactivos') }
    $partes.Add("Generado el $((Get-Date).ToString('dd/MM/yyyy HH:mm')) por $($Script:Sesion.Nombre)")
    return ($partes -join ' · ')
}

function Update-Reporte {
    $def = $Reportes[$cmbRep.SelectedItem]
    try {
        $sql = $def.Sql.Replace('{FILTRO}', (Get-CondicionFiltro $def.Columnas))
        $f = ConvertTo-TextoBusqueda $txtRepFiltro.Text
        $area = $null; if ($cmbRepArea.SelectedIndex -gt 0) { $area = [string]$cmbRepArea.SelectedItem }
        $seccion = $null; if ($cmbRepSeccion.SelectedIndex -gt 0) { $seccion = [string]$cmbRepSeccion.SelectedItem }
        $valor = $null; if ($f) { $valor = $f }
        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $gridRep.Tag.Ancha = $def.Ancha
        $t = Invoke-AppConsulta -Sql $sql -Parametros @{
            f = $valor; area = $area; seccion = $seccion
            desde = $dtpRepDesde.Value.Date; hasta = $dtpRepHasta.Value.Date
            soloExist = [int]$chkRepExist.Checked; inactivos = [int]$chkRepInactivos.Checked; altas = [int]$chkRepAltas.Checked }
        $Script:RepTabla = $t
        $gridRep.DataSource = $t
        $resumen = "$($t.Rows.Count) renglones"
        foreach ($c in $def.Totales) {
            $suma = $t.Compute("SUM([$c])", '')
            if ($suma -is [DBNull]) { $suma = 0 }
            if ($c -eq 'Valor') { $resumen += " · Valor: $(Format-Dinero $suma)" }
            else { $resumen += " · $($c): $(([decimal]$suma).ToString('#,0.##'))" }
        }
        $lblRepResumen.Text = $resumen
    } catch {
        $lblRepResumen.Text = ''
        Show-Mensaje "Error al generar el reporte: $(Get-AppMensajeError $_)" 'Error'
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
}

$timerRep = New-TemporizadorBusqueda { Update-Reporte }
$txtRepFiltro.Add_TextChanged({ $timerRep.Stop(); $timerRep.Start() })
$txtRepFiltro.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { $_.SuppressKeyPress = $true; $timerRep.Stop(); Update-Reporte } })
$btnRepGenerar.Add_Click({ $timerRep.Stop(); Update-Reporte })
$cmbRep.Add_SelectedIndexChanged({ Set-RepFiltros; if ($Script:RepListo) { Update-Reporte } })
$cmbRepArea.Add_SelectedIndexChanged({ Update-RepSecciones; if ($Script:RepListo) { Update-Reporte } })
$cmbRepSeccion.Add_SelectedIndexChanged({ if ($Script:RepListo) { Update-Reporte } })
foreach ($c in @($chkRepExist, $chkRepAltas, $chkRepInactivos)) { $c.Add_CheckedChanged({ if ($Script:RepListo) { Update-Reporte } }) }
$dtpRepDesde.Add_CloseUp({ Update-Reporte })
$dtpRepHasta.Add_CloseUp({ Update-Reporte })
$btnRepExcel.Add_Click({
    Save-AppReporte -Tabla $Script:RepTabla -Columnas (Get-ColumnasVisibles $gridRep) -Titulo ([string]$cmbRep.SelectedItem) `
                    -Subtitulo (Get-RepDescripcion) -Totales @($Reportes[$cmbRep.SelectedItem].Totales) -Formato xlsx
})
$btnRepCsv.Add_Click({
    Save-AppReporte -Tabla $Script:RepTabla -Columnas (Get-ColumnasVisibles $gridRep) -Titulo ([string]$cmbRep.SelectedItem) `
                    -Subtitulo (Get-RepDescripcion) -Totales @($Reportes[$cmbRep.SelectedItem].Totales) -Formato csv
})

function Open-PestanaReportes {
    if (-not $Script:RepListo) {
        Update-RepAreas; Update-RepSecciones; Set-RepFiltros
        $Script:RepListo = $true
    }
    Update-Reporte
}

# -
$txtCosFiltro = New-Texto 70 10 300
$chkCosExist = New-Casilla 'Solo con existencia' 385 11 145
$chkCosExist.Checked = $true
$chkCosSinCosto = New-Casilla 'Solo sin costo' 535 11 115
$btnCosImportar = New-Boton 'Importar costos…' 660 8 140 28
$btnCosExcel = New-Boton 'Exportar a Excel' 810 8 140 28
$panCosArriba = New-Panel 'Top' 44
$panCosArriba.Controls.AddRange(@((New-Etiqueta 'Buscar:' 10 11 60), $txtCosFiltro, $chkCosExist, $chkCosSinCosto,
                                  $btnCosImportar, $btnCosExcel))

$gridCos = New-Rejilla -Llenar -Ancha 'Producto' -Ocultas 'ProductoID'
$gridCos.ReadOnly = $false
$gridCos.SelectionMode = 'CellSelect'
$gridCos.EditMode = 'EditOnKeystrokeOrF2'

$lblCosMostrado = New-Etiqueta '' 10 6 1100
$lblCosMostrado.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$lblCosTotal = New-Etiqueta '' 10 30 1100
$lblCosTotal.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
$lblCosTotal.ForeColor = [System.Drawing.Color]::FromArgb(0, 70, 140)
$txtCosMotivo = New-Texto 70 62 330
$btnCosGuardar = New-Boton 'Guardar cambios' 410 58 170 32
$btnCosDescartar = New-Boton 'Descartar cambios' 590 58 150 32
$lblCosResp = New-Etiqueta '' 755 64 500
$lblCosResp.ForeColor = [System.Drawing.Color]::Gray
$panCosAbajo = New-Panel 'Bottom' 100
$panCosAbajo.Controls.AddRange(@($lblCosMostrado, $lblCosTotal, (New-Etiqueta 'Motivo:' 10 62 60), $txtCosMotivo,
                                 $btnCosGuardar, $btnCosDescartar, $lblCosResp))
Add-Pestana $tabCos $gridCos $panCosArriba $panCosAbajo

$Script:CosTabla = $null

# Renglones cuyo costo de inventario cambió respecto de lo cargado
function Get-CambiosCostos {
    $lista = New-Object System.Collections.Generic.List[object]
    if (-not $Script:CosTabla) { return ,$lista }
    # Solo los renglones modificados (lo resuelve .NET: rápido aunque haya más de 10 mil productos)
    foreach ($r in $Script:CosTabla.Select('', '', [System.Data.DataViewRowState]::ModifiedCurrent)) {
        $antes = $r.Item('CostoInventario', [System.Data.DataRowVersion]::Original)
        $ahora = $r.Item('CostoInventario', [System.Data.DataRowVersion]::Current)
        $igual = ($antes -is [DBNull] -and $ahora -is [DBNull]) -or
                 ($antes -isnot [DBNull] -and $ahora -isnot [DBNull] -and [decimal]$antes -eq [decimal]$ahora)
        if (-not $igual) { $lista.Add($r) }
    }
    return ,$lista
}

function Update-CosResumen {
    $n = (Get-CambiosCostos).Count
    $btnCosGuardar.Text = if ($n -gt 0) { "Guardar cambios ($n)" } else { 'Guardar cambios' }
    $btnCosGuardar.Enabled = $n -gt 0
    $btnCosDescartar.Enabled = $n -gt 0
    if ($Script:CosTabla) {
        $v = $Script:CosTabla.Compute('SUM(Valor)', '')
        $sinCosto = $Script:CosTabla.Select("Existencia <> 0 AND OrigenCosto = 'SIN COSTO'").Count
        $extra = if ($n -gt 0) { ' (incluye cambios sin guardar)' } else { '' }
        $lblCosMostrado.Text = "Mostrados: $($Script:CosTabla.Rows.Count) productos · Valor de lo mostrado: $(Format-Dinero $v)$extra" +
                               $(if ($sinCosto -gt 0) { " · $sinCosto con existencia y sin costo" } else { '' })
    }
    $lblCosResp.Text = "Responsable: $($cmbResponsable.Text) (se elige en Administración)"
}

# Total de TODO el inventario guardado (no solo lo mostrado)
function Update-CosTotalGeneral {
    try {
        $t = Invoke-AppConsulta -Sql @'
SELECT SUM(Valor) AS Valor,
       SUM(CASE WHEN Existencia <> 0 THEN 1 ELSE 0 END) AS ConExistencia,
       SUM(CASE WHEN Existencia <> 0 AND OrigenCosto = 'SIN COSTO' THEN 1 ELSE 0 END) AS SinCosto
FROM dbo.vw_InventarioValorizado
WHERE Activo = 1
'@
        $r = $t.Rows[0]
        $lblCosTotal.Text = "VALOR TOTAL DEL INVENTARIO: $(Format-Dinero $r.Valor) · $($r.ConExistencia) productos con existencia" +
                            $(if ([int]$r.SinCosto -gt 0) { " · $($r.SinCosto) de ellos sin costo (valen 0)" } else { '' })
    } catch {
        $lblCosTotal.Text = "No se pudo calcular el total: $(Get-AppMensajeError $_)"
    }
}

function Update-Costos {
    param([switch]$Forzar)
    $pendientes = (Get-CambiosCostos).Count
    if (-not $Forzar -and $pendientes -gt 0 -and
        -not (Confirm-App "Hay $pendientes costos cambiados sin guardar.`r`n¿Descartarlos y volver a cargar?")) { return }
    try {
        $sql = @'
SELECT ProductoID, Codigo, Producto, Unidad, Existencia, CostoCONTPAQi, CostoInventario
FROM dbo.vw_InventarioValorizado
WHERE Activo = 1 AND {FILTRO}
  AND (@soloExist = 0 OR Existencia <> 0)
  AND (@sinCosto = 0 OR OrigenCosto = 'SIN COSTO')
ORDER BY Producto
'@
        $sql = $sql.Replace('{FILTRO}', (Get-CondicionFiltro 'Codigo', 'Producto'))
        $f = ConvertTo-TextoBusqueda $txtCosFiltro.Text
        $valor = $null; if ($f) { $valor = $f }
        $t = Invoke-AppConsulta -Sql $sql -Parametros @{ f = $valor; soloExist = [int]$chkCosExist.Checked
                                                         sinCosto = [int]$chkCosSinCosto.Checked }
        # Columnas calculadas en la tabla: se actualizan solas al editar el costo
        [void]$t.Columns.Add('CostoUsado', [decimal], 'IIF(IsNull(CostoInventario, -1) >= 0, CostoInventario, CostoCONTPAQi)')
        [void]$t.Columns.Add('Valor', [decimal], 'Existencia * CostoUsado')
        [void]$t.Columns.Add('OrigenCosto', [string],
            'IIF(IsNull(CostoInventario, -1) >= 0, ''INVENTARIO'', IIF(CostoCONTPAQi > 0, ''CONTPAQi'', ''SIN COSTO''))')
        $Script:CosTabla = $t
        $gridCos.DataSource = $t
        foreach ($c in $gridCos.Columns) { $c.ReadOnly = ($c.Name -ne 'CostoInventario') }
        if ($gridCos.Columns.Contains('CostoInventario')) {
            $col = $gridCos.Columns['CostoInventario']
            $col.HeaderText = 'Costo inventario (editar)'
            $col.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(232, 245, 233)
            $col.DefaultCellStyle.Format = '#,0.00##'
        }
        if ($gridCos.Columns.Contains('CostoCONTPAQi')) { $gridCos.Columns['CostoCONTPAQi'].HeaderText = 'Costo CONTPAQi' }
        if ($gridCos.Columns.Contains('CostoUsado')) { $gridCos.Columns['CostoUsado'].HeaderText = 'Costo usado' }
        if ($gridCos.Columns.Contains('Valor')) { $gridCos.Columns['Valor'].DefaultCellStyle.Format = 'N2' }
        Update-CosResumen
        Update-CosTotalGeneral
    } catch {
        Show-Mensaje "Error al cargar los costos: $(Get-AppMensajeError $_)" 'Error'
    }
}

# Llama a usp_GuardarCostos con una tabla de (Fila, Codigo, Costo)
function Invoke-AppCostos {
    param([System.Data.DataTable]$Filas, [bool]$SoloValidar, [string]$Origen, [string]$Motivo)
    if (-not $cmbResponsable.SelectedValue) { throw 'Elija el responsable en la pestaña Administración.' }
    $cn = New-EtlConexion
    try {
        $cmd = $cn.CreateCommand()
        $cmd.CommandType = [System.Data.CommandType]::StoredProcedure
        $cmd.CommandText = 'dbo.usp_GuardarCostos'
        $cmd.CommandTimeout = 300
        $p = $cmd.Parameters.Add('@Filas', [System.Data.SqlDbType]::Structured)
        $p.TypeName = 'dbo.tt_Costos'; $p.Value = $Filas
        [void]$cmd.Parameters.AddWithValue('@SoloValidar', $SoloValidar)
        [void]$cmd.Parameters.AddWithValue('@Origen', $Origen)
        $m = [DBNull]::Value; if ($Motivo) { $m = $Motivo }
        [void]$cmd.Parameters.AddWithValue('@Motivo', $m)
        [void]$cmd.Parameters.AddWithValue('@Responsable', [string]$cmbResponsable.SelectedValue)
        $t = New-Object System.Data.DataTable
        $da = New-Object System.Data.SqlClient.SqlDataAdapter $cmd
        [void]$da.Fill($t)
        return ,$t
    } finally {
        $cn.Close()
    }
}

function New-TablaCostos {
    $t = New-Object System.Data.DataTable
    [void]$t.Columns.Add('Fila', [int]); [void]$t.Columns.Add('Codigo', [string]); [void]$t.Columns.Add('Costo', [decimal])
    return ,$t
}

$timerCos = New-TemporizadorBusqueda { Update-Costos }
$txtCosFiltro.Add_TextChanged({ $timerCos.Stop(); $timerCos.Start() })
$chkCosExist.Add_CheckedChanged({ Update-Costos })
$chkCosSinCosto.Add_CheckedChanged({ Update-Costos })
$gridCos.Add_CellValueChanged({ Update-CosResumen })
$gridCos.Add_CellFormatting({
    if ($_.RowIndex -lt 0) { return }
    $fila = $gridCos.Rows[$_.RowIndex].DataBoundItem
    if ($fila -and $fila.Row.RowState -eq 'Modified') { $_.CellStyle.BackColor = [System.Drawing.Color]::FromArgb(255, 243, 205) }
})
$gridCos.Add_CellValidating({
    if ($gridCos.Columns[$_.ColumnIndex].Name -ne 'CostoInventario') { return }
    $texto = ([string]$_.FormattedValue).Trim()
    if (-not $texto) { return }                        # vacío = quitar el costo de inventario
    $v = [decimal]0
    if (-not [decimal]::TryParse($texto, [System.Globalization.NumberStyles]::Number,
                                 [System.Globalization.CultureInfo]::CurrentCulture, [ref]$v) -or $v -lt 0) {
        $gridCos.Rows[$_.RowIndex].ErrorText = 'El costo debe ser un número mayor o igual a 0 (vacío = quitarlo).'
        $_.Cancel = $true
    } else { $gridCos.Rows[$_.RowIndex].ErrorText = '' }
})
$gridCos.Add_CellEndEdit({ $gridCos.Rows[$_.RowIndex].ErrorText = ''; Update-CosResumen })
$gridCos.Add_DataError({ $_.ThrowException = $false; $_.Cancel = $true })

$btnCosDescartar.Add_Click({
    if ($Script:CosTabla) { $Script:CosTabla.RejectChanges() }
    Update-CosResumen; $gridCos.Invalidate()
})

$btnCosGuardar.Add_Click({
    $gridCos.EndEdit()
    $cambios = Get-CambiosCostos
    if ($cambios.Count -eq 0) { return }
    $filas = New-TablaCostos
    $i = 0
    foreach ($r in $cambios) {
        $n = $filas.NewRow(); $n['Fila'] = ++$i; $n['Codigo'] = $r['Codigo']; $n['Costo'] = $r['CostoInventario']
        $filas.Rows.Add($n)
    }
    try {
        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $res = Invoke-AppCostos -Filas $filas -SoloValidar $false -Origen 'CAPTURA' -Motivo $txtCosMotivo.Text.Trim()
        $ok = @($res.Select("Estado = 'GUARDADO'")).Count
        $txtCosMotivo.Text = ''
        Update-Costos -Forzar
        Show-Mensaje "Se guardaron $ok costos de inventario."
    } catch {
        Show-Mensaje "No se guardó ningún costo: $(Get-AppMensajeError $_)" 'Warning'
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
})

$btnCosExcel.Add_Click({
    Save-AppReporte -Tabla $Script:CosTabla -Columnas (Get-ColumnasVisibles $gridCos) -Titulo 'Costos e inventario valorizado' `
                    -Subtitulo ("$($lblCosTotal.Text) · Generado el $((Get-Date).ToString('dd/MM/yyyy HH:mm')) por $($Script:Sesion.Nombre)") `
                    -Totales @('Existencia', 'Valor') -Formato xlsx
})

# Importación de costos (TXT o CSV con código y costo)
function Split-LineaCsv {
    param([string]$Linea, [char]$Sep)
    $campos = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $comillas = $false
    for ($i = 0; $i -lt $Linea.Length; $i++) {
        $ch = $Linea[$i]
        if ($comillas) {
            if ($ch -eq '"') {
                if ($i + 1 -lt $Linea.Length -and $Linea[$i + 1] -eq '"') { [void]$sb.Append('"'); $i++ } else { $comillas = $false }
            } else { [void]$sb.Append($ch) }
        } elseif ($ch -eq '"') { $comillas = $true }
        elseif ($ch -eq $Sep) { $campos.Add($sb.ToString()); [void]$sb.Clear() }
        else { [void]$sb.Append($ch) }
    }
    $campos.Add($sb.ToString())
    return ,$campos
}

function ConvertTo-Importe {
    param([string]$Texto)
    $t = $Texto.Trim().Replace('$', '').Trim()
    if (-not $t) { return $null }
    $v = [decimal]0
    $estilo = [System.Globalization.NumberStyles]::Number
    if ([decimal]::TryParse($t, $estilo, [System.Globalization.CultureInfo]::CurrentCulture, [ref]$v)) { return $v }
    if ([decimal]::TryParse($t, $estilo, $Inv, [ref]$v)) { return $v }
    return (ConvertTo-Cantidad $t)
}

function Show-RevisionImportacion {
    param([System.Data.DataTable]$Resultado, [string]$Archivo)
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Revisar importación de costos'
    if ($Script:IconoApp) { $f.Icon = $Script:IconoApp }
    $f.StartPosition = 'CenterParent'
    $f.Size = New-Object System.Drawing.Size(980, 620)
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $g = New-Rejilla -Llenar -Ancha 'Producto'
    $g.Add_CellFormatting({
        if ($_.RowIndex -lt 0) { return }
        $estado = [string]$this.Rows[$_.RowIndex].Cells['Estado'].Value
        if ($estado -eq 'CAMBIA') { $_.CellStyle.BackColor = [System.Drawing.Color]::FromArgb(232, 245, 233) }
        elseif ($estado -ne 'SIN CAMBIO') { $_.CellStyle.BackColor = [System.Drawing.Color]::FromArgb(253, 226, 226) }
    })
    $cambian = @($Resultado.Select("Estado = 'CAMBIA'")).Count
    $iguales = @($Resultado.Select("Estado = 'SIN CAMBIO'")).Count
    $errores = $Resultado.Rows.Count - $cambian - $iguales
    $abajo = New-Panel 'Bottom' 92
    $resumen = New-Etiqueta "$cambian cambian (verde) · $iguales sin cambio · $errores con error (rojo, no se importan)" 10 8 900
    $resumen.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
    $motivo = New-Texto 70 42 420
    $motivo.Text = "Importación de $Archivo"
    $ok = New-Boton "Importar $cambian cambios" 510 38 190 32
    $ok.DialogResult = 'OK'; $ok.Enabled = $cambian -gt 0
    $cancelar = New-Boton 'Cancelar' 710 38 110 32
    $cancelar.DialogResult = 'Cancel'
    $abajo.Controls.AddRange(@($resumen, (New-Etiqueta 'Motivo:' 10 42 60), $motivo, $ok, $cancelar))
    Add-Pestana $f $g $null $abajo
    $f.AcceptButton = $ok; $f.CancelButton = $cancelar
    $g.DataSource = $Resultado
    try {
        if ($f.ShowDialog($form) -ne 'OK') { return $null }
        return $motivo.Text.Trim()
    } finally {
        $f.Dispose()
    }
}

$btnCosImportar.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'Archivo con código y costo de inventario'
    $dlg.Filter = 'Texto o CSV (*.txt;*.csv)|*.txt;*.csv|Todos los archivos (*.*)|*.*'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    try {
        $lineas = @(Read-EtlLineas $dlg.FileName | Where-Object { $_.Trim() })
        if ($lineas.Count -eq 0) { Show-Mensaje 'El archivo está vacío.' 'Warning'; return }
        $sep = if ($lineas[0].Contains("`t")) { [char]"`t" } elseif ($lineas[0].Contains(';')) { [char]';' } else { [char]',' }
        # Encabezado en las primeras 10 líneas (el Excel exportado trae título arriba)
        $colCodigo = 0; $colCosto = 1; $inicio = 0
        $clave = { param($s)                              # "Código" -> "CODIGO", "Costo inventario" -> "COSTOINVENTARIO"
            $n = ([string]$s).Normalize([System.Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
            return ($n.ToUpper() -replace '[^A-Z]', '') }
        for ($i = 0; $i -lt [Math]::Min(10, $lineas.Count); $i++) {
            $enc = @(Split-LineaCsv $lineas[$i] $sep | ForEach-Object { & $clave $_ })
            $ic = [array]::IndexOf($enc, 'CODIGO')
            $ik = -1
            foreach ($nombre in 'COSTOINVENTARIO', 'COSTOINVENTARIOEDITAR', 'COSTONUEVO', 'COSTO') {
                $ik = [array]::IndexOf($enc, $nombre); if ($ik -ge 0) { break }
            }
            if ($ic -ge 0 -and $ik -ge 0) { $colCodigo = $ic; $colCosto = $ik; $inicio = $i + 1; break }
        }
        $filas = New-TablaCostos
        $invalidos = New-Object System.Collections.Generic.List[object]
        for ($i = $inicio; $i -lt $lineas.Count; $i++) {
            $campos = Split-LineaCsv $lineas[$i] $sep
            $codigo = if ($campos.Count -gt $colCodigo) { $campos[$colCodigo].Trim() } else { '' }
            $textoCosto = if ($campos.Count -gt $colCosto) { $campos[$colCosto] } else { '' }
            if (-not $codigo -or $codigo -eq 'TOTAL') { continue }
            if (-not $textoCosto.Trim()) { continue }                    # sin costo en el archivo: no se toca
            $costo = ConvertTo-Importe $textoCosto
            if ($null -eq $costo) { $invalidos.Add(@($i + 1, $codigo, $textoCosto)); continue }
            $n = $filas.NewRow(); $n['Fila'] = $i + 1; $n['Codigo'] = $codigo; $n['Costo'] = $costo
            $filas.Rows.Add($n)
        }
        if ($filas.Rows.Count -eq 0 -and $invalidos.Count -eq 0) { Show-Mensaje 'No se encontraron renglones con código y costo.' 'Warning'; return }

        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $res = Invoke-AppCostos -Filas $filas -SoloValidar $true -Origen 'IMPORTACION' -Motivo $null
        foreach ($x in $invalidos) {
            $r = $res.NewRow(); $r['Fila'] = $x[0]; $r['Codigo'] = $x[1]; $r['Estado'] = "COSTO INVÁLIDO: $($x[2])"
            $res.Rows.Add($r)
        }
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        $motivo = Show-RevisionImportacion -Resultado $res -Archivo (Split-Path $dlg.FileName -Leaf)
        if ($null -eq $motivo) { return }

        $enviar = New-TablaCostos
        foreach ($r in $res.Select("Estado = 'CAMBIA'")) {
            $n = $enviar.NewRow(); $n['Fila'] = $r['Fila']; $n['Codigo'] = $r['Codigo']; $n['Costo'] = $r['CostoNuevo']
            $enviar.Rows.Add($n)
        }
        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $fin = Invoke-AppCostos -Filas $enviar -SoloValidar $false -Origen 'IMPORTACION' -Motivo $motivo
        Update-Costos -Forzar
        Show-Mensaje "Se importaron $(@($fin.Select("Estado = 'GUARDADO'")).Count) costos de inventario."
    } catch {
        Show-Mensaje "No se pudo importar: $(Get-AppMensajeError $_)" 'Warning'
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
})

# -
function Update-CatalogosCaptura {
    $usuarioSel = $cmbUsuario.SelectedValue
    $areaSel = $cmbArea.SelectedValue
    $seccionSel = $cmbSeccion.SelectedValue
    $responsableSel = $cmbResponsable.SelectedValue

    $u = Invoke-AppConsulta -Sql @'
SELECT NombreUsuario, CONCAT(NombreCompleto, N' (', NombreUsuario, N')') AS Texto
FROM dbo.Usuarios
WHERE Activo = 1 AND Rol <> 'SISTEMA'
ORDER BY NombreCompleto
'@
    $cmbUsuario.DisplayMember = 'Texto'
    $cmbUsuario.ValueMember = 'NombreUsuario'
    $cmbUsuario.DataSource = $u
    if ($usuarioSel) { $cmbUsuario.SelectedValue = $usuarioSel }
    elseif (-not $Script:Sesion.Windows) { $cmbUsuario.SelectedValue = $Script:Sesion.Usuario }   # por omisión, quien inició sesión

    $a = Invoke-AppConsulta -Sql 'SELECT AreaID, Nombre FROM dbo.Areas WHERE Activo = 1 ORDER BY Nombre'
    $cmbArea.DisplayMember = 'Nombre'
    $cmbArea.ValueMember = 'AreaID'
    $cmbArea.DataSource = $a
    if ($areaSel) { $cmbArea.SelectedValue = $areaSel }
    Update-Secciones
    if ($seccionSel) { $cmbSeccion.SelectedValue = $seccionSel }

    $r = Invoke-AppConsulta -Sql @'
SELECT NombreUsuario, CONCAT(NombreCompleto, N' (', NombreUsuario, N' - ', Rol, N')') AS Texto
FROM dbo.Usuarios
WHERE Activo = 1 AND Rol IN ('ADMINISTRADOR', 'SUPERVISOR')
ORDER BY CASE Rol WHEN 'ADMINISTRADOR' THEN 0 ELSE 1 END, NombreCompleto
'@
    $cmbResponsable.DisplayMember = 'Texto'
    $cmbResponsable.ValueMember = 'NombreUsuario'
    $cmbResponsable.DataSource = $r
    if ($responsableSel) { $cmbResponsable.SelectedValue = $responsableSel }
    Set-AppSesionEnCombos
}

$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabCap) { Set-DivisionCaptura }
    if ($tabs.SelectedTab -eq $tabAdm -and $tabsAdm.Enabled) { Update-AdmPestana }
    if ($tabs.SelectedTab -eq $tabRep -and $tabRep.Enabled) { Open-PestanaReportes }
    if ($tabs.SelectedTab -eq $tabCos -and $tabCos.Enabled) {
        if ($Script:CosTabla) { Update-CosResumen } else { Update-Costos -Forzar }
    }
})

$itemContrasena.Add_Click({ Show-CambioContrasena })
$itemCerrar.Add_Click({
    if ($tablaPend.Rows.Count -gt 0 -and -not (Confirm-App "Hay $($tablaPend.Rows.Count) renglones sin enviar que se perderán.`r`n¿Cerrar sesión de todos modos?")) { return }
    $lanzador = Join-Path (Split-Path $Script:RutaApp) 'Inventario.exe'
    if (Test-Path $lanzador) { Start-Process -FilePath $lanzador }
    else {
        Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
                      -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$Script:RutaApp`"")
    }
    $form.Close()
})
$form.Add_FormClosing({
    if ($_.CloseReason -ne 'UserClosing') { return }
    if ($tablaPend.Rows.Count -gt 0 -and
        -not (Confirm-App "Hay $($tablaPend.Rows.Count) renglones sin generar o enviar que se perderán.`r`n¿Salir de todos modos?")) {
        $_.Cancel = $true; return
    }
    $costos = (Get-CambiosCostos).Count
    if ($costos -gt 0 -and -not (Confirm-App "Hay $costos costos cambiados sin guardar que se perderán.`r`n¿Salir de todos modos?")) {
        $_.Cancel = $true
    }
})

$form.Add_Shown({
    try {
        # Lo que cambia cuando se trabaja desde otra PC
        if ($Script:ModoRed) {
            $btnGenerar.Text = 'Enviar conteos al servidor'
            $chkProcesar.Visible = $false                  # el servidor los procesa al recibirlos
        }
        if (-not $Script:Sesion.Windows -and $Script:Sesion.Rol -eq 'CAPTURISTA') {
            $tabs.TabPages.Remove($tabCat)                 # la carga del catálogo es de supervisor o administrador
        }

        Update-CatalogosCaptura

        # La pestaña de administración solo aparece para quien puede usarla
        $perm = Invoke-AppConsulta -Sql @'
SELECT CAST(CASE WHEN IS_SRVROLEMEMBER('sysadmin') = 1 OR IS_MEMBER('db_owner') = 1
                   OR IS_MEMBER('rol_administracion') = 1 THEN 1 ELSE 0 END AS BIT) AS PuedeAdministrar,
       CAST(CASE WHEN OBJECT_ID(N'dbo.usp_GuardarProducto', N'P') IS NULL THEN 0 ELSE 1 END AS BIT) AS Instalado,
       CAST(CASE WHEN OBJECT_ID(N'dbo.usp_GuardarAcceso', N'P') IS NULL THEN 0 ELSE 1 END AS BIT) AS AccesoRed,
       CAST(CASE WHEN OBJECT_ID(N'dbo.usp_GuardarCostos', N'P') IS NULL THEN 0 ELSE 1 END AS BIT) AS Costos
'@
        $Script:AccesoRedInstalado = [bool]$perm.Rows[0].AccesoRed
        if (-not $Script:AccesoRedInstalado) {
            $txtAdmUsuPwd.Enabled = $false; $txtAdmUsuPwd2.Enabled = $false
            $lblAdmUsuAcceso.Text = 'Requiere el script 15'
        }
        if (-not $perm.Rows[0].PuedeAdministrar) {
            $tabs.TabPages.Remove($tabAdm)
            $tabs.TabPages.Remove($tabRep)                 # reportes y costos: supervisor o administrador
            $tabs.TabPages.Remove($tabCos)
        } elseif (-not $perm.Rows[0].Costos) {
            foreach ($p in @($panRepArriba, $panRepAbajo, $gridRep, $panCosArriba, $panCosAbajo, $gridCos)) { $p.Enabled = $false }
            $tabRep.Enabled = $false; $tabCos.Enabled = $false
            $lblRepResumen.ForeColor = [System.Drawing.Color]::Firebrick
            $lblRepResumen.Text = 'Falta ejecutar el script 16_costos_reportes.sql en SQL Server.'
            $lblCosTotal.ForeColor = [System.Drawing.Color]::Firebrick
            $lblCosTotal.Text = 'Falta ejecutar el script 16_costos_reportes.sql en SQL Server.'
        }
        if ($perm.Rows[0].PuedeAdministrar -and -not $perm.Rows[0].Instalado) {
            $tabsAdm.Enabled = $false
            $cmbResponsable.Enabled = $false
            $lblAdmInfo.ForeColor = [System.Drawing.Color]::Firebrick
            $lblAdmInfo.Text = 'Falta ejecutar el script 14_administracion.sql en SQL Server.'
        }

        if ($Script:Sesion.Windows) { $quien = "$($Script:Sesion.Nombre) (cuenta de Windows)" }
        else { $quien = "$($Script:Sesion.Nombre) ($($Script:Sesion.Usuario), $($Script:Sesion.Rol))" }
        $modo = if ($Script:ModoRed) { 'envío por red' } else { 'carpetas del ETL en este servidor' }
        if ($Script:Sesion.Windows) { $estado.Text = "Conectado a $($Script:Sesion.Servidor) / $($Config.BaseDatos) como $quien · $modo" }
        else { $estado.Text = "Conectado como $quien" }
        Set-DivisionCaptura
    } catch {
        $estado.Text = 'Sin conexión a SQL Server'
        Show-Mensaje "No se pudo conectar a InventarioDB: $(Get-AppMensajeError $_)" 'Error'
    }
})

# Acciones principales en azul
foreach ($b in @($btnGenerar, $btnCargarCat, $btnAdmProdGuardar, $btnAdmUniGuardar, $btnAdmUsuGuardar,
                 $btnAdmAreaGuardar, $btnAdmSeccionGuardar, $btnCosGuardar)) {
    if ($b) { Set-BotonPrincipal $b }
}

[void]$form.ShowDialog()
