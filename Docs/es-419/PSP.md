<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Biblioteca

Agrega una carpeta con imágenes de disco (`.iso`, `.cso`, `.zso`), discos extraídos, homebrew (`EBOOT.PBP`) o paquetes. La biblioteca muestra el ícono, el fondo, la música, la versión y el firmware necesario.

El botón grande inicia el juego con un emulador. La primera vez eliges el programa, normalmente PPSSPP. Después puedes cambiarlo en la página **Emuladores**.

## Herramientas

### Convertidor de CSO

Comprime imágenes de disco y las vuelve a descomprimir.

| Opción | Significado |
| --- | --- |
| CSO | Funciona con todos los custom firmware y emuladores |
| ZSO | Carga más rápido, pero necesita un custom firmware más reciente o PPSSPP |
| Nivel de compresión | 1 es rápido; 9 crea el archivo más pequeño |
| Tamaño de bloque | 2 KB funciona en todas partes. Los bloques más grandes crean archivos más pequeños, pero no todos los programas los leen |

Se pueden descomprimir archivos CSO, ZSO y DAX.

### Empaquetador de PBP

- **Desempaquetar un PBP** guarda las partes de un `EBOOT.PBP`: PARAM.SFO, ícono, fondo, sonido y datos del programa.
- **Crear un PBP** crea un archivo PBP a partir de archivos individuales. Solo hace falta PARAM.SFO; los campos vacíos se omiten.

### Convertidor de PBP e ISO

Empaqueta una imagen de disco en un `EBOOT.PBP` firmado y vuelve a extraer la imagen de un archivo de este tipo. La conversión usa el programa IsoPbpConverter y solo funciona en Windows.
