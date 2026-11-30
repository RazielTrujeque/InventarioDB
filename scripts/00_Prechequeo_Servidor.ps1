#Requires -RunAsAdministrator
# =====================================================================================
#  InventarioDB - PRECHEQUEO DE SOLO LECTURA antes de instalar en un servidor con CONTPAQi
# =====================================================================================
#  NO cambia nada del servidor: solo lee el registro, servicios, puertos, firewall, DSC
#  y ejecuta consultas SELECT en la instancia de CONTPAQi. El unico archivo que escribe
#  es el reporte .txt en el escritorio.
#
#  Uso (PowerShell como administrador):
#     .\00_Prechequeo_Servidor.ps1
#     .\00_Prechequeo_Servidor.ps1 -InstanciaContpaqi COMPAC2025 -UsuarioSql sa
#  Con -UsuarioSql pide la contrasena en pantalla (no se guarda en ningun lado).
# =====================================================================================
param(
    [string]$InstanciaContpaqi = 'COMPAC2025',
    [string]$UsuarioSql = '',
    [string]$Salida = (Join-Path ([Environment]::GetFolderPath('Desktop')) ("Prechequeo_InventarioDB_{0:yyyyMMdd_HHmm}.txt" -f (Get-Date)))
)
$ErrorActionPreference = 'Continue'
$Script:Hallazgos = New-Object System.Collections.Generic.List[object]

function Write-Seccion([string]$t) { Write-Host "`n==== $t" -ForegroundColor Cyan }
function Add-Hallazgo([ValidateSet('OK', 'ATENCION', 'ALTO')][string]$Nivel, [string]$Texto) {
    $Script:Hallazgos.Add([pscustomobject]@{ Nivel = $Nivel; Hallazgo = $Texto })
    $color = @{ OK = 'Green'; ATENCION = 'Yellow'; ALTO = 'Red' }[$Nivel]
    Write-Host ("[{0}] {1}" -f $Nivel, $Texto) -ForegroundColor $color
}

Start-Transcript -Path $Salida -Force | Out-Null
Write-Host "Prechequeo InventarioDB - $(Get-Date -Format 'yyyy-MM-dd HH:mm') - equipo $env:COMPUTERNAME"
Write-Host 'Este script es de SOLO LECTURA.'

# -------------------------------------------------------------------------------------
Write-Seccion '1. Equipo y sistema operativo'
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$roles = @{ 0 = 'Estacion independiente'; 1 = 'Estacion en dominio'; 2 = 'Servidor independiente (grupo de trabajo)';
            3 = 'Servidor miembro de dominio'; 4 = 'CONTROLADOR DE DOMINIO (respaldo)'; 5 = 'CONTROLADOR DE DOMINIO (principal)' }
[pscustomobject]@{
    Equipo        = $env:COMPUTERNAME
    Sistema       = $os.Caption
    Compilacion   = "$($os.Version) (UBR $((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR))"
    Dominio       = $cs.Domain
    Rol           = $roles[[int]$cs.DomainRole]
    UltimoArranque = $os.LastBootUpTime
} | Format-List | Out-Host
if ($cs.DomainRole -ge 4) { Add-Hallazgo ALTO 'Es controlador de dominio: no existen cuentas locales, 05a (svc_etl local) no funcionara; hay que usar una cuenta de dominio.' }
elseif ($cs.PartOfDomain) { Add-Hallazgo ATENCION "Miembro del dominio $($cs.Domain): una GPO podria sobrescribir el derecho 'Iniciar sesion como proceso por lotes' que da Instalar_ETL.ps1." }
else { Add-Hallazgo OK 'Servidor en grupo de trabajo: las cuentas locales (svc_etl) funcionan como en el repositorio.' }

$reinicio = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
            (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
            [bool](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue)
if ($reinicio) { Add-Hallazgo ATENCION 'Hay un reinicio pendiente: el instalador de SQL Server lo marcara como error. Reinicie en horario sin uso de CONTPAQi antes de instalar.' }
else { Add-Hallazgo OK 'Sin reinicio pendiente.' }

# -------------------------------------------------------------------------------------
Write-Seccion '2. Recursos'
$ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
$libreGB = [math]::Round($os.FreePhysicalMemory * 1KB / 1GB, 1)
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
Write-Host "CPU: $($cpu.Name)  Nucleos: $($cpu.NumberOfCores)  Hilos: $($cpu.NumberOfLogicalProcessors)"
Write-Host "RAM: $ramGB GB total, $libreGB GB libres ahora"
Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' |
    Select-Object DeviceID, VolumeName,
        @{ n = 'TotalGB'; e = { [math]::Round($_.Size / 1GB, 1) } },
        @{ n = 'LibreGB'; e = { [math]::Round($_.FreeSpace / 1GB, 1) } } | Format-Table -AutoSize | Out-Host
$c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
if ($c.FreeSpace / 1GB -lt 20) { Add-Hallazgo ATENCION ("C: tiene {0:N1} GB libres; SQL Server + respaldos piden al menos 20 GB." -f ($c.FreeSpace / 1GB)) }
else { Add-Hallazgo OK ("C: tiene {0:N1} GB libres." -f ($c.FreeSpace / 1GB)) }

# -------------------------------------------------------------------------------------
Write-Seccion '3. Instancias de SQL Server instaladas'
$rutaNombres = 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL'
$instancias = @()
if (Test-Path $rutaNombres) {
    $props = Get-ItemProperty $rutaNombres
    foreach ($nombre in ($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' }).Name) {
        $id = $props.$nombre
        $base = "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$id"
        $setup = Get-ItemProperty "$base\Setup" -ErrorAction SilentlyContinue
        $mss = Get-ItemProperty "$base\MSSQLServer" -ErrorAction SilentlyContinue
        $tcp = Get-ItemProperty "$base\MSSQLServer\SuperSocketNetLib\Tcp" -ErrorAction SilentlyContinue
        $ipall = Get-ItemProperty "$base\MSSQLServer\SuperSocketNetLib\Tcp\IPAll" -ErrorAction SilentlyContinue
        $svcNombre = if ($nombre -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { "MSSQL`$$nombre" }
        $agNombre = if ($nombre -eq 'MSSQLSERVER') { 'SQLSERVERAGENT' } else { "SQLAgent`$$nombre" }
        $svc = Get-CimInstance Win32_Service -Filter "Name='$svcNombre'" -ErrorAction SilentlyContinue
        $ag = Get-CimInstance Win32_Service -Filter "Name='$agNombre'" -ErrorAction SilentlyContinue
        $instancias += [pscustomobject]@{
            Instancia       = $nombre
            IdRegistro      = $id
            Edicion         = $setup.Edition
            Version         = $setup.PatchLevel
            Autenticacion   = if ($mss.LoginMode -eq 2) { 'Mixta' } else { 'Solo Windows' }
            TcpHabilitado   = [bool]$tcp.Enabled
            PuertoFijo      = $ipall.TcpPort
            PuertoDinamico  = $ipall.TcpDynamicPorts
            Servicio        = "$($svc.State) / $($svc.StartMode) / $($svc.StartName)"
            Agente          = if ($ag) { "$($ag.State) / $($ag.StartMode)" } else { 'NO EXISTE (Express?)' }
            CarpetaDatos    = $setup.SQLDataRoot
        }
    }
}
$instancias | Format-List | Out-Host

$contpaqi = $instancias | Where-Object Instancia -eq $InstanciaContpaqi
if (-not $contpaqi) { Add-Hallazgo ATENCION "No se encontro la instancia $InstanciaContpaqi en el registro; revise el nombre." }
else {
    Add-Hallazgo OK "Instancia de CONTPAQi: $InstanciaContpaqi, $($contpaqi.Edicion), version $($contpaqi.Version). NO se tocara."
    if ($contpaqi.PuertoFijo -eq '1433') { Add-Hallazgo ALTO "$InstanciaContpaqi usa el puerto fijo 1433: la instancia nueva NO puede usar 1433 (hay que elegir otro puerto y ajustar clientes)." }
}
if ($instancias.Instancia -contains 'MSSQLSERVER') {
    Add-Hallazgo ALTO 'Ya existe una instancia predeterminada MSSQLSERVER: averigue quien la usa antes de seguir; la nueva tendria que ser una instancia con nombre.'
} else {
    Add-Hallazgo OK 'El nombre de instancia predeterminada (MSSQLSERVER) esta libre: el repositorio funciona sin cambios con esa instancia.'
}

# -------------------------------------------------------------------------------------
Write-Seccion '4. Servicios compartidos de SQL Server'
Get-CimInstance Win32_Service | Where-Object { $_.Name -match '^(SQLBrowser|SQLWriter|MsDtsServer\d*|SSISTELEMETRY\d*|SQLTELEMETRY.*|MSSQLFDLauncher.*)$' } |
    Select-Object Name, State, StartMode, StartName | Format-Table -AutoSize | Out-Host
$browser = Get-Service SQLBrowser -ErrorAction SilentlyContinue
if ($browser -and $browser.Status -eq 'Running') {
    Add-Hallazgo ATENCION 'SQL Browser esta en uso (lo necesita la instancia con nombre de CONTPAQi). El instalador de SQL 2025 lo actualiza y puede reiniciarlo: hagalo fuera de horario.'
}

# -------------------------------------------------------------------------------------
Write-Seccion '5. Puertos en escucha de SQL Server'
$pidServicio = @{}
Get-CimInstance Win32_Service | Where-Object { $_.ProcessId -gt 0 } | ForEach-Object { $pidServicio[[int]$_.ProcessId] = $_.Name }
$sqlPids = @(Get-Process sqlservr, sqlbrowser -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalPort -eq 1433 -or $sqlPids -contains $_.OwningProcess } |
    Select-Object LocalAddress, LocalPort, OwningProcess, @{ n = 'Servicio'; e = { $pidServicio[[int]$_.OwningProcess] } } |
    Sort-Object LocalPort -Unique | Format-Table -AutoSize | Out-Host
Get-NetUDPEndpoint -LocalPort 1434 -ErrorAction SilentlyContinue |
    Select-Object LocalAddress, LocalPort, @{ n = 'Servicio'; e = { $pidServicio[[int]$_.OwningProcess] } } | Format-Table -AutoSize | Out-Host
$en1433 = Get-NetTCPConnection -State Listen -LocalPort 1433 -ErrorAction SilentlyContinue | Select-Object -First 1
if ($en1433) { Add-Hallazgo ALTO "El puerto TCP 1433 ya esta ocupado por '$($pidServicio[[int]$en1433.OwningProcess])' (PID $($en1433.OwningProcess)). La instancia nueva debe usar otro puerto." }
else { Add-Hallazgo OK 'El puerto TCP 1433 esta libre.' }

# -------------------------------------------------------------------------------------
Write-Seccion '6. Firewall y perfil de red'
Get-NetConnectionProfile | Select-Object InterfaceAlias, Name, NetworkCategory | Format-Table -AutoSize | Out-Host
$reglas = Get-NetFirewallRule -Direction Inbound -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match 'SQL|COMPAC|CONTPAQ|1433|1434|Inventario' }
$filasFirewall = foreach ($r in $reglas) {
    $p = $r | Get-NetFirewallPortFilter
    $a = $r | Get-NetFirewallApplicationFilter
    [pscustomobject]@{ Regla = $r.DisplayName; Activa = $r.Enabled; Accion = $r.Action; Perfil = $r.Profile
                       Protocolo = $p.Protocol; Puerto = ($p.LocalPort -join ','); Programa = $a.Program }
}
$filasFirewall | Format-Table -AutoSize -Wrap | Out-Host
if (@(Get-NetConnectionProfile | Where-Object NetworkCategory -eq 'Public').Count -gt 0) {
    Add-Hallazgo ATENCION 'Hay una red marcada como Publica: la regla del repositorio (Dominio/Privado) no deja pasar conexiones ahi. NO la cambie sin revisar como entran hoy las PCs de CONTPAQi.'
}

# -------------------------------------------------------------------------------------
Write-Seccion "7. Consultas de solo lectura en .\$InstanciaContpaqi"
$cadena = "Server=.\$InstanciaContpaqi;Database=master;Encrypt=True;TrustServerCertificate=True;Connect Timeout=8;Application Name=Prechequeo_InventarioDB;"
$credSql = $null
if ($UsuarioSql) {
    $clave = Read-Host -AsSecureString "Contrasena de $UsuarioSql (no se guarda)"
    $clave.MakeReadOnly()
    $credSql = New-Object System.Data.SqlClient.SqlCredential($UsuarioSql, $clave)
} else { $cadena += 'Integrated Security=True;' }

$consultas = [ordered]@{
    'Servidor' = @"
SELECT @@SERVERNAME AS Servidor, SERVERPROPERTY('Edition') AS Edicion, SERVERPROPERTY('ProductVersion') AS Version,
       SERVERPROPERTY('ProductLevel') AS Nivel, SERVERPROPERTY('Collation') AS Intercalacion,
       SERVERPROPERTY('IsIntegratedSecurityOnly') AS SoloWindows, IS_SRVROLEMEMBER('sysadmin') AS SoySysadmin;
"@
    'Memoria' = @"
SELECT name AS Opcion, CAST(value_in_use AS BIGINT) AS ValorEnUso FROM sys.configurations
WHERE name IN (N'max server memory (MB)', N'min server memory (MB)', N'max degree of parallelism');
"@
    'Bases de datos' = @"
SELECT d.name AS Base, d.state_desc AS Estado, d.recovery_model_desc AS Recuperacion,
       CAST(SUM(mf.size) * 8 / 1024.0 AS DECIMAL(12,1)) AS TamanoMB,
       (SELECT MAX(b.backup_finish_date) FROM msdb.dbo.backupset b WHERE b.database_name = d.name AND b.type = 'D') AS UltimoRespaldoCompleto
FROM sys.databases d JOIN sys.master_files mf ON mf.database_id = d.database_id
GROUP BY d.name, d.state_desc, d.recovery_model_desc ORDER BY d.name;
"@
    'InventarioDB ya existe aqui?' = "SELECT DB_ID(N'InventarioDB') AS IdInventarioDB, SUSER_ID(N'login_InventarioAccesos') AS LoginCertificado;"
}
try {
    $cn = New-Object System.Data.SqlClient.SqlConnection $cadena
    if ($credSql) { $cn.Credential = $credSql }
    $cn.Open()
    foreach ($titulo in $consultas.Keys) {
        Write-Host "-- $titulo"
        $cmd = $cn.CreateCommand(); $cmd.CommandText = $consultas[$titulo]; $cmd.CommandTimeout = 30
        $t = New-Object System.Data.DataTable
        $t.Load($cmd.ExecuteReader())
        $t | Format-Table -AutoSize | Out-Host
        if ($titulo -eq 'InventarioDB ya existe aqui?' -and -not [Convert]::IsDBNull($t.Rows[0].IdInventarioDB)) {
            Add-Hallazgo ALTO "Ya hay una InventarioDB dentro de ${InstanciaContpaqi}: NO ejecute 99/20a ni reconstruya ahi."
        }
        if ($titulo -eq 'Servidor') {
            $ed = [string]$t.Rows[0].Edicion
            if ($ed -match 'Express') { Add-Hallazgo ATENCION "$InstanciaContpaqi es $ed (sin Agente SQL): otra razon para no alojar InventarioDB ahi." }
        }
    }
    $cn.Close()
    Add-Hallazgo OK "Se leyo $InstanciaContpaqi sin cambios."
} catch {
    Add-Hallazgo ATENCION "No se pudo consultar $InstanciaContpaqi ($($_.Exception.Message.Split([Environment]::NewLine)[0])). Repita con -UsuarioSql sa o ejecute en SSMS las consultas de esta seccion."
    $consultas.Values | ForEach-Object { Write-Host $_ }
}

# -------------------------------------------------------------------------------------
Write-Seccion '8. Restos de una instalacion anterior de InventarioDB'
$restos = [ordered]@{
    'Cuenta local svc_etl'           = [bool](Get-LocalUser -Name svc_etl -ErrorAction SilentlyContinue)
    'Carpeta C:\InventarioETL'       = Test-Path 'C:\InventarioETL'
    'Carpeta C:\InventarioDB_scripts' = Test-Path 'C:\InventarioDB_scripts'
    'Tareas \InventarioETL\'         = [bool](Get-ScheduledTask -TaskPath '\InventarioETL\' -ErrorAction SilentlyContinue)
    'Fuente de eventos InventarioETL' = [System.Diagnostics.EventLog]::SourceExists('InventarioETL')
    'Variable INVENTARIOETL_RAIZ'    = [bool][Environment]::GetEnvironmentVariable('INVENTARIOETL_RAIZ', 'Machine')
    'Regla de firewall InventarioDB' = [bool](Get-NetFirewallRule -DisplayName 'SQL Server InventarioDB*' -ErrorAction SilentlyContinue)
}
$restos.GetEnumerator() | Select-Object @{ n = 'Elemento'; e = { $_.Key } }, @{ n = 'Existe'; e = { $_.Value } } | Format-Table -AutoSize | Out-Host
if (@($restos.Values | Where-Object { $_ }).Count -gt 0) { Add-Hallazgo ATENCION 'Hay restos de una instalacion previa: revise antes de reinstalar.' }
else { Add-Hallazgo OK 'Servidor limpio: no hay restos de InventarioDB.' }

# -------------------------------------------------------------------------------------
Write-Seccion '9. DSC, PowerShell y .NET'
try {
    $lcm = Get-DscLocalConfigurationManager -ErrorAction Stop
    Write-Host "LCM: RefreshMode=$($lcm.RefreshMode) ConfigurationMode=$($lcm.ConfigurationMode) Estado=$($lcm.LCMState)"
    $actual = Test-Path "$env:SystemRoot\System32\Configuration\Current.mof"
    if ($actual) { Add-Hallazgo ALTO 'Ya existe una configuracion DSC aplicada (Current.mof). InventarioServidor_DSC.ps1 -Accion Aplicar la REEMPLAZARIA: consulte antes a quien la puso.' }
    else { Add-Hallazgo OK 'No hay configuracion DSC previa; aplicar la de InventarioDB no pisa nada.' }
} catch { Add-Hallazgo ATENCION "No se pudo leer DSC: $($_.Exception.Message)" }
Write-Host "PowerShell: $($PSVersionTable.PSVersion)   Directiva de ejecucion: $(Get-ExecutionPolicy)"
$net = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
if ($net -ge 461808) { Add-Hallazgo OK ".NET Framework 4.x release $net (SQL 2025 pide 4.7.2 o superior)." }
else { Add-Hallazgo ALTO ".NET Framework release ${net}: SQL Server 2025 requiere 4.7.2 o superior." }
if (Get-Module -ListAvailable SqlServer) { Write-Host 'Modulo SqlServer: instalado' } else { Write-Host 'Modulo SqlServer: no instalado (las rutinas no lo necesitan; usan System.Data.SqlClient)' }

# -------------------------------------------------------------------------------------
Write-Seccion 'RESUMEN'
$Script:Hallazgos | Sort-Object @{ e = { @{ ALTO = 0; ATENCION = 1; OK = 2 }[$_.Nivel] } } | Format-Table -AutoSize -Wrap | Out-Host
$maxSql = [math]::Max(2048, [math]::Min(8192, [int](($ramGB - 8) * 1024 / 2)))
Write-Host ("Sugerencia de memoria maxima para la instancia NUEVA: {0} MB (deja RAM para Windows, CONTPAQi y sus usuarios)." -f $maxSql)
Write-Host "`nReporte guardado en: $Salida" -ForegroundColor Green
Write-Host 'Envie este archivo para revisar el plan antes de instalar.'
Stop-Transcript | Out-Null
