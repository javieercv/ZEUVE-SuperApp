# Acceso rápido al Descargador — ZEUVE 0.22.0.0

> **En validación.** Implementado y compilado; la captura desde el icono agotó la espera en la prueba automatizada de Brave. El lector aislado sí obtuvo la URL. El usuario ha aplazado expresamente la comprobación manual completa y la descarga desde esta entrada. [Evidencia](../../Historico/Pruebas/TEST_RESULTS_0.22.0.0.md).

## Uso

El icono de ZEUVE (monograma Z) en la barra de menús abre una ventana rápida ampliable. Al pulsarlo con una página delante, obtiene únicamente la URL de la pestaña activa y empieza el análisis normal del Descargador. El usuario selecciona los contenidos y puede cambiar las mismas opciones simples/avanzadas, formato, calidad, audio, subtítulos, pistas, nombres, conflictos y carpeta de salida antes de descargar. No se inicia una descarga automáticamente.

El panel y la ventana principal comparten `UniversalDownloaderViewModel`, catálogo, selección, valores por defecto, presets, perfiles por plataforma/dominio, carpeta, progreso, cancelación y resultado. No hay una segunda cola ni otra instancia de `OperationCoordinator`. El panel adapta la cabecera y reutiliza la vista del Descargador. Los avisos/resultados tienen un único presentador mientras el panel está abierto.

Si ya hay enlaces o un catálogo diferente, la página queda pendiente en memoria: el botón «Analizar esta página y sustituir el catálogo actual» exige una acción expresa. Volver a pulsar desde la misma página ya preparada conserva selección/opciones y no repite el análisis. Una operación activa no se reemplaza. Cerrar el panel descarta una lectura pendiente, pero conserva una descarga iniciada; Salir de ZEUVE cancela las operaciones y termina sus procesos externos.

## Navegadores y límites

La integración reconoce Safari, Safari Technology Preview, Brave, Chrome, Edge, Chromium, Vivaldi y Opera mediante identificadores exactos y contratos Apple Events de Safari/Chromium. Se consulta la URL de la pestaña activa de la primera ventana del proceso capturado al pulsar; no se enumeran otras ventanas o pestañas. La comprobación real de cada navegador debe distinguirse de la prueba del contrato. Firefox y navegadores sin esa interfaz no están soportados; permiten seguir usando pegado manual en la ventana principal.

No se añade una extensión ni se inspeccionan DOM, JavaScript, tráfico o reproductores del navegador. Los vídeos múltiples se descubren mediante el HTML y los motores actuales. Contenido cargado después de interacciones, fuentes `blob:`, DRM, emisiones activas/programadas o acceso restringido conservan los límites del Descargador. El acceso rápido no garantiza encontrar todos los vídeos de cualquier web.

## Permisos, privacidad y red

El usuario puede tener que permitir que ZEUVE automatice su navegador en macOS. La app incluye únicamente el entitlement `com.apple.security.automation.apple-events` y una explicación `NSAppleEventsUsageDescription`; se conservan Hardened Runtime y ausencia de App Sandbox. No requiere Accesibilidad, grabación de pantalla, cámara o micrófono.

La lectura es un `get` nativo dirigido al PID capturado, con espera máxima de 15 s fuera de MainActor, y no ejecuta scripts ni shell. Se valida HTTP/HTTPS, host, longitud y ausencia de credenciales/caracteres de control antes de entregar la URL al validador del Descargador, que conserva sus políticas de red local y contenido. Cancelar o cerrar invalida la solicitud y ningún resultado tardío puede iniciar un análisis. No se acumulan lecturas mientras una petición nativa acaba de cancelarse.

No hay observación continua, lectura del portapapeles, importación automática de cookies, persistencia de la URL capturada, telemetría ni servicios de terceros nuevos. Los errores de Apple Events se convierten en mensajes cerrados sin exponer el texto original. Tras el clic, el análisis contacta con la página y los servidores necesarios según el [contrato de red del Descargador](UNIVERSAL_DOWNLOADER_PRIVACY_AND_NETWORK.md). Sesiones, publicación segura, validación y temporales conservan sus reglas vigentes.

## Ajustes y ciclo de aplicación

Ajustes > General > Acceso rápido al Descargador permite mostrar/ocultar el icono y solicitar inicio con macOS. El icono está activado por defecto; inicio con macOS es opcional y no se registra al arrancar. Las preferencias usan `SettingsRepository`; el estado efectivo de inicio siempre se consulta en `SMAppService.mainApp`, incluyendo autorización pendiente o app no disponible en su ubicación. No se migra ni reactiva ninguna clave antigua de microutilidades.

El inicio con macOS usa la misma aplicación y su arranque normal; no hay helper privilegiado ni daemon. Cerrar la ventana principal mantiene disponible el icono; el menú secundario ofrece recuperar el panel, abrir ZEUVE, abrir Ajustes y Salir. El panel puede redimensionarse y respeta el tema elegido. Ocultar el icono no cancela descargas ni cierra un panel en uso. Restaurar todos los ajustes vuelve a mostrar el icono y desactiva el inicio de sesión, informando si macOS o el almacenamiento no permiten el cambio.

La antigua familia de microutilidades sigue retirada. Esta función es una entrada al Descargador existente, sin nuevo módulo ni cambios de motores, endpoints o compatibilidad de Instagram/Reddit.
