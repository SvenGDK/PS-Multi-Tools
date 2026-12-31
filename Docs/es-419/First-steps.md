<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Primeros pasos

## La ventana

- **Barra lateral**: Inicio, Actividad, una entrada por consola, Configuración y Acerca de.
- **Página de la consola**: todas las consolas tienen las mismas pestañas.
  - **Biblioteca** muestra tus backups. La PSX tiene **Proyectos** en su lugar.
  - **Herramientas** muestra todas las herramientas para esta consola, ordenadas por finalidad.
  - **Descargas** muestra homebrew, payloads, firmware y más.
  - **Consola** contiene la dirección de la consola y las herramientas que se comunican con ella.
  - **Guías** contiene enlaces a exploits, hosts web y servidores DNS.
- **Atrás**: el botón de la parte superior izquierda de una herramienta, o Alt+Izquierda. Una herramienta conserva sus valores hasta que cierras el programa.

Esta página describe el programa para computadoras. Las aplicaciones tienen sus propias páginas: [Android](Android.md), [iPhone y iPad](iOS.md).

## Abrir un archivo

Arrastra un archivo o una carpeta a cualquier lugar de la ventana, o elígelo en la página Inicio. El programa lo reconoce por su contenido y abre la herramienta adecuada. Si hay varias, eliges una.

| Archivo | Abre |
| --- | --- |
| PKG | Información del paquete, extractor, combinación de partes |
| ISO, BIN/CUE, CSO | Herramientas para imágenes de disco |
| PARAM.SFO | Editor de PARAM.SFO |
| param.json, manifest.json | Editores de PS5 |
| PBP | Herramientas para PBP |
| RCO | Extractor de RCO |
| ELF, BIN, JAR, JS | Enviar payloads |
| PUP | Extractor de firmware |
| BPS | Parcheador BPS |
| Carpeta de un juego | Las herramientas para esta consola |

También puedes arrastrar un archivo al ícono del programa o iniciar el programa con una ruta como argumento.

## Buscar

Ctrl+K, en macOS Cmd+K, abre la búsqueda. Encuentra herramientas, descargas y consolas por su nombre, por ejemplo, “webman”, “iso” o “kstuff”. Las teclas de flecha seleccionan, Enter abre y Esc cierra.

## Bibliotecas

1. Abre una consola y presiona **Agregar carpeta**. El programa busca en todas las subcarpetas y recuerda la carpeta para el próximo inicio.
2. Selecciona un elemento para ver sus detalles. El botón grande es la acción más habitual; las demás están en **Más acciones** y en el menú contextual.
3. Los botones de filtro muestran juegos, actualizaciones y otros grupos. El campo de la parte superior derecha filtra por título o ID.
4. El botón que está junto a “Agregar carpeta” muestra las carpetas de la biblioteca. Allí puedes volver a leerlas, quitarlas, guardar todas las carátulas como imágenes o guardar la lista como tabla.

En tus carpetas no cambia nada hasta que eliges una acción que lo indique. Quitar una carpeta de la biblioteca no elimina archivos.

En la PS3, webMAN MOD muestra las carátulas que están junto a un backup y tienen el mismo nombre, por ejemplo, `Game.iso` y `Game.jpg`. “Guardar carátulas” las crea.

## Tareas

Cada herramienta muestra en su página el progreso, un registro y un botón para cancelar. **Actividad** muestra todas las tareas y descargas de la sesión. Puedes salir de una página mientras su tarea está en curso. Un mensaje te avisa cuando termina.

Un archivo solo recibe su nombre definitivo cuando está completo. Las tareas canceladas no dejan archivos a medias.

## Teclado

| Windows, Linux, FreeBSD | macOS | Acción |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Buscar |
| Alt+Izquierda | Cmd+[ | Atrás |
| Ctrl+Enter | Cmd+Enter | Iniciar la herramienta |
| Ctrl+S | Cmd+S | Guardar, en los editores |
| Supr | Cmd+Retroceso | Eliminar los archivos seleccionados de la consola o de la tarjeta de memoria |
| | Cmd+, | Configuración |
| Esc | Esc | Cerrar un diálogo o la búsqueda |
