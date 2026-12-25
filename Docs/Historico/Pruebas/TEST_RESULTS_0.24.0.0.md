# Pruebas — ZEUVE 0.24.0.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega. Cifras obtenidas con `Scripts/test_report.py`.

## Verificación automática

- Swift: 640 pruebas definidas; 632 superadas, cero fallidas y 8 omitidas. XCTest: 426 superadas y 3 omitidas. Swift Testing: 206 superadas y 5 omitidas.
- Las omitidas son tres mediciones opcionales y cinco pruebas nativas que requieren fixtures.
- Python: 156 pruebas superadas, cero fallidas.
- Verificadores de `Scripts/verify` y `build_macos.sh Release`: correctos.

Una ejecución previa falló en `pausedVideoSeekPublishesNewFrameAndRapidReplacementLeavesNoBusyRunner`. La prueba original no se ha modificado y destapó dos defectos anteriores a esta entrega:

- Orden de los fotogramas en pausa. `pausedSeekKeepsTheRequestedFrameWhenManyArriveTogether` lo provoca: 10 fallos de 10 antes de corregir, ninguno después.
- Hilos compartidos agotados por los procesos externos. El grupo completo del Inspector, tres a la vez, falló 27 de 27 veces antes y pasó 27 de 27 después. `testManyRunningProcessesDoNotStallOtherWork` lo mide: una pausa de 0,3 s volvía a los 2 s; falla 3 de 3 con el código anterior y pasa 3 de 3 con el nuevo.

`testCancellingOneProcessNeverStopsTheNextOne` también pasa con el código anterior: vigila ese comportamiento, pero no demuestra un fallo previo.

## App Release con datos ficticios

- Presets dañados: valor original copiado al respaldo sin modificarse, y ventana de aviso al abrir. En un arranque normal no hay aviso.
- Presets de un esquema más nuevo: valor completo conservado en el respaldo.
- Descarga temporal abandonada hace cinco días: borrada al abrir. Una reciente: conservada.

## Rendimiento

Cinco repeticiones en Release con la misma entrada:

| Medición | Resultado |
|---|---|
| Chat de 500.000 mensajes, memoria | 56–76 MB de pico |
| Chat de 500.000 mensajes, tiempo | 18,6–18,8 s en tres pasadas; 26,2 y 26,5 s en las dos primeras |
| Organizador, 2.000 archivos | 0,57–0,61 s; el diario de recuperación no añade tiempo |

Con el mismo archivo, tres pasadas por versión: 0.22.6.0 tarda 16,0–16,6 s y 0.22.7.0, 18,4–18,6 s. La diferencia, un 13 %, es la lectura previa que decide el orden de las fechas. El archivo de prueba es el peor caso: ninguna fecha es clara y hay que leerlo entero.

## Límites

- La pantalla del Mac estaba bloqueada durante la última comprobación: se confirmó que la ventana de aviso aparece, no se leyó su texto en pantalla.
- Los fallos de disco al incrustar la procedencia son simulados.
- La lentitud de las dos primeras pasadas de Chats no se ha explicado; no se repitió en las siguientes.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
