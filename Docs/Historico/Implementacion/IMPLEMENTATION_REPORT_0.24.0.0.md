# Implementación — ZEUVE 0.24.0.0

Fecha: 25/12/2026. Base remota verificada: `07ab6d20e2eb630d02bd6cc510931774dbbd2f4e`.

Programado por Codex y revisado por Claude, que simplificó la parte de vídeos y añadió la limpieza de temporales.

- **Presets** (`UniversalDownloadPresetService`): `loadWithWarning()` informa de qué ha ocurrido; `SettingsRepository.copyRawValueIfAbsent` guarda el valor original sin decodificarlo.
- **Procedencia** (`DownloadOriginFileReplacement`): la sustitución restaura el original si falla. Si ni eso es posible, el elemento figura como fallido y pide repetir la descarga. Un fallo al limpiar temporales es un aviso, no un segundo resultado.
- **Temporales** (`DownloadWorkspace.cleanAbandoned`): la detección existía, pero nada la usaba.
- **Vista previa de vídeo** (`MultimediaVideoPreviewService`): cada fotograma llegaba en su propia tarea, sin orden garantizado. En pausa solo se entrega el primero y, al reproducir, uno atrasado ya no sustituye a otro posterior. El fallo era anterior a esta entrega.
- **Ejecutor de procesos** (`ExternalProcessRunner`): la espera al proceso y la lectura de sus tuberías usan hilos propios en lugar de los compartidos de Swift, que podían agotarse. Además, una cancelación que llega tarde ya no puede alcanzar al proceso siguiente; esta parte es preventiva, deducida al leer el código y no reproducida. Ambos comportamientos eran anteriores a esta entrega.
- **Concurrencia**: 22 tipos pasan a `Sendable` comprobado por el compilador y `AudioLoudnessTimelineAccumulator` deja de declararlo.
- **Documentación**: README con la entrega actual y la anterior; fuera las versiones caducadas de los títulos vigentes.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.24.0.0.md).
