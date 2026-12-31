<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

La PSX (DESR) es la PS2 con un grabador de video con disco duro. PS Multi Tools instala juegos y homebrew en su disco duro y modifica archivos de su menú.

Tu PSX tiene que poder iniciar programas sin firmar, por ejemplo, gracias a una tarjeta de memoria con FreeMcBoot.

## Conectar el disco duro

Hay dos formas:

| Forma | Qué necesitas |
| --- | --- |
| Por la red | Un servidor NBD en la PSX. Open PS2 Loader contiene uno. Windows necesita además el controlador NBD, que se instala en la página **Proyectos**. Linux necesita `nbd-client`. macOS no tiene ningún controlador para esto |
| Directamente | El disco duro de la PSX conectado a la computadora con un adaptador SATA o IDE |

1. Abre **PSX DVR > Proyectos**.
2. Para la conexión por red, escribe la dirección IP de la PSX y presiona **Conectar**. Para un disco duro, presiona **Buscar unidades**.
3. El sistema pide permisos de administrador, porque sin ellos los programas no pueden abrir unidades. Solo una pequeña parte de PS Multi Tools recibe estos permisos.
4. Elige la unidad. La pregunta indica el modelo y el tamaño.

PS Multi Tools solo acepta unidades formateadas por una PS2 o una PSX. Las unidades con particiones de una computadora y la unidad del sistema en uso no se ofrecen nunca. Antes de cada cambio, el programa vuelve a verificar que siga siendo la misma unidad. No hay ninguna función que formatee unidades.

Haz una copia del disco duro antes del primer cambio. Sin ella, las grabaciones y los juegos que contiene no se pueden recuperar.

## Proyectos

Un proyecto es una carpeta con un juego o programa, sus textos y sus imágenes para el menú de la PSX.

1. Presiona **Nuevo proyecto** y elige **Juego de PS2**, **Juego de PS1** o **Homebrew**.
2. Elige la imagen de disco o el programa. Los juegos de PS2 son archivos ISO o CUE; los de PS1 tienen que ser archivos VCD. El [Convertidor para POPS](PS1.md#convertidor-para-pops) los crea.
3. **Cargar datos** obtiene el título, los textos y las imágenes de psxdatacenter.com. Puedes cambiarlo todo.
4. Guarda el proyecto y presiona **Preparar**. Así se empaqueta el programa de inicio y se crean los archivos para el menú.
5. Abre **Instalar proyecto**, conecta la unidad y presiona **Instalar**.

Los proyectos instalados se pueden actualizar y quitar en la misma página. Si un proyecto solo se instaló en parte, aparece marcado.

### Archivos que tienes que proporcionar

Estos archivos pertenecen a otros desarrolladores y no forman parte del código fuente. Si falta un archivo, la página indica cuál es y en qué carpeta va.

| Archivo | Uso |
| --- | --- |
| `KRYPTO.KHN` | Empaquetar programas para la PSX |
| `EXECUTE.KELF` o `OPL-Launcher.elf` | Iniciar juegos de PS2. La página ofrece la descarga |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Iniciar juegos de PS1 |

## Particiones de la unidad

Muestra todas las particiones, los juegos instalados y los archivos de cada partición.

- Copia archivos en ambos sentidos, crea carpetas, renombra y elimina.
- Crea, renombra y elimina particiones. Las particiones del sistema están protegidas.
- **Editar juego** cambia el título, los modos de compatibilidad y el modo de transferencia de un juego de PS2.
- **Abrir como unidad** muestra una partición en el explorador de archivos. Para ello, Windows necesita [Dokan](https://github.com/dokan-dev/dokany/releases). Los demás cambios en la unidad esperan hasta que se cierre la partición.
- La pestaña **Archivos para POPS y OPL** verifica si POPS y Open PS2 Loader tienen todo lo que necesitan.

## Archivos del menú

Estas páginas trabajan con una copia del menú. Primero, copia la carpeta `xosd` o `_system` de la unidad con **Particiones de la unidad**. Conserva una copia sin modificar y, al final, vuelve a copiar en la unidad los archivos modificados.

| Página | Qué hace |
| --- | --- |
| Archivos del menú | Muestra imágenes, videos, sonidos, fuentes y textos y los reemplaza. **Restaurar** recupera el original |
| Textos del menú | Edita archivos XML y DIC y los traduce con un servidor de LibreTranslate. Escribe la dirección de un servidor que puedas usar |
| Colores de imágenes | Reemplaza un color o desplaza todos los colores de una imagen |
