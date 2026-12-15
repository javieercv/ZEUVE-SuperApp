---
name: zeuve-documentacion
description: Mantener documentación viva, decisiones, contexto de agentes y skills de ZEUVE sin confundir especificación actual e histórico. Usar para documentación y continuidad de este proyecto.
---

# Documentación y continuidad de ZEUVE

Localiza la raíz activa verificada de ZEUVE. Antes de analizar, lee `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`, revisa estado local, preserva cambios, consulta/sincroniza el remoto e identifica el SHA inicial. Si no puedes sincronizar, declara el impedimento y no modifiques sin autorización expresa para trabajar sobre esa copia.

Lee `AGENTS.md`, `SUPERAPP_PROJECT_RULES.md`, el estado vigente de `PROJECT_DECISIONS.md`, `README.md` y `Docs/INDEX.md`. Inspecciona el código/documentos reales relativos al encargo, no una versión recordada. Todas las rutas de esta skill parten de la raíz del proyecto.

## Elegir la fuente que corresponde

| Información | Fuente mantenida |
| --- | --- |
| Reglas y aprobación | `SUPERAPP_PROJECT_RULES.md` |
| Decisiones y sustituciones | `PROJECT_DECISIONS.md` |
| Instrucciones operativas de agentes | `AGENTS.md`, `Docs/Fundamentos/CODEX_CONTEXT.md` |
| Estado público y mapa | `README.md`, `Docs/INDEX.md` |
| Arquitectura, seguridad, build, pruebas y Git | `Docs/Fundamentos/` |
| Desarrollo y contrato de módulos | `Docs/Modulos/Desarrollo/` |
| Comportamiento vigente de una herramienta | `Docs/Modulos/Funcionales/` |
| Motores y su instantánea real | `Docs/Motores/`, `Resources/Engines/engines.json` |
| Evolución y evidencia de una entrega | `CHANGELOG.md`, `Docs/Historico/` |
| Procedimientos reutilizables para agentes | `.agents/skills/`, índice en `Docs/Fundamentos/AGENT_SKILLS.md` |

La documentación viva explica cómo funciona el proyecto ahora. Conserva el histórico como evidencia de su momento; no lo reescribas para aparentar pruebas posteriores. Marca decisiones sustituidas de forma inequívoca y sigue la vigente, sin rescatar funciones descartadas ni pendientes de QA que el usuario haya excluido.

Si código y documentación discrepan, comprueba los contratos y decisiones actuales. Corrige una descripción inequívocamente obsoleta dentro del mantenimiento autorizado; si resolver la discrepancia exige elegir comportamiento, plantea la decisión y espera aprobación antes de cambiar producto. Una tarea documental no autoriza código funcional, UI, dependencias, permisos ni cambios de versión de la app.

## Editar con alcance claro

Modifica la fuente canónica y los enlaces/resúmenes que dependan de ella. Evita copiar especificaciones extensas a `AGENTS.md`, skills o informes. No acumules transcripciones de chats. Mantén las nuevas fuentes vivas enlazadas desde `Docs/INDEX.md`; usa enlaces locales relativos y comprueba que sus destinos existen.

Si el encargo incluye skills, conserva un procedimiento breve por responsabilidad, descripciones de activación específicas de ZEUVE y consulta diferida de las fuentes canónicas. No fijes versiones, cifras de QA, rutas personales ni permisos históricos como reglas permanentes. Las skills facilitan aplicar las reglas actuales; no las sustituyen ni conceden aprobaciones. Mantén sus metadatos de interfaz coherentes y comprueba el formato con el validador de skills disponible.

Registra el mantenimiento en el changelog sin atribuirlo a una entrega antigua. No incrementes versión/build por una edición exclusivamente documental. Añade evidencia nueva bajo `Docs/Historico/` cuando el trabajo la requiera y enlázala sin alterar la evidencia anterior.

## Validar y cerrar

Ejecuta `python3 Scripts/verify/documentation.py` y `python3 Scripts/validate_module_docs.py` para comprobar enlaces, mapa, reglas, manifests y coherencia documental. Añade otras verificaciones solo si los archivos afectados lo requieren. Si falla una comprobación, investiga si el fallo pertenece al cambio o ya existía; no debilites el verificador para aprobar la edición.

Antes de entregar, vuelve a consultar el remoto, integra sin sobrescribir y repite verificaciones afectadas. Revisa el diff, crea el commit documental, publica y verifica su presencia remota salvo instrucción expresa de no publicar. Informa qué fuentes se actualizaron, pruebas y limitaciones, versión sin cambio cuando corresponda y commit final. Una revisión sin modificaciones no requiere commit vacío.
