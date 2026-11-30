# Paso 5a: Cuenta local de Windows para el ETL

$clave = Read-Host -AsSecureString "Escribe la contraseña para svc_etl"

New-LocalUser -Name "svc_etl" `
              -Password $clave `
              -FullName "Servicio ETL Inventario" `
              -Description "Ejecuta las rutinas ETL de InventarioDB" `
              -PasswordNeverExpires `
              -UserMayNotChangePassword

# Verificación
Get-LocalUser -Name "svc_etl" | Select-Object Name, FullName, Enabled, PasswordExpires
