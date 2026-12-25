<div align="center">

# ZEUVE

### Una superapp modular para macOS

Herramientas distintas, una sola aplicación, con especial cuidado por la privacidad, los archivos originales y la experiencia de uso.

<br>

![Versión](https://img.shields.io/badge/ZEUVE-0.23.0.0-2f81f7?style=flat-square)
![macOS](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple&logoColor=white)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-nativo-000000?style=flat-square&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)
![Telemetría](https://img.shields.io/badge/telemetr%C3%ADa-no-2ea043?style=flat-square)

<br>

**[Módulos](#módulos)** · **[Principios](#principios)** · **[Desarrollo](#desarrollo)** · **[Documentación](#documentación)**

</div>

---

## Qué es ZEUVE

**ZEUVE** es una aplicación nativa y modular para **macOS 14+ en Apple Silicon** que reúne herramientas de organización, descarga, análisis, conversión, inspección multimedia y mantenimiento dentro de una única interfaz.

El proyecto está pensado para crecer por módulos sin perder una experiencia común: navegación compartida, historial, ajustes centralizados, operaciones coordinadas y criterios de seguridad coherentes en toda la aplicación.

> [!IMPORTANT]
> **Privacidad primero.** ZEUVE no incorpora telemetría ni analítica. Las funciones que no necesitan Internet trabajan localmente y las que sí necesitan red limitan su uso al necesario para la operación.

---

## Módulos

| | Módulo | Función principal | Documentación |
|:--:|---|---|:--:|
| 📁 | **Organizador** | Organización y tratamiento de archivos | [Ver](Docs/Modulos/Funcionales/ORGANIZER.md) |
| ⬇️ | **Descargador universal** | Descarga de contenido desde fuentes compatibles | [Ver](Docs/Modulos/Funcionales/UNIVERSAL_DOWNLOADER.md) |
| 💬 | **Analizador de chats** | Análisis local de conversaciones exportadas | [Ver](Docs/Modulos/Funcionales/CHAT_ANALYZER.md) |
| 🔄 | **Conversor universal** | Conversión de archivos entre formatos compatibles | [Ver](Docs/Modulos/Funcionales/UNIVERSAL_CONVERTER.md) |
| 👥 | **Comparador de seguidores de Instagram** | Comparación local de listas exportadas | [Ver](Docs/Modulos/Funcionales/INSTAGRAM_FOLLOWERS_COMPARATOR.md) |
| 🎬 | **Inspector multimedia** | Inspección, análisis y edición estructural segura | [Ver](Docs/Modulos/Funcionales/MULTIMEDIA_INSPECTOR.md) |
| 🧹 | **Limpiador** | Inventario, residuos, limpieza segura y desinstalación asistida | [Ver](Docs/Modulos/Funcionales/CLEANER.md) |

ZEUVE también dispone de **Historial**, ajustes centralizados y personalización del orden y los atajos de los módulos.

**Registro del intento, retirado el 23/10/2026:** las [**Utilidades rápidas**](Docs/Utilidades/QUICK_UTILITIES.md) forman una familia residente independiente: barra de menús única, inicio de sesión opcional y funciones locales de audio, entrada, ventanas y productividad. Cerrar una ventana conserva la aplicación residente; Salir detiene sus servicios. Las limitaciones y permisos se muestran por utilidad.

---

Las microutilidades descritas en el párrafo anterior ya no forman parte del código ni de la aplicación. Se conserva su documentación y el histórico. [Retirada y verificación](Docs/Historico/Implementacion/QUICK_UTILITIES_RETIREMENT_20261023.md).

## Principios

### 🔒 Privacidad y control

- Sin telemetría ni analítica.
- Minimización de datos y registros.
- Uso de red únicamente cuando la función lo requiere.
- Ajustes persistentes centralizados.

### 🛡️ Protección de archivos

- Los originales se protegen y no se sobrescriben silenciosamente.
- Los resultados se publican mediante flujos seguros.
- Las operaciones destructivas requieren revisión y protecciones específicas.
- Los resultados relevantes se validan antes de considerarse correctos.

### ⚙️ Arquitectura y operaciones

- Arquitectura modular con componentes compartidos.
- Operaciones pesadas coordinadas y cancelables.
- Motores externos ejecutados con argumentos separados y validados.
- Sin comandos de shell interpolados para ejecutar motores.

---

## Plataforma

| Componente | Estado |
|---|---|
| **Sistema** | macOS 14 o posterior |
| **Arquitectura** | Apple Silicon |
| **Lenguaje** | Swift 6 |
| **Interfaz** | SwiftUI + AppKit cuando es necesario |
| **Seguridad** | Hardened Runtime |
| **Sandbox** | Sin App Sandbox en la fase actual |

### Motores

Algunas funciones utilizan motores locales incluidos o preparados para ZEUVE, como **FFmpeg** y **FFprobe**.

Los motores no se descargan ni actualizan automáticamente al abrir la aplicación. Su preparación, validación y empaquetado forman parte del proceso controlado de construcción de ZEUVE.

---

## Desarrollo

Desde la carpeta raíz del proyecto:

```bash
./Scripts/run_tests.sh
./Scripts/verify_project.sh
./Scripts/build_macos.sh Release
```

> [!NOTE]
> La validación final de Xcode, firma, Hardened Runtime, SwiftUI/AppKit y motores ARM64 debe realizarse en un Mac Apple Silicon compatible.

---

## Documentación

La documentación técnica y funcional se mantiene fuera del README para que esta página siga siendo una portada clara del proyecto.

### **[→ Abrir el índice completo de documentación](Docs/INDEX.md)**

Desde ahí se puede acceder a:

- arquitectura, alcance, seguridad, compilación y pruebas;
- documentación funcional de cada módulo;
- desarrollo y API de módulos;
- motores y empaquetado;
- licencias, créditos y avisos de software de terceros;
- informes de implementación;
- resultados de pruebas;
- entregas e histórico de versiones.

### Licencias y créditos

La documentación distingue el código propio de ZEUVE de los componentes externos y conserva los textos legales originales de los motores y dependencias empaquetados.

**[→ Licencias y créditos](Docs/Fundamentos/LICENCIAS_Y_CREDITOS.md)** · **[→ Avisos de software de terceros](THIRD_PARTY_NOTICES.md)**

Para consultar la evolución del proyecto:

### **[→ Ver el histórico de ZEUVE](Docs/Historico/)**

---

<div align="center">

### ZEUVE 0.23.0.0 — accesibilidad y diseño

ZEUVE se usa mejor con teclado, con VoiceOver y en ventanas pequeñas: todos los controles tienen nombre, los textos pequeños se leen bien en tema claro y los módulos se ordenan también con botones. El Descargador vuelve a mostrar el porcentaje y acierta el nombre del archivo, y el Limpiador enseña primero lo que va a retirar. Metadata Apple 0.23.0, revisión 0/build 88. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.23.0.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.23.0.0.md).

### Entrega anterior — ZEUVE 0.22.7.0 — chats y análisis

El Analizador de chats deduce del archivo el orden de las fechas, no cuenta dos veces la misma conversación ni confunde los avisos de WhatsApp con personas. El Conversor admite carpetas enlazadas y explica por qué no puede preparar una conversión, y el Organizador sigue adelante aunque una subcarpeta no se pueda leer. Metadata Apple 0.22.7, revisión 0/build 87. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.7.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.22.7.0.md).

### Entrega anterior — ZEUVE 0.22.6.0 — resultados veraces

Todos los módulos cuentan igual lo que ha pasado: qué salió bien, qué falló y qué quedó sin procesar al cancelar. El Limpiador analiza desinstalaciones sin bloquear la ventana, el Conversor protege la carpeta anterior al sustituirla y el proxy se aplica a todas las conexiones del Descargador. Metadata Apple 0.22.6, revisión 0/build 86. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.6.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.22.6.0.md).

### Entrega anterior — ZEUVE 0.22.5.0 — recuperación y Deshacer

Si ZEUVE se cierra a medias de una organización, al volver a abrir avisa y permite devolver los archivos a su sitio. Deshacer se puede reintentar, muestra todo lo que ha quedado pendiente y funciona igual desde el Historial, que ahora abre con mucha menos memoria. Metadata Apple 0.22.5, revisión 0/build 85. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.5.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.22.5.0.md).

### Entrega anterior — ZEUVE 0.22.4.0 — Descargador y seguridad

El Descargador explica mejor los vídeos no disponibles y el disco lleno, sin repetir descargas inútiles; comprueba el proxy antes de conectar y protege sus datos, y analiza enlaces a archivos grandes con poca memoria. Un ajuste dañado ya no afecta a los demás. Metadata Apple 0.22.4, revisión 0/build 84. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.4.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.22.4.0.md).

### Entrega anterior — ZEUVE 0.22.3.0 — motores actualizados

yt-dlp, Deno, FFmpeg, gallery-dl e Instaloader pasan a versiones de mantenimiento recientes, sin cambiar la interfaz, los permisos ni los ajustes. Metadata Apple 0.22.3, revisión 0/build 83. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.3.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.22.3.0.md).

### Entrega anterior — ZEUVE 0.22.2.0 — correcciones de estabilidad

El Organizador responde con miles de archivos, reconoce nombres que solo difieren en mayúsculas y avisa si no puede devolver un archivo a su sitio. ZEUVE pregunta antes de salir con una operación en curso y espera a cerrarla bien. Los chats grandes usan mucha menos memoria, el Limpiador vuelve a comprobar las aplicaciones abiertas antes de borrar y un fallo inicial del Conversor o del Inspector ya no bloquea el resto. Metadata Apple 0.22.2, revisión 0/build 82. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.2.0.md).

### Entrega anterior — ZEUVE 0.22.1.0 — cinco correcciones de mantenimiento

YouTube público vuelve a funcionar sin sesión, las credenciales de descarga quedan limitadas a su dominio, el Limpiador protege las carpetas compartidas al desinstalar, el Organizador rechaza la raíz personal y su Biblioteca, y los temporales de chats se eliminan al salir. Metadata Apple 0.22.1, revisión 0/build 81. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.1.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.22.1.0.md).

### Entrega anterior — ZEUVE 0.22.0.0 — descarga desde el navegador · en validación

Icono de ZEUVE en la barra de menús, lectura expresa de la pestaña activa y ventana rápida ampliable con el catálogo, selección y todas las opciones del Descargador. Comparte valores predeterminados, presets, perfiles, carpeta, progreso y cancelación. Inicio con macOS opcional; sin extensión ni vigilancia continua. Metadata Apple 0.22.0, revisión 0/build 80; módulos y motores conservados. [Uso, navegadores y permisos](Docs/Modulos/Funcionales/DOWNLOADER_QUICK_ACCESS.md), [pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.22.0.0.md).

La implementación, pruebas automáticas y compilaciones están completadas. La captura desde Brave agotó la espera en el clic automatizado; la aceptación manual completa queda aplazada por decisión del usuario. No se declara validado ese recorrido.

### Entrega anterior — ZEUVE 0.21.0.0 — microutilidades retiradas

El 23/10/2026 se retira del código la familia de microutilidades por decisión del usuario. ZEUVE conserva sus siete módulos y recupera las ventanas/Ajustes anteriores. El siguiente registro describe el intento previo, no el producto actual ni trabajo pendiente:

Versión visible única de desarrollo y marketing 0.21.0.0; metadata Apple 0.21.0, revisión 0/build 79. Infraestructura residente y familia de utilidades rápidas integradas con Ajustes. La protección de audio en llamadas no se declara completada: dispone de una prueba integrada de ruta al 100 % con fuentes elegidas y niveles RMS sólo en RAM; la comparación real con FaceTime/altavoces y su eficacia siguen pendientes. [Funciones y límites](Docs/Utilidades/QUICK_UTILITIES.md), [implementación](Docs/Historico/Implementacion/IMPLEMENTATION_REPORT_0.21.0.0.md), [pruebas](Docs/Historico/Pruebas/TEST_RESULTS_0.21.0.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.21.0.0.md). La continuación del 13/10 pasa 728 tests (107 de utilidades) y builds oficiales Debug/Release. QA nativa parcial: publicación completa desde Finder, Servicios de TextEdit, ruta de audio y eventos de arranque residente sin ventanas; Accesibilidad efectiva, arrastre final, hardware y prueba FaceTime conservan sus pendientes documentados. Sin ZIP.

### Entrega anterior — ZEUVE 0.20.8.4

**Pruebas cerradas por decisión del usuario el 12/10/2026.** El alcance de esa ronda quedó aplazado; el acceso rápido de 0.22.0.0 no amplía su QA de plataformas; resultados, parciales y límite del catálogo completo de Instagram conservados. [Decisión de cierre](PROJECT_DECISIONS.md#cierre-de-la-ronda-de-pruebas-y-aplazamiento-del-descargador--12102026).

Marketing 0.20.8, revisión 4/build 78; Descargador 0.7.8; instaloader-zeuve 4.15.3-zeuve.7, mismo upstream. El catálogo público conserva sesión opcional y completa vídeos/Reels de la muestra mediante la resolución anónima de publicaciones ya incluida. [Implementación](Docs/Historico/Implementacion/IMPLEMENTATION_REPORT_0.20.8.4.md), [pruebas](Docs/Historico/Pruebas/TEST_RESULTS_0.20.8.4.md), [QA nativa](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.8.4_20261012.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.20.8.4.md). QA real: 24→42 elementos, cuatro Reels y tres archivos descargados/verificados; checklist 637 OK, cero fallidas, dos parciales excluidas y cero pendientes. La muestra se declara parcial cuando Instagram no permite consultar el feed global. Stories activas y cuentas privadas fuera de esta ronda; Reddit online aplazado. Sin ZIP.

### Entrega anterior — ZEUVE 0.20.8.0

Marketing 0.20.8, build 74; Descargador 0.7.4. Correcciones de privacidad de logs, selección y validación de recursos, cookies Netscape, estados de Instagram, duplicados, complemento de álbumes y URLs Tumblr. Adaptador propio instaloader-zeuve 4.15.3-zeuve.3 sobre la misma base 4.15.3. [Implementación](Docs/Historico/Implementacion/IMPLEMENTATION_REPORT_0.20.8.0.md), [verificación automática](Docs/Historico/Pruebas/TEST_RESULTS_0.20.8.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.20.8.0.md).

El usuario autoriza posteriormente las pruebas reales. La [QA de Release](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.8.0_20261011.md) acepta Snapchat, EroMe, importación/guardado/reset de sesión y privacidad en el alcance ejercitado; persisten fallos y se detectan regresiones de SoundCloud y recuperación del Llavero. Checklist al cierre de esa ronda: 621 OK, 7 fallidas, 6 parciales y 5 pendientes; 634 pruebas ejecutadas de 639. Reddit online sigue aplazado. Sin cambios de producto ni ZIP en esta ronda.

### Aceptación manual anterior — ZEUVE 0.20.7.0

Desarrollo activo para macOS · Apple Silicon

Nueve parciales locales corregidos y comprobados desde la interfaz: reglas del Organizador, AAC/favoritos, OCR, revisión de planes y portada MOV. [QA manual](Docs/Historico/Pruebas/MANUAL_QA_0.20.7.0_20261005.md) y [evidencia técnica](Docs/Historico/Pruebas/TEST_RESULTS_0.20.7.0.md). El [cierre de volumen y sincronía](Docs/Historico/Pruebas/MANUAL_QA_0.20.7.0_20261005_AUDIO_VIDEO.md) completó el alcance local el 05/10/2026. La [QA del Descargador del 09/10/2026](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.7.0_20261009.md) añade comprobaciones remotas en Debug. La [continuación del 10/10/2026](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.7.0_20261010.md) cierra Twitch, orden del carrusel y rechazo de directos, amplía carpetas y conserva los límites remotos. El [remate posterior](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.7.0_20261010_CONTINUATION.md) acepta la repetición completa, registra fallo de galería EroMe y demuestra persistencia de canarios de credenciales en un error de log. La [QA de sesión autorizada](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.7.0_20261010_SESSION.md) comprueba exportación limitada a Instagram, rechazo del archivo original por caducidad vacía, aceptación de una copia normalizada y ausencia de cookies en los logs de esos análisis. El catálogo sigue sin resolverse y no aparece el panel para pegar/recordar sesión. El [contraste con otro perfil público](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.7.0_20261010_PUBLIC_PROFILE.md) confirma contenido visible en navegador, perfil vacío en ZEUVE y enlaces concretos operativos (publicación de 17 elementos y Reel descargado/verificado), sin modificar estados de aceptación. La checklist al cierre del 10/10/2026 registraba 630 pruebas ejecutadas: 613 OK, 9 fallidas y 8 parciales; 9 permanecían sin probar. Probada no significa correcta ni aceptación completa de Release. Todo estado sin OK pertenece al Descargador o a su autenticación. La [QA manual de 0.20.6.0](Docs/Historico/Pruebas/MANUAL_QA_0.20.6.0_20261004.md) conserva los 22 IDs revalidados anteriormente.

La [Story privada autorizada](Docs/Historico/Pruebas/DOWNLOADER_QA_0.20.7.0_20261010_PRIVATE_STORY.md) se reproduce en Brave, pero ZEUVE devuelve catálogo vacío sin sesión y también con archivo aceptado tras desbloquear macOS; no aparece panel ni se valida acceso efectivo. El perfil con sesión se cancela a ≈184 s sin resultados. Cookies temporales eliminadas, auditoría de 234 logs sin valores reales de sesión y app cerrada; no se modifica producto y los estados acumulados se conservan. Los 9 pendientes dependen de catálogo/panel operativos. Reddit queda aplazado por el usuario.

</div>
