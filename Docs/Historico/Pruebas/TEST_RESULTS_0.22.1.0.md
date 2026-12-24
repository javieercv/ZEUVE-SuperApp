# Pruebas — ZEUVE 0.22.1.0

Fecha: 24/12/2026. Entorno: macOS Apple Silicon con Xcode. Verificación sobre una copia limpia con el mismo contenido publicado.

## Verificación automática

- 496 pruebas Swift (293 XCTest + 203 Swift Testing) y 137 Python: 633 en total, cero fallos. Cinco pruebas nativas opcionales de Conversor e Inspector se omiten por falta de fixtures, como en entregas anteriores.
- Los controles de `verify_project.sh` se ejecutan por partes: estructura, documentación y enlaces, integración, motores, rendimiento, módulos, manifests, fuentes de la app, coherencia SwiftPM/Xcode, build SwiftPM Release y build nativa Debug. Todos correctos.
- `./Scripts/build_macos.sh Release`: correcto. Motores empaquetados, Hardened Runtime, firma y metadata 0.22.1/build 81 verificados.

## Pruebas nuevas

- YouTube: ningún comando fija `player_client`, con o sin sesión.
- Credenciales: dominios parecidos, HTTP, otros puertos, subdominios, otras plataformas y redirecciones, con reglas puras, URLSession y un servidor loopback con datos sintéticos.
- Limpiador: grupo compartido con otra aplicación instalada, ausente, en volumen no disponible o en ejecución, en ambos órdenes y con repeticiones; copias del mismo Bundle ID y aplicaciones sin identificador.
- Organizador: ubicaciones bloqueadas, excepciones de nubes, mayúsculas, nombres parecidos y enlaces simbólicos.
- Chats: bloqueo activo, restos recientes, restos de versiones anteriores, carpetas sin marcador, enlaces simbólicos y cierre del ViewModel real con sesión abierta y con un análisis de 100.000 mensajes en curso.

## Comprobaciones reales

- YouTube público sin sesión, con los servicios de producción y los motores incluidos: tres de tres vídeos analizados y una descarga completa validada con FFprobe (vídeo y audio, 19 s).
- App Release con ajustes aislados y un chat ficticio abierto desde la interfaz: al salir desde el menú no queda ningún temporal. Tras un cierre forzado, los restos desaparecen en el siguiente arranque. Se conservan una carpeta bloqueada por otro proceso y otra sin marcador.

## Límites

- No se han usado sesiones, cookies reales ni cuentas privadas. No se ha comprobado si algún archivo privado de Instagram exige la sesión fuera de `instagram.com`; en ese caso la descarga fallaría.
- Limpiador y Organizador se validan con carpetas sintéticas; no se ha desinstalado ninguna aplicación real.
- YouTube puede volver a cambiar sus requisitos; el resultado corresponde a la fecha indicada.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
