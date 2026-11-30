# Crea Inventario.exe: un lanzador pequeño que abre InventarioApp.ps1 SIN la ventana negra de PowerShell
# y con el icono de la aplicación. Se compila en esta misma PC con el compilador que trae Windows
# (.NET Framework 4), así que no se descarga nada.
#
# Uso: .\Crear_Lanzador.ps1 [-Carpeta <carpeta donde está InventarioApp.ps1>]
# Devuelve la ruta del .exe, o $null si no se pudo crear (en ese caso se sigue usando powershell.exe).
param([string]$Carpeta = $PSScriptRoot)
$ErrorActionPreference = 'Continue'     # un fallo aquí no debe detener la instalación

$exe = Join-Path $Carpeta 'Inventario.exe'
$ico = Join-Path $Carpeta 'Inventario.ico'
$csc = @("$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
         "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) { Write-Warning 'No se encontró el compilador de .NET Framework 4; se usará powershell.exe.'; return $null }

$codigo = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

public static class LanzadorInventario
{
    [STAThread]
    public static void Main()
    {
        string carpeta = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(carpeta, "InventarioApp.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("No se encontró InventarioApp.ps1 en " + carpeta, "Control de Inventario",
                            MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }
        string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                                         @"WindowsPowerShell\v1.0\powershell.exe");
        ProcessStartInfo inicio = new ProcessStartInfo(powershell,
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"");
        inicio.UseShellExecute = false;
        inicio.CreateNoWindow = true;          // sin ventana de consola
        inicio.WorkingDirectory = carpeta;
        Process.Start(inicio);
    }
}
'@

$fuente = Join-Path $env:TEMP 'LanzadorInventario.cs'
[System.IO.File]::WriteAllText($fuente, $codigo, (New-Object System.Text.UTF8Encoding($true)))
$argumentos = @('/nologo', '/target:winexe', '/optimize+', "/out:$exe", '/reference:System.Windows.Forms.dll')
if (Test-Path $ico) { $argumentos += "/win32icon:$ico" }
$argumentos += $fuente

if (Test-Path $exe) { Remove-Item $exe -Force -ErrorAction SilentlyContinue }
$salida = & $csc @argumentos 2>&1
Remove-Item $fuente -ErrorAction SilentlyContinue
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exe)) {
    Write-Warning "No se pudo crear Inventario.exe; se usará powershell.exe. $($salida -join ' ')"
    return $null
}
Write-Host "Lanzador creado: $exe"
return $exe
