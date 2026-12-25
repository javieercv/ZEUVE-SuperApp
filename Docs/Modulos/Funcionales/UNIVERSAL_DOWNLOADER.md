# Descargador universal 0.7.13 — ZEUVE 0.24.0.0

## Identidad

- Identificador: `com.zeuve.universal-downloader`.
- Identificador heredado reconocido: `com.zeuve.youtube-downloader`.
- Tecnología: Swift 6 con motores locales incluidos u opcionales.
- Versión mínima declarada en el manifest: ZEUVE 0.10.4.

## Acceso desde la barra de menús

El icono de ZEUVE permite analizar la pestaña activa de un navegador compatible y seleccionar/configurar la descarga desde una ventana rápida ampliable. Comparte el catálogo, las opciones y la operación con la ventana principal. No instala una extensión ni amplía la detección de vídeos respecto a los motores actuales. [Uso, navegadores, permisos y límites](DOWNLOADER_QUICK_ACCESS.md).

## Progreso y nombre de los archivos

La descarga muestra fase y porcentaje cuando el servidor informa del tamaño. El nombre previsto reproduce las reglas del motor (`DownloadExpectedFilename`, que debe mantenerse alineado con `YTDLPDownloadCommandBuilder.outputTemplate`). Puede variar si ya existe un archivo igual, si el servicio cambia el título entre el análisis y la descarga o si falta la fecha o el canal. El resultado enumera los archivos guardados.

## Errores, espacio y cancelación

- El contenido eliminado, no disponible o no encontrado tiene un mensaje propio, distinto del bloqueo regional, la sesión necesaria y el contenido privado.
- Si el disco se llena, la operación se detiene sin reintentos ni motor de respaldo, limpia sus temporales y marca los elementos restantes como no intentados.
- Cancelar interrumpe también las descargas directas, que quedan como canceladas.

## Organización interna 0.7.9

El target vigente es `UniversalDownloaderModule` y la UI vive en `Sources/ZEUVEApp/UniversalDownloader`. La organización vigente diferencia explícitamente:

- coordinación universal de análisis y descarga;
- lógica específica de plataforma bajo `Platforms` únicamente cuando existe una responsabilidad propia;
- lógica específica de motor bajo `Engines/YTDLP`, `Engines/GalleryDL`, `Engines/Instaloader` y `Engines/DirectHTTP`;
- servicios comunes de publicación, archivos, validación, almacenamiento y descubrimiento;
- modelos universales separados de los modelos de formato/progreso propios de yt-dlp.

`YouTubeURLCanonicalizer` y la política pública de clientes de YouTube conservan su nombre porque son realmente específicos de la plataforma. Los builders, parsers, formatos, caché y fragmentación que pertenecen a yt-dlp utilizan nombres `YTDLP*`.

Los identificadores y claves persistentes legacy no se renombran. `UniversalDownloaderStorageKeys.Legacy` documenta y conserva `youtube.defaultSettings`, `youtube.defaultAdvancedMode`, `youtubeDownloader.presets` y `youtubeDownloader.outputFolderBookmark`. El historial continúa aceptando `com.zeuve.youtube-downloader`.

Este cambio es estructural: para una misma entrada, configuración y entorno deben mantenerse la misma selección de motores, argumentos, fallbacks, resultados, publicación, historial y comportamiento visible.

## Estrategia multimotor

El módulo no obliga a utilizar un único extractor. `UniversalEngineRouter` elige una estrategia según la plataforma:

- `yt-dlp`: plataformas de vídeo y audio, enlaces directos, colecciones y numerosos sitios compatibles.
- `gallery-dl`: fotografías, galerías, carruseles y redes sociales orientadas a imágenes.
- `instaloader-zeuve`: resolución directa y catálogo progresivo de Instagram.
- extractor HTML de ZEUVE: archivos directos, reproductores y manifiestos encontrados en páginas concretas.
- FFmpeg/FFprobe: unión, remultiplexado y validación multimedia.
- navegador opcional: reservado como compatibilidad futura; en 0.7.9 no existe una opción funcional de instalación/activación ni participa en el routing porque el contrato ejecutable anterior estaba incompleto. Ajustes conserva únicamente una sección informativa heredada sobre esta posibilidad.

El orden puede usar motores de respaldo aprobados. No se rastrea un sitio completo desde una página genérica.

### Contrato de éxito y fallback

Un motor no se considera correcto solo por terminar con código cero. Antes de publicar, ZEUVE exige archivos candidatos no vacíos y válidos para el tipo anunciado. En contenidos compuestos también comprueba que estén presentes todos los elementos esperados y conserva su orden.

Si un intento falla, queda vacío o produce un conjunto incompleto, sus temporales se eliminan antes de ejecutar el siguiente motor. Las salidas de dos estrategias no se mezclan para aparentar un éxito completo. Cuando sea seguro continuar, un fallo aislado se informa como parcial sin detener los demás elementos del lote.


## Motores de Instagram

`gallery-dl` e `instaloader-zeuve` son obligatorios en la aplicación compilada. La compilación se detiene si faltan, son obsoletos o no coinciden con el manifiesto. Su preparación sigue siendo una acción explícita del desarrollador y nunca ocurre en segundo plano.

## Robustecimiento del ciclo de operación

El ViewModel conserva una tarea propietaria para análisis/descarga y otra independiente para la importación expresa de sesión de Instagram. Una importación de sesión no puede sustituir la referencia de una operación activa. La descarga normal y la descarga tras confirmar un reemplazo convergen en el mismo ejecutor, por lo que comparten progreso, errores, cancelación, publicación e historial.

La finalización espera `OperationCoordinator.finish()` antes de devolver la interfaz a estado disponible. Los procesos externos quedan además ligados a la cancelación de la `Task` Swift propietaria mediante `ExternalProcessRunner`, que termina el grupo POSIX completo con la política ya aprobada. La detección de posibles duplicados mantiene incrementalmente sus firmas en lugar de volver a recorrer todos los análisis anteriores.

## Plataformas específicas

La versión inicial incluye estrategias específicas para YouTube, Instagram, TikTok, Pinterest, X/Twitter, Facebook, Reddit, Twitch, Vimeo, Dailymotion, SoundCloud, Tumblr, Threads, Snapchat público y EroMe.

Instagram admite perfiles completos. En el resto de redes se exige el enlace concreto de la publicación, vídeo, foto, álbum o contenido. EroMe solo acepta enlaces concretos.

La compatibilidad efectiva depende de que la plataforma continúe exponiendo el contenido y de los motores fijados. No se promete compatibilidad permanente con cualquier página de Internet.

## TikTok y descargas sociales 0.6.7

- Los enlaces concretos `/video/` y `/photo/` se clasifican directamente como vídeo o galería y usan `gallery-dl` como motor principal.
- El análisis interpreta el protocolo vigente de `gallery-dl 1.32.23` y conserva compatibilidad con el protocolo anterior.
- La descarga parte otra vez de la URL pública estable y selecciona el elemento por su posición. Así el motor puede renovar URLs firmadas y probar sus rutas alternativas ante un HTTP 403.
- Una ejecución no se considera correcta hasta que el espacio temporal contiene al menos un archivo candidato. Un código de salida cero con resultado vacío se trata como fallo.
- Si `gallery-dl` falla, termina vacío o produce contenido inválido, ZEUVE limpia el espacio temporal y reintenta únicamente ese TikTok con el `yt-dlp` incluido y la misma URL pública estable. El respaldo debe terminar correctamente y producir archivos antes de publicar.
- Si ambos motores fallan, la operación queda marcada como fallo total, no publica restos parciales y muestra una referencia técnica saneada con acceso a los registros.
- El contenido se guarda en su formato original y se valida con FFprobe; no se recodifica.
- Las URLs firmadas, cookies y cabeceras de sesión permanecen fuera del historial, los metadatos, los registros y el ZIP del proyecto.

## YouTube público sin sesión 0.6.5

- Los vídeos públicos de YouTube se analizan y descargan sin cookies, cuenta ni sesión del navegador.
- ZEUVE no fija clientes de YouTube: usa los predeterminados del yt-dlp incluido, que se mantienen con el propio motor. La cadena fija anterior dejó de funcionar y se retiró en ZEUVE 0.22.1.0.
- Análisis y descarga utilizan la misma política. Durante la descarga se vuelve a resolver la URL estable de YouTube y no se reutiliza una URL `googlevideo` firmada que pueda haber caducado o devolver HTTP 403.
- Un HTTP 403 o la ausencia de un PO token no se presentan por sí solos como una exigencia de iniciar sesión. ZEUVE informa de un rechazo temporal o de que no existe un formato público compatible.
- Las sesiones continúan disponibles únicamente como una opción expresa para contenido que realmente esté protegido por edad, cuenta o permisos. Un `cookies.txt` seleccionado conserva prioridad sobre la importación temporal del navegador.

## Resultados, selección y errores

El catálogo distingue recursos independientes y variantes del mismo vídeo. Las variantes conocidas de X, incluidas las resueltas como genéricas por otro motor, se agrupan por identificador del recurso y se conserva la referencia de mayor resolución; elementos distintos de una publicación no se agrupan por título o duración. Los resultados genéricos de EroMe se complementan con imágenes originales de grupos multimedia del álbum, sin recoger avatares ni posters de vídeo.

La selección de gallery-dl conserva un ordinal del motor independiente del número visible. Al descargar aplica un filtro de identidad del recurso y limita la salida a una coincidencia; una identidad que no se pueda verificar no permite sustituir el elemento por otro. El nombre usa la extensión real del motor. Subtítulos y metadatos son auxiliares, no contenido primario ni criterio de éxito.

El tipo de yt-dlp se conserva desde los codecs anunciados: un MP4 con solo audio se clasifica como Audio. En TikTok, si gallery-dl anuncia MP3 pero FFprobe verifica audio MP4/M4A, se corrige a `.m4a` únicamente dentro del temporal propio, sin recodificar ni cambiar los bytes; imágenes y vídeo no se reclasifican como audio.

Tumblr puede recuperar los bloques de la publicación concreta desde el estado JSON de su página pública cuando los motores no la resuelven. Selecciona la imagen de mayor resolución disponible de cada bloque, en orden; excluye avatar, recomendaciones y otras publicaciones. No añade una API, credenciales, rastreo ni solicitudes fuera del flujo HTML ya previsto. El MIME de la respuesta determina la extensión efectiva.

Antes de publicar se valida formato y pistas reales de audio/vídeo con FFprobe y las firmas de imágenes. Una imagen renombrada a MP3 se rechaza; un MP4 con solo audio sigue siendo válido para audio. Un JSON de análisis vacío no detiene un fallback permitido. Las referencias explícitas de playlists planas siguen resolviéndose durante la descarga.

Las peticiones de análisis usan el tiempo configurado de red (20 s de fábrica). Instagram, TikTok, X, Tumblr, Threads, Snapchat, EroMe y Reddit tienen un presupuesto total de 120 s por acción/página. Al agotarlo se cancelan los procesos; los recursos válidos ya emitidos se conservan como catálogo parcial, con aviso. Este presupuesto no limita descargas ni playlists de otros servicios.

Tumblr admite publicaciones concretas con ID numérico, incluidas /blog/ID, /post/ID e /image/ID; rechaza perfiles y rutas de navegación. Threads mantiene motores genéricos: reconocer su dominio no garantiza compatibilidad con cualquier publicación.

## Instagram

Se puede introducir:

- `@usuario` o un nombre de usuario, seleccionando Instagram;
- enlace de perfil;
- publicación, fotografía, carrusel, vídeo o reel;
- story activa;
- historia destacada o elemento individual compatible.

El perfil se cataloga progresivamente. Puede mostrar publicaciones, fotos, vídeos, reels, stories activas, highlights y foto de perfil actual. No incluye publicaciones etiquetadas ni directos.

Las publicaciones y Reels directos públicos se resuelven primero con `instaloader-zeuve 4.16.1-zeuve.1`, sin cookies. El adaptador devuelve cada foto o vídeo del sidecar como un elemento independiente, conservando orden, tipo y formato. Si no puede resolverlo, ZEUVE continúa anónimamente con `gallery-dl`, `yt-dlp` y el descubrimiento genérico aprobado. Esta ruta conserva prioridad aunque exista una sesión guardada. Solo una señal explícita de contenido privado permite repetir con una sesión ya autorizada.

Los enlaces concretos de Stories y Destacadas se encaminan a gallery-dl con una sesión aportada expresamente; sin ella se muestra el panel de autenticación. No se envían como shortcodes de publicaciones al comando direct. Cada Story/Destacada conserva su necesidad de sesión al pasar a la descarga, incluso si el perfil es público.

Redirecciones al inicio de sesión, respuestas 401, 403 o 429, límites temporales y mensajes ambiguos como `login required` no demuestran por sí solos que el contenido sea privado. No autorizan a adjuntar una sesión a una petición que todavía pueda resolverse públicamente.

El panel de sesión es opcional y accesible para perfiles y análisis no disponibles; no afirma que un bloqueo remoto pruebe privacidad. El mensaje de filtros solo aparece si existen recursos ocultos. Se muestran las secciones fallidas y el carácter parcial de un respaldo limitado a publicaciones. El adaptador emite los elementos de la página progresivamente; cambiar a un cliente anónimo limpia su estado de sesión validada. Una validación bloqueada no prueba caducidad de cookies.

Los archivos Netscape aceptan caducidad vacía para cookies de sesión, equivalente a 0 internamente. Acceso imposible, formato inválido y ausencia de cookies tienen errores distintos. Los originales seleccionados no se modifican.

## Perfiles por plataforma 0.7.9

«Por defecto de la plataforma» se resuelve para cada elemento, no para el lote completo. Todos los perfiles incorporados son editables desde Ajustes y pueden restaurarse individualmente o en conjunto. En 0.7.9, sus valores de fábrica son los mismos para todas las plataformas, incluido YouTube:

- contenido: «Original sin convertir»;
- calidad: mejor disponible;
- contenedor: automático, sin forzar conversión.

Por ello un lote mixto conserva, siempre que el origen y el motor lo permitan, JPEG, WebP, MP4, audio u otros formatos originales sin extracción automática de audio ni recodificación. Las opciones manuales «Vídeo», «Solo audio» y «Original» siguen disponibles y prevalecen cuando se seleccionan.

Las instalaciones procedentes de un esquema anterior migran únicamente el perfil de YouTube que coincida exactamente con el antiguo valor de fábrica MP3 320 kb/s. Cualquier personalización real del usuario se conserva.

La decisión utiliza la plataforma real detectada. Elegir una etiqueta genérica como «Página web» no transforma un enlace reconocido de Instagram o YouTube ni altera silenciosamente su política automática.

Cada operación conserva una instantánea de los ajustes ya resueltos para sus elementos. Editar un perfil después de preparar o iniciar una descarga no altera silenciosamente esa operación.

### Plataformas personalizadas

El usuario puede añadir una regla a partir de un enlace de ejemplo o un dominio. ZEUVE normaliza y guarda únicamente el host; descarta esquema, puerto, credenciales, ruta, consulta y fragmento. La regla puede aplicarse al dominio exacto o también a sus subdominios, y puede desactivarse sin eliminarla.

La comparación utiliza el origen estable de la página analizada, no una URL efímera del CDN. Si coinciden varias reglas gana el host más específico. El orden de prioridad es:

1. modo elegido manualmente para la operación;
2. regla personalizada por dominio;
3. perfil editable de la plataforma incorporada;
4. perfil genérico de página web;
5. valor de fábrica como recuperación defensiva.

Las reglas personalizadas configuran contenido, formato, calidad, nombres, conflictos, listas, metadatos, archivos auxiliares, subtítulos y procedencia cuando el motor y el tipo de contenido lo permiten. No almacenan sesiones, cookies, credenciales, proxy, carpeta de salida ni selecciones exactas de pistas. Crear una regla tampoco añade compatibilidad a una web que los motores no puedan resolver.

### Preset «Mejor calidad compatible»

Este preset utiliza «Original sin convertir» para cualquier plataforma: conserva fotografías, vídeos, audio y elementos de carruseles en el formato entregado por el origen, sin extracción automática de audio, recodificación ni contenedor forzado. Los presets 1080p, 720p y vídeo con subtítulos continúan siendo específicamente de vídeo.

Las instalaciones que todavía guardaban la copia incluida anterior en modo Vídeo la migran selectivamente al esquema 3. No se sustituye la lista completa ni se modifican presets personales con una configuración diferenciada.

La interfaz permite:

- cuadrícula o lista;
- tamaño de miniaturas;
- secciones visibles;
- número inicial y tamaño de cada carga adicional;
- selección individual o masiva;
- seleccionar solo contenido nuevo;
- carpetas por plataforma, perfil, sección, highlight o publicación múltiple.

## Perfiles privados y sesiones

ZEUVE no intenta saltar la privacidad. Si el perfil es privado o Instagram exige autenticación, el usuario debe proporcionar una sesión que ya tenga acceso mediante:

- cabecera `Cookie:` pegada;
- contenido de `cookies.txt`;
- archivo Netscape seleccionado;
- importación expresa desde Safari, Chrome, Firefox, Brave, Edge, Arc, Chromium, Opera o Vivaldi.

La sesión es temporal por defecto. Si el usuario activa «Recordar», se guarda en el Llavero de macOS. Nunca se solicita la contraseña de Instagram. Las sesiones no se escriben en logs, historial, presets, metadatos ni diagnósticos. Una sesión solo se aplica a un elemento cuya consulta haya necesitado autenticación; no se adjunta a descargas públicas.

En las descargas directas, el texto de sesión de Instagram solo se envía a elementos de Instagram, por HTTPS y a `instagram.com` o sus subdominios. Las cookies de archivo se recalculan por dominio, ruta y seguridad en cada redirección. Las credenciales aportadas por un motor solo valen para el origen exacto del archivo y nunca acompañan a una redirección a otro origen o a HTTP.

La restauración global de Ajustes > General elimina del Llavero cualquier sesión de Instagram recordada y olvida la carpeta de salida persistida del Descargador. Conserva los presets y las reglas personalizadas por dominio, y no borra historial ni archivos descargados.

## Fotos de perfil

La foto actual se presenta en la mayor resolución accesible al extractor. Opcionalmente:

- ZEUVE puede conservar un historial local cuando detecta cambios después de una descarga autorizada;
- el usuario puede iniciar una búsqueda retrospectiva en Wayback Machine y otras fuentes públicas compatibles.

La búsqueda histórica no garantiza resultados. Solo se presentan imágenes que puedan recuperarse y asociarse a una captura; una página archivada sin imagen no se muestra como foto válida.

## Contenido adulto

«Permitir contenido para adultos» está desactivado por defecto. Si el dominio o la plataforma se clasifican como adultos:

- se bloquea el análisis antes de cargar miniaturas;
- se explica que debe activarse la opción en Ajustes > Descargador universal > Contenido;
- se ofrece abrir Ajustes;
- no se guardan cookies ni datos del contenido bloqueado.

La lista local cubre dominios conocidos y admite dominios adicionales configurados por el usuario. Ningún clasificador puede detectar de forma perfecta todas las páginas genéricas.

## Directos, DRM y acceso

No se descargan directos activos ni programados de ninguna plataforma. Una repetición publicada como vídeo normal puede tratarse como contenido ordinario.

ZEUVE no evita DRM, pagos, CAPTCHA ni controles de acceso. Solo utiliza contenido que la URL o la sesión autorizada ya pueden visualizar.

## Descarga y publicación

Las fotografías y archivos directos se descargan por streaming a temporales privados, sin recodificación. Se conserva la extensión real cuando puede determinarse. Las imágenes se validan por firma y los vídeos o audios con FFprobe antes de publicarse.

Las operaciones:

- no sobrescriben por defecto;
- publican mediante movimiento atómico cuando es posible;
- no publican `.part`;
- limpian únicamente temporales pertenecientes a la operación;
- continúan con el resto del lote cuando un elemento falla de forma aislada;
- muestran progreso real o indeterminado y resumen final.

## Metadatos

Opcionalmente se puede guardar descripción y un JSON sanitario con identificador, tipo, plataforma y metadatos disponibles. Se excluyen claves de cookies, sesiones, tokens, autorización, contraseñas, secretos, proxy y cabeceras.

## Motores externos

Ajustes > Descargador universal > Motores permite instalar desde un archivo local una versión estable o experimental en:

`~/Library/Application Support/ZEUVE/Engines/`

La versión incluida dentro de la aplicación no se modifica. Puede restaurarse en cualquier momento. Toda sustitución, incluso estable, muestra una advertencia; las versiones experimentales añaden una advertencia reforzada.

## Perfiles públicos de Instagram sin sesión 0.6.4

- Los perfiles públicos se analizan sin exigir una sesión: publicaciones, reels y foto de perfil continúan disponibles cuando los motores pueden consultarlos públicamente.
- Stories y Destacadas se omiten cuando no existe una sesión validada y se muestran como secciones no disponibles; no bloquean ni deshabilitan el resto del perfil.
- Una respuesta ambigua, un límite temporal o un endpoint que pida inicio de sesión no convierten el perfil en privado ni abren automáticamente la tarjeta obligatoria de autenticación.
- Si una sesión aportada es inválida, ZEUVE vuelve a intentar el perfil de forma anónima antes de declarar la consulta no disponible.
- `gallery-dl` continúa como respaldo público cuando `instaloader-zeuve` no resuelve el perfil.
- `instaloader-zeuve 4.16.1-zeuve.1` añade la resolución directa anónima de publicaciones, Reels y sidecars completos sobre Instaloader 4.16.1.
- La sesión sigue siendo obligatoria para perfiles privados sin acceso, stories, destacadas y enlaces concretos que Instagram proteja expresamente.
- Los registros indican solo si se aportó y validó una sesión, el motor, el fallback y las secciones restringidas; nunca guardan cookies, tokens ni el usuario de la cuenta iniciada.

## Elementos ya descargados

El historial anota como descargados solo los elementos publicados de verdad, también si la operación se cancela a medias. Los registros anteriores a 0.7.11 con fallos u omisiones no se tienen en cuenta, porque no distinguían cuáles se publicaron. «Ya descargado» sigue siendo una sugerencia y nunca impide descargar.

## Persistencia secundaria del historial

El resultado de una descarga tiene prioridad sobre su entrada de historial. Si los archivos se descargan y publican correctamente pero falla únicamente la escritura en SQLite, la descarga sigue considerándose correcta y la interfaz muestra un aviso. El log asociado conserva solo el tipo técnico del error. No se añaden URLs, rutas, cookies, sesiones ni otros datos privados para diagnosticar ese fallo. El bookmark de salida usa la infraestructura común de `ZEUVECore`, manteniendo sin cambios las claves actual y legacy del Descargador.

## Organización de la vista — Fase 4

`UniversalDownloaderView.swift` conserva la composición principal de la herramienta y la tarjeta de ajustes se aloja en `Sources/ZEUVEApp/UniversalDownloader/Views/UniversalDownloaderSettingsCard.swift`. La extracción mantiene exactamente las opciones, textos, bindings, modos simple/avanzado y política de red/acceso ya aprobados; no crea una pantalla ni una configuración nueva.

`UniversalDownloaderViewModel` y `UniversalDownloadAnalysisService` se revisaron durante el saneamiento. Se mantienen como coordinadores porque su estado/tareas y su routing respectivamente forman ciclos cohesivos; no se dividen por un límite arbitrario de líneas ni se altera el orden de motores o fallbacks.

## Documentación relacionada

- [Privacidad y red](UNIVERSAL_DOWNLOADER_PRIVACY_AND_NETWORK.md)
- [Motores](../../Motores/UNIVERSAL_DOWNLOADER_ENGINES.md)
- [Empaquetado de motores](../../Motores/UNIVERSAL_DOWNLOADER_ENGINE_PACKAGING.md)
- [Gestión y overrides](../../Motores/ENGINE_MANAGEMENT.md)

El control «Recordar en el Llavero» del panel persiste la misma preferencia centralizada que Ajustes y conserva también una sesión ya importada cuando se activa después de importarla. El adaptador de Instagram sustituye cookies anónimas sin dominio antes de cargar las cookies de Instagram y sincroniza CSRF; no envía dos sessionid por la importación ni acepta dominios ajenos. Un rechazo remoto no acredita sesión inválida ni perfil inexistente.

### Resolución de perfiles y Threads

Con sesión validada, el adaptador busca una coincidencia exacta de usuario y obtiene metadata mediante la consulta GraphQL ya incluida en Instaloader; valida de nuevo usuario e ID. Sin sesión mantiene la resolución pública y, si falla, inspecciona el encabezado de la página ordinaria. Canonical y tipo de perfil deben coincidir. Un avatar recuperado de esa página se ofrece como elemento independiente y el catálogo se declara parcial; no confirma privacidad, publicaciones, Reels ni disponibilidad de paginación.

La sesión se presenta plegada como «Sesión de Instagram (opcional)» en perfiles o consultas bloqueadas que no exigen autenticación confirmada. Stories/Destacadas concretas y contenido protegido mantienen el panel desplegado. La biografía y las advertencias únicas se conservan conjuntamente.

Sin sesión, el catálogo consulta primero la página pública del perfil y sus publicaciones. Instagram puede ocultar la biografía o el número total de publicaciones: esos datos se consideran desconocidos y no detienen el análisis.

Si falla la consulta pública del perfil o del feed sin recursos de publicaciones, el respaldo anónimo puede consultar la inserción pública del perfil (`/USUARIO/embed/`). Solo decodifica el contexto de ese perfil y valida usuario, ID cuando está disponible, enlace y propietario público de cada publicación. No ejecuta scripts ni consulta visores terceros. Extrae fotos con extensión real y resolución disponible. Para los vídeos/Reels de esa misma muestra, reutiliza la consulta anónima de publicación concreta ya incluida en Instaloader (`PolarisPostRootQuery`), con código, ID, usuario y propietario exactos; los hijos del carrusel deben coincidir por ID y posición. Elige la versión de reproducción disponible de mayor resolución y conserva todos los ordinales. Las miniaturas nunca sustituyen a un vídeo. No se aplica a perfiles privados ni a operaciones con sesión aportada.

Ese resultado se identifica como `instagram-public-embed` y se declara parcial, con el número de publicaciones expuestas y advertencia específica solo si quedan vídeos/Reels sin resolver. «Cargar más» recorre únicamente las posiciones verificadas de la muestra finita; nunca usa el contador global del perfil para fabricar páginas. Los fallos de reproducción no desplazan los ordinales de paginación ni hacen saltarse fotos, y los vídeos de ventanas anteriores no se vuelven a consultar. La resolución de reproducción usa como máximo una consulta por post, con timeout de hasta 10 s y ventana opcional de 50 s dentro del presupuesto de análisis existente. Se detiene tras rechazo 401/403/429, desafío o timeout y conserva las fotos. Después de obtener la muestra no se repite el feed con gallery-dl. Si no existe un contexto válido, se conserva el encabezado/avatar o el diagnóstico de acceso existente. Timeout, cancelación y descarga segura mantienen el contrato vigente.

Las destacadas conservan sus elementos GraphQL cuando la metadata móvil auxiliar omite precisamente esa colección, sin repetir tras un rechazo HTTP. Los recursos mantienen títulos de colección para las carpetas. Stories y destacadas se acotan a la ventana solicitada más un elemento para decidir «Cargar más».

Threads usa la inserción pública del mismo código únicamente tras HTML ordinario sin recursos. La inserción se consulta anónimamente, valida el enlace del post y limita el análisis al primer contenedor de publicación y su región multimedia. Avatares, respuestas y enlaces adjuntos quedan fuera. Se conserva el orden de imágenes y vídeos, su extensión y las validaciones de descarga existentes. Los bloqueos y la cancelación no se convierten en éxito.

## Protección de presets y temporales

Un conjunto de presets ilegible o de un esquema más nuevo se copia a un respaldo de los ajustes antes de sustituirlo, con aviso. Si la lectura falla, los cambios de presets quedan bloqueados hasta que funcione o se restauren los de fábrica. Al abrir se borran las carpetas temporales de descarga propias con más de 24 horas; las ajenas o sin marcador válido no se tocan.
