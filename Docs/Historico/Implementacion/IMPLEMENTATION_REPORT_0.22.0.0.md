# Implementación — ZEUVE 0.22.0.0

Fecha: 25/10/2026. Base remota verificada: `bc23addafdceedacc9731b79226a22326528517d`; copia local inicialmente limpia.

## Alcance aprobado

Acceso rápido al Descargador mediante icono de ZEUVE, lectura expresa de la URL de la pestaña y ventana ampliable con las mismas opciones. El usuario aprueba «haz lo que has dicho». La variante recomendada utiliza los motores existentes, sin extensión ni observación continua, disponible tras cerrar ventanas y con inicio con macOS opcional/desactivado de fábrica.

## Integración

- `Sources/ZEUVEApp/DownloaderQuickAccess`: política de navegador/URL/admisión, lectura Apple Events en actor, controlador del icono/panel, ajustes y vista rápida.
- `ZEUVEApp.swift`/`AppModel.swift`: propiedad del arranque en el ciclo de app, un ViewModel/coordinador compartido y cierre completo.
- `UniversalDownloaderView.swift`/`UniversalDownloaderViewModel.swift`: presentación rápida de la misma UI y entrada desde navegador protegida frente a operación activa; un solo presentador de avisos/resultados.
- `SettingsView`: icono e inicio de sesión en General; almacenamiento central y estado efectivo del sistema.
- Recursos/generador/build: explicación de Automatización y entitlement Apple Events exclusivo, comprobados sobre el bundle/firma.
- Tests nativos de contratos y políticas; documentación viva y de entrega actualizada.

No cambian motores, endpoints, compatibilidad de plataformas ni versiones de módulos. El cambio de función de aplicación incrementa MINOR a 0.22.0.0, build 80. Apple conserva 0.22.0 y revisión 0. No se crea ZIP ni otra carpeta versionada.

## Protecciones

Consulta nativa de una propiedad URL sobre la pestaña activa de la primera ventana del PID capturado. Sin scripts/shell/DOM/cookies/portapapeles; espera acotada fuera de MainActor. Validación de URL y descarte de resultados cancelados. Catálogo previo conservado hasta sustitución expresa. La descarga reutiliza seguridad de archivos, conflictos, temporales, validación, progreso y cancelación vigentes. La antigua familia residente sigue retirada.

Resultados de ejecución y límites: [pruebas](../Pruebas/TEST_RESULTS_0.22.0.0.md). Contrato vivo: [acceso rápido](../../Modulos/Funcionales/DOWNLOADER_QUICK_ACCESS.md).
