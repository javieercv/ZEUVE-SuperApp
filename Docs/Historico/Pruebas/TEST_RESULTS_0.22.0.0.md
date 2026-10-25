# Pruebas — ZEUVE 0.22.0.0

Fecha: 25/10/2026. Estado: implementación y verificación automática completadas; QA manual aplazada expresamente por el usuario.

## Verificación automática

- `./Scripts/run_tests.sh`: 487 pruebas Swift (284 XCTest + 203 Swift Testing) y 136 Python, cero fallos: 623 pruebas en total.
- `./Scripts/verify_project.sh`: correcto. Incluye pruebas, build SwiftPM Release, estructura, documentación/enlaces, integración, motores, rendimiento, módulos, manifests, parseo de 86 fuentes de app, coherencia SwiftPM/Xcode y build nativa Debug.
- `./Scripts/build_macos.sh Release`: correcto sobre 0.22.0.0/build 80. Motores empaquetados, Hardened Runtime, entitlement Apple Events, explicación de privacidad, firmas deep/strict y metadata de versión verificados.
- Los tests nativos específicos ejecutan el código de producción sin leer pestañas reales: validación HTTP/HTTPS, límites/credenciales/esquemas, contratos Safari/Chromium sobre PID y primera ventana/pestaña activa, admisión/preservación/sustitución de catálogo, errores saneados y cancelación antes del envío. Entitlement mínimo y explicación de privacidad comprobados.
- Se conservan avisos previos del compilador en otras áreas (Vision/OCR, capturas de ViewModels y APIs de Limpiador). No se modifican partes ajenas para suprimirlos.

## QA nativa obtenida

- Arranque real Debug y Release; Ajustes nuevos, icono activado y versión 0.22.0.0 (80) comprobados.
- Inicio con macOS no activado. El estado efectivo informa «No disponible en esta ubicación» para la app bajo DerivedData; no se simula registro ni arranque en una sesión real.
- Apertura del panel desde el icono y cancelación de lectura. Se corrige la liberación de la tarea cancelada, evitando impedir reintentos.
- Timeout del navegador presentado sin bloquear el uso posterior de la app.
- Recuperación del Descargador desde el panel sin multiplicar ventanas; cierre de la última ventana con proceso/icono conservados; recuperación del panel y reapertura de la principal comprobados. Apertura de Ajustes desde el panel y Salir/reiniciar comprobados.
- Análisis manual de dos MP4 públicos de muestra (MDN flower y W3Schools mov_bbb), catálogo compartido mostrado en la ventana rápida con dos seleccionados, valores habituales, presets y modos de contenido. Esta evidencia no se presenta como captura desde navegador ni descarga realizada.
- Una página HTML de ejemplo de MDN no proporcionó contenido compatible al extractor actual; error y referencia saneada visibles. No se amplía la compatibilidad de motores por esta función.

## Captura real y límites

La primera prueba desde Brave agotó la espera de 15 s mientras macOS requería permiso. La herramienta de interfaz no permite operar el diálogo de UserNotificationCenter; se solicita intervención humana. El usuario confirma «Ya lo he autorizado». El clic automatizado continúa agotando la espera; pruebas aisladas del mismo lector nativo, con y sin bucle de NSApplication, obtienen correctamente la URL de YouTube de prueba. Se solicita un clic humano para aislar la interferencia de la automatización frente a la autorización efectiva de la app. El usuario responde «Prefiero terminar las pruebas después»: se aplaza la QA manual y no se considera validada la captura real ni la descarga desde ella. Antes de cerrar se fija también por valor el navegador/PID antes de activar el panel; este último ajuste se incluye en la compilación Release final y conserva pendiente su aceptación manual.

La conexión de Computer Use se interrumpió al cambiar de ventana; System Events se utiliza como alternativa previamente autorizada para operar ZEUVE. No se eluden restricciones ni se conceden permisos del sistema por código. Los archivos y ventanas de prueba son propios; no se importan cookies ni se usa contenido privado. La QA histórica de Instagram/Reddit no se repite ni amplía.
