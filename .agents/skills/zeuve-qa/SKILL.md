---
name: zeuve-qa
description: Ejecutar o revisar pruebas y aceptación de ZEUVE, registrar evidencia reproducible y distinguir ejecución, éxito, parcialidad y límites de plataforma. Usar para QA y regresiones de este proyecto.
---

# QA y evidencia de ZEUVE

Trabaja en la raíz activa verificada de ZEUVE. Antes de analizar, lee `Docs/Fundamentos/REPOSITORY_WORKFLOW.md`, revisa estado local, preserva cambios, consulta/sincroniza el remoto e identifica el SHA inicial. Si no es posible sincronizar, no afirmes estar al día ni modifiques sin autorización expresa para esa copia.

Lee `AGENTS.md`, reglas y decisiones vigentes, `README.md`, `Docs/INDEX.md`, `Docs/Fundamentos/TESTING.md`, seguridad y el contrato funcional afectado. Consulta `BUILDING.md` para builds/firmas y el histórico solo para evidencia o regresiones concretas. Comprueba qué pruebas están excluidas o aplazadas hoy; no las reactives porque una checklist antigua las enumere.

## Fijar el alcance de la prueba

Identifica requisito/ID, versión/commit, configuración Debug/Release, fixture y resultado observable esperado. Una petición de probar o revisar no autoriza corregir producto. Si aparecen fallos, documenta impacto y causa demostrada; presenta un plan y espera aprobación antes de corregir código si esa aprobación no existe ya.

Usa fixtures sintéticos o anonimizados y temporales controlados. La QA no autoriza importar sesiones, consultar datos privados, modificar originales o borrar datos personales. Reutiliza autorizaciones vigentes de la sesión cuando cubran exactamente la acción; no conviertas permisos históricos acotados en acceso permanente.

## Elegir la capa adecuada

Inspecciona los scripts actuales antes de ejecutarlos. Selecciona verificaciones según el cambio; no ejecutes builds pesadas para una edición meramente documental.

| Evidencia buscada | Flujo del proyecto |
| --- | --- |
| SwiftPM y tests Python | `./Scripts/run_tests.sh` |
| Verificación integrada del proyecto | `./Scripts/verify_project.sh` |
| Coherencia documental | `python3 Scripts/verify/documentation.py` y `python3 Scripts/validate_module_docs.py` |
| App nativa y Release | Flujo de `BUILDING.md`, incluido `./Scripts/build_macos.sh Release` cuando corresponda |
| Aceptación de uso | Recorrido real en la app compilada, requisito por requisito |

Comprueba resultados reales, sin debilitar tests anteriores. Para archivos, compara originales antes/después y valida las salidas; exit cero o existencia de un archivo no bastan. En UI observa estados, errores, reintentos, cancelación, navegación y persistencia pertinentes. En rendimiento usa volúmenes representativos y mide el comportamiento que se pretendía mejorar.

SwiftPM o parseo no sustituyen Xcode, firmas, ARM64, SwiftUI/AppKit ni lanzamiento. Un test de servicio no sustituye un clic real; crear un recurso no acredita su eficacia. Distingue skips ambientales, fallos reproducidos y pruebas no realizadas.

Si la integración habitual falla para una acción autorizada, intenta AppleScript/System Events conforme a `AGENTS.md` y a los permisos efectivos del sistema. Si tampoco es viable, registra el impedimento real sin ampliar acceso.

## Registrar sin sobreafirmar

Documenta comandos, versión/entorno, pasos, observación, resultados, cobertura y límites, sin secretos, cookies, URLs privadas o contenido personal. Conserva IDs y evidencias anteriores; una prueba no repetida no pasa a ser evidencia nueva.

En la checklist manual existente, la casilla expresa ejecución; el símbolo expresa resultado: ✅ correcto, ❌ fallido, ⚠️ parcial y ➖ no probado. No confundas «probado» con «aceptado». Una corrección automática pendiente de recorrido manual no convierte por sí sola el ID en OK. Calcula totales desde el registro actual; no copies cifras históricas como estado vigente.

Si procede registrar nueva evidencia, crea el informe en `Docs/Historico/Pruebas/` y enlázalo desde las fuentes pertinentes sin reescribir informes antiguos. Limpia solo temporales QA propios, conserva datos y configuración del usuario.

Si cambias registros o documentación, vuelve a consultar el remoto, integra sin pérdida, repite las verificaciones afectadas, publica el commit y verifica su presencia remota. Una revisión sin cambios no requiere commit. Informa de lo ejecutado, resultados y pendientes con su motivo; no declares aceptación completa de una muestra parcial.
