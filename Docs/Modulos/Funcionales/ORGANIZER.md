# Organizador de archivos

## Estado

`OrganizerModule` 0.1.10 forma parte de ZEUVE como módulo built-in para macOS. Su identificador estable es `com.zeuve.organizer`, su versión mínima de ZEUVE es `0.1.0`, pertenece a la categoría visible **Archivos** y su atajo de fábrica es `⌘1`. El usuario puede personalizar o desactivar ese atajo desde la navegación central.

El módulo trabaja sobre una carpeta elegida explícitamente por el usuario. Genera primero una vista previa completa y solo mueve los elementos seleccionados después de una confirmación.

## Objetivo

El Organizador clasifica archivos por categoría y formato, permite revisar el plan antes de ejecutarlo y evita sobrescrituras silenciosas. No modifica el contenido interno de los archivos.

Su flujo principal es:

```text
carpeta seleccionada
        ↓
análisis y clasificación
        ↓
vista previa revisable
        ↓
selección de operaciones
        ↓
preflight y fingerprints
        ↓
confirmación
        ↓
revalidación
        ↓
movimiento seguro
        ↓
historial / deshacer verificable
```

## Interfaz

La vista principal permite:

- seleccionar una carpeta mediante selector nativo;
- arrastrar una carpeta sobre la herramienta;
- reutilizar carpetas recientes;
- elegir nivel de organización;
- activar o desactivar la agrupación de archivos relacionados;
- incluir subcarpetas;
- configurar la política de conflictos;
- incluir archivos y carpetas ocultos;
- analizar la carpeta y revisar la vista previa;
- seleccionar o excluir operaciones antes de ejecutar;
- exportar la planificación a CSV;
- cancelar una operación en curso;
- abrir la carpeta al terminar;
- deshacer una organización válida desde el resultado o el historial.

Las preferencias persistentes del módulo se administran desde los Ajustes centralizados de ZEUVE mediante `SettingsRepository` y `OrganizerStorageKeys`. Las opciones de la operación actual permanecen en la herramienta. También se recuerda la última carpeta y hasta cinco carpetas recientes.

## Reglas personalizadas por extensión

Ajustes → Organizador permite añadir, editar y eliminar reglas con extensión, categoría y carpeta de formato. La extensión se normaliza sin punto y en minúsculas; cada carpeta es un único componente válido, sin separadores, controles ni `..`. El plan revalida también las reglas persistidas antes de analizar.

Las reglas sobrescriben la clasificación de esa extensión. Simple utiliza la categoría y Detallado añade la carpeta de formato. Se guardan en los defaults existentes de `SettingsRepository`: afectan a nuevas operaciones y pueden aplicarse expresamente a la actual desde Ajustes. Los destinos con enlaces simbólicos se rechazan durante el preflight y se revalidan antes de cada movimiento para evitar salir de la carpeta elegida. Editar una regla no mueve archivos; la vista previa, selección, confirmación y Undo mantienen sus protecciones.

## Niveles de organización

### Simple

Agrupa los archivos únicamente por categoría general.

Ejemplos:

```text
Imágenes/foto.jpg
Documentos/manual.pdf
Audio/cancion.flac
```

### Detallado

Añade una carpeta de formato dentro de la categoría.

Ejemplos:

```text
Imágenes/JPG-JPEG/foto.jpg
Documentos/PDF/manual.pdf
Audio/FLAC/cancion.flac
```

Las reglas incorporadas cubren imágenes, vídeo, audio, documentos, datos, comprimidos, instaladores, código, diseño y fuentes. Las extensiones sin regla conocida se clasifican en **Otros** usando su extensión; los archivos sin extensión usan `SIN_EXTENSION`.

También pueden existir reglas personalizadas persistidas en los Ajustes del Organizador.

## Archivos relacionados

Cuando **Agrupar archivos con el mismo nombre** está activo, archivos con el mismo nombre base y extensiones distintas pueden mantenerse juntos.

Si pertenecen a la misma categoría:

```text
proyecto.pdf
proyecto.docx
        ↓
Documentos/proyecto/
```

Si pertenecen a categorías distintas:

```text
portada.pdf
portada.png
        ↓
Relacionados/portada/
```

La agrupación puede desactivarse para que cada archivo siga únicamente su clasificación normal.

## Carpetas y análisis recursivo

Por defecto se analiza la carpeta seleccionada. La opción **Incluir subcarpetas** permite recorrer también su contenido interno mediante una pila explícita y atendiendo cancelación.

El Organizador:

- no sigue enlaces simbólicos;
- no recorre paquetes de macOS como aplicaciones, bundles, frameworks o fototecas;
- evita volver a procesar sus propias carpetas de categorías cuando trabaja recursivamente desde la raíz seleccionada;
- puede omitir archivos y carpetas ocultos;
- ignora determinados archivos de sistema y temporales;
- omite las subcarpetas que no puede leer, lo avisa sobre la vista previa y organiza el resto; si la carpeta elegida no puede leerse, no continúa;
- señala elementos sin permisos de lectura u otros elementos incompatibles cuando corresponde.

Las ubicaciones críticas del sistema, como `/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/sbin` y `/private`, no se aceptan como carpetas organizables.

Tampoco se aceptan `/Users`, la raíz de una carpeta personal ni `~/Library` y su contenido. Son excepciones el contenido de iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs`) y el de cada proveedor bajo `~/Library/CloudStorage`. Descargas, Documentos, Escritorio, el resto de subcarpetas personales y los volúmenes externos siguen disponibles. La comprobación resuelve enlaces simbólicos y no distingue mayúsculas.

Cada archivo candidato recibe una clasificación por extensión y un destino propuesto. El plan conserva un `FileFingerprint` de la fuente para detectar cambios entre análisis y ejecución.

## Plan y revisión

`OrganizerPlan` conserva la carpeta base, movimientos propuestos, elementos ignorados y su motivo, opciones aplicadas, número de subcarpetas detectadas y fecha de generación.

La interfaz permite seleccionar o deseleccionar operaciones antes de ejecutar. El resumen presenta archivos, categorías, formatos, carpetas a crear, grupos relacionados, conflictos, ignorados y subcarpetas. Las carpetas que faltan se consultan una sola vez al construir el plan; cambiar la selección no vuelve a leer el disco. El progreso se agrupa a unas diez actualizaciones por segundo.

## Conflictos

El Organizador nunca sobrescribe silenciosamente un archivo existente.

Las políticas disponibles son:

- **Renombrar automáticamente**: busca un nombre libre seguro, por ejemplo `foto_2.jpg`;
- **Omitir**: excluye el archivo conflictivo del plan;
- **Revisar conflictos**: mantiene el conflicto visible para su revisión antes de ejecutar.

Los nombres se comparan como lo hace el volumen de la carpeta: si no distingue mayúsculas, o no se puede saber, `Foto.jpg` y `foto.jpg` son el mismo destino y se aplica la política elegida.

El destino se vuelve a comprobar al ejecutar. Si aparece un archivo nuevo después de generar la vista previa, la operación se invalida antes de sobrescribirlo.

## Protección de archivos y ejecución

Antes de mover, `OrganizerExecutor` realiza un preflight de todas las operaciones seleccionadas:

- la fuente debe seguir existiendo;
- su fingerprint debe coincidir;
- el destino no debe existir.

Durante la ejecución se comprueba cancelación antes de cada movimiento. Las carpetas necesarias se crean de forma controlada dentro de la carpeta base. No se eliminan ni reemplazan archivos existentes como mecanismo de resolución de conflictos.

Si una operación falla después de haber completado movimientos anteriores, el ejecutor intenta **rollback** en orden inverso y elimina únicamente carpetas creadas por la operación que hayan quedado vacías. Cada movimiento queda registrado en cuanto se realiza. Si algún archivo no puede volver a su origen, no se sobrescribe nada y se informa de cuántos son, dónde están los primeros y la causa original; los registros no guardan rutas ni nombres.

## Diario de recuperación

Antes de mover el primer archivo se guarda de forma duradera el plan completo. Si no se puede guardar, no se organiza nada. Al terminar, el historial se guarda y el diario se retira en una única transacción.

Si ZEUVE se cierra a la fuerza o se corta la corriente, al abrir de nuevo se avisa sin mover nada:

- **Revisar** muestra todos los archivos por devolver y el motivo de los que no se pueden verificar. Mira el disco cada vez que se abre, y «Comprobar de nuevo» lo repite tras resolver un conflicto;
- **Restaurar los verificables** devuelve los que siguen siendo los mismos y tienen libre su sitio original;
- **Más tarde** conserva el aviso dentro del Organizador;
- **Dejar los archivos como están** pasa la operación al Historial, desde donde se puede deshacer.

No se ofrece continuar una organización interrumpida. Una operación solo se considera resuelta cuando todos sus archivos están en su origen o el usuario decide conservarlos.

## OperationCoordinator y cancelación

Análisis y ejecución son cancelables; Undo no se interrumpe y termina siempre su recorrido. Los tres se integran con `OperationCoordinator`. Al salir de ZEUVE durante una organización se pide confirmación, se devuelven los archivos movidos y solo entonces se cierra; un Undo en curso termina antes de salir. El trabajo pesado de enumeración y movimiento no se ejecuta deliberadamente en el hilo principal.

Cancelar no convierte un plan parcial en resultado válido ni elimina elementos ajenos a la operación.

## Historial y deshacer

Las operaciones completadas se integran en el historial de ZEUVE mediante `OrganizerHistoryService`. Las que fallan o se cancelan también quedan anotadas, con su causa y sin Deshacer, porque los archivos ya se devolvieron.

El Undo es verificable:

- comprueba que el archivo organizado sigue siendo el mismo;
- no restaura sobre una ruta original ocupada;
- no sobrescribe archivos nuevos;
- conserva carpetas creadas por ZEUVE si contienen elementos ajenos;
- marca la operación como no deshacible cuando ya no puede revertirse de forma segura.

Undo recorre los movimientos en orden inverso y puede terminar como completo, parcial o no disponible. Cada archivo conserva su resultado: un conflicto, un disco desconectado o un permiso denegado se pueden resolver y **reintentar**; un archivo modificado o desaparecido no se mueve.

En el Historial, Deshacer pide confirmación, muestra el resultado y actualiza la lista. «Ver pendientes…» enumera todos los archivos sin restaurar con su motivo. «Comprobar de nuevo» revisa, solo a petición, registros antiguos que quedaron bloqueados.

«Borrar historial…» elimina los registros resueltos de todos los módulos; nunca los que se pueden deshacer ni los pendientes de recuperar. No borra archivos.

Un fallo al guardar el historial no convierte en fallida una organización que ya terminó: el diario se conserva y permite devolver los archivos o pasarlos al Historial.

## CSV de planificación

La vista previa puede exportarse a CSV mediante `OrganizerCSVExporter`. El archivo distingue operaciones incluidas y excluidas para que el usuario pueda revisar o conservar el plan fuera de la aplicación.

Exportar el plan no mueve archivos ni modifica la carpeta analizada.

## Privacidad y permisos

El Organizador trabaja únicamente sobre la carpeta seleccionada por el usuario y no necesita red. No sigue symlinks ni usa shell. El historial no debe convertirse en un inventario privado innecesario más allá de lo requerido para Undo y presentación.

El manifiesto declara únicamente:

- `readUserSelectedFiles`;
- `writeUserSelectedFolder`;
- `openExternalApplications`.

No existe acceso de red como parte del Organizador.

## Integración y archivos principales

El módulo utiliza:

- `OrganizerModule` para modelos, reglas, planificación, ejecución e historial;
- `ZEUVEApp/Organizer` para ViewModel e interfaz SwiftUI;
- `ZEUVEOperations` para coordinación de operaciones pesadas;
- `ZEUVEStorage` para preferencias e historial;
- `BuiltInModuleCatalog` para identidad, navegación, Ajustes, historial y atajo.

Archivos principales:

- `Sources/OrganizerModule/OrganizerModels.swift`
- `Sources/OrganizerModule/ExtensionRules.swift`
- `Sources/OrganizerModule/OrganizerPlanner.swift`
- `Sources/OrganizerModule/OrganizerExecutor.swift`
- `Sources/OrganizerModule/OrganizerHistoryService.swift`
- `Sources/OrganizerModule/OrganizerRestorationEngine.swift`
- `Sources/OrganizerModule/OrganizerRecoveryService.swift`
- `Sources/ZEUVEStorage/OrganizerJournalRepository.swift`
- `Sources/OrganizerModule/OrganizerCSVExporter.swift`
- `Sources/OrganizerModule/OrganizerStorageKeys.swift`
- `Sources/ZEUVEApp/Organizer/`
- `Tests/OrganizerModuleTests/`

## Garantías cubiertas por pruebas

Las pruebas actuales cubren, entre otros casos:

- clasificación simple y detallada;
- equivalencias de extensiones;
- agrupación de relacionados;
- reglas personalizadas;
- carpetas grandes;
- conflictos y renombrado seguro;
- recorrido recursivo;
- archivos ocultos y temporales;
- symlinks y paquetes de macOS;
- invalidación por cambios posteriores a la vista previa;
- aparición de destinos conflictivos;
- cancelación antes y durante la ejecución;
- rollback de movimientos completados;
- Undo seguro;
- preservación de contenido ajeno;
- exportación CSV;
- persistencia separada entre defaults y opciones legacy.
