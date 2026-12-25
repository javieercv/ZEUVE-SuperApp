# Implementación — ZEUVE 0.22.4.0

Fecha: 25/12/2026. Base remota verificada: `3241f77038d23ff016f08d7e196e12a8b15df79b`.

## Alcance

Ocho correcciones del Descargador, los ajustes y la firma, con el plan aprobado por el usuario. Codex programó los cambios; Claude revisó el código, aplicó ajustes menores y realizó las comprobaciones.

## Cambios

- **Proxy** (`DownloadPathValidator`, `DownloadProxyConfiguration`): dirección y puerto obligatorios, validados antes de resolver motores o conectar. yt-dlp y gallery-dl reciben la configuración en un archivo 0600 dentro de un directorio 0700 propio, eliminado al terminar, fallar o cancelar. Los restos de un cierre inesperado se retiran pasadas 24 horas, sin afectar a operaciones vivas.
- **Lectura de páginas** (`LimitedHTTPDataReader`): decide con las cabeceras y lee por bloques con un máximo de 16 MB. También la utiliza la búsqueda histórica de fotos de perfil.
- **Mensajes** (`DownloadErrorClassifier`): categorías propias para contenido no disponible y disco lleno, conservando la prioridad del bloqueo regional, la sesión y el contenido privado.
- **Disco lleno** (`UniversalDownloadService`): detiene la operación sin reintentos ni respaldos, limpia los temporales y marca los elementos restantes como no intentados. Cubre la descarga, los metadatos, la publicación y la creación del espacio temporal.
- **Cancelación** (`DirectHTTPDownloadService`, `UniversalDownloadService`): interrumpe la transferencia directa y la registra como cancelada.
- **Ajustes** (`SettingsRepository`): lectura recuperable para el tema, la navegación, el Descargador y el Conversor. El valor ilegible no se borra ni se sobrescribe al leerlo.
- **Firma** (`generate_xcode_project.py`, `build_macos.sh`): Release no incorpora autorizaciones de depuración y la compilación lo comprueba.

Descargador 0.7.10 y Conversor 0.3.4. Sin dependencias, motores, permisos, servicios ni migraciones nuevos.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.4.0.md).
