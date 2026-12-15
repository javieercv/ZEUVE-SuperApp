# Skills de trabajo de ZEUVE

Las skills de `.agents/skills/` convierten procedimientos recurrentes del proyecto en instrucciones reutilizables para agentes. Se mantienen en el mismo repositorio y consultan las fuentes canónicas vigentes; no sustituyen las reglas, las decisiones aprobadas ni el código real.

## Qué skill utilizar

| Skill | Cuándo usarla | Ejemplo de petición |
| --- | --- | --- |
| [zeuve-flujo](../../.agents/skills/zeuve-flujo/SKILL.md) | Inicio, análisis, alcance, plan y aprobación de trabajo | «Usa $zeuve-flujo para preparar esta corrección» |
| [zeuve-modulos](../../.agents/skills/zeuve-modulos/SKILL.md) | Definición, integración y modificación de módulos built-in | «Usa $zeuve-modulos para diseñar el módulo que hemos descrito» |
| [zeuve-qa](../../.agents/skills/zeuve-qa/SKILL.md) | Pruebas, regresiones, aceptación y registro de evidencia | «Usa $zeuve-qa para comprobar la cancelación del Conversor» |
| [zeuve-entrega](../../.agents/skills/zeuve-entrega/SKILL.md) | Versionado, verificación, build cuando proceda y cierre remoto | «Usa $zeuve-entrega para cerrar el trabajo aprobado» |
| [zeuve-documentacion](../../.agents/skills/zeuve-documentacion/SKILL.md) | Fuentes vivas, decisiones, contexto de agentes y skills | «Usa $zeuve-documentacion para actualizar el contrato vigente» |

Pueden aplicarse en una misma tarea cuando sus responsabilidades sean pertinentes. No es necesario cargar todas: las reglas de `AGENTS.md` y del flujo de repositorio se aplican aunque no se invoque ninguna skill.

## Descubrimiento y ubicación

Cada carpeta contiene `SKILL.md` y `agents/openai.yaml`, con nombre visible, descripción y ejemplo de invocación. Se mantiene la selección automática por defecto; también pueden invocarse expresamente con `$zeuve-flujo`, por ejemplo.

Las instalaciones de Codex que descubren skills del proyecto pueden leer `.agents/skills/` directamente. Para instalaciones que las descubren desde `~/.codex/skills/`, pueden usarse enlaces simbólicos a las mismas carpetas. Estos enlaces son configuración local del agente y no se versionan. No deben reemplazar skills ajenas ni crear copias divergentes del contenido. Tras crearlas, una sesión nueva puede ser necesaria para renovar el catálogo de skills.

Las skills se ejecutan sobre la carpeta activa de ZEUVE, no sobre su directorio de instalación. Localizan la raíz por Git y comprueban los archivos identificativos. No contienen rutas personales, números de versión ni totales de QA fijados como estado permanente. Si se mueve el checkout, deben actualizarse los enlaces locales que apuntaban a su ubicación anterior.

## Fuentes y autorizaciones

- [Reglas permanentes](../../SUPERAPP_PROJECT_RULES.md): autoridad principal y aprobación previa a cambios de producto.
- [Decisiones](../../PROJECT_DECISIONS.md): estado vigente y trazabilidad de decisiones sustituidas.
- [Flujo de repositorio](REPOSITORY_WORKFLOW.md): sincronización, preservación de cambios, publicación y comprobación remota.
- [Índice documental](../INDEX.md): contratos y fundamentos que se consultan según el trabajo.

La petición de una función no sustituye la aprobación de su plan técnico. Una aprobación ya otorgada para el mismo alcance se conserva. Crear o usar una skill no aprueba nuevas dependencias, red, acceso a sesiones, cambios de producto ni pruebas expresamente aplazadas. La alternativa AppleScript/System Events respeta el alcance autorizado y los permisos efectivos del sistema.

## Mantenimiento y validación

Actualiza una skill cuando cambie el procedimiento que representa. Mantén el detalle funcional en su documento canónico y evita replicar contratos completos o transcripciones de chats. Añade recursos o scripts solo si tienen una utilidad concreta; estas skills reutilizan los verificadores del proyecto.

Comprueba frontmatter, nombre de carpeta, descripción, metadatos de interfaz, ausencia de borradores y rutas a fuentes reales. Cuando esté disponible la skill `skill-creator`, ejecuta su `scripts/quick_validate.py` para cada carpeta; ese validador comprueba estructura, no demuestra comportamiento del agente. Revisa además casos de aplicación: cambios de producto sin aprobar, aprobación ya concedida, QA sin permiso para corregir, remoto inaccesible y entrega exclusivamente documental.

Para los cambios en fuentes documentales del proyecto:

```bash
python3 Scripts/verify/documentation.py
python3 Scripts/validate_module_docs.py
```

El cierre del mantenimiento también exige publicar y verificar el commit remoto, salvo instrucción expresa contraria. La incorporación de estas skills no incrementa versión ni build de la aplicación.
