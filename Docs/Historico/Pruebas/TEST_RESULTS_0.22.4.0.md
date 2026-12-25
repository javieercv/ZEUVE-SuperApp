# Pruebas — ZEUVE 0.22.4.0

Fecha: 25/12/2026. Entorno: Mac con Apple Silicon y Xcode. Verificación sobre la carpeta activa con los cambios de esta entrega.

## Verificación automática

- Swift: 541 pruebas (332 XCTest y 209 Swift Testing), cero fallos y una omitida. Las suites se ejecutaron por grupos.
  - **Corrección (0.22.5.0):** de esas 541 pruebas, 535 se superaron y 6 se omitieron: una medición opcional y cinco pruebas nativas que requieren fixtures.
- Python: 144 pruebas, cero fallos. Una de ellas maneja una alerta real y necesita la pantalla desbloqueada.
- Verificadores de `Scripts/verify`: correctos.
- `build_macos.sh Release`: correcto. Motores empaquetados, Hardened Runtime, firma, autorizaciones y metadata 0.22.4/build 84 verificados.

## Comportamiento con los motores incluidos

| Comprobación | Resultado |
| --- | --- |
| Enlace a un archivo de vídeo de 400 MB | 28 MB de memoria máxima; la conexión se cierra al recibir las cabeceras |
| Página HTML de 400 MB sin tamaño declarado | Rechazada al superar 16 MB; 50 MB de memoria máxima |
| Volumen de 40 MB que se llena al descargar | Un solo intento, aviso de espacio, segundo elemento no intentado y sin restos |
| Proxy local con contraseña con símbolos, yt-dlp y gallery-dl | Credenciales recibidas completas por el proxy; ausentes de argumentos y entorno; archivo privado eliminado |

## Comprobaciones en la app Release

Con ajustes aislados y dos valores dañados a propósito: la app abre con el almacenamiento disponible y no altera esos valores. Vídeo inexistente con su mensaje propio; proxy sin puerto rechazado con la indicación correspondiente; descarga a través de un proxy ficticio sin exponer la contraseña; y descarga pública normal completada.

## Límites

- El proxy se probó con un servidor local que rechaza la conexión final, no con un servicio real. SOCKS solo se comprobó en la validación.
- La cancelación de una descarga directa se verificó con pruebas automáticas, no en la app.
- No se han probado sesiones ni contenido privado.
- La compatibilidad con macOS 14 se comprueba al compilar, no en un equipo con esa versión.
- La aceptación manual del acceso rápido al Descargador sigue aplazada por el usuario.
