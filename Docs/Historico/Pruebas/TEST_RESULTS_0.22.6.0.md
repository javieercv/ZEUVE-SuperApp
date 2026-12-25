# Pruebas — ZEUVE 0.22.6.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega. Cifras obtenidas con `Scripts/test_report.py`.

## Verificación automática

- Swift: 599 pruebas definidas; 591 superadas, cero fallidas y 8 omitidas. XCTest: 387 superadas y 3 omitidas. Swift Testing: 204 superadas y 5 omitidas.
- Las omitidas son tres mediciones opcionales y cinco pruebas nativas que requieren fixtures.
- Python: 148 pruebas superadas, cero fallidas.
- Verificadores de `Scripts/verify`: correctos.
- `build_macos.sh Release`: correcto. Motores empaquetados, Hardened Runtime, firma y autorizaciones verificados.

En una de las ejecuciones se perdieron 59 líneas del registro de Swift Testing, aunque el propio motor de pruebas declaró las 209 superadas. El recuento lo rechazó; los grupos afectados se repitieron hasta obtener un registro completo.

## Casos nuevos

- Limpieza de 100 elementos cancelada en el 37: 37 retirados y 63 sin procesar. Su restauración, detenida en el 10, continúa y completa los 27 restantes.
- Sustitución de carpeta en la que fallan el cambio y la vuelta atrás: el aviso indica la ruta de la versión anterior y al abrir de nuevo regresa a su sitio.
- Temporales: se retira el abandonado; se conservan el que está en uso, el que solo se parece por el nombre, un archivo ajeno y el de un disco ausente.
- Proxy local que exige credenciales, sin salir a internet: descarga directa, análisis de páginas y archivo histórico se identifican; el motor de Instagram incluido abre su túnel con las credenciales recibidas por entorno.
- Análisis de desinstalación con el ViewModel real y una app ficticia de 6.000 archivos: la interfaz no se detuvo más de 7 ms, y cancelar conserva el análisis anterior.

## Recorrido en la app Release

Con carpeta de datos aislada y archivos ficticios, usando los botones reales de la aplicación:

- Organización de 20 archivos matada tras mover 8: aviso al abrir, revisión, restauración con un conflicto que no se sobrescribe, y restauración final de los 20 sin carpetas sobrantes.
- Organización terminada: Deshacer desde el Historial, con confirmación y resultado.
- Historial con registros antiguos: «Completada con errores: 1 correcta, 2 fallidas», «Fallida» y «Cancelada: 37 completados, 63 sin procesar».

Este recorrido cubre también la comprobación pendiente de 0.22.5.0. Descubrió que el aviso esperaba al diagnóstico de motores y que la revisión no se actualizaba al resolver un conflicto; ambos quedan corregidos.

## Límites

- No se han probado un proxy real de terceros, unidades de red reales ni un corte de corriente.
- El Limpiador no se ha ejecutado sobre aplicaciones reales; se usan archivos ficticios.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
