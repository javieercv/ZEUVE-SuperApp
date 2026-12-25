# Implementación — ZEUVE 0.22.7.0

Fecha: 25/12/2026. Base remota verificada: `42ba8e3efe488859288cb46f70945d023808d8e5`.

## Alcance

Exactitud del Analizador de chats y análisis que no se detienen por un caso aislado en el Conversor y el Organizador. Programado y revisado por Claude, porque Codex había agotado su límite de uso.

## Cambios

- **Fechas** (`ChatNumericDates`): una pasada previa cuenta las fechas que solo admiten una lectura y se detiene al reunir 16 unánimes. Se validan día y mes, incluidos los años bisiestos.
- **Avisos de WhatsApp** (`WhatsAppSystemNotice`): frases inequívocas en español e inglés; las más corrientes solo valen junto a la marca invisible con la que WhatsApp señala sus avisos.
- **Fuentes idénticas**: huella SHA-256 del texto, solo cuando hay más de una fuente comparable.
- **Resultados de chats**: los bloques vacíos distinguen entre estar calculando y no tener datos.
- **Conversor**: `ConverterSafePath.isInside` resuelve la parte existente de la ruta. El método anterior del sistema no resolvía nada si el archivo final aún no existía: rechazaba carpetas enlazadas válidas y no detectaba enlaces interiores hacia fuera. El motivo por el que no hay vista previa se muestra en su sección.
- **Organizador**: una subcarpeta ilegible se añade a los omitidos y se avisa.

[Pruebas y límites](../Pruebas/TEST_RESULTS_0.22.7.0.md).
