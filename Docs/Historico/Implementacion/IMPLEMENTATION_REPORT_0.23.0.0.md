# Implementación — ZEUVE 0.23.0.0

Fecha: 25/12/2026. Base remota verificada: `2d4ca30afd727e161fb452affd9198f65afb4249`.

## Alcance

Accesibilidad, textos y ventana pequeña en toda la app, y presentación del Descargador, el Limpiador y el Conversor. Programado y revisado por Claude, porque Codex había agotado su límite de uso.

## Cambios

- **Colores** (`ZEUVEColors`): seis colores de texto adaptados a cada tema. Se midió el dibujo real de los del sistema sobre fondo claro: gris 3,1:1, gris suave 1,7:1, verde y naranja 2:1. La lista seleccionable de participantes conserva los del sistema, que se adaptan a la fila activa.
- **Nombres accesibles** en casillas, selectores y botones de icono.
- **Recuentos** (`SpanishCount`): singular y plural en un solo sitio.
- **Orden de módulos**: botones Subir y Bajar en Ajustes.
- **Ventana pequeña**: ancho y dos líneas en la barra lateral; el Limpiador ocupa siempre toda el área, por lo que su cabecera no se mueve.
- **Porcentaje del Descargador**: `--print` activa el modo silencioso del motor y ocultaba el progreso. Se añade `--progress`.
- **Nombre previsto** (`DownloadExpectedFilename`): antes usaba el identificador interno y otras sustituciones de caracteres.
- **Limpiador**: orden inicial con lo marcado primero, filtro, y separación de aplicaciones de macOS o internas. El análisis sigue usando el inventario completo para relacionar residuos.
- **Conversor**: `ConversionPlan.sharedWarnings` separa los avisos compartidos de los propios.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.23.0.0.md).
