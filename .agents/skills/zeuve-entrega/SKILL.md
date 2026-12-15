---
name: zeuve-entrega
description: Preparar y cerrar una entrega de ZEUVE con versionado coherente, verificaciones, build/firma cuando proceda y publicación Git comprobada. Usar para entregas y empaquetado solicitado del proyecto.
---

# Entregas de ZEUVE

Localiza la raíz activa de ZEUVE y consulta `AGENTS.md`, reglas/decisiones vigentes, `README.md`, `Docs/INDEX.md`, `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`, `BUILDING.md` y `TESTING.md`. Antes de analizar la entrega, revisa cambios locales, preserva trabajo ajeno, consulta/sincroniza el remoto y registra el SHA inicial. Una entrega iniciada dentro de un trabajo ya sincronizado conserva ese punto de partida y vuelve a comprobar el remoto antes de publicar.

## Determinar qué se está entregando

Revisa el diff y las aprobaciones de la sesión. No amplíes alcance ni conviertas pendientes manuales en aceptaciones. Para cambios nuevos de producto, arquitectura, dependencias, privacidad, UI o empaquetado no incluidos en una aprobación existente, presenta el plan basado en archivos reales y espera aprobación. No pidas otra aprobación para el push normal exigido por el flujo del repositorio.

Mantén la única carpeta activa `ZEUVE_*`. No crees una carpeta de otra versión ni ejecutes `Scripts/package_release.py` salvo petición de empaquetado; crear ZIP exige petición expresa. Una entrega documental no requiere fabricar una nueva versión de app ni reconstruirla.

## Mantener versiones coherentes

Lee los valores reales y la regla 45 antes de proponer o aplicar un incremento; respeta el versionado incluido en el plan aprobado.

| Fuente | Formato y función |
| --- | --- |
| `VERSION` y versión visible | `MAJOR.MINOR.PATCH.REVISION` |
| Apple `MARKETING_VERSION` / `CFBundleShortVersionString` | Los tres primeros componentes |
| `ZEUVEReleaseRevision` | Cuarto componente |
| `CURRENT_PROJECT_VERSION` / `CFBundleVersion` | Build independiente para nueva build entregable |
| Manifests de módulos | SemVer propio de tres componentes |

REVISION es solo una corrección técnica mínima sin cambio funcional; mantenimiento de comportamiento corresponde a PATCH y nueva función relevante a MINOR según la política vigente. No uses REVISION para ocultar cambios funcionales. Actualiza changelog y fuentes operativas afectadas cuando cambie la versión; no actualices el histórico para hacerlo pasar por una entrega nueva.

## Verificar la entrega concreta

Inspecciona scripts y requisitos actuales. Ejecuta las pruebas/verificadores pertinentes y, cuando corresponda, el flujo oficial `./Scripts/build_macos.sh Release`. Para build/firma/motores lee además `Docs/Motores/` pertinente y `Resources/Engines/engines.json`; no descargues ni actualices motores por inercia ni evites verificadores con una build ad hoc.

La validación de app requiere el Mac/Xcode adecuados, arquitectura, recursos, motores, firma/Hardened Runtime, apertura y recorrido afectado. Declara cada paso no ejecutado. No elimines requisitos de plataforma para que el informe parezca completo.

Preserva configuración y artefactos necesarios. `Resources/Engines` no es una caché; no borres motores, manifests, hashes o licencias para limpiar. Si se pidió ZIP, inspecciona el empaquetador y comprueba el contenido completo sin credenciales, logs privados, cachés ni resultados de QA.

## Publicar y acreditar

Revisa el diff final y separa cambios ajenos. Vuelve a obtener el estado remoto, integra nuevos commits necesarios de forma segura y repite verificaciones afectadas si cambia la base. Crea commits limitados al encargo y publica en el remoto/rama correctos; no hagas force-push ni reescribas historial compartido.

Verifica el commit final contra la referencia remota correspondiente, por ejemplo con fetch y comprobación de igualdad o pertenencia de ancestro si el remoto avanzó. No confundas un commit local ni una salida de push con esa comprobación. Si falla la publicación, declara el bloqueo y qué falta; no marques la entrega como completada.

El informe final sigue la regla 48: resumen, estado, pruebas/resultados, explicación, archivos, versión anterior/nueva o sin cambio, limitaciones y repositorio/entrega. Incluye el SHA final verificado, cambios remotos detectados/integrados y enlace a la carpeta activa. Distingue implementado, probado automáticamente, probado manualmente, compilado y abierto.
