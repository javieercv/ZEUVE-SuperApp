# Implementación — ZEUVE 0.22.6.0

Fecha: 25/12/2026. Base remota verificada: `e365d79a6de029639162ebab4a66f7f932c52b3e`.

## Alcance

Resultados veraces en todos los módulos y publicación segura de archivos. Programado y revisado por Claude, porque Codex había agotado su límite de uso.

## Cambios

- **Regla común** (`OperationOutcome`): decide estado y texto a partir de correctos, omitidos, fallidos y sin procesar. La usan los módulos y `GlobalHistoryView`. Los resúmenes guardados por versiones anteriores se rehacen una vez.
- **Temporales** (`PublicationTemporaryRegistry`): anotación bloqueada por operación antes de crear cada temporal; limpieza al abrir.
- **Limpiador**: cuentas de lo no procesado al limpiar y restaurar; análisis de desinstalación fuera del hilo principal, cancelable y visible en el coordinador; tamaño de archivos sueltos; discos desconectados.
- **Conversor** (`ConverterSafeReplacement`): sustitución de archivos y carpetas con la versión anterior localizable.
- **Inspector**: estado del lote según sus resultados.
- **Descargador**: identificadores publicados en el historial; proxy en Instagram, descargas directas, análisis de páginas y archivo histórico (`DownloadSessionProxy`). macOS no pide credenciales al proxy en HTTP sin cifrar, así que en ese caso se envían en la petición dirigida al proxy.
- **Recuperación del Organizador**: el aviso ya no espera al diagnóstico de motores y la revisión vuelve a mirar el disco. Ambos ajustes salen de recorrer la app de 0.22.5.0.
- **Chats y Organizador**: los fallos y las cancelaciones quedan anotados o se avisa de que no se pudieron anotar.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.6.0.md).
