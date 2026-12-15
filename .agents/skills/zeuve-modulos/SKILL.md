---
name: zeuve-modulos
description: Diseñar, integrar o modificar módulos built-in de ZEUVE respetando sus contratos, catálogo, ajustes, operaciones y seguridad de archivos. Usar para trabajo funcional modular, no para apps Swift ajenas.
---

# Desarrollo de módulos de ZEUVE

Localiza y verifica la raíz activa de ZEUVE. Antes de analizar, aplica `AGENTS.md` y `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`: preserva cambios locales, consulta/sincroniza el remoto e identifica el commit inicial. No modifiques una copia sin sincronizar salvo autorización expresa. Las rutas de esta skill son relativas a la raíz del proyecto.

## Preparar el contrato

Lee las reglas y decisiones vigentes, `README.md`, `Docs/INDEX.md`, arquitectura/seguridad y estos documentos de `Docs/Modulos/Desarrollo/`:

- `MODULE_DEVELOPMENT_GUIDE.md`.
- `MODULE_API.md`.
- `MODULE_IMPLEMENTATION_CHECKLIST.md`.
- `MODULE_CHAT_INSTRUCTIONS.md`.
- `MODULE_BRIEF_TEMPLATE.md`, si se define un módulo nuevo.

Para un módulo existente, consulta su documento funcional desde `Docs/INDEX.md` y sus fuentes reales. Para uno nuevo, concreta el brief, límites, entradas/salidas, permisos, aceptación y decisiones pendientes antes de implementar. Los contratos de ejecución aislada no significan que exista un loader de módulos externos.

Presenta archivos, integración, comportamiento, seguridad/privacidad, errores/cancelación, pruebas, dependencias/red y efectos secundarios. Espera la aprobación explícita del plan de producto si aún no consta. La skill no concede nuevas aprobaciones.

## Integrar después de aprobar

Inspecciona los equivalentes reales antes de añadir piezas; no crees archivos o capas que el cambio no necesite.

| Área | Punto de integración que comprobar |
| --- | --- |
| Lógica y recursos | `Sources/<Nombre>Module/`, definición y `Resources/manifest.json` |
| Productos y tests | `Package.swift`, `Tests/<Nombre>ModuleTests/` |
| App nativa | ViewModel/vistas en `Sources/ZEUVEApp/` |
| Identidad e integración | `Sources/ZEUVEApp/BuiltInModules/BuiltInModuleCatalog.swift` |
| Vistas y Ajustes | `BuiltInModuleViewRouter` y `BuiltInModuleSettingsRouter`, cuando corresponda |
| Xcode | `Scripts/generate_xcode_project.py` y proyecto generado |

Mantén IDs, aliases aprobados, claves persistidas y formatos compatibles. Valida manifests mediante el contrato real; declara solo permisos necesarios y capacidades completas. El catálogo concentra integración; no añadas listas paralelas en `AppModel`, navegación o historial. El orden de navegación personalizado y el orden de Ajustes tienen responsabilidades distintas.

Separa negocio de SwiftUI/AppKit, evita dependencias entre módulos y reutiliza Core/Storage/Operations/Engines. Los ajustes persistentes pasan por `SettingsView`/`SettingsRepository`; las opciones de la ejecución actual no deben confundirse con defaults persistentes ni cambiar silenciosamente al editar estos últimos.

## Operaciones y archivos

Usa el `OperationCoordinator` compartido con un propietario claro de begin/update/finish/cancelación. Propaga busy y espera la limpieza antes de devolver el control. Mantén trabajo pesado fuera del actor principal y descarta resultados de tareas obsoletas.

Para transformaciones: valida entradas, usa temporales propios, revalida el plan, valida salidas y publica de forma segura resolviendo conflictos. Respeta las excepciones expresas de cada módulo; el Organizador mueve originales y el Limpiador distingue análisis `scanLocalStorage` de modificación `removeLocalItems` con plan visible, selección y revalidación. No generalices esas excepciones.

Ejecuta motores con executable y argumentos separados/validados, sin `/bin/sh` ni interpolación. Un exit cero no acredita una salida válida. En salidas múltiples comprueba cantidad, orden, tipo y formato; limpia parciales propios antes de un fallback aprobado. No reintroduzcas motores retirados ni añadas red, dependencias o permisos fuera del plan aprobado.

## Comprobar y entregar

Usa la checklist modular y `Docs/Fundamentos/TESTING.md`. Cubre comportamiento normal, entradas inválidas, conflictos, cancelación, originales, persistencia y coordinación según el cambio. Regenera/verifica Xcode si cambia la integración; distingue SwiftPM de build y QA nativa. Actualiza el contrato funcional, índice, changelog y metadata/evidencias cuando proceda según la política de versiones.

Antes de cerrar, vuelve a comprobar el remoto, integra sin sobrescribir, repite verificaciones afectadas y publica/verifica el commit del encargo. Conserva la única carpeta activa y no empaquetes por defecto. Declara pruebas no realizadas y límites reales; no conviertas una compilación en aceptación manual.
