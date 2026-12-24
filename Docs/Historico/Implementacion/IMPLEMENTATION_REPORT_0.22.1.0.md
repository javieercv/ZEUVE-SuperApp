# Implementación — ZEUVE 0.22.1.0

Fecha: 24/12/2026. Base remota verificada: `5591197d01d87f4b75be57d2c2e1d2616ed6c2aa`.

## Alcance aprobado

Cinco correcciones, aprobadas por el usuario con un plan previo. Programadas por Codex y revisadas por el agente principal. Sin mejoras adicionales.

## Cambios

- **YouTube sin sesión** (`YTDLPCommandBuilder`): se elimina la cadena fija `web_embedded,web_safari`; análisis y descarga usan los clientes predeterminados del yt-dlp incluido. La URL estable se sigue resolviendo de nuevo al descargar.
- **Credenciales en descargas directas** (`DirectHTTPDownloadService`, `UniversalDownloadService`): una política única decide las cabeceras de cada petición y de cada redirección. La sesión de Instagram exige elemento de Instagram, HTTPS y dominio propio; las credenciales de un motor exigen el origen exacto; las cookies de archivo se filtran por dominio, ruta y seguridad. La sesión de red no guarda cookies ni credenciales.
- **App Groups compartidos** (`CleanerAssociationService`, `CleanerUninstallAnalyzer`): se cuentan todas las aplicaciones conocidas y no ausentes, sin duplicar copias del mismo Bundle ID, con un orden estable. La carpeta compartida se muestra, se explica y no se puede seleccionar.
- **Ubicaciones protegidas** (`OrganizerPlanner`): `/Users`, raíces personales y `~/Library`, con excepción de iCloud Drive y otras nubes. Comparación por componentes, sin mayúsculas y con enlaces simbólicos resueltos.
- **Temporales de chats** (`ChatAnalyzerStorage`, `ChatAnalyzerService`, `ChatAnalyzerViewModel`): el cierre cancela, espera y elimina. Un bloqueo exclusivo del sistema distingue las carpetas en uso de los restos de un cierre inesperado.

Versiones: Organizador 0.1.6, Descargador 0.7.9, Analizador de chats 0.1.7, Limpiador 0.1.5; metadata Apple 0.22.1, revisión 0/build 81. Sin dependencias, motores, permisos, servicios ni migraciones nuevos.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.1.0.md).
