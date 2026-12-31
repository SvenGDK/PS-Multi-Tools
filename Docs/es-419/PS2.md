<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Biblioteca

Agrega una carpeta con imágenes de disco: ISO, CSO, ZSO o BIN con CUE. Los títulos vienen del ID de título del disco; las carátulas y los datos de los juegos, de psxdatacenter.com.

- El botón grande inicia el juego con PCSX2.
- **Enviar a PS4 o PS5** abre la herramienta Enviar payloads con el juego. La consola lo inicia con mast1c0re y su cargador de juegos por red (consulta [PS5](PS5.md#enviar-payloads)).
- **Crear proyecto de PSX** prepara el juego para el disco duro de la PSX DVR.
- Con **Más acciones** puedes comprimir, convertir y copiar el juego.

## Herramientas

### Parcheador ESR

Con ESR, una PS2 sin chip de modificación puede iniciar juegos grabados en disco. El parche hace que la consola lea el disco como un DVD de video.

1. Elige la ISO de un juego en DVD. Los juegos en CD no funcionan con ESR.
2. Presiona **Aplicar parche**. Activa **Conservar el original y modificar una copia** si el archivo original no debe cambiar.
3. Graba la imagen en un DVD-R e iníciala con ESR en la PS2.

**Quitar el parche** restaura la imagen exactamente como estaba.

### Creador de KELF

Empaqueta un programa de PS2 (`.elf`) en el contenedor que inician el disco duro de la PS2 y el menú de la PSX. Elige para qué consola es el archivo. La PSX y la PS2 buscan el nombre `EXECUTE.KELF`.

### Archivos PAK y paquetes STAR

Ambas páginas funcionan igual. **Abrir archivo** muestra el contenido y extrae uno, varios o todos los archivos. **Crear archivo** crea uno nuevo:

- Un archivo PAK necesita un manifiesto, un archivo de texto con una línea por archivo. **Guardar manifiesto** lo crea a partir de un archivo PAK existente.
- Un paquete STAR necesita `metadata.xml` e `install.txt` en la carpeta elegida.

### Convertidor de trucos

Convierte trucos PNACH de PCSX2 en códigos RAW de Open PS2 Loader, y viceversa. Pega el texto o abre un archivo: el resultado aparece de inmediato.

**Obtener del juego** lee el ID y la suma de verificación de una imagen de disco. PCSX2 y Open PS2 Loader encuentran un archivo de trucos por este nombre.

### Tarjetas de memoria

Lee y escribe tarjetas de memoria de PS2. Hay dos tipos posibles:

| Tarjeta | Cómo funciona |
| --- | --- |
| Archivos de imagen de PCSX2 (`.ps2`), PS3 (`.vm2`) y Open PS2 Loader (`.bin`) | Ábrelos o crea una tarjeta vacía con **Nueva imagen** |
| Tarjetas físicas | Necesitan el adaptador de tarjetas de memoria de la PS3 (CECHZM1) y una tarjeta original de PS2 de 8 MB |

Con una tarjeta abierta puedes agregar archivos y carpetas, extraerlos, crear carpetas, eliminar y formatear. **Tarjeta > Guardar tarjeta como imagen** guarda una copia de seguridad de una tarjeta física. Hazlo antes de modificar una tarjeta.

**Instalar FreeMcBoot 1.94** copia FreeMcBoot en la tarjeta. Tarda de 4 a 5 minutos. No desconectes el adaptador durante ese tiempo.

En Windows, el adaptador necesita un controlador. Si falta, la página lo ofrece. En Linux hace falta una regla que permita usar el adaptador; la página muestra la línea que tienes que copiar.

Una tarjeta de PS1 en el adaptador se puede guardar como imagen. No es posible escribir en tarjetas de PS1.

### Más herramientas

- **Convertidor de BIN/CUE** y **Convertidor para POPS**: consulta [PS1](PS1.md#herramientas).
- **Convertidor de CSO**: consulta [PSP](PSP.md#convertidor-de-cso). Open PS2 Loader lee archivos ZSO, pero no archivos CSO.
- **Grabador de discos**: consulta [Herramientas para todas las consolas](Tools-for-all-consoles.md#grabador-de-discos).
