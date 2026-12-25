# Pruebas — ZEUVE 0.22.5.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega. Cifras obtenidas con `Scripts/test_report.py`.

## Verificación automática

- Swift: 570 pruebas definidas; 562 superadas, cero fallidas y 8 omitidas. XCTest: 358 superadas y 3 omitidas. Swift Testing: 204 superadas y 5 omitidas.
- Las omitidas son tres mediciones opcionales y cinco pruebas nativas que requieren fixtures. Las dos mediciones del Organizador se ejecutaron aparte, en Release.
- Python: 147 pruebas superadas, cero fallidas.
- Verificadores de `Scripts/verify`: correctos.
- `build_macos.sh Release`: correcto. Motores empaquetados, Hardened Runtime, firma y autorizaciones verificados.

## Coste del diario (Release)

| Archivos | Sin diario | Con diario | Diferencia |
| --- | --- | --- | --- |
| 2.000, primera serie | 0,61 s | 0,58 s | −5 % |
| 2.000, segunda serie | 0,62 s | 0,66 s | +8 % |
| 60.000 | 20,5 s | 18,6 s | −8 % |

Límite aceptado: +10 %. El recorrido nuevo evita comprobaciones repetidas y compensa la escritura del diario.

## Historial

Con 20 organizaciones de 10.000 archivos, listar añade 52 MB de memoria máxima. En 0.22.4.0, la app completa llegaba a 417 MB con esos datos.

## Interrupciones

- Proceso matado de verdad antes de guardar el plan, después de guardarlo, entre movimientos, antes del historial y durante la restauración: el estado se recupera sin perder ni sobrescribir archivos.
- Volumen exFAT real, sin cambio de nombre exclusivo: organiza, recupera y no deja archivos añadidos.
- App Release con una organización de 20.000 archivos matada tras mover 8.000: al abrir no mueve nada y conserva el diario.
- Flujo con el ViewModel real: aviso, conflicto sin sobrescritura, reintento, conservar, Deshacer parcial y completo, y borrado solo de lo resuelto.

## YouTube

Análisis y descarga de un vídeo público sin sesión con un motor simulado que rechaza clientes fijos y cookies. Al reintroducir a propósito el fallo corregido en 0.22.1.0, la prueba falla.

## Límites

- Las pantallas nuevas del Organizador se revisaron dibujadas fuera de pantalla. Falta recorrerlas con clics en la app final: la pantalla del Mac estaba bloqueada.
- No se ha cortado la corriente del equipo; se mata el proceso.
- No se han probado unidades de red reales.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
