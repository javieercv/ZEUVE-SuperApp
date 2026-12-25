# Implementación — ZEUVE 0.22.5.0

Fecha: 25/12/2026. Base remota verificada: `4884272b7f65ae921d4c63fcb971181c69059d82`.

## Alcance

Recuperación de organizaciones interrumpidas, Deshacer reintentable e historial ligero, con el plan por fases aprobado por el usuario. Codex programó el almacenamiento y el motor de restauración hasta agotar su límite de uso; Claude revisó y corrigió ese trabajo y completó la interfaz, las pruebas y la documentación.

## Cambios

- **Diario** (`OrganizerJournalRepository`, migración 4): el plan completo se guarda de forma duradera antes de mover. El historial y el borrado del diario comparten transacción. Un bloqueo por operación evita que dos instancias actúen sobre la misma.
- **Restauración** (`OrganizerRestorationEngine`): un único motor para la marcha atrás, Deshacer y la recuperación. Trabaja con descriptores de carpeta sin seguir enlaces y con un cambio de nombre que no sobrescribe; en volúmenes que no lo admiten comprueba antes que el sitio esté libre. Solo elimina carpetas vacías que creó la propia operación.
- **Recuperación** (`OrganizerRecoveryService`): detecta operaciones abandonadas, restaura lo verificable o las pasa al Historial sin mover nada.
- **Deshacer** (`OrganizerHistoryService`): guarda el resultado de cada archivo; los conflictos, permisos y discos desconectados permiten reintentar.
- **Historial** (`HistoryRepository`, `GlobalHistoryView`): el listado lee un resumen guardado aparte; los registros antiguos lo reciben la primera vez que se consultan. Deshacer actúa por identificador, pide confirmación y muestra el resultado. Nuevo botón para borrar lo resuelto.
- **Salida** (`ZEUVEApp`): el aviso distingue entre deshacer una organización y restaurar desde el Limpiador.
- **Pruebas**: proceso auxiliar que se mata de verdad, flujo completo con el ViewModel real, vídeo público de YouTube con motor simulado y `Scripts/test_report.py`. El arnés de salida usa ahora el bucle de eventos de una aplicación y responde una vez a cada alerta; conserva todas sus comprobaciones y ya no depende de la pantalla desbloqueada.

Organizador 0.1.8. Sin dependencias, motores, permisos ni servicios nuevos.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.5.0.md).
