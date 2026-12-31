<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Biblioteca

Agrega una carpeta que contenga carpetas de aplicaciones (por ejemplo, `PCSB00360`) o paquetes. Las carátulas vienen del repositorio de carátulas; el fondo y la música, del backup.

El botón grande inicia el juego con el emulador Vita3K. En la página **Emuladores** puedes cambiar el programa.

## Herramientas

### Extractor de paquetes de PS Vita

Desempaqueta un paquete con el programa pkg2zip. Un juego de Vita necesita su clave zRIF para que se pueda usar. La escribes tú: PS Multi Tools no busca claves. Los paquetes con juegos de PSP, juegos de PS1 y temas no necesitan clave.

### Descifrar contenido PFS

Descifra los archivos protegidos de la carpeta de un juego con el programa psvpfsparser. La carpeta tiene que contener `sce_pfs`. Escribe la clave zRIF del juego, también para los volcados hechos con NoNpDrm. Solo las carpetas con un archivo de clave propio (`sealedkey`) funcionan sin ella.

psvpfsparser pide al servicio `cma.henkaku.xyz` una clave que depende de los archivos. El servicio pertenece a otras personas y puede no estar disponible. El programa funciona en Windows y Linux.

### Archivos de recursos (RCO)

Muestra y guarda las imágenes, los sonidos y los textos de los archivos RCO (consulta [PS5](PS5.md#archivos-de-recursos-rco)).
