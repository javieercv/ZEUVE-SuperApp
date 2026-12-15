---
name: zeuve-flujo
description: Iniciar y conducir trabajo sobre ZEUVE con sincronización remota, consulta de fuentes vigentes, plan y aprobación de cambios de producto. Usar al analizar, planificar, corregir o ampliar este proyecto.
---

# Flujo de trabajo de ZEUVE

Aplica esta skill solo al proyecto ZEUVE. Localiza la raíz de la carpeta activa con Git y comprueba su identidad mediante `AGENTS.md` y `SUPERAPP_PROJECT_RULES.md`. Todas las rutas siguientes parten de esa raíz. Si no está disponible, pide su ubicación; no reconstruyas el proyecto desde memoria ni desde la carpeta de instalación de la skill.

## Partir del remoto

Antes de analizar el proyecto, revisa rama, remoto, estado local y cambios no comprometidos. Lee `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`, obtén el estado remoto y sincroniza mediante avance seguro cuando proceda. Identifica el SHA inicial. No descartes cambios para sincronizar, no hagas force-push ni reescribas historial compartido. Ante divergencias, inspecciónalas y resuélvelas sin pérdida; pregunta únicamente si hace falta una decisión del usuario. Si el remoto es inaccesible, informa del bloqueo y pide autorización expresa para modificar una copia no sincronizada.

## Entender antes de proponer

Lee `AGENTS.md`, `SUPERAPP_PROJECT_RULES.md`, el estado vigente de `PROJECT_DECISIONS.md`, `README.md` y `Docs/INDEX.md`. Añade solo los fundamentos pertinentes y el contrato funcional del módulo afectado. Usa el índice para localizar documentos; no cargues todo `Docs/` por sistema.

Inspecciona los archivos reales, pruebas, scripts, manifests y metadata afectados. Las evidencias de `Docs/Historico/` sirven para investigar entregas o regresiones, no para sustituir una especificación viva. Si código y documentación discrepan, explica la diferencia; no decidas un cambio de producto a partir de una frase histórica.

## Respetar el tipo de encargo

- Ideas o revisión: analiza e informa; no apliques correcciones no solicitadas.
- Cambios de código o comportamiento: explica la organización del área y presenta un plan concreto basado en archivos reales. Incluye resultado esperado, archivos, protección de originales, conflictos, temporales, errores, cancelación, pruebas, dependencias, red/APIs/herramientas externas y efectos secundarios. Agrupa las decisiones importantes y espera aprobación explícita del plan; la petición inicial de una función no la sustituye.
- Mantenimiento documental o de contexto solicitado: realiza ese trabajo sin convertirlo en un cambio de producto. No repitas una aprobación que ya consta para el mismo alcance.

Tras aprobarse el plan, completa la implementación integrada. Conserva lo aprobado y no añadas saneamientos, dependencias o arreglos ajenos. Si surge una decisión importante nueva, pausa solo la parte dependiente y continúa lo independiente.

## Invariantes al ejecutar

Mantén la carpeta activa `ZEUVE_*`; no crees otra copia vigente ni un ZIP salvo petición expresa. Reutiliza servicios compartidos y respeta privacidad, originales y permisos. No recuperes funciones retiradas ni QA aplazada sin que el usuario retome ese alcance; consulta siempre su estado actual en las fuentes canónicas.

Si una integración normal no permite completar una acción ya autorizada, `AGENTS.md` autoriza AppleScript/System Events como alternativa. Inténtala cuando sea viable, respetando permisos efectivos de macOS y el mismo alcance; cambiar de mecanismo no requiere otra aprobación ni autoriza acceso adicional.

## Cerrar el trabajo

Ejecuta verificaciones proporcionales al cambio y actualiza las fuentes vivas afectadas. Antes de entregar cambios, vuelve a consultar el remoto, integra de forma segura lo necesario, repite verificaciones afectadas, revisa el diff, crea commits limitados al encargo, publica y comprueba que el commit final está presente en la rama remota correcta. Una revisión sin cambios no requiere commit vacío ni push.

Comunica en español qué cambió, qué se probó y qué queda sin comprobar, además de SHA inicial/final y estado remoto. No confundas código implementado, pruebas automáticas, QA manual, compilación y lanzamiento real. La fuente de los requisitos de entrega es la regla 48 de `SUPERAPP_PROJECT_RULES.md`.
