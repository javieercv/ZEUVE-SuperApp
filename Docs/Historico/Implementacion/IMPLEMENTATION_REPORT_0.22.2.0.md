# Implementación — ZEUVE 0.22.2.0

Fecha: 25/12/2026. Base remota verificada: `aaf4add0cdd984f7dc3842734749ea7f176fca95`.

## Alcance aprobado

Seis correcciones de estabilidad y la mejora de la marcha atrás del Organizador, aprobadas por el usuario con un plan previo. Programadas por Codex y revisadas por el agente principal. Sin mejoras adicionales.

## Cambios

- **Organizador con muchos archivos** (`OrganizerViewModel`, `OrganizerPlanView`, `OrganizerView`, `OrganizerModels`): progreso agrupado; carpetas pendientes consultadas una vez; resumen, grupos y búsqueda fuera del hilo principal; lista virtual de altura fija que solo construye las filas visibles. La primera solución, una lista perezosa, abortaba al saltar por 60.000 filas en la app real y se sustituyó antes de entregar.
- **Mayúsculas** (`OrganizerPlanner`): las colisiones se detectan según el volumen; si no se puede saber, se considera que no distingue mayúsculas.
- **Marcha atrás** (`OrganizerExecutor`): cada movimiento se registra al realizarse y se informa de los archivos que no se hayan podido devolver. Los registros no incluyen rutas ni nombres.
- **Salida** (`ZEUVEApp`, `AppModel`, `OperationCoordinator`, `CleanerViewModel`, `UniversalDownloaderViewModel`): confirmación con una operación activa, rechazo de operaciones nuevas durante el cierre y espera a la limpieza de cada módulo.
- **Conversor e Inspector** (servicios de ejecución, edición, adjuntos y carátulas): la operación se libera si no se puede crear el espacio temporal.
- **Limpiador** (`CleanerExecutionService`): las aplicaciones abiertas se consultan justo antes de retirar cada elemento; si la aplicación se omite al desinstalar, también sus asociados.
- **Analizador de chats** (`WhatsAppImporter`): memoria liberada por bloques en TXT y ZIP, y expresiones regulares reutilizadas con los mismos patrones.

Versiones: Organizador 0.1.7, Analizador de chats 0.1.8, Conversor 0.3.3, Inspector 0.7.6, Limpiador 0.1.6; metadata Apple 0.22.2, revisión 0/build 82. Sin dependencias, motores, permisos, servicios ni migraciones nuevos.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.2.0.md).
