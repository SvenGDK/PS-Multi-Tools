<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Biblioteca

Agrega una carpeta con paquetes (`.pkg`) o aplicaciones extraídas. Los filtros separan juegos, actualizaciones y complementos.

- El botón grande extrae el paquete o inicia un juego extraído con un emulador.
- **Detalles de la tienda** muestra la ficha de PlayStation Store.
- Con **Más acciones** accedes a la información del paquete, al editor de PARAM.SFO, a las funciones para copiar y renombrar y a las demás funciones del elemento.
- Si el juego seleccionado tiene música, se reproduce.

## Herramientas

### Extractor de paquetes de PS4

Extrae los archivos de los paquetes con firma falsa. Un paquete oficial necesita los 32 caracteres del código de acceso con el que se creó. Sin carpeta de destino, los archivos se guardan en una carpeta junto al paquete.

| Estructura de carpetas | Resultado |
| --- | --- |
| Una carpeta | Los archivos tal como los usa la PS4, con `sce_sys` dentro. Los emuladores y la biblioteca pueden leerla |
| Image0 y Sc0 | Los archivos del programa y los del sistema en carpetas separadas, como los guarda la herramienta de Sony |

### Paquetes de PS Classics

Crea un paquete a partir de un juego propio de PS1, PS2 o PSP. Consulta [Herramientas para todas las consolas](Tools-for-all-consoles.md#paquetes-de-ps-classics).

### PPPwn

Inicia el exploit de red PPPwn para firmware 7.50 a 11.00.

1. Conecta la PS4 a esta computadora con un cable de red, directamente o a través de un switch.
2. Elige el adaptador Ethernet y el firmware de la PS4.
3. Presiona **Iniciar PPPwn**.
4. En la PS4, abre Configuración > Red > Configurar conexión a Internet > Usar un cable de red LAN > Personalizar > PPPoE. Escribe cualquier nombre de usuario y contraseña y prueba la conexión.

Windows necesita el controlador [Npcap](https://npcap.com/#download). Si falta, la página abre la descarga. En Linux y macOS, inicia PS Multi Tools con permisos de administrador para usar esta función. En FreeBSD no funciona.

Activa **Reintentar hasta que funcione** si fallan los primeros intentos. Para el primer inicio, GoldHEN tiene que estar en una unidad USB. Los botones del final de la página lo copian o lo descargan.

### Grabador de unidades USB

Graba una imagen, como `exfathax.img`, en una unidad USB y compara el resultado con la imagen.

- Solo se muestran las unidades USB extraíbles. Los discos duros, los SSD y la unidad del sistema en uso no aparecen nunca.
- Se borra todo el contenido de la unidad. La pregunta indica la unidad y su tamaño.
- Los permisos de administrador se piden al empezar la escritura.

### Desempaquetador de PUP

Divide en sus partes un archivo de actualización descifrado (`.PUP.dec` o `.PUP`) de la PS4 o la PS5. El archivo se tiene que descifrar primero en una consola.

### Detalles de la tienda

Muestra el título, la descripción, el precio y la imagen de un producto a partir de su ID de contenido. Elige la tienda de la región a la que pertenece el producto.

## Consola

La pestaña **Consola** contiene [Enviar PKG](PS5.md#enviar-pkg), [Enviar payloads](PS5.md#enviar-payloads), el [Explorador FTP](Tools-for-all-consoles.md#explorador-ftp) y [Capturas de pantalla y videos](Tools-for-all-consoles.md#capturas-de-pantalla-y-videos). GoldHEN proporciona los servicios para todas estas herramientas (consulta [Conectar una consola](Connect-a-console.md)).
