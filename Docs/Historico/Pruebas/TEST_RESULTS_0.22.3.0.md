# Pruebas — ZEUVE 0.22.3.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega.

## Procedencia de los motores

- yt-dlp y Deno: SHA-256 iguales a los publicados en sus entregas oficiales de GitHub; firmas originales conservadas.
- FFmpeg: SHA-256 fijado y firma PGP oficial del código fuente comprobada. Codificadores externos con las mismas huellas que antes.
- gallery-dl e Instaloader: versiones fijadas de PyPI, empaquetadas en este Mac.
- `prepare_engines_macos.sh` completó la preparación de principio a fin. Después se reconstruyeron los dos motores sociales con su script oficial para incluir la corrección del ayudante de Instagram.

## Verificación automática

- Swift: 311 XCTest y 209 Swift Testing superadas, cero fallos. Se omiten una medición opcional de rendimiento y cinco pruebas nativas que requieren fixtures.
  - **Corrección (0.22.5.0):** las 209 de Swift Testing incluían esas cinco omitidas; las superadas fueron 204.
- Python: 142 pruebas, cero fallos.
- Los 14 verificadores de `Scripts/verify`: correctos.
- `verify_engines_macos.sh`, `build_macos.sh Release` y `verify_app_macos.sh`: correctos. Motores empaquetados, Hardened Runtime, firma y metadata 0.22.3/build 83 verificados.

## Motores anteriores frente a nuevos

- 34 conversiones y operaciones de FFmpeg (vídeo, audio, imagen, subtítulos, carátulas, adjuntos y metadatos): las 34 equivalentes; en 33 el contenido decodificado es idéntico y en la restante, subtítulos ASS, coincide el tamaño.
- Pruebas nativas opcionales de audio y edición multimedia: superadas con ambos conjuntos. Las seis de texto no pueden ejecutarse con ninguno porque Pandoc no está incluido.

Enlaces públicos sin sesión, con los servicios de producción:

| Contenido | Motores anteriores | Motores nuevos |
| --- | --- | --- |
| YouTube, tres vídeos | Analizados; uno descargado | Igual |
| TikTok, un vídeo | Descargado | Igual |
| X, una imagen | Descargada | Igual |
| Instagram, una publicación | Sin resultado en ese intento | Descargada |
| Instagram, un perfil público | Muestra de 4 elementos | Publicaciones reales, con carruseles y «Cargar más» |
| Vimeo, un vídeo con DRM | Rechazado | Rechazado |

Con el ayudante sin adaptar, el motor nuevo de Instagram fallaba en perfiles públicos sin sesión. Se corrigió y se añadió una prueba de regresión.

## Comprobaciones en la app Release

Con ajustes aislados: vídeo público descargado en MP4 y en MP3, conversión de un MP4 ficticio a MKV con el original intacto y perfil público de Instagram con 24 elementos.

## Límites

- No se han probado sesiones ni contenido privado: Stories, destacadas y perfiles con sesión de Instagram quedan sin comprobar con los motores nuevos.
- Las webs pueden cambiar o limitar peticiones; estos resultados corresponden a la fecha indicada.
- El análisis del perfil de Instagram tardó unos 41 s en la app para 24 elementos.
- El reconocimiento de subtítulos de imagen (OCR) no se ha probado con un archivo real.
- La interfaz se comprobó mediante accesibilidad, sin capturas. La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
