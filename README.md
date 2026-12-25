<div align="center">

# ZEUVE

### Una superapp modular para macOS

Herramientas distintas, una sola aplicación, con especial cuidado por la privacidad, los archivos originales y la experiencia de uso.

<br>

![Versión](https://img.shields.io/badge/ZEUVE-0.24.0.0-2f81f7?style=flat-square)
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

Las antiguas «Utilidades rápidas» se retiraron el 23/10/2026 y no forman parte de la aplicación. [Retirada y verificación](Docs/Historico/Implementacion/QUICK_UTILITIES_RETIREMENT_20261023.md).

---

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

### ZEUVE 0.24.0.0 — mantenimiento

El Descargador protege tus presets si no se pueden leer, no da por fallido un vídeo ya guardado y limpia los restos de un cierre inesperado. El Inspector muestra el fotograma exacto al saltar en pausa. Metadata Apple 0.24.0, revisión 0/build 89. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.24.0.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.24.0.0.md).

### Entrega anterior — ZEUVE 0.23.0.0 — accesibilidad y diseño

ZEUVE se usa mejor con teclado, con VoiceOver y en ventanas pequeñas: todos los controles tienen nombre, los textos pequeños se leen bien en tema claro y los módulos se ordenan también con botones. El Descargador vuelve a mostrar el porcentaje y acierta el nombre del archivo, y el Limpiador enseña primero lo que va a retirar. Metadata Apple 0.23.0, revisión 0/build 88. [Pruebas y límites](Docs/Historico/Pruebas/TEST_RESULTS_0.23.0.0.md) y [entrega](Docs/Historico/Entregas/DELIVERY_0.23.0.0.md).

Las entregas anteriores están en el [historial de cambios](CHANGELOG.md) y en el [índice de documentación](Docs/INDEX.md).

</div>
