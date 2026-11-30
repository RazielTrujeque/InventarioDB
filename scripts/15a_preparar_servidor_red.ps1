#Requires -RunAsAdministrator
# Preparar SQL Server para conexiones desde otras PCs de la red
param([string]$Instancia = 'MSSQLSERVER', [int]$Puerto = 1433)
$ErrorActionPreference = 'Stop'

function Write-Paso([string]$Texto) { Write-Host "`n== $Texto" -ForegroundColor Cyan }

# Carpeta de registro de la instancia (ej. MSSQL17.MSSQLSERVER para SQL Server 2025)
$id = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL').$Instancia
if (-not $id) { throw "No se encontró la instancia $Instancia de SQL Server." }
$base = "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$id\MSSQLServer"
Write-Host "Instancia: $Instancia ($id)"

Write-Paso '1. Modo de autenticación mixto'
$modo = (Get-ItemProperty $base).LoginMode
if ($modo -eq 2) { Write-Host 'Ya estaba en modo mixto.' }
else { Set-ItemProperty $base -Name LoginMode -Value 2 -Type DWord; Write-Host 'Modo mixto activado (antes: solo Windows).' }

Write-Paso "2. TCP/IP en el puerto $Puerto"
$tcp = "$base\SuperSocketNetLib\Tcp"
Set-ItemProperty $tcp -Name Enabled -Value 1 -Type DWord
Set-ItemProperty "$tcp\IPAll" -Name TcpPort -Value "$Puerto"
Set-ItemProperty "$tcp\IPAll" -Name TcpDynamicPorts -Value ''
Write-Host "TCP/IP habilitado; puerto fijo $Puerto (sin puertos dinámicos)."

Write-Paso '3. Reinicio de SQL Server'
$servicio = if ($Instancia -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { "MSSQL`$$Instancia" }
$agente   = if ($Instancia -eq 'MSSQLSERVER') { 'SQLSERVERAGENT' } else { "SQLAgent`$$Instancia" }
$agenteActivo = (Get-Service $agente -ErrorAction SilentlyContinue).Status -eq 'Running'
Restart-Service $servicio -Force
if ($agenteActivo) { Start-Service $agente }
Write-Host "Servicio $servicio reiniciado."

Write-Paso '4. Firewall'
$regla = "SQL Server InventarioDB (TCP $Puerto)"
Get-NetFirewallRule -DisplayName $regla -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $regla -Direction Inbound -Protocol TCP -LocalPort $Puerto -Action Allow `
                    -Profile Domain, Private -RemoteAddress LocalSubnet `
                    -Description 'Permite que la aplicación Inventario de otras PCs de la red local se conecte a SQL Server.' | Out-Null
Write-Host "Regla '$regla' creada: solo perfiles Dominio/Privado y la subred local."

Write-Paso '5. Perfil de la red'
$publicas = @(Get-NetConnectionProfile | Where-Object NetworkCategory -eq 'Public')
foreach ($r in Get-NetConnectionProfile) { Write-Host ("{0,-25} {1}" -f $r.InterfaceAlias, $r.NetworkCategory) }
if ($publicas.Count -gt 0) {
    Write-Warning 'Hay redes marcadas como Públicas: ahí el firewall NO deja pasar las conexiones.'
    Write-Host   'Si es la red de confianza del negocio, márquela como Privada con:'
    foreach ($r in $publicas) { Write-Host "  Set-NetConnectionProfile -InterfaceAlias '$($r.InterfaceAlias)' -NetworkCategory Private" -ForegroundColor Yellow }
}

Write-Paso 'Datos para las otras PCs'
$ips = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' }
Write-Host "Nombre del servidor: $env:COMPUTERNAME"
foreach ($ip in $ips) { Write-Host "Dirección IP:        $($ip.IPAddress)  ($($ip.InterfaceAlias))" }
Write-Host "`nListo. Siguiente paso: ejecutar 15_acceso_red.sql en SSMS." -ForegroundColor Green
