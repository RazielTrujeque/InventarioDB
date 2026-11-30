#Requires -RunAsAdministrator
# Instalación de las rutinas ETL (ejecutar UNA vez, como Administrador)

$Raiz   = 'C:\InventarioETL'
$Cuenta = "$env:COMPUTERNAME\svc_etl"

# 1) Carpetas
$carpetas = @('Entrada\Catalogo', 'Entrada\Conteos', 'Procesados', 'Errores',
              'Reportes', 'Respaldos', 'Archivo', 'Logs', 'Scripts')
foreach ($c in $carpetas) {
    New-Item -ItemType Directory -Path (Join-Path $Raiz $c) -Force | Out-Null
}
Write-Host "Carpetas creadas en $Raiz"

# 2) Scripts
Get-ChildItem -Path $PSScriptRoot -File |
    Where-Object { $_.Extension -in '.ps1', '.ico' -and $_.Name -ne 'Instalar_ETL.ps1' } |
    Copy-Item -Destination (Join-Path $Raiz 'Scripts') -Force
Write-Host 'Scripts copiados a' (Join-Path $Raiz 'Scripts')

# 3) Permisos de carpeta para svc_etl (modificar, heredado a subcarpetas y archivos)
icacls $Raiz /grant "${Cuenta}:(OI)(CI)M" /T /Q | Out-Null
Write-Host "Permiso de modificación otorgado a $Cuenta"

# El servicio de SQL Server escribe los respaldos: necesita permiso en la carpeta Respaldos
icacls (Join-Path $Raiz 'Respaldos') /grant "NT SERVICE\MSSQLSERVER:(OI)(CI)M" /Q | Out-Null
Write-Host 'Permiso de escritura en Respaldos otorgado al servicio de SQL Server'

# 3b) Derecho "Iniciar sesión como proceso por lotes" para svc_etl (lo necesitan las tareas programadas)
$sid = (New-Object System.Security.Principal.NTAccount($Cuenta)).Translate([System.Security.Principal.SecurityIdentifier]).Value
$exp = Join-Path $env:TEMP 'derechos_exp.inf'
$imp = Join-Path $env:TEMP 'derechos_imp.inf'
$bd  = Join-Path $env:TEMP 'derechos.sdb'
secedit /export /cfg $exp /areas USER_RIGHTS | Out-Null
$linea = Get-Content $exp | Where-Object { $_ -like 'SeBatchLogonRight*' }
if (-not $linea) { $linea = "SeBatchLogonRight = *$sid" }
elseif ($linea -notlike "*$sid*") { $linea = "$linea,*$sid" }
@('[Unicode]', 'Unicode=yes', '[Version]', 'signature="$CHICAGO$"', 'Revision=1', '[Privilege Rights]', $linea) |
    Set-Content -Path $imp -Encoding Unicode
secedit /configure /db $bd /cfg $imp /areas USER_RIGHTS | Out-Null
Remove-Item $exp, $imp, $bd -ErrorAction SilentlyContinue
Write-Host "Derecho 'Iniciar sesión como proceso por lotes' otorgado a $Cuenta"

# 4) Fuente del Visor de eventos
if (-not [System.Diagnostics.EventLog]::SourceExists('InventarioETL')) {
    New-EventLog -LogName Application -Source 'InventarioETL'
}
Write-Host 'Fuente InventarioETL registrada en el Visor de eventos (Aplicación)'

# 5) Tareas programadas (solo las rutinas cuyo script ya existe)
$tareas = @(
    @{ Nombre = 'R1 - Carga del catalogo';    Script = 'R1_CargarCatalogo.ps1';
       Disparador = { New-ScheduledTaskTrigger -Daily -At '22:00' };
       Descripcion = 'Rutina 1: carga y sincroniza el catálogo de productos desde Entrada\Catalogo' },
    @{ Nombre = 'R2 - Ingesta de conteos';    Script = 'R2_CargarConteos.ps1';
       Disparador = { New-ScheduledTaskTrigger -Daily -At '22:30' };
       Descripcion = 'Rutina 2: carga los conteos y ajustes desde Entrada\Conteos' },
    @{ Nombre = 'R3 - Reportes';              Script = 'R3_Reportes.ps1';
       Disparador = { New-ScheduledTaskTrigger -Daily -At '23:00' };
       Descripcion = 'Rutina 3: exporta a CSV movimientos del día, existencias y productos sin conteo' },
    @{ Nombre = 'R4 - Respaldo y mantenimiento'; Script = 'R4_RespaldoMantenimiento.ps1';
       Disparador = { New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '23:30' };
       Descripcion = 'Rutina 4: respaldo de InventarioDB, limpieza de preparación, archivo de CSV y revisión de la bitácora' }
)

$pendientes = @($tareas | Where-Object { Test-Path (Join-Path $Raiz "Scripts\$($_.Script)") })
if ($pendientes.Count -gt 0) {
    $credencial = Get-Credential -UserName $Cuenta -Message 'Contraseña de svc_etl (para que las tareas se ejecuten con esa cuenta)'
    $clave = $credencial.GetNetworkCredential().Password
    # Se permite ejecutar con batería (equipos portátiles) y no se detiene si se desconecta la corriente
    $config = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew `
                                           -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                                           -ExecutionTimeLimit (New-TimeSpan -Hours 2)
    foreach ($t in $pendientes) {
        $rutaScript = Join-Path $Raiz "Scripts\$($t.Script)"
        $accion = New-ScheduledTaskAction -Execute 'powershell.exe' `
                     -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$rutaScript`"" `
                     -WorkingDirectory (Join-Path $Raiz 'Scripts')
        Register-ScheduledTask -TaskName $t.Nombre -TaskPath '\InventarioETL\' `
            -Action $accion -Trigger (& $t.Disparador) -Settings $config `
            -User $Cuenta -Password $clave -RunLevel Limited `
            -Description $t.Descripcion -Force | Out-Null
        Write-Host "Tarea programada: \InventarioETL\$($t.Nombre)"
    }
}

# 5b) Permiso para INICIAR las tareas a quien instala (el administrador que usa la aplicación en el
$sidInstalador = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$programador = New-Object -ComObject Schedule.Service
$programador.Connect()
foreach ($tarea in $programador.GetFolder('\InventarioETL').GetTasks(0)) {
    $dacl = $tarea.GetSecurityDescriptor(4)                       # 4 = solo la lista de permisos (DACL)
    if ($dacl -notmatch [regex]::Escape($sidInstalador)) {
        $tarea.SetSecurityDescriptor($dacl + "(A;;GRGX;;;$sidInstalador)", 0)   # leer y ejecutar
    }
}
Write-Host "Permiso para iniciar las tareas otorgado a $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"

# 6) Acceso directo a la interfaz en el escritorio de todos los usuarios
$app = Join-Path $Raiz 'Scripts\InventarioApp.ps1'
if (Test-Path $app) {
    # Lanzador Inventario.exe: abre la aplicación sin la ventana negra de PowerShell
    $lanzador = & (Join-Path $PSScriptRoot 'Crear_Lanzador.ps1') -Carpeta (Join-Path $Raiz 'Scripts')
    $icono = Join-Path $Raiz 'Scripts\Inventario.ico'
    $wsh = New-Object -ComObject WScript.Shell
    $acceso = $wsh.CreateShortcut((Join-Path $env:PUBLIC 'Desktop\Inventario.lnk'))
    if ($lanzador) {
        $acceso.TargetPath = $lanzador
        $acceso.Arguments = ''
    } else {
        $acceso.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $acceso.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$app`""
    }
    $acceso.WorkingDirectory = Join-Path $Raiz 'Scripts'
    $acceso.IconLocation = if (Test-Path $icono) { "$icono,0" } else { "$env:SystemRoot\System32\imageres.dll,165" }
    $acceso.Description = 'Control de Inventario: catálogo, captura de conteos y consulta'
    $acceso.Save()
    Write-Host 'Acceso directo "Inventario" creado en el escritorio'
}

Write-Host "`nInstalación terminada."
Get-ScheduledTask -TaskPath '\InventarioETL\' -ErrorAction SilentlyContinue |
    Select-Object TaskPath, TaskName, State | Format-Table -AutoSize
