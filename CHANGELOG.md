# Historial de cambios

## Actividad 8: reproducibilidad
- `00_reconstruir_base.sql`: reconstruye la base completa en un solo paso (modo SQLCMD).
- `19_verificar_instalacion.sql`: comprueba objetos, seguridad y Agente, y calcula la huella SHA-256 de la
  estructura.
- `20a`, `20b` y `20c`: prueba de reconstrucción en el mismo servidor. Respalda, reconstruye, compara objeto
  por objeto y restaura la base real.
- `dsc\InventarioServidor_DSC.ps1`: configuración del servidor con Desired State Configuration.
- `Iniciar_Repositorio.ps1`, `README.md` (guía de reproducción), `.gitignore` y
  `cliente\Empaquetar_Cliente.ps1`.
- `21_reiniciar_catalogo.sql`: borra el catálogo con vista previa, sin perder la bitácora de otras rutinas.
- `Instalar_ETL.ps1`: da permiso de iniciar las tareas a quien instala (la aplicación abierta sin
  "Ejecutar como administrador" recibía "Acceso denegado").
- `17_variante_b_ssis.sql`: la simulación de la verificación se omite en una base sin catálogo, para que
  `00_reconstruir_base.sql` no se detenga en un servidor nuevo.
- `demo\`: demostración del coloquio.
- `Verificar_Repositorio.ps1` y `MANIFIESTO_SHA256.txt`: verifican en cualquier equipo, sin SQL Server, que la
  copia del repositorio está completa (sintaxis, archivos requeridos y huella SHA-256 de cada archivo).

## Actividad 7: variante B (SSIS) y comparación
- Paquete `R2_Conteos_B.dtsx`, objetos de apoyo (17), trabajo del Agente con proxy (17b) y limpieza de las
  pruebas (18).
- Generador de archivos con errores sembrados y script de comparación de tiempos y calidad.
- **Corrección** en `10_rutina2_conteos.sql`: el código del producto se normaliza con `fn_NormalizarCodigo`,
  igual que en el catálogo. Antes, `fn_LimpiarTexto` juntaba los espacios dobles internos y esos productos
  se rechazaban (encontrado en la comparación A/B).
- `Comparar_Variantes.ps1`: cada corrida lleva un sello de fecha y hora en el nombre de los archivos y se
  detiene si un lote queda OMITIDO o FALLIDO.

## Interfaz (entre las actividades 6 y 7)
- Buscador en los filtros de consulta (13).
- Pestaña de administración de productos, unidades, usuarios, áreas y secciones, con auditoría (14).
- Acceso desde otras PCs con un login por persona, envío por parámetros con valores de tabla y firma con
  certificado (15 y 15a).
- Reportes en CSV y Excel, captura de costos e inventario valorizado (16).
- Instalador para las PCs cliente.

## Actividad 6: rutinas automatizadas (variante A)
- Lotes y bitácora (07), rutina 1 de catálogo (08), rutina 2 de conteos (10), rutinas 3 y 4 de reportes,
  respaldo y mantenimiento (11), buscador (12).
- Scripts de PowerShell de las rutinas, el instalador del ETL con tareas programadas y la aplicación de
  captura.

## Actividad 5: base de datos
- Creación de InventarioDB, tablas, disparadores, funciones, vistas, procedimientos, datos iniciales,
  seguridad (cuenta `svc_etl` y roles) y pruebas.
