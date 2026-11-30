#Requires -RunAsAdministrator
# Actividad 8: configuración del servidor con DSC
# Uso: .\InventarioServidor_DSC.ps1
#      .\InventarioServidor_DSC.ps1 -Accion Aplicar
#      .\InventarioServidor_DSC.ps1 -SoloVarianteA [-Accion Aplicar]   (sin Agente ni SSIS; por ejemplo, SQL Server Express)
param(
    [ValidateSet('Probar', 'Aplicar')][string]$Accion = 'Probar',
    [string]$Instancia = 'MSSQLSERVER',
    [int]$Puerto = 1433,
    [string]$RaizETL = 'C:\InventarioETL',
    [switch]$SoloVarianteA    # no exige el Agente, el paquete SSIS ni las carpetas de la variante B
)
$ErrorActionPreference = 'Stop'
$repositorio = Split-Path $PSScriptRoot -Parent

# Datos del servidor que se calculan al compilar
$idInstancia = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL').$Instancia
if (-not $idInstancia) { throw "No se encontró la instancia $Instancia de SQL Server." }
$claveSql = "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Microsoft SQL Server\$idInstancia\MSSQLServer"
$servicioSql = if ($Instancia -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { "MSSQL`$$Instancia" }
$servicioAgente = if ($Instancia -eq 'MSSQLSERVER') { 'SQLSERVERAGENT' } else { "SQLAgent`$$Instancia" }
$paquete = $null
if (-not $SoloVarianteA) {
    $paquete = Get-ChildItem (Join-Path $repositorio 'ssis') -Filter 'R2_Conteos_B.dtsx' -Recurse -ErrorAction SilentlyContinue |
               Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } | Select-Object -First 1
    if (-not $paquete) { throw "No está ssis\...\R2_Conteos_B.dtsx en el repositorio ($repositorio). Use -SoloVarianteA si no instalará la variante B." }
}

[DscLocalConfigurationManager()]
Configuration InventarioLCM {
    Node 'localhost' {
        Settings {
            RefreshMode                    = 'Push'
            ConfigurationMode              = 'ApplyAndMonitor'   # aplica una vez y después solo AVISA si algo cambia
            ConfigurationModeFrequencyMins = 30
            RebootNodeIfNeeded             = $false
        }
    }
}

Configuration InventarioServidor {
    Import-DscResource -ModuleName PSDesiredStateConfiguration

    Node 'localhost' {
        # 1. Servicios
        Service SqlServer {
            Name        = $servicioSql
            StartupType = 'Automatic'
            State       = 'Running'
        }
        if (-not $SoloVarianteA) {
            Service AgenteSql {
                Name        = $servicioAgente
                StartupType = 'Automatic'
                State       = 'Running'
                DependsOn   = '[Service]SqlServer'
            }
        }

        # ---- 2. Configuración de red de SQL Server (requiere reiniciar el servicio si cambia)
        Registry ModoMixto {
            Key       = $claveSql
            ValueName = 'LoginMode'
            ValueType = 'Dword'
            ValueData = '2'
            Ensure    = 'Present'
        }
        Registry TcpHabilitado {
            Key       = "$claveSql\SuperSocketNetLib\Tcp"
            ValueName = 'Enabled'
            ValueType = 'Dword'
            ValueData = '1'
            Ensure    = 'Present'
        }
        Registry TcpPuerto {
            Key       = "$claveSql\SuperSocketNetLib\Tcp\IPAll"
            ValueName = 'TcpPort'
            ValueType = 'String'
            ValueData = "$Puerto"
            Ensure    = 'Present'
        }

        # 3. Firewall: puerto de SQL solo para la red local
        Script FirewallSql {
            GetScript  = {
                $regla = 'SQL Server InventarioDB (TCP ' + $using:Puerto + ')'
                @{ Result = [string](Get-NetFirewallRule -DisplayName $regla -ErrorAction SilentlyContinue).Enabled }
            }
            TestScript = {
                $regla  = 'SQL Server InventarioDB (TCP ' + $using:Puerto + ')'
                $puerto = [string]$using:Puerto
                $r = Get-NetFirewallRule -DisplayName $regla -ErrorAction SilentlyContinue
                if (-not $r -or [string]$r.Enabled -ne 'True' -or [string]$r.Action -ne 'Allow') { return $false }
                $p = $r | Get-NetFirewallPortFilter
                $d = $r | Get-NetFirewallAddressFilter
                return ([string]$p.LocalPort -eq $puerto -and @($d.RemoteAddress) -contains 'LocalSubnet' -and
                        [string]$r.Profile -notmatch 'Public|Any')
            }
            SetScript  = {
                $regla = 'SQL Server InventarioDB (TCP ' + $using:Puerto + ')'
                Get-NetFirewallRule -DisplayName $regla -ErrorAction SilentlyContinue | Remove-NetFirewallRule
                New-NetFirewallRule -DisplayName $regla -Direction Inbound -Protocol TCP `
                    -LocalPort $using:Puerto -Action Allow -Profile Domain, Private -RemoteAddress LocalSubnet `
                    -Description 'Permite que la aplicación Inventario de otras PCs de la red local se conecte a SQL Server.' | Out-Null
            }
        }

        # 4. Carpetas del ETL
        $carpetas = 'Entrada\Catalogo', 'Entrada\Conteos', 'Procesados', 'Errores',
                    'Reportes', 'Respaldos', 'Archivo', 'Logs'
        if (-not $SoloVarianteA) {
            $carpetas += 'Entrada\ConteosB', 'SSIS', 'Comparacion\Archivos', 'Comparacion\Resultados'
        }
        foreach ($c in $carpetas) {
            $nombre = 'Carpeta_' + ($c -replace '\\', '_')
            File $nombre {
                DestinationPath = Join-Path $RaizETL $c
                Type            = 'Directory'
                Ensure          = 'Present'
            }
        }

        Script PermisosSvcEtl {
            GetScript  = { @{ Result = ((Get-Acl $using:RaizETL).Access | Where-Object IdentityReference -like '*\svc_etl' |
                                        ForEach-Object { [string]$_.FileSystemRights }) -join ', ' } }
            TestScript = {
                $ok = (Get-Acl $using:RaizETL).Access | Where-Object {
                    $_.IdentityReference -like '*\svc_etl' -and $_.AccessControlType -eq 'Allow' -and
                    ($_.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Modify) -eq
                     [System.Security.AccessControl.FileSystemRights]::Modify -and
                    $_.InheritanceFlags -match 'ContainerInherit' -and $_.InheritanceFlags -match 'ObjectInherit' }
                return [bool]$ok
            }
            SetScript  = {
                $cuenta = $env:COMPUTERNAME + '\svc_etl:(OI)(CI)M'
                & icacls $using:RaizETL /grant $cuenta /T /Q | Out-Null
            }
            DependsOn  = '[Script]CuentaSvcEtl', '[File]ScriptsETL'
        }

        # 5. Scripts y paquete: iguales a los del repositorio
        File ScriptsETL {
            SourcePath      = Join-Path $repositorio 'etl'
            DestinationPath = Join-Path $RaizETL 'Scripts'
            Type            = 'Directory'
            Recurse         = $true
            Checksum        = 'SHA-256'
            MatchSource     = $true
            Ensure          = 'Present'
        }
        if (-not $SoloVarianteA) {
            File PaqueteSSIS {
                SourcePath      = $paquete.FullName
                DestinationPath = Join-Path $RaizETL 'SSIS\R2_Conteos_B.dtsx'
                Type            = 'File'
                Checksum        = 'SHA-256'
                MatchSource     = $true
                Ensure          = 'Present'
                DependsOn       = '[File]Carpeta_SSIS'
            }
        }

        # 6. Visor de eventos
        Script FuenteEventos {
            GetScript  = { @{ Result = [string][System.Diagnostics.EventLog]::SourceExists('InventarioETL') } }
            TestScript = { [System.Diagnostics.EventLog]::SourceExists('InventarioETL') }
            SetScript  = { New-EventLog -LogName Application -Source 'InventarioETL' }
        }

        # 7. Solo verificación (necesitan la contraseña de svc_etl)
        Script CuentaSvcEtl {
            GetScript  = { @{ Result = [string](Get-LocalUser -Name 'svc_etl' -ErrorAction SilentlyContinue).Enabled } }
            TestScript = { [bool](Get-LocalUser -Name 'svc_etl' -ErrorAction SilentlyContinue | Where-Object Enabled) }
            SetScript  = { Write-Warning 'Falta la cuenta svc_etl: ejecute scripts\05a_crear_cuenta_windows.ps1.' }
        }
        Script TareasProgramadas {
            GetScript  = { @{ Result = (Get-ScheduledTask -TaskPath '\InventarioETL\' -ErrorAction SilentlyContinue).TaskName -join ', ' } }
            TestScript = {
                $esperadas = 'R1 - Carga del catalogo', 'R2 - Ingesta de conteos', 'R3 - Reportes', 'R4 - Respaldo y mantenimiento'
                $t = @(Get-ScheduledTask -TaskPath '\InventarioETL\' -ErrorAction SilentlyContinue |
                       Where-Object { $_.State -ne 'Disabled' -and $_.Principal.UserId -like '*svc_etl' })
                return (@($esperadas | Where-Object { $t.TaskName -notcontains $_ }).Count -eq 0)
            }
            SetScript  = { Write-Warning 'Faltan tareas programadas: ejecute etl\Instalar_ETL.ps1 (pide la contraseña de svc_etl).' }
            DependsOn  = '[Script]CuentaSvcEtl'
        }
    }
}

# Compilar a MOF
$salida = Join-Path $env:TEMP 'InventarioDSC'
Remove-Item $salida -Recurse -Force -ErrorAction SilentlyContinue
InventarioLCM -OutputPath $salida | Out-Null
InventarioServidor -OutputPath $salida | Out-Null
$mof = Join-Path $salida 'localhost.mof'
Write-Host "Configuración compilada: $mof" -ForegroundColor Cyan

function Show-Resultado($r) {
    # Se filtran los nulos: si todo cumple, ResourcesNotInDesiredState viene vacío y no debe contar como un recurso
    $si = @($r.ResourcesInDesiredState    | Where-Object { $_ })
    $no = @($r.ResourcesNotInDesiredState | Where-Object { $_ })
    $filas = @()
    $filas += $si | ForEach-Object { [pscustomobject]@{ Recurso = $_.ResourceId; Cumple = 'SÍ' } }
    $filas += $no | ForEach-Object { [pscustomobject]@{ Recurso = $_.ResourceId; Cumple = 'NO' } }
    $filas | Sort-Object Cumple, Recurso | Format-Table -AutoSize | Out-Host
    if ($no.Count -eq 0) { Write-Host "El servidor CUMPLE la configuración ($($si.Count) recursos)." -ForegroundColor Green }
    else                 { Write-Host "$($no.Count) recurso(s) NO cumplen la configuración." -ForegroundColor Yellow }
    $no = $no.Count
    return $no
}

if ($Accion -eq 'Probar') {
    # Compara contra el MOF sin aplicarlo: no cambia nada del servidor
    $r = Test-DscConfiguration -ReferenceConfiguration $mof -ComputerName localhost
    [void](Show-Resultado $r)
    Write-Host 'Para corregir lo que no cumple: .\InventarioServidor_DSC.ps1 -Accion Aplicar'
    return
}

# Aplicar
$antes = Test-DscConfiguration -ReferenceConfiguration $mof -ComputerName localhost
$redCambia = @($antes.ResourcesNotInDesiredState | Where-Object { $_.ResourceId -like '[[]Registry]*' }).Count -gt 0

Set-DscLocalConfigurationManager -Path $salida -ComputerName localhost -Force
Start-DscConfiguration -Path $salida -ComputerName localhost -Wait -Force -Verbose

if ($redCambia) {
    # El modo de autenticación y TCP solo se leen al iniciar SQL Server
    Write-Host "Cambió la configuración de red de SQL Server: reiniciando $servicioSql..." -ForegroundColor Cyan
    Restart-Service $servicioSql -Force
    if (-not $SoloVarianteA) { Start-Service $servicioAgente }
}

Write-Host "`nResultado después de aplicar:" -ForegroundColor Cyan
[void](Show-Resultado (Test-DscConfiguration -Detailed))
