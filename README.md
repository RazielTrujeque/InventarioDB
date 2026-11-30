# InventarioDB: inventario físico con ETL automatizado

Proyecto **Interoperabilidad y automatización en BD** (UABC FCQI, 2026-2).
Autor: José Raziel Trujeque Castor.

Este repositorio tiene **todo lo necesario para reconstruir el sistema en otro servidor** y obtener el mismo
resultado:
- la base de datos;
- las cuatro rutinas ETL (variante A: PowerShell y T-SQL);
- el paquete SSIS (variante B);
- la aplicación de escritorio;
- la configuración del servidor, descrita con DSC.

Ningún archivo guarda contraseñas.

---

## 1. Contenido

| Carpeta | Contenido |
|---|---|
| `scripts\` | Scripts T-SQL numerados en orden de ejecución (01 a 20, 98 y 99) y los dos de PowerShell que preparan el servidor (05a y 15a) |
| `etl\` | Rutinas R1 a R4, funciones comunes, instalador del ETL, aplicación `InventarioApp.ps1` y scripts de la comparación de variantes |
| `ssis\` | Proyecto de Visual Studio `InventarioSSIS` con el paquete `R2_Conteos_B.dtsx`, y el código C# y las expresiones del paquete |
| `dsc\` | `InventarioServidor_DSC.ps1`: configuración de estado deseado del servidor |
| `pruebas\` | Archivos pequeños de catálogo y conteos para probar las rutinas |
| `cliente\` | Instalador de la aplicación para las PCs de la red |
| `demo\` | Demostración del coloquio: archivo de conteos con errores y consultas |

## 2. Requisitos

Estas son las versiones con las que se construyó y probó el sistema:

| Componente | Versión usada | Para qué |
|---|---|---|
| Windows Server | 2025 Standard (Experiencia de escritorio) | Sistema operativo del servidor |
| SQL Server | 2025 Developer, instancia predeterminada `MSSQLSERVER` (MSSQL17) | Motor, **Agente** e **Integration Services**. La edición Express no sirve, porque no tiene Agente |
| SQL Server Management Studio | 22 | Ejecutar los scripts T-SQL |
| Windows PowerShell | 5.1 (incluido en Windows Server) | Rutinas, instaladores y DSC |
| Visual Studio | 2022 con la extensión *SQL Server Integration Services Projects 2022+* | Solo para **editar** el paquete SSIS; para ejecutarlo no hace falta |
| Proveedor OLE DB | Microsoft OLE DB Driver 19 (MSOLEDBSQL19) | Conexión del paquete SSIS |
| Git for Windows | 2.x | Versionado de este repositorio |

## 3. Instalación en un servidor nuevo

Ejecute los pasos en este orden. Todos los de PowerShell se corren **como administrador**.

**Paso 0. Copiar el repositorio**
1. Copie el repositorio a `C:\InventarioDB_scripts`.
2. Desbloquee los archivos descargados:
   ```powershell
   Get-ChildItem C:\InventarioDB_scripts -Recurse -File | Unblock-File
   ```

**Paso 0b. Verificar la copia.** Antes de instalar, compruebe que la copia está completa y sin cambios:
```powershell
cd C:\InventarioDB_scripts
.\Verificar_Repositorio.ps1 -Comparar
```
Revisa la sintaxis de todos los scripts de PowerShell, que existan los archivos que usa la instalación y que
la huella SHA-256 de cada archivo coincida con `MANIFIESTO_SHA256.txt`.

**Paso 1. Instalar Windows Server y SQL Server.** Instale el motor, el Agente SQL Server e Integration
Services, con autenticación de Windows y su usuario como administrador (sección 4 del reporte).

**Paso 2. Crear la cuenta de servicio del ETL.** Pide la contraseña de `svc_etl`:
```powershell
cd C:\InventarioDB_scripts\scripts
.\05a_crear_cuenta_windows.ps1
```

**Paso 3. Configurar SQL Server para la red local.** El script deja el modo mixto, TCP en el puerto 1433 y
la regla de firewall solo para la subred local:
```powershell
.\15a_preparar_servidor_red.ps1
```

**Paso 4. Crear la base de datos completa.**
1. En SSMS abra `scripts\00_reconstruir_base.sql`.
2. Active **Consulta > Modo SQLCMD**.
3. Revise que la variable `Carpeta` apunte a la carpeta `scripts`.
4. Ejecute con F5.

El script ejecuta del 01 al 17 en orden y se detiene en el primero que falle.

**Paso 5. Instalar las rutinas ETL (variante A).** El instalador crea las carpetas de `C:\InventarioETL`,
da los permisos, registra la fuente del Visor de eventos, crea las 4 tareas programadas, le da permiso a
quien instala para iniciarlas desde la aplicación y pone el acceso directo. Pide la contraseña de `svc_etl`:
```powershell
cd C:\InventarioDB_scripts\etl
.\Instalar_ETL.ps1
```

**Paso 6. Instalar la variante B (SSIS).**
1. Publique el paquete:
   ```powershell
   .\Preparar_VarianteB.ps1 -Paquete "C:\InventarioDB_scripts\ssis\R2_Conteos_B.dtsx"
   ```
2. En SSMS abra `scripts\17b_trabajo_agente_ssis.sql` y escriba la contraseña de `svc_etl` en `@Clave`.
3. Ejecute con F5.
4. Cierre el script **sin guardar**, para que la contraseña no quede en el archivo.

**Paso 7. Aplicar y comprobar la configuración del servidor (DSC):**
```powershell
cd C:\InventarioDB_scripts\dsc
.\InventarioServidor_DSC.ps1 -Accion Aplicar
.\InventarioServidor_DSC.ps1          # Probar: todo debe decir Cumple = SÍ
```

**Paso 8. Verificar la instalación.**
1. En SSMS, sin modo SQLCMD, ejecute `scripts\19_verificar_instalacion.sql`. Debe resultar:
   - todos los objetos **OK**;
   - ningún objeto sin documentar;
   - la seguridad y el Agente en **OK**.
2. Ejecute `scripts\06_pruebas.sql`. Todas las pruebas se revierten al final.
3. Pruebe las dos rutinas de carga con los archivos de `pruebas\`:
   ```powershell
   Copy-Item C:\InventarioDB_scripts\pruebas\catalogo_prueba_1.txt C:\InventarioETL\Entrada\Catalogo\
   Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName 'R1 - Carga del catalogo'
   Copy-Item C:\InventarioDB_scripts\pruebas\conteos_prueba.txt C:\InventarioETL\Entrada\Conteos\
   Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName 'R2 - Ingesta de conteos'
   ```
4. Revise el resultado con `scripts\09_verificar_rutinas.sql`.
5. Antes de cargar datos reales, borre los datos de prueba con `scripts\21_reiniciar_catalogo.sql`
   (primero en vista previa).

**Paso 9. Cargar los datos reales.**
1. Copie el catálogo exportado de CONTPAQi a `C:\InventarioETL\Entrada\Catalogo`, o cárguelo desde
   la aplicación.
2. Dé de alta los capturistas y sus accesos de red en la pestaña **Administración** de la aplicación.

**Paso 10. Instalar las PCs cliente.**
1. Arme el instalador:
   ```powershell
   cd C:\InventarioDB_scripts\cliente
   .\Empaquetar_Cliente.ps1
   ```
2. Ejecútelo en el servidor: el zip queda con la IP de ese servidor (para otra dirección: `-Servidor 192.168.x.x`).
3. Siga las instrucciones de `cliente\LEEME.txt` en cada PC.

## 3b. Instalación solo con la variante A (operación en una sucursal)

Para operar el inventario en una sucursal se usa solo la variante A (PowerShell, T-SQL y el Programador de
tareas), que no necesita el Agente ni SSIS. La edición Developer **no** está permitida en producción; use
**SQL Server 2025 Express** (gratuita, base de hasta 50 GB) o una licencia Standard.

Si el servidor ya tiene otra instancia de SQL Server (por ejemplo, la de CONTPAQi), **no** instale
InventarioDB en ella: instale una instancia nueva y nunca pase el nombre de la otra a `-Instancia`.

Cambios respecto a la sección 3:

| Paso | Qué cambia |
|---|---|
| 1 | Instale **Express** como **instancia predeterminada** (MSSQLSERVER), solo con el motor de base de datos. En el tipo de instalación elija *Realizar una nueva instalación*, no *Agregar características* a la instancia existente |
| 4 | `00_reconstruir_base.sql` se detiene si la ventana no está conectada a MSSQLSERVER. Si el modo SQLCMD de SSMS da problemas, use `.\00_reconstruir_base.ps1`, que ejecuta los mismos scripts |
| 6 | **Se omite** (no se ejecutan `Preparar_VarianteB.ps1` ni `17b_trabajo_agente_ssis.sql`) |
| 7 | `.\InventarioServidor_DSC.ps1 -SoloVarianteA -Accion Aplicar` y después `.\InventarioServidor_DSC.ps1 -SoloVarianteA` |
| 8 | En `19_verificar_instalacion.sql` la credencial, el proxy y el trabajo del Agente salen **NO APLICA**. Pruebe también la rutina 4: `Start-ScheduledTask -TaskPath '\InventarioETL\' -TaskName 'R4 - Respaldo y mantenimiento'` |

Para empezar el inventario real después de las pruebas, use `98_reiniciar_datos.sql` (borra productos, movimientos y
la bitácora; conserva unidades, áreas, secciones y usuarios).

En Express, la rutina 4 y `20a` respaldan sin compresión (Express no la admite); en las demás ediciones
siguen comprimiendo.

## 3c. Actualizar la interfaz en un servidor ya instalado

Después de bajar la versión nueva del repositorio a `C:\InventarioDB_scripts`, ejecute como administrador
`.\Actualizar_Interfaz_Servidor.ps1`. Copia los scripts a `C:\InventarioETL\Scripts`, crea `Inventario.exe`
(abre la aplicación sin la ventana de PowerShell), actualiza el acceso directo y arma `cliente\Inventario_Cliente.zip`
con la IP del servidor. No toca la base de datos ni las tareas programadas. En cada PC cliente basta con volver a
ejecutar `Instalar.cmd` del zip nuevo.

El catálogo puede tomarse directo de CONTPAQi (solo lectura) con `etl\Exportar_Catalogo_CONTPAQi.ps1`
(`-Instancia`, `-BaseEmpresa`, `-UsuarioSql`, `-Cargar`, `-IncluirInactivos`).

## 4. Prueba de reconstrucción en el mismo servidor sin perder datos

Esta prueba comprueba que **los scripts bastan para obtener la misma base**: se borra la base real, se
reconstruye desde cero y se compara objeto por objeto con la original. Al final se regresan los datos reales.

| Paso | Script | Qué hace |
|---|---|---|
| 1 | `scripts\20a_respaldar_y_borrar.sql` | Respaldo completo con CHECKSUM, verificación del respaldo y borrado de la base (con `@Confirmar = 1`) |
| 2 | `scripts\00_reconstruir_base.sql` | Reconstrucción completa en modo SQLCMD |
| 3 | `scripts\19_verificar_instalacion.sql` | Objetos, seguridad y huella SHA-256 de la estructura |
| 4 | `scripts\20b_comparar_con_original.sql` | Restaura el respaldo como `InventarioDB_Original` y compara módulos, columnas e índices: todo debe salir **IGUAL** |
| 5 | `scripts\20c_restaurar_original.sql` y luego `15_acceso_red.sql` | Regresa la base real y rehace la firma de `usp_GuardarAcceso` |

Antes de la prueba, desactive las tareas programadas y pida que nadie use la aplicación. Al terminar, vuelva
a activarlas:
```powershell
Get-ScheduledTask -TaskPath '\InventarioETL\' | Disable-ScheduledTask    # antes
Get-ScheduledTask -TaskPath '\InventarioETL\' | Enable-ScheduledTask     # después
```

## 5. Configuración del servidor con DSC

`dsc\InventarioServidor_DSC.ps1` describe **cómo debe estar** el servidor. Solo usa los recursos que trae
Windows, así que no hay que instalar módulos.

| Recurso | Estado deseado |
|---|---|
| `Service` | Servicios de SQL Server y del Agente: automáticos y en ejecución |
| `Registry` | SQL Server en modo mixto y con TCP en el puerto 1433 |
| `Script` FirewallSql | Regla del puerto 1433 solo para los perfiles Dominio y Privado y la subred local |
| `File` (13 carpetas) | Estructura de `C:\InventarioETL` |
| `Script` PermisosSvcEtl | Permiso de modificación de `svc_etl` sobre `C:\InventarioETL` |
| `File` ScriptsETL y PaqueteSSIS | Scripts de las rutinas y paquete SSIS **idénticos a los del repositorio** (comparados con SHA-256) |
| `Script` FuenteEventos | Fuente `InventarioETL` en el Visor de eventos |
| `Script` CuentaSvcEtl y TareasProgramadas | Solo se verifican, porque se crean con 05a e `Instalar_ETL.ps1` (necesitan la contraseña) |

- `-Accion Probar` (la opción predeterminada) compara el servidor con la configuración **sin cambiar nada**.
- `-Accion Aplicar` deja el servidor en ese estado. Además, configura el administrador local de DSC en
  modo `ApplyAndMonitor`, que revisa el servidor cada 30 minutos y registra cualquier desviación.

Para ver el estado en cualquier momento:
```powershell
Test-DscConfiguration -Detailed
```

## 6. Versionado

El repositorio se creó con `Iniciar_Repositorio.ps1`, con un commit y una etiqueta por actividad
(`actividad-5` a `actividad-8`).

- Ver el historial: `git log --oneline --decorate`
- Ver qué cambió entre actividades: `git diff actividad-7 actividad-8 --stat`
- Guardar un cambio nuevo: `git add -A` y después `git commit -m "Descripción"`
- Recuperar un archivo como estaba en una actividad: `git checkout actividad-6 -- scripts\10_rutina2_conteos.sql`

## 7. Seguridad: ninguna contraseña en archivos

| Dónde se usa una contraseña | Cómo se da |
|---|---|
| Cuenta `svc_etl` (05a) | Se escribe al ejecutar; queda solo en Windows |
| Tareas programadas (`Instalar_ETL.ps1`) | Se pide al ejecutar; la guarda el Programador de tareas |
| Credencial del Agente (17b) | Se escribe en el script, se ejecuta y se cierra **sin guardar** |
| Rutinas ETL y paquete SSIS | Autenticación de Windows; el paquete usa `DontSaveSensitive` |
| Usuarios de la aplicación (`inv.<usuario>`) | Los asigna un administrador desde la aplicación; `conexion.json` guarda el servidor y el usuario, nunca la contraseña |
| Firma de `usp_GuardarAcceso` (15) | Contraseña aleatoria que no se guarda; la clave privada se elimina |

## 8. Valores que cambian de un servidor a otro

| Valor | Dónde se ajusta |
|---|---|
| Nombre del servidor | Automático: los scripts usan `SERVERPROPERTY('MachineName')` y `$env:COMPUTERNAME` |
| Instancia de SQL Server | Parámetro `-Instancia` de `15a_preparar_servidor_red.ps1` y de `InventarioServidor_DSC.ps1`; parámetros `-Servidor` e `-InstanciaEsperada` de `00_reconstruir_base.ps1` |
| Carpeta del ETL (`C:\InventarioETL`) | Variable de entorno `INVENTARIOETL_RAIZ` y parámetro `-RaizETL` de DSC |
| Carpeta del repositorio | Variable `Carpeta` de `00_reconstruir_base.sql` |
| Áreas, secciones y usuarios iniciales | `scripts\04_datos_iniciales.sql` |
| IP del servidor para los clientes | Automática al ejecutar `cliente\Empaquetar_Cliente.ps1` en el servidor (o parámetro `-Servidor`) |
