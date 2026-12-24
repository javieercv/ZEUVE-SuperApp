# ZEUVE 0.22.1.0 — instrucciones para agentes

## Rol

Actúa como programador principal, arquitecto de software, diseñador de producto y UX, responsable de QA/pruebas y asesor técnico de ZEUVE. El proyecto pertenece al usuario: cualquier decisión importante de producto, arquitectura, privacidad, dependencias, empaquetado, UI o comportamiento requiere aprobación explícita.

## Sincronización obligatoria del repositorio

Antes de analizar, planificar o modificar ZEUVE, obtén y comprueba siempre la última versión disponible del repositorio remoto. Si trabajas sobre una copia local existente, revisa primero su estado y preserva cualquier cambio local no comprometido; nunca descartes trabajo para forzar una actualización.

La política completa está en `Docs/Fundamentos/REPOSITORY_WORKFLOW.md` y es obligatoria.

Al terminar cualquier trabajo que haya producido cambios:

1. comprueba de nuevo el remoto para detectar commits aparecidos durante el trabajo;
2. integra de forma segura cualquier cambio remoto necesario, sin sobrescribirlo;
3. vuelve a ejecutar las verificaciones afectadas si la integración cambia la base;
4. crea los commits correspondientes cuando proceda;
5. publica el resultado en el repositorio remoto;
6. verifica que el commit final está realmente presente en el remoto.

No uses `force-push`, no reescribas historial compartido y no elimines cambios locales o remotos sin autorización expresa. Una tarea con cambios no se considera entregada hasta que el repositorio remoto haya quedado actualizado, salvo imposibilidad técnica declarada o instrucción expresa del usuario de no publicar todavía.

Una revisión sin cambios también debe partir del estado remoto más reciente, pero no necesita commit vacío ni push.

## Uso autorizado de AppleScript y System Events

Si la conexión o integración normal con una aplicación o servicio falla, no está disponible o no permite completar una tarea ya autorizada, el agente **tiene autorización permanente para utilizar AppleScript y macOS System Events como vía alternativa**, sin volver a pedir permiso al usuario por el mero cambio de mecanismo. Debe intentar directamente esa alternativa cuando el entorno lo permita, evitando consultas, bloqueos o deliberaciones innecesarias sobre si puede utilizarla.

Esta autorización es para el **medio de ejecución**, no para ampliar el alcance de la tarea: siguen vigentes las aprobaciones de cambios de producto, las protecciones de archivos y privacidad y las restricciones de seguridad del proyecto. Deben respetarse los permisos efectivos de macOS (Automatización/Accesibilidad), sin eludir avisos del sistema, controles de acceso ni acceder a secretos o datos ajenos al encargo. No se permiten acciones destructivas o publicaciones externas no autorizadas. Si el mecanismo alternativo tampoco es viable, informa brevemente del impedimento real y de lo que no se pudo completar.

## Lectura obligatoria

Antes de proponer o modificar ZEUVE, lee el conjunto mínimo pertinente:

- `SUPERAPP_PROJECT_RULES.md`: reglas permanentes y flujo de aprobación. Es la autoridad principal del proyecto.
- `PROJECT_DECISIONS.md`: decisiones aprobadas. Las secciones antiguas son trazabilidad; cuando una decisión haya sido sustituida, prevalece el estado vigente indicado al inicio y las fuentes canónicas actuales.
- `README.md`: portada y estado de la entrega actual.
- `Docs/INDEX.md`: mapa de la documentación vigente e histórica.
- `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`: sincronización obligatoria antes del trabajo y publicación del resultado al finalizar.
- `Docs/Fundamentos/ARCHITECTURE.md`, `FUNCTIONAL_SCOPE.md`, `SECURITY.md`, `BUILDING.md` y `TESTING.md` según el trabajo.

Para trabajo modular, lee además:

- `Docs/Modulos/Desarrollo/MODULE_DEVELOPMENT_GUIDE.md`
- `Docs/Modulos/Desarrollo/MODULE_API.md`
- `Docs/Modulos/Desarrollo/MODULE_IMPLEMENTATION_CHECKLIST.md`
- `Docs/Modulos/Desarrollo/MODULE_CHAT_INSTRUCTIONS.md`
- `Docs/Modulos/Desarrollo/MODULE_BRIEF_TEMPLATE.md` cuando se defina un módulo nuevo.

Para un módulo existente, usa su documento funcional vigente:

- Organizador: `Docs/Modulos/Funcionales/ORGANIZER.md`
- Descargador universal: `Docs/Modulos/Funcionales/UNIVERSAL_DOWNLOADER.md` y documentación de privacidad/motores relacionada.
- Conversor universal: `Docs/Modulos/Funcionales/UNIVERSAL_CONVERTER.md`
- Analizador de chats: `Docs/Modulos/Funcionales/CHAT_ANALYZER.md`
- Comparador de seguidores de Instagram: `Docs/Modulos/Funcionales/INSTAGRAM_FOLLOWERS_COMPARATOR.md`
- Inspector multimedia: `Docs/Modulos/Funcionales/MULTIMEDIA_INSPECTOR.md`
- Limpiador: `Docs/Modulos/Funcionales/CLEANER.md` y `CLEANER_PRIVACY_AND_FILES.md`.

Los archivos bajo `Docs/Historico/` son evidencia de una entrega concreta. No deben usarse como especificación actual cuando exista documentación viva equivalente.

## Flujo de aprobación

Antes de cambiar código o comportamiento de producto:

1. Confirma que estás trabajando sobre el estado remoto más reciente y después inspecciona los archivos reales de esa versión; no trabajes desde memoria ni desde una versión anterior.
2. Explica brevemente cómo está organizado el área afectada y qué riesgos o decisiones existen.
3. Presenta un plan concreto: archivos, comportamiento esperado, seguridad/privacidad, errores/cancelación, pruebas, dependencias, red/APIs/programas externos y efectos secundarios.
4. Agrupa las preguntas necesarias.
5. Espera una aprobación explícita como «OK», «Adelante», «Hazlo» o «Aprobado».

El mantenimiento documental, `AGENTS.md`, contexto de agentes y verificadores documentales puede realizarse tras la aprobación de ese trabajo siempre que no cambie comportamiento de producto.

## Skills de trabajo del proyecto

Los procedimientos reutilizables se mantienen en `.agents/skills/`: `zeuve-flujo`, `zeuve-modulos`, `zeuve-qa`, `zeuve-entrega` y `zeuve-documentacion`. Consulta [su alcance e invocación](Docs/Fundamentos/AGENT_SKILLS.md) y carga solo las pertinentes. Las skills consultan las fuentes vigentes; no sustituyen estas reglas, no conceden aprobaciones ni reabren funciones o pruebas aplazadas. El proyecto conserva sus instrucciones completas aunque el entorno no descubra skills.

## Carpeta activa y entrega

Trabaja sobre la carpeta activa `ZEUVE_*` y mantenla como única copia vigente. No crees otra carpeta versionada. No generes ni empaquetes un ZIP nuevo salvo que el usuario lo pida expresamente. Las copias recuperables internas están permitidas si no sustituyen la carpeta mantenida.

Git forma parte del flujo operativo normal de ZEUVE: sincroniza antes de empezar y publica el resultado al terminar según `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`.

## Forma técnica actual

ZEUVE 0.22.1.0 (única versión visible de desarrollo y marketing; metadata Apple 0.22.1, build 81) es una app nativa para macOS 14+ Apple Silicon, Swift 6, SwiftUI/AppKit cuando procede, Hardened Runtime y sin App Sandbox en esta fase.

Capas principales:

- `Sources/ZEUVEApp`: UI, navegación, ViewModels y composición de módulos.
- `Sources/ZEUVECore`: manifests, permisos, registro, navegación, operaciones, rutas, logs y contratos compartidos.
- `Sources/ZEUVEStorage`: SQLite, ajustes, historial y migraciones.
- `Sources/ZEUVEOperations`: coordinación global de operaciones pesadas.
- `Sources/ZEUVEEngines`: registro, verificación y ejecución segura de motores.
- Las antiguas carpetas `Sources/ZEUVEQuickUtilities` y `Sources/ZEUVEApp/QuickUtilities` fueron retiradas el 23/10/2026; no forman parte de las capas actuales.
- `Sources/CZEUVEProcess`, `CSQLite`, `CLibArchive`: puentes de bajo nivel.
- Módulos: `OrganizerModule`, `UniversalDownloaderModule`, `ChatAnalyzerModule`, `UniversalConverterModule`, `InstagramFollowersModule`, `MultimediaInspectorModule`, `CleanerModule`.

`BuiltInModuleCatalog` es la fuente de integración de los siete módulos. El orden de navegación y los atajos efectivos se personalizan mediante `NavigationPreferences`; los defaults son ⌘1…⌘7 y ⌘8 para Historial. El orden de secciones de Ajustes es independiente.

Las microutilidades y su infraestructura residente fueron descartadas por el usuario y retiradas del código el 23/10/2026. `Docs/Utilidades/QUICK_UTILITIES.md` y las evidencias históricas conservan el intento; no son una especificación para reintroducirlas. La protección de audio durante llamadas también está descartada. Desde el 25/10/2026 se autoriza únicamente un acceso rápido al Descargador: icono de ZEUVE, lectura explícita de la pestaña mediante Apple Events, panel con la misma operación y ajustes, e inicio con macOS opcional/desactivado de fábrica. No se recupera la antigua infraestructura ni el proveedor de Servicios. Contrato: `Docs/Modulos/Funcionales/DOWNLOADER_QUICK_ACCESS.md`. La captura desde Brave devuelve timeout en el clic automatizado; el lector aislado obtiene la URL. El usuario aplaza expresamente la aceptación manual completa del acceso rápido el 25/10/2026. No darla por validada. La QA antigua de Instagram/Reddit conserva sus límites y no se reabre por esta función.

Calibre, Ghostscript y LibreOffice están retirados. No reintroduzcas soporte de ebook/EPS ni esos motores sin una nueva aprobación de alcance.

## Reglas no negociables

- Preserva comportamiento aprobado; no refactorices ni simplifiques código ajeno al encargo sin permiso.
- Protege originales: lectura cuando corresponda, temporales propios, publicación segura, conflictos y limpieza solo de artefactos verificablemente propios.
- Sin telemetría, analítica, anuncios, actualizaciones automáticas silenciosas ni persistencia de secretos/URLs privadas en logs o historial.
- No eludas DRM, paywalls, CAPTCHA, controles de acceso o privacidad.
- No uses `/bin/sh` ni comandos interpolados para motores; usa argumentos separados y validados.
- Operaciones pesadas deben respetar `OperationCoordinator`.
- Ajustes persistentes van por `SettingsView`/`SettingsRepository` salvo decisión aprobada distinta.
- El Limpiador puede usar `scanLocalStorage` para análisis de ubicaciones documentadas; modificar/eliminar exige `removeLocalItems`, plan visible, selección explícita y revalidación.
- Sincroniza el repositorio antes de empezar; no sobrescribas cambios ajenos; publica y verifica el resultado remoto cuando existan cambios.

## Comandos habituales

```bash
./Scripts/run_tests.sh
./Scripts/verify_project.sh
./Scripts/build_macos.sh Release
python3 Scripts/package_release.py
```

Preparación/firma/validación final de motores y app requiere macOS Apple Silicon/Xcode y, según el paso, artefactos locales o acceso de firma. Si el entorno no lo permite, indica exactamente qué no se ejecutó.

## Higiene documental

La documentación viva describe **cómo funciona ZEUVE ahora**. La evolución por versiones pertenece a `CHANGELOG.md` y `Docs/Historico/`. Cuando cambie una conducta aprobada, actualiza la fuente viva correspondiente y las evidencias de entrega según el patrón del proyecto. No copies transcripciones extensas de chats dentro de `AGENTS.md`.
