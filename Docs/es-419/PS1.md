<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Biblioteca

Agrega una carpeta con imágenes de disco: BIN con CUE, ISO y archivos VCD para POPS. Un juego con varios archivos BIN aparece como un solo elemento.

- El título y la región vienen del ID de título del disco. La carátula y los datos del juego vienen de psxdatacenter.com y se guardan para la próxima vez.
- El botón grande inicia el juego con un emulador. La primera vez eliges el programa, por ejemplo, DuckStation. Después puedes cambiarlo en la página **Emuladores**.
- Con **Más acciones** puedes convertir el juego, ver su página web, copiar los archivos y crear un proyecto para la PSX DVR.
- Si un disco no tiene el ID de título en el lugar habitual, **Buscar el ID en todo el archivo** lee la imagen completa.

## Herramientas

### Convertidor de BIN/CUE

| Tarea | Resultado |
| --- | --- |
| Pistas a ISO y WAV | Cada pista en su propio archivo, los datos como ISO y el audio como WAV |
| Combinar en un solo BIN | Un archivo BIN con todas las pistas y un archivo CUE nuevo |
| Dividir en pistas | Un archivo BIN por pista y un archivo CUE nuevo |
| Crear TOC | El archivo TOC que necesitan los paquetes de PS1 para la PS4 en los juegos con pistas de música |

Elige los archivos CUE; el programa encuentra los archivos BIN a través de ellos. Un archivo BIN sin archivo CUE cuenta como una sola pista de datos. Si no eliges ninguna carpeta, los archivos nuevos se guardan junto al original.

### Convertidor para POPS

Crea archivos VCD, el formato que usa el emulador de PS1 POPS en la PS2 y la PSX, y los convierte de nuevo en BIN y CUE.

| Opción | Se usa para |
| --- | --- |
| Inicio de las pistas | Juegos que reproducen la música demasiado pronto o demasiado tarde |
| Cambiar el modo de video a NTSC y desplazar la imagen (vmode) | Juegos PAL con la imagen desplazada o en negro |
| Activar trucos (trainer) | El menú de pruebas oculto en tres versiones conocidas |

En un disco duro, POPS necesita el nombre de archivo `IMAGE0.VCD`. POPStarter acepta cualquier nombre.

### Más herramientas

- **Tarjetas de memoria** guarda como imagen una tarjeta de PS1 insertada en el adaptador de tarjetas de memoria de PS3 (consulta [PS2](PS2.md#tarjetas-de-memoria)).
- **Paquetes de PS Classics** crea un paquete para la PS4 o la PS5 (consulta [Herramientas para todas las consolas](Tools-for-all-consoles.md#paquetes-de-ps-classics)).
- **Grabador de discos** graba una imagen en un CD-R (consulta [Herramientas para todas las consolas](Tools-for-all-consoles.md#grabador-de-discos)).
