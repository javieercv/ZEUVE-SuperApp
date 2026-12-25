# Pruebas — ZEUVE 0.22.7.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega. Cifras obtenidas con `Scripts/test_report.py`.

## Verificación automática

- Swift: 612 pruebas definidas; 604 superadas, cero fallidas y 8 omitidas. XCTest: 400 superadas y 3 omitidas. Swift Testing: 204 superadas y 5 omitidas.
- Las omitidas son tres mediciones opcionales y cinco pruebas nativas que requieren fixtures.
- Python: 149 pruebas superadas, cero fallidas.
- Verificadores de `Scripts/verify`: correctos.
- `build_macos.sh Release`: correcto.

En la primera ejecución completa falló `testIdentityRoundTrip`, del Organizador. No era un defecto de la app: la prueba recalculaba la fecha con otra fórmula, que en 4.580 de 20.000 fechas medidas redondea de forma distinta. La lectura que usa ZEUVE coincidió en las 20.000. La prueba conserva esa comprobación con un margen de 256 ns y añade la igualdad exacta con la lectura de la app.

## Casos nuevos

- Fechas: orden día/mes y mes/día deducidos, sin evidencia, mezclados, una fecha contraria tras decidir el orden y fechas imposibles. En TXT, ZIP e Instagram.
- Avisos de WhatsApp en español e inglés, con dos puntos y en formato iOS; mensajes reales que se les parecen conservan su autor.
- Mismo contenido con otro nombre (TXT, TXT y ZIP, y HTML de Instagram) y chats solo parecidos.
- Carpeta de salida enlazada, y enlaces interiores hacia fuera o rotos.
- Subcarpeta sin permiso y carpeta elegida sin permiso.
- ViewModel real del Conversor con categorías mezcladas, y del Analizador, que nunca presenta resultados vacíos sin indicar que está calculando.

## Recorrido en la app Release

Con carpeta de datos aislada, archivos ficticios y los botones reales:

- Conversor con un TXT y un PNG: la vista previa explica que no pueden mezclarse.
- Chat de 60.001 mensajes en orden mes/día añadido dos veces: 60.001 mensajes contados, 3 participantes, periodo del 1 de enero al 28 de diciembre y los dos avisos esperados. Durante el cálculo apareció «Calculando…» y nunca «Sin datos».
- Organizador con una subcarpeta sin permiso: aviso y vista previa del resto.

## Límites

- Los avisos de WhatsApp se reconocen en español e inglés, por frases conocidas; no se han comprobado con exportaciones reales de todas las versiones.
- En Instagram el orden de las fechas se deduce página a página, y una misma conversación añadida como ZIP y como carpeta no se detecta como repetida.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
