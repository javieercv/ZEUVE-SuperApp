# Pruebas — ZEUVE 0.22.2.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega.

## Verificación automática

- Swift: 311 XCTest y 209 Swift Testing superadas, cero fallos. Se omiten una medición opcional de rendimiento y cinco pruebas nativas de Conversor e Inspector por falta de fixtures. Ejecutada con el código final.
- Python: 141 pruebas, cero fallos, con el código final. La prueba que pulsa teclas sobre el aviso de salida necesita la sesión de macOS desbloqueada: con la pantalla bloqueada falló y, desbloqueada, pasa.
- Los controles de `verify_project.sh` se ejecutan por partes: estructura, documentación y enlaces, módulos, manifests, integración Xcode, fuentes de la app y build SwiftPM Release. Todos correctos.
- `./Scripts/build_macos.sh Release` y `./Scripts/verify_app_macos.sh`: correctos. Motores, Hardened Runtime, firma y metadata 0.22.2/build 82 verificados.

## Pruebas nuevas

- Organizador: planes grandes, mayúsculas según el volumen, marcha atrás con incidencias, cálculo de filas visibles y saltos por 60.000 filas.
- Salida: decisión repetible, rechazo de operaciones nuevas durante el cierre y espera a la limpieza.
- Conversor e Inspector: liberación de la operación si no se puede crear el espacio temporal.
- Limpiador: aplicación que se abre entre el análisis y la ejecución.
- Chats: equivalencia de resultados en TXT y ZIP con la lectura por bloques.

## Comprobaciones en la app Release

Con ajustes aislados y datos ficticios:

| Comprobación | Resultado |
| --- | --- |
| Plan de 60.000 archivos | Listo en unos 8 s; la interfaz sigue respondiendo |
| Once saltos por las 60.000 filas, incluido el final | Filas correctas, botón final presente, sin cierres |
| «Cancelar y salir» con más de 31.000 archivos movidos | Cierre en 4 s; 60.000 de 60.000 en su sitio, los mismos archivos y sin carpetas sobrantes |
| Organización completa de 60.000 | Todos los archivos conservados |
| Chat de 500.000 mensajes | Pico de 147 MB; análisis en unos 25 s; sin temporales al salir |

Con la build anterior al cambio de lista también se comprobó que 2.000 archivos se analizan con menos de 1 s de CPU, que «Seguir en ZEUVE» no interrumpe la organización, que sin operación activa no se pregunta al salir y que `Foto.jpg` y `foto.jpg` se conservan tanto en un volumen que distingue mayúsculas como en uno que no.

La lectura de 60.000 y 500.000 mensajes produce los mismos resultados que la versión anterior; el pico de esa fase baja de 923 MB y 2.597 MB a 12 MB.

## Límites

- La interfaz se comprobó mediante accesibilidad, sin capturas: el aspecto visual de la lista no está verificado por imagen.
- Limpiador, Conversor, Inspector y el aviso de archivos no restaurados se validan con pruebas automáticas y datos sintéticos, no con un recorrido manual.
- Con la ventana de resultado del Organizador abierta, macOS no permite salir hasta cerrarla. Ocurre igual en 0.22.1.0 y no se cambia en esta entrega.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- Planificar 60.000 archivos usa cerca de 0,9 GB de memoria, como en la versión anterior.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
