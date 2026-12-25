# Pruebas — ZEUVE 0.23.0.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega. Cifras obtenidas con `Scripts/test_report.py`.

## Verificación automática

- Swift: 622 pruebas definidas; 614 superadas, cero fallidas y 8 omitidas. XCTest: 409 superadas y 3 omitidas. Swift Testing: 205 superadas y 5 omitidas.
- Las omitidas son tres mediciones opcionales y cinco pruebas nativas que requieren fixtures.
- Python: 156 pruebas superadas, cero fallidas.
- Verificadores de `Scripts/verify`: correctos.
- `build_macos.sh Release`: correcto.

En la primera ejecución falló `test_preview_virtualizes_arbitrary_jumps`: su arnés compila vistas sueltas y no incluía el archivo nuevo de colores. Se añadió a su lista; la comprobación no cambia.

## Mediciones

- Contraste sobre fondo claro, leído del dibujo real de los colores del sistema: gris 3,1:1, gris suave 1,7:1, verde 2,0:1, naranja 2,0:1, rojo 3,1:1 y azul 2,9:1. Los nuevos superan 4,5:1 por cálculo sobre los fondos más desfavorables de cada tema.
- Progreso del motor con un archivo local: sin `--progress`, ninguna línea; con él, avance de 0 a 100 %.
- Nombres previstos: comparados con los que devuelve el motor real para las mismas plantillas, con caracteres reservados, horas y recorte por tamaño.

## Recorrido en la app Release

Con carpetas de datos y de usuario ficticias:

- Ventana mínima (1.008 × 724): nombre más largo de la barra lateral completo en dos líneas, «Quitar» en una y cabecera del Limpiador en la misma posición en todas sus áreas.
- Recorrido de los siete módulos, el Historial y los Ajustes leyendo la información de accesibilidad: ningún control propio sin nombre. Antes de corregirlos faltaban doce deslizadores del Inspector y el cuadro de enlaces.
- Atajos ⌘1 a ⌘8, y reordenar módulos con los botones Subir y Bajar.
- Descarga desde un servidor local lento: porcentaje de 7 a 85 %, velocidad y tiempo restante; resultado «Completado» con el nombre del archivo.
- Limpiador: análisis de solo lectura; 256 aplicaciones listadas, sin las de macOS ni las internas. No se retiró nada.

## Límites

- No se ha hecho un recorrido escuchando VoiceOver ni una revisión visual por captura: se ha leído la información que VoiceOver utiliza.
- El Limpiador no se ha repetido sobre la carpeta de usuario real, porque macOS pide un permiso que solo puede conceder el usuario.
- Los textos que dibuja macOS por su cuenta, como los valores de algunas filas de Ajustes, conservan el color del sistema.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
