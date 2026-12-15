# Contexto operativo para agentes — ZEUVE 0.22.0.0

Este documento es un mapa rápido. No sustituye a `SUPERAPP_PROJECT_RULES.md`, `PROJECT_DECISIONS.md` ni a la documentación funcional concreta.

## Sincronización del repositorio

Antes de analizar o modificar ZEUVE, obtén y comprueba siempre la última versión disponible del repositorio remoto. Si existe una copia local, revisa primero su estado y preserva cualquier cambio no comprometido; no descartes trabajo para forzar una actualización.

Al terminar una tarea con cambios, comprueba otra vez el remoto, integra de forma segura cualquier cambio nuevo que corresponda, ejecuta de nuevo las verificaciones afectadas, publica los cambios y confirma que el commit final está realmente presente en el repositorio.

No uses `force-push`, no reescribas historial compartido y no sobrescribas cambios ajenos. La política completa y obligatoria está en `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`.

## Fuentes canónicas

1. `SUPERAPP_PROJECT_RULES.md`: reglas permanentes y aprobaciones.
2. `PROJECT_DECISIONS.md`: decisiones aprobadas y su trazabilidad.
3. `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`: sincronización obligatoria del repositorio antes y después del trabajo.
4. `Docs/Fundamentos/`: arquitectura, alcance, seguridad, build y pruebas actuales.
5. `Docs/Modulos/Funcionales/`: comportamiento vigente de cada módulo.
6. `Docs/Motores/` y `Resources/Engines/engines.json`: motores y empaquetado.
7. `Docs/Historico/`: evidencia de versiones anteriores; no es especificación vigente.

Los procedimientos reutilizables se mantienen dentro del proyecto en `.agents/skills/`; su [mapa de uso](AGENT_SKILLS.md) explica flujo, módulos, QA, entrega y documentación. Son una ayuda opcional para aplicar las fuentes anteriores, no una dependencia externa ni una sustitución de las reglas. No debe suponerse que recursos ajenos al repositorio están disponibles.

## Estado de producto

- ZEUVE: `0.22.0.0`.
- Versión visible de desarrollo y marketing: `0.22.0.0`; metadata Apple: `0.22.0`.
- Build: `80`.
- Plataforma: macOS 14+ Apple Silicon.
- Swift 6; SwiftUI + AppKit; Hardened Runtime; sin App Sandbox en esta fase.

## Módulos built-in

| ID | Versión | Atajo por defecto |
| --- | --- | --- |
| `com.zeuve.organizer` | 0.1.5 | ⌘1 |
| `com.zeuve.universal-downloader` | 0.7.8 | ⌘2 |
| `com.zeuve.chat-analyzer` | 0.1.6 | ⌘3 |
| `com.zeuve.universal-converter` | 0.3.2 | ⌘4 |
| `com.zeuve.instagram-followers` | 0.1.0 | ⌘5 |
| `com.zeuve.multimedia-inspector` | 0.7.5 | ⌘6 |
| `com.zeuve.cleaner` | 0.1.4 | ⌘7 |

Historial usa ⌘8 por defecto. `BuiltInModuleCatalog` conserva IDs/defaults; `NavigationPreferences` determina orden y atajos efectivos personalizados.

## Fronteras importantes

- No hay carga dinámica de módulos externos implementada.
- Los módulos no deben depender entre sí; comparten capacidades mediante Core/Storage/Operations/Engines.
- `SettingsRepository` centraliza preferencias persistentes; `GlobalHistoryService`/repositorios de historial evitan almacenar contenido privado innecesario.
- `OperationCoordinator` es la autoridad para una operación pesada principal.
- Motores se ejecutan por `ExternalProcessRunner`, sin shell interpolado.
- FFprobe compartido vive en `ZEUVEEngines`; módulos multimedia no deben duplicar un ejecutor inseguro.
- Calibre, Ghostscript y LibreOffice están retirados.

## Cómo leer el histórico

Una frase de un `IMPLEMENTATION_REPORT_*`, `DELIVERY_*` o `TEST_RESULTS_*` describe esa entrega, no necesariamente el presente. Si contradice una fuente viva o el código actual, conserva el documento histórico y corrige la documentación viva; no reescribas el pasado para que parezca actual.

## Familia residente retirada

El usuario descarta las microutilidades el 23/10/2026. Se retiran su código, target, pruebas exclusivas, infraestructura residente, barra de menús, inicio con macOS, Servicios y permisos exclusivos de audio. La app recupera `WindowGroup` y `Settings`, con almacenamiento/coordinador propios en `AppModel`. Las mejoras independientes de firma/compilación y cancelación se conservan. Las claves de preferencias antiguas quedan sin consumidores; no se borran datos personales.

[Utilidades rápidas](../Utilidades/QUICK_UTILITIES.md) conserva el diseño intentado y sus límites, incluidas las pruebas de audio que no llegaron a aceptarse. No reactivar ese trabajo ni interpretar sus pendientes como alcance vigente. [Registro de retirada](../Historico/Implementacion/QUICK_UTILITIES_RETIREMENT_20261023.md). La antigua ronda de QA del Descargador conserva sus límites.

## Entrada rápida vigente

El usuario autoriza el 25/10/2026 un acceso rápido al Descargador mediante icono de ZEUVE en la barra de menús. `Sources/ZEUVEApp/DownloaderQuickAccess` contiene lectura explícita por Apple Events, panel ampliable, ajustes y ciclo de vida. Comparte la vista/ViewModel/operación actuales; ninguna segunda cola ni monitor de navegación. Inicio con macOS opcional, nunca registrado al arrancar. Único entitlement nuevo: Automatización, concedida por el usuario en macOS. No reintroducir la familia retirada, una extensión ni motores/endpoints nuevos. [Contrato](../Modulos/Funcionales/DOWNLOADER_QUICK_ACCESS.md).

La entrega 0.22.0.0 queda en validación manual: el clic automatizado desde Brave agotó la espera, aunque el lector aislado obtuvo la URL. El usuario ha aplazado expresamente la prueba real del clic y la descarga; no interpretar builds/tests automáticos como aceptación de ese recorrido.
