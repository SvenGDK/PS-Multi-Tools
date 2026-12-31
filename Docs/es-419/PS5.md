<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Muchas funciones necesitan un servicio en la consola, por ejemplo, un servidor FTP o un cargador de ELF. [Conectar una consola](Connect-a-console.md) explica qué payload proporciona cada servicio.

## Biblioteca

Agrega una carpeta con backups. La biblioteca encuentra juegos y aplicaciones extraídos, paquetes (con firma falsa, de depuración, oficiales, de metadatos y divididos) y títulos de PS4. Los filtros separan juegos, aplicaciones, actualizaciones, complementos y homebrew.

**Cargar desde la consola** lee por FTP los títulos de la PS5: de la unidad interna, de la unidad M.2 y de las unidades USB.

| Backup | Acciones |
| --- | --- |
| Carpeta de esta computadora | Subir a la consola, editar `param.json`, cambiar el título, las versiones, el ícono, el fondo y la música, cambiar el tipo, empaquetar, firmar programas, backport |
| Paquete | Enviar a la consola, extraer, mostrar los detalles, combinar partes, buscar actualizaciones |
| Título en la consola | Iniciar, copiar a esta computadora, mover a otra unidad, editar, calcular el tamaño, eliminar |

Si se interrumpe una subida o una copia, después continúa donde se detuvo. Antes de eliminar algo en la consola, el programa pregunta e indica el nombre de la carpeta. Los traslados entre unidades de la consola pasan por esta computadora, porque FTP no puede copiar de una unidad a otra.

**Iniciar en la consola** necesita el payload `websrv` y el programa `dump_runner.elf`. Si el archivo falta en la consola, PS Multi Tools lo pide.

## Editores

### Editor de param.json y editor de manifest.json

1. Abre un archivo de esta computadora, de la consola o de un paquete, o empieza uno nuevo.
2. **Valores** muestra todos los valores conocidos con su significado, ordenados por grupos. **Agregar** incluye en el archivo un valor que falta; la cruz quita uno.
3. **Texto** muestra el archivo tal como está escrito.
4. **Guardar** verifica el archivo y lo vuelve a escribir. Los valores que el editor no conoce no cambian.

Los archivos que pertenecen a un paquete solo se pueden leer.

## Enviar archivos

### Enviar payloads

Envía payloads (ELF, BIN, JAR, JS, LUA) a una PS4 o PS5. Los archivos de una lista se envían uno tras otro, con una pausa entre ellos si la configuraste. La lista se conserva para la próxima vez. En la PS4, GoldHEN desactiva su BinLoader después de cada payload. La página espera entonces hasta que lo vuelvas a activar.

La pestaña **Juego de PS2** envía una imagen de disco al cargador de juegos por red de mast1c0re. La consola recibe primero el cargador, después la imagen y, si tienes uno, un archivo de configuración.

### Enviar PKG

Instala paquetes en una PS4 o PS5 a través de la red. La consola los descarga de un pequeño servidor web de PS Multi Tools o directamente de una dirección web.

1. Elige la consola y verifica su dirección.
2. Inicia en la consola uno de los instaladores de la tabla.
3. Agrega los paquetes: con **Agregar archivos**, arrastrando archivos y carpetas a la página o con **Agregar dirección** para un archivo de internet.
4. Presiona **Enviar**.

| Instalador | Consola | Qué haces en la consola |
| --- | --- | --- |
| Remote Package Installer | PS4 | Abre la aplicación y mantenla abierta. Es el único instalador que reporta su progreso y se puede pausar |
| GoldHEN (BinLoader Server) | PS4 | Activa “BinLoader Server” en la configuración de GoldHEN. PS Multi Tools le envía un pequeño instalador |
| etaHEN | PS5 | Activa el Direct Package Installer (V1 o V2) en la toolbox de etaHEN, en **Services** |
| Receptor de pkg-sender | PS5 | Nada, si hay un cargador de ELF en ejecución. PS Multi Tools inicia allí el receptor después de preguntar. El receptor sigue activo hasta que reinicies la PS5 |
| ezRemote | PS5 | Inicia su instalador de paquetes |

**Verificar el instalador** pregunta a la consola cuáles de ellos responden y no envía nada.

- PS Multi Tools ordena los paquetes de un mismo juego: primero el juego, después la actualización y, por último, los complementos.
- Agrega a la vez todas las partes de un paquete dividido (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`). La consola las recibe como un solo archivo, y no hace falta combinarlas antes.
- Si un paquete falla, los demás continúan. El botón **Reintentar** lo envía de nuevo.
- No te desconectes de la red hasta que un paquete muestre **Enviado**. Las notificaciones de la consola muestran el final de la instalación.
- Si el firewall bloquea la consola, el menú **Firewall** agrega una regla después de preguntar y también puede volver a quitarla.
- **Opciones** contiene la dirección de esta computadora, el puerto del servidor web y un interruptor para consolas sin acceso a internet: con él, el propio PS Multi Tools descarga los paquetes de las direcciones web y los transmite a la consola.

### Administrador de homebrew

Instala homebrew para el payload `websrv`, edita su `homebrew.js` y lo inicia.

## Herramientas para la consola

| Herramienta | Qué hace |
| --- | --- |
| Información de la consola y acciones rápidas | Lee el modelo, las versiones, las temperaturas y los datos del disco, activa y desactiva kstuff y vacía el historial de errores |
| Verificación de puertos | Muestra qué servicios responden |
| Registro del kernel | Muestra el registro en tiempo real, con filtros y palabras en color |
| Volcado por FTP | Copia el juego en ejecución con sus metadatos, un disco, cualquier carpeta, programas descifrados o bibliotecas del sistema |
| Explorador FTP | Consulta [Herramientas para todas las consolas](Tools-for-all-consoles.md#explorador-ftp) |
| Administrador de notificaciones | Agrega accesos directos a las notificaciones, por ejemplo, a la configuración de depuración |
| Configuración de etaHEN | Cambia la configuración de etaHEN |
| Bloquear actualizaciones de aplicaciones | Evita que la consola pida la actualización de una aplicación |
| Herramientas de YouTube | Archivo de datos, actualización por USB e instalación para Y2JB |
| Instalador del navegador web | Agrega el navegador web oculto a la pantalla de inicio |
| Acceso directo en la pantalla de inicio | Crea un paquete que abre una página web o una aplicación |

### Funciones que modifican bases de datos

**Administrador de notificaciones**, **Bloquear actualizaciones de aplicaciones** e **Instalador del navegador web** modifican bases de datos del sistema de la PS5. Estos archivos están en uso mientras la consola funciona. Una base de datos dañada puede hacer que la consola elimine paquetes instalados y partidas guardadas.

PS Multi Tools reduce el riesgo: primero guarda el original en esta computadora, verifica el archivo nuevo, lo vuelve a leer después de subirlo y restaura el original si no coinciden. Aun así, sigue estas reglas:

1. Haz una copia de seguridad de tus partidas guardadas antes del primer cambio.
2. Cierra todos los juegos y espera a que terminen las instalaciones en curso.
3. Abre la Configuración de la PS5 y quédate ahí hasta que termine la función.
4. Reinicia la consola cuando la página lo pida.

**Restaurar una copia de seguridad** recupera cualquier original guardado. Las copias de seguridad están en la carpeta `Backups`, junto a la configuración del programa. **Configuración > Abrir carpeta de configuración** la muestra.

## Actualizaciones de juegos

La página **Actualizaciones de juegos** busca en prosperopatches.com las actualizaciones oficiales de un juego por su ID de título. Todas las partes numeradas y el archivo `SC` forman una sola actualización. Las partes se reúnen en la lista **Descargas**. Cuando están todas, **Combinar** las une en un solo paquete.

## Paquetes

### Crear paquete de PS5

Empaqueta una aplicación extraída o un proyecto GP5 como paquete con firma falsa (`fPKG`). La consola necesita un activador de homebrew con `kstuff` para instalarlo e iniciarlo.

1. Elige la carpeta de la aplicación. Tiene que contener `eboot.bin` y `sce_sys/param.json`.
2. Elige dónde guardar el paquete.
3. Presiona **Crear paquete**.

Todos los programas se firman al incluirlos en el paquete. Los archivos de la carpeta no se modifican. Los programas cifrados no se pueden iniciar. Los volcados suelen tener copias legibles de ellos en la carpeta `decrypted`, y el paquete recibe esas copias en su lugar. El registro indica cuáles son.

| Opción | Significado |
| --- | --- |
| Código de acceso | Cifra los archivos de red y la licencia del paquete. Lo habitual son 32 ceros |
| Crear con | **PS Multi Tools** no necesita ningún otro programa. **Herramientas de publicación** usa tu propio `prospero-pub-cmd.exe`. Sus paquetes están cifrados y son solo para consolas de desarrolladores; `kstuff` los rechaza |
| Comprimir archivos | Un paquete más pequeño, igual que con las herramientas de publicación. Tarda más en crearse |

PS Multi Tools pone todos los archivos en un solo fragmento. Los proyectos con varios fragmentos necesitan las herramientas de publicación.

Antes de que empieces a crear el paquete, la página indica los programas que no se pueden iniciar.

### Verificar paquete de PS5

Indica si `kstuff` acepta un paquete, si la aplicación que contiene se puede iniciar y si el archivo está dañado. La respuesta aparece arriba; debajo están los resultados individuales. El registro contiene todos los detalles.

| Respuesta | Qué hacer |
| --- | --- |
| kstuff acepta este paquete | Instálalo |
| kstuff acepta este paquete, pero la aplicación que contiene no se puede iniciar | Las líneas de debajo indican los programas. Vuelve a crear el paquete con programas legibles |
| kstuff rechaza este paquete | Vuelve a crearlo con PS Multi Tools. Los paquetes de las herramientas de publicación solo funcionan en consolas para desarrolladores |
| El paquete viene de la tienda | Solo puede usarlo una consola con una licencia para él |
| El paquete está dañado | Descárgalo o cópialo de nuevo |
| Esto es una parte de un paquete dividido | Combina primero las partes |

**Buscar daños** lee el archivo completo y lo compara con sus sumas de verificación. En los paquetes de la tienda, los archivos del juego están cifrados, así que solo una consola puede verificarlos.

**ID de contenido esperado** es para las actualizaciones. Estas necesitan el ID de contenido del juego instalado.

### Verificar aplicación de PS5

Indica qué impide que se inicie la aplicación o el juego de una carpeta, antes de que crees un paquete o copies la carpeta a la consola. Los archivos solo se leen.

| Línea | Significado |
| --- | --- |
| Cifrado | Estos programas vienen de un disco o de la tienda. Necesitan copias legibles (consulta [Programas y bibliotecas](#programas-y-bibliotecas)). Si un volcado las tiene en la carpeta `decrypted`, el paquete las recibe |
| Sin firmar | Al crear un paquete, estos programas se firman. Para iniciarlos desde la carpeta, usa [Firma falsa de programas](#firma-falsa-de-programas) |
| eboot.bin | Falta el programa de la aplicación, o el archivo es otra cosa |
| param.json, param.sfo | La consola necesita `param.json`. No inicia aplicaciones con un `param.sfo` |

La verificación no puede conocer tu consola. Compara el software del sistema de la consola con el firmware que la página muestra para la aplicación. Una consola con software más antiguo necesita un [backport](#backport).

### Backup de disco de PS5

El juego de un disco de PS5 es un paquete en varias partes. La carpeta `app/PPSA00000` contiene `app_0.pkg` y `app_sc.pkg`, la lista `app.json` y las sumas de verificación `app.crc`. Esta página une las partes en un solo paquete y, al mismo tiempo, lo compara todo con las sumas de verificación.

1. Elige la unidad con el disco o una copia del disco. **Volcado por FTP** puede copiar un disco desde la consola.
2. Elige dónde guardar el paquete.
3. Presiona **Unir**.

**Solo verificar** no crea ningún paquete e indica todos los archivos dañados. Vuelve a copiar esos archivos del disco.

Muchas unidades Blu-ray de computadora no pueden leer discos de PS5. Los juegos de un disco están cifrados como los de la tienda: se pueden extraer las imágenes y los detalles, y solo una consola con licencia puede usar el paquete.

### Extraer paquete de PS5

Desempaqueta paquetes con firma falsa. Estos solo necesitan su código de acceso para los archivos de red y las licencias. Los paquetes de las herramientas de publicación lo necesitan para todos los archivos. De los paquetes de la tienda solo se pueden guardar las imágenes y los detalles, porque los archivos del juego están cifrados con una clave que solo tiene una consola.

### Visor de paquetes de PS5

Muestra el título, las imágenes, el `param.json`, las tablas y los archivos de un paquete, y guarda partes individuales.

### Editor de proyectos de paquetes

Crea y modifica proyectos GP5. Agrega archivos y carpetas o una carpeta de aplicación completa, define el código de acceso y el fragmento de cada archivo y, después, crea el paquete. Un complemento puede tener una clave que pide su juego. Para todos los demás complementos, lo correcto son ceros.

### Acceso directo en la pantalla de inicio

Crea una pequeña aplicación para la pantalla de inicio. Abre una página web, una aplicación homebrew de `websrv`, una página del sistema, como la configuración de depuración, o cualquier dirección. Elige el título, el ícono, el fondo y la música. La imagen de la izquierda muestra el resultado. Cada acceso directo de la consola necesita su propio ID de contenido.

### Combinar paquetes divididos

Los juegos y las actualizaciones de la tienda vienen en partes: `name_0.pkg`, `name_1.pkg` y `name_sc.pkg`. Algunas actualizaciones solo tienen dos archivos, `name.pkg` y `name_sc.pkg`. Elige la carpeta con todas las partes y presiona **Combinar**.

## Programas y bibliotecas

Estas funciones trabajan con programas descifrados. Los payloads para descifrar están en la pestaña **Descargas**.

### Descifrador de SELF

Envía un payload de descifrado a la consola y muestra sus mensajes. El payload guarda los archivos descifrados en la consola o en una unidad USB.

### Backport

Reduce la versión del SDK en programas descifrados para que un juego se inicie en un firmware anterior. Elige la carpeta del juego y el firmware de tu consola. La opción **Parchear bibliotecas del sistema y guardarlas con firma falsa en fakelib** también toma las bibliotecas que necesitan esos juegos, las modifica con los parches de `Tools/PS5/patches` y las pone en la carpeta `fakelib`.

### Firma falsa de programas

Firma todos los programas descifrados de una carpeta para consolas con un activador de homebrew. Sirve para juegos que se inician desde una carpeta. Los paquetes no lo necesitan, porque sus programas siempre están firmados. Los originales se conservan con la extensión `.esbak`. **Restaurar los originales** los recupera.

### Parcheador de bibliotecas

Aplica y crea parches BPS. La página muestra las sumas de verificación de la biblioteca, así como la consola y la versión para las que se creó el parche.

### Compilador de payloads

Compila el Descifrador de SELF y el payload **Títulos de aplicaciones** con tu propia configuración. La compilación se ejecuta en GitHub, en tu propio repositorio, que tiene que contener el código fuente y el workflow de estos payloads. La página necesita un token de acceso con permisos para el contenido y las acciones de este repositorio. El token solo se envía a GitHub y se olvida al cerrar el programa.

## Sonidos, imágenes y recursos

### Multimedia de juegos

Muestra y reproduce los videos, los sonidos, las imágenes y las fuentes de un juego extraído, y los guarda en formatos habituales.

### Convertidor de AT9

Reproduce sonidos AT9 y los guarda como WAV. Para crear archivos AT9, por ejemplo, para la música de un acceso directo, necesitas tu propio `at9tool.exe`.

### Archivos de recursos (RCO)

Abre los archivos de recursos de las aplicaciones del sistema de PS Vita, PS4 y PS5, también directamente desde una PS5. Las imágenes, los sonidos y los textos se pueden ver y guardar.
