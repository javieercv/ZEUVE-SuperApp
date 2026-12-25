# Seguridad y privacidad — ZEUVE 0.22.7.0

## Principio general

ZEUVE minimiza datos, acceso y persistencia. No incluye telemetría, analítica ni anuncios. Una función que no necesita red debe seguir siendo local; una función con red debe limitarla a la operación solicitada.

## Red

El Descargador universal es la principal superficie de red en uso normal y declara `networkAccess`. La preparación de motores puede usar red durante desarrollo, pero no es un comportamiento silencioso de la app instalada. Los demás módulos actuales trabajan localmente salvo apertura explícita de recursos externos mediante APIs del sistema cuando su permiso lo contempla.

No se añaden comprobaciones automáticas de actualizaciones de motores ni descargas en segundo plano.

## Sesiones, cookies y secretos

Cookies, tokens, cabeceras privadas y credenciales no deben persistirse en logs, historial, presets o favoritos. La importación de sesión del navegador solo puede ocurrir tras acción expresa y para un flujo que la admita. ZEUVE no solicita contraseñas ni intenta evadir controles de acceso.

## Procesos externos

Los motores se ejecutan con executable y argumentos separados/validados mediante infraestructura aprobada. Está prohibido usar `/bin/sh` o construir comandos interpolados con datos del usuario. La cancelación debe terminar procesos y grupos sin dejar tareas huérfanas.

## Motores y firma

La configuración Release no incorpora `com.apple.security.get-task-allow`; `build_macos.sh` rechaza una app final que lo contenga. Los argumentos de los motores son visibles para otros procesos del usuario, así que la dirección y las credenciales del proxy nunca se incluyen en ellos. yt-dlp y gallery-dl la leen de un archivo privado temporal; el motor de Instagram la recibe en su entorno de ejecución. Las conexiones propias de ZEUVE solo entregan las credenciales al proxy, nunca al servidor de destino.

`Resources/Engines/engines.json` es la fuente de la instantánea empaquetable actual. Los motores obligatorios son yt-dlp, Deno, FFmpeg, FFprobe, gallery-dl e instaloader-zeuve. Pandoc puede ser opcional. Deno conserva su firma oficial y entitlements JIT; las políticas concretas de firma y verificación están en `Docs/Motores/` y scripts de build.

Calibre, Ghostscript y LibreOffice están retirados y no deben reaparecer por dependencia accidental.

## Archivos originales

Regla general: leer originales y producir salidas nuevas. Cuando una operación necesite modificar la disposición de archivos —por ejemplo Organizador o Limpiador— debe ser precisamente la función aprobada y debe ofrecer plan/revisión, conflictos, cancelación y protecciones específicas.

Para resultados nuevos:

- usar temporales propiedad de la operación;
- revalidar fingerprints/entradas cuando proceda;
- no seguir symlinks de forma que amplíe silenciosamente el alcance;
- resolver conflictos antes de publicar;
- no sobrescribir silenciosamente;
- limpiar solo temporales verificablemente propios.

## Excepciones aprobadas de alcance local

El Limpiador declara `scanLocalStorage` y puede **analizar** ubicaciones locales documentadas aunque no hayan sido seleccionadas una a una. Esa excepción no autoriza a modificar. Eliminar/mover exige `removeLocalItems` y la secuencia descubrimiento → análisis → plan visible → selección explícita → revalidación → ejecución. Si inventario o decisiones «Conservar» no pueden leerse de forma fiable, el plan se detiene en vez de asumir que esas protecciones no existen.

El Organizador mueve originales porque esa es su función explícita, siempre desde la carpeta escogida/arrastrada y después de planificar las operaciones.

## Historial, logs y ajustes

- Logs: diagnósticos mínimos; no URLs firmadas completas, headers, tokens, cookies, listas privadas o contenido sensible.
- Historial: estado, contadores y metadata operativa mínima; evitar rutas y contenido innecesarios. El Organizador conserva, solo en este Mac, las rutas necesarias para deshacer; no caducan y se retiran con «Borrar historial…» cuando ya no hay nada pendiente.
- Diario del Organizador: rutas e identidad de los archivos de una organización en curso o interrumpida. Se borra al terminar y nunca se copia en los registros de diagnóstico.
- Restauración: usa descriptores de carpeta sin seguir enlaces simbólicos y un cambio de nombre que no puede sobrescribir. En volúmenes que no lo admiten, como exFAT, comprueba antes que el sitio esté libre.
- Ajustes: preferencias técnicas y de UX, no secretos. Un valor ilegible se sustituye por el de fábrica al leerlo; no se borra ni bloquea los demás.
- Favoritos/presets: configuración reutilizable, no rutas privadas salvo una decisión específica y justificada.

## Bookmarks y acceso persistente

Los módulos que declaran `persistentFolderAccess` pueden conservar acceso a carpetas expresamente autorizadas según el mecanismo aprobado. Un fallo del entorno de bookmarks debe distinguirse de una ruta realmente ausente; no se debe ampliar acceso como workaround.

## Archivos comprimidos

Las importaciones deben impedir path traversal, rutas absolutas, colisiones normalizadas y expansiones inseguras. Para datasets grandes deben usarse límites y procesamiento incremental cuando proceda.

## Privacidad por módulo

- Organizador: local; mueve archivos elegidos, sin red.
- Descargador: red explícita; sesiones minimizadas y controladas.
- Analizador de chats: contenido local; no registrar mensajes.
- Conversor: local; salidas seguras y originales intactos.
- Comparador Instagram: procesa la exportación local, sin login ni scraping.
- Inspector: análisis/preview/edición local; OCR no entra en logs/informes como contenido textual.
- Limpiador: análisis local amplio pero conservador; eliminación siempre explícita/revalidada.

## Plataforma

La app usa Hardened Runtime. No está dentro de App Sandbox en 0.22.7.0; por ello las protecciones de alcance, validación, permisos internos y UI no pueden delegarse al sandbox.

## Estado de permisos tras la retirada

Desde el 23/10/2026 no se incluyen los proveedores de Servicios ni la declaración de captura de audio o el entitlement Audio Input exclusivos de las microutilidades. No hay taps de audio/eventos, atajos globales ni backend AX de esa familia. Se conservan Hardened Runtime y las protecciones de los módulos. No se modifican permisos TCC, registros de inicio de sesión o preferencias personales ya existentes en macOS.

## Automatización explícita del navegador

ZEUVE incluye `com.apple.security.automation.apple-events` y `NSAppleEventsUsageDescription` para leer únicamente la URL activa cuando el usuario pulsa el icono de ZEUVE. No se conceden permisos de macOS por código: denegación, revocación y timeout producen mensajes saneados. La solicitud se dirige al PID capturado y utiliza un `get` de URL sobre la pestaña activa de la primera ventana, sin scripts, DOM, capturas, portapapeles, otras pestañas ni cookies. La respuesta se valida y las lecturas canceladas se descartan. El análisis posterior conserva las políticas de red y sesiones del Descargador. No hay persistencia nueva de URLs ni ampliación de logs/historial. El inicio con macOS solo se registra mediante una acción expresa en Ajustes. [Contrato](../Modulos/Funcionales/DOWNLOADER_QUICK_ACCESS.md).

## Utilidades rápidas residentes — registro retirado

> Retirado del código el 23/10/2026 por decisión del usuario. Este apartado conserva el diseño y los límites del intento, no describe funciones actuales ni QA pendiente. Véase el [registro de retirada](../Historico/Implementacion/QUICK_UTILITIES_RETIREMENT_20261023.md).

Permisos TCC solicitados por utilidad y acción concreta: Accesibilidad para modificar eventos/AX, captura del audio del sistema para Process Taps. El atajo Carbon no implica registrar pulsaciones. No se solicita pantalla para una lista textual ni micrófono para el mezclador. Denegación/revocación detiene el servicio afectado y no impide usar los módulos independientes.

Entrada observa exclusivamente scroll y botones adicionales necesarios; el grabador de atajo es local y temporal. No hay keylogging ni persistencia de teclas, actividad o identificadores físicos del ratón. Los atajos emitidos llevan una marca propia y pares completos. Botones esenciales protegidos; acciones omitidas ante entrada segura. El índice global no se presenta como identidad física.

Audio no conserva PCM, conversaciones o grabaciones. Excluye ZEUVE y aplicaciones de llamada/entrada. Las rutas admitidas comprueban Float32 estéreo y salida sin streams de entrada; si faltan garantías rechazan antes de enrutar. Se destruyen taps, dispositivos agregados e IOProc propios al parar; los fallos de limpieza permanecen visibles. El diagnóstico de llamadas utiliza selección expresa, reproducción privada a ganancia 1 y propietarios separados del mezclador; conflictos de ganancia se rechazan sin modificar la otra utilidad. No se persiste ni se autoactiva la prueba. Conserva sólo RMS agregado del último callback y contadores en RAM, sin muestras, historial o logs. Cero RMS no permite inferir permiso revocado. Crear la ruta o comparar sus niveles internos no prueba que la salida física evite atenuación: la protección y su QA real continúan pendientes.

Los títulos de ventanas se usan sólo en memoria para seleccionar, no en perfiles ni logs. Los perfiles guardan geometría, aplicación y posiciones; tras reinicio la asociación debe ser explícita. La bandeja no persiste rutas ni copia originales. Servicios obtiene selección entregada por el host, sin portapapeles general ni campos protegidos; rechaza texto enriquecido. La publicación de archivos fija el directorio mediante descriptores, no sigue symlinks y exige creación exclusiva; limpia únicamente el temporal cuya identidad se verifica.

No hay nuevas dependencias externas, red, telemetría, driver o componente root en esta familia. [Contrato y límites](../Utilidades/QUICK_UTILITIES.md).
