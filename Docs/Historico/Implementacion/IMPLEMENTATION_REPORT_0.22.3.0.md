# Implementación — ZEUVE 0.22.3.0

Fecha: 25/12/2026. Base remota verificada: `62c4e7c8659d3d4cd248064ba7af549526884b1e`.

## Alcance

Actualización de los motores incluidos, con el plan presentado y la aplicación directa autorizada por el usuario. Cambios realizados y revisados por el mismo agente, sin revisión independiente.

| Motor | Antes | Ahora |
| --- | --- | --- |
| yt-dlp | 2026.08.19 | 2026.12.12 |
| Deno | 2.9.0 | 2.9.10 |
| FFmpeg y FFprobe | 8.1.2 | 8.1.4 |
| gallery-dl | 1.32.9 | 1.32.23 |
| instaloader-zeuve | 4.15.3-zeuve.7 | 4.16.1-zeuve.1 |

## Cambios

- **Motores** (`Resources/Engines`): binarios, `engines.json` y avisos de terceros regenerados. Opus, LAME, x264 y libwebp conservan sus versiones, igual que las opciones de compilación de FFmpeg.
- **Preparación** (`prepare_engines_macos.sh`): versiones y SHA-256 nuevos; yt-dlp y Deno se obtienen de sus publicaciones oficiales en GitHub; Pandoc se omite si su ZIP no está en la caché local; se retira la entrada vacía del navegador auxiliar; corregidos una variable usada antes de definirse y el permiso de ejecución de `static_pkg_config.py`, que impedían completar la preparación.
- **Ayudante de Instagram** (`instagram_catalog.py`): versión nueva y una corrección de compatibilidad. Instaloader 4.16 resuelve los perfiles públicos sin sesión, pero no siempre entrega la biografía o el número de publicaciones; esos datos se tratan ahora como desconocidos en lugar de cerrar el ayudante. El respaldo público anterior se conserva.
- **Verificadores y pruebas**: versiones y procedencias actualizadas.

FFmpeg permanece en la rama 8.1 porque la 9 elimina la opción `-vsync`, que ZEUVE utiliza; ese salto necesita su propia adaptación. Sin cambios de interfaz, permisos, ajustes, datos ni versiones de módulos.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.3.0.md).
