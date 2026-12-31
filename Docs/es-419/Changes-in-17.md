<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Cambios en la versión 17

## Versión 17.1

### Novedades

- Una [aplicación para iPhone y iPad](iOS.md) lleva la mayoría de las herramientas, todas las descargas y todas las guías a iOS 17 y versiones posteriores. También se adapta al iPhone Duo. La aplicación no está en el App Store: la [instalas con tu propia cuenta de Apple](Installation.md#iphone-y-ipad).
- Una [aplicación para Android](Android.md) las lleva a teléfonos, plegables y tablets con Android 8 y versiones posteriores.
- PS Multi Tools [instala estas aplicaciones](Tools-for-all-consoles.md#aplicación-para-teléfono-y-tablet) en tu dispositivo. El programa firma la aplicación para iPhone y iPad con tu cuenta de Apple, así que no hace falta ningún otro. Para los dispositivos Android, basta con un cable o un código QR.
- [Enviar PKG](PS5.md#enviar-pkg) también instala paquetes en una PS4. Funciona con Remote Package Installer, GoldHEN, etaHEN, ezRemote y el receptor de pkg-sender. Envía varios paquetes seguidos y une los paquetes divididos durante el envío.
- [Buscar consolas](Tools-for-all-consoles.md#buscar-consolas) busca una PS3, PS4 o PS5 en tu red y completa su dirección.
- [Capturas de pantalla y videos](Tools-for-all-consoles.md#capturas-de-pantalla-y-videos) copia tus capturas de una PS4 o PS5 y convierte las capturas de pantalla HDR en JPG.
- PS Multi Tools muestra imágenes JPEG XR (`.jxr`).
- Todas las guías están disponibles en 18 idiomas, en este repositorio y en [psmulti.tools](https://psmulti.tools).
- Los scripts de instalación para Linux y FreeBSD muestran sus mensajes en el idioma de tu sistema.

### Problemas corregidos

PS5 y PS4:

- La biblioteca de PS5 abre **Más acciones** para las carpetas de juegos. Antes, el programa se cerraba al hacerlo. [moisesbueno](https://github.com/moisesbueno) encontró este problema y envió una corrección.
- **Crear paquete de PS5** empaqueta todos los archivos de una carpeta. Antes, en el paquete faltaban los archivos situados junto a un programa con una copia legible en la carpeta `decrypted`.
- **Extraer paquete de PS5** lee una forma más de archivos comprimidos, presente en algunos paquetes de otras herramientas.
- **Verificar paquete de PS5** muestra su informe también cuando el ID de contenido del paquete está dañado.
- **Combinar paquetes divididos** encuentra todos los demás paquetes de una carpeta cuando uno de ellos está dañado, y reconoce cualquier última parte incompleta.
- **Actualizaciones de juegos** y **Combinar paquetes divididos** también unen las actualizaciones que solo tienen dos archivos, por ejemplo, la de YouTube.
- La biblioteca de PS5 y **Renombrar backups** mantienen juntos los dos archivos de una actualización de este tipo.
- La página **Actualizaciones de juegos** vuelve a preguntar si un servidor muestra un certificado distinto del que aceptaste.
- **Administrador de homebrew** lee y guarda rutas como `${window.workingDir}/media` en `homebrew.js`. También muestra las variables de entorno de los scripts que las llaman `ENV`. Las ROM y los archivos multimedia pueden estar fuera de la carpeta del homebrew, por ejemplo, en `/mnt/usb0/roms`. Los comentarios en los argumentos ya no dañan el script al guardarlo.
- **Editor de param.json** y **Editor de manifest.json** te dicen qué hacer cuando un archivo tiene un texto en lugar de una lista. Además, preguntan antes de que un archivo nuevo ocupe el lugar de otro.
- **Registro del kernel** solo filtra por el texto que ves. Los números de prioridad ocultos ya no cuentan.
- **Compilador de payloads** espera cuando GitHub tiene una interrupción breve. Antes reportaba un error aunque la compilación continuaba.
- **Desempaquetador de PUP** reporta cada parte con una suma de verificación incorrecta.
- La página **Archivos de recursos (RCO)** indica las entradas dañadas y las omite. Antes guardaba sus bytes comprimidos sin avisar.

Otras consolas:

- La página **Herramientas ISO de PS3** indica qué parte falta de un archivo dividido al crear una imagen o unir sus partes. Antes, la imagen nueva quedaba incompleta sin ningún aviso.
- La página **Herramientas ISO de PS3** descifra las imágenes sin el programa ps3dec. En Windows, este dañaba algunos sectores fuera de las zonas cifradas. Ahora la página muestra el progreso y detecta una clave incorrecta antes de escribir la imagen.
- La página **Herramientas ISO de PS3** elimina las partes antiguas o el archivo completo antiguo cuando extrae un archivo con el mismo nombre. Antes se mezclaban partes antiguas y nuevas. Una imagen nueva ya no contiene dos archivos con el mismo nombre.
- **Corrector de TAR** escribe el propietario que tienen los propios archivos de Sony. Antes, el ID de usuario era incorrecto.
- **webMAN MOD** nunca muestra las temperaturas de otra consola debajo de una dirección nueva.
- **Convertidor de BIN/CUE** avisa si sus opciones no sirven para ninguna pista de un disco y continúa con el disco siguiente.
- **Convertidor de BIN/CUE** y **Convertidor para POPS** tratan un archivo CUE y los archivos BIN que están junto a él como un solo disco si los agregas a la vez. Antes, cada archivo se convertía en una tarea propia.
- **Convertidor de CSO** elige el sentido correcto de la conversión cuando arrastras un archivo a la página.
- La página **Tarjetas de memoria** calcula y libera correctamente el espacio de las tarjetas dañadas cuando dos entradas llevan a la misma carpeta. Los nombres con un espacio al principio o al final llevan al archivo correcto.
- **Explorador FTP** conserva los espacios al final de un nombre. Eliminar `/data/a ` ya no afecta a `/data/a`. Renombrar un archivo nunca sobrescribe otro.
- Si una imagen DAX, un disco UDF, un archivo PAK o un archivo CUE está dañado, aparece un mensaje claro.

Todas las páginas:

- Un archivo que arrastras dos veces a una lista ya no quita los demás archivos de ella.
- Aparece un mensaje claro cuando una carpeta ya tiene el nombre de un archivo nuevo.
- Los campos para archivos y carpetas aceptan rutas que terminan en un espacio, lo que es importante en Linux y macOS.
- Las bibliotecas muestran las carátulas en cuanto las activas en la configuración.
- El botón **Probar**, junto a la dirección de una consola, solo muestra la respuesta de la dirección que ves.

## Novedades de la versión 17.0

- Una sola ventana con una barra lateral en lugar de muchas ventanas separadas. Cada consola tiene su biblioteca, sus herramientas, sus descargas, su conexión y sus guías en una página.
- 18 idiomas, también con escritura de derecha a izquierda. El programa se inicia en el idioma del sistema.
- Cuatro temas: Medianoche, Grafito, Azul profundo y Claro.
- Búsqueda en todas las herramientas, descargas y consolas con Ctrl+K, en macOS con Cmd+K.
- Puedes arrastrar archivos y carpetas a cualquier lugar. El programa los reconoce por su contenido.
- Cada tarea muestra el progreso, un registro y un botón para cancelar. La página Actividad muestra todas las tareas y descargas.
- Las descargas usan la versión más reciente de GitHub, continúan tras una interrupción y se verifican con SHA-256.
- El software del sistema más reciente para PS3, PS4, PS5 y PS Vita, directamente de Sony.
- Las bibliotecas recuerdan sus carpetas, guardan carátulas junto a los backups para webMAN MOD y guardan la lista como tabla.
- Los enlaces a archivos y carpetas funcionan en todas las bibliotecas y herramientas, por ejemplo, a juegos de otra unidad.
- Los archivos `.pkg` se pueden abrir con un doble clic.
- Un archivo comprimido aparte con emuladores para Windows, Linux y macOS.
- Los paquetes de PS5 se crean sin las herramientas de publicación. Llevan una firma falsa para consolas con `kstuff`, al igual que todos los programas que contienen.
- Los paquetes de PS5 y las carpetas de aplicaciones se pueden verificar antes de pasarlos a la consola. La verificación indica los programas que no se pueden iniciar y encuentra archivos dañados.
- Las partes de un disco de PS5 se unen en un solo paquete y se comparan con las sumas de verificación del disco.
- El sitio web [psmulti.tools](https://psmulti.tools) muestra todas las herramientas y la documentación.
- El programa se actualiza a sí mismo en todos los sistemas. Si algo sale mal, la versión anterior queda intacta.

## Cambios técnicos en la versión 17.0

- .NET 10 con C# 14 y Avalonia 12.
- El entorno de ejecución de .NET forma parte del programa. En Windows y macOS no hay que instalar nada antes del primer inicio.
- La mayoría de los programas externos se reemplazaron por código propio; los que quedan están en [Programas externos](External-programs.md). Así, además, las funciones se comportan igual en todos los sistemas.
- Ya no hay un navegador Chromium integrado. Las páginas usan la vista web del sistema.
- La configuración está en la carpeta del usuario y ya no junto al programa. La configuración antigua se importa.

## Problemas corregidos en la versión 17.0

| Problema | Solución |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Carátulas y carpetas de red en la PS3 | Las bibliotecas guardan las carátulas como imágenes junto a los backups. La biblioteca de PS3 lee desde la consola el disco duro, las unidades USB y las carpetas de red de ps3netsrv. Una página nueva renombra backups |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) El creador de PS Classics se cierra de forma inesperada | El creador se reescribió y no necesita ningún programa `crc` |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) La versión para macOS no se inicia | La versión para macOS usaba partes para Linux. Ahora es una aplicación de Mac completa para Apple Silicon e Intel, con firma, menú propio y los atajos de teclado de macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) Paquetes de PS5 en formato FIH | Compatibles con la biblioteca, el visor y la información del paquete |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Campos poco claros al descifrar una imagen de PS3 | Cada operación tiene su propia página con campos rotulados |

### Todo el programa

- La búsqueda de actualizaciones siempre decía “Se encontró una actualización” y, sin conexión, “actualizado”.
- Los archivos, las carpetas y el archivo de configuración solo se encontraban si el programa se iniciaba desde su propia carpeta.
- Una sola carpeta ilegible o un solo archivo dañado cerraba el programa mientras se cargaba una biblioteca. Ahora, esos elementos aparecen como omitidos, con el motivo.
- Al copiar un backup siempre aparecía “correcto”, también después de un error. En Linux y macOS, la copia terminaba en un lugar incorrecto.
- Al cargar bibliotecas, buscar paquetes o transferir archivos por FTP, la ventana se bloqueaba durante segundos o minutos.
- La música seguía sonando después de cerrar una ventana y, si faltaba un reproductor, el programa se cerraba.
- Las descargas continuaban de forma invisible después de cerrar su ventana o reemplazaban un archivo sin preguntar.
- Los cambios en la configuración se perdían si el archivo de configuración todavía no existía.
- En Linux y macOS, los programas no tenían permiso de ejecución después de una actualización.
- En FreeBSD, el programa no tenía sonido y sus páginas mencionaban paquetes que FreeBSD no tiene. Ahora funcionan allí el sonido, las unidades USB, la grabación de discos, el servidor de red para la PS3 y los programas de Windows.

### PS1, PS2 y tarjetas de memoria

- La búsqueda ampliada de ID de título nunca encontraba ninguno. Los discos con otros nombres de carpeta o con ID japoneses, coreanos y asiáticos se quedaban sin título.
- Las imágenes CSO aparecían sin ID, título ni carátula.
- “Enviar a PS4 o PS5” ponía el juego en el campo de los payloads.
- Los archivos de BIOS se copiaban en un lugar incorrecto, así que ePSXe volvía a preguntar en cada inicio.
- El convertidor para POPS escribía tiempos incorrectos en algunos discos y dejaba datos aleatorios en el silencio que agrega.

### PS3

- El descifrado de imágenes nunca funcionó en Linux.
- El desempaquetador de firmware se detenía a mitad de los archivos de firmware más recientes.
- El `fwpkg` incluido cortaba el final de los paquetes de CoreOS al cifrarlos.
- Al extractor de recursos le faltaban sus archivos de definición y no podía funcionar.
- En la consola, las listas de carpetas para ps3netsrv solo mostraban la primera carpeta.

### PS4

- Los paquetes de homebrew y los paquetes de otras consolas cerraban la biblioteca.
- “Detener PPPwn” iniciaba un segundo PPPwn. En Linux y macOS, PPPwn no podía funcionar en absoluto.
- En Linux y macOS, el extractor de paquetes no se podía iniciar.
- Creador de PS Classics: no funcionaba en Windows, usaba archivos incorrectos para la tarjeta de memoria y la configuración, perdía opciones configuradas, empaquetaba imágenes deformadas y reportaba éxito o error al azar.

### PS5

- Al renombrar un juego o cambiar su tipo, se eliminaban de `param.json` todos los valores que el programa no conocía.
- Los paquetes en formato FIH se omitían y la ventana de progreso se quedaba abierta.
- Un solo backup dañado impedía que la biblioteca cargara los demás.
- Bloquear actualizaciones de aplicaciones, Administrador de notificaciones e Instalador del navegador web eliminaban la base de datos de la consola antes de que llegara la nueva. Si se perdía la conexión, la consola podía quedarse sin ella.
- “Verificar antes de instalar”, del instalador del navegador web, y el volcado por FTP no podían conectarse.
- Los creadores de accesos directos y de paquetes mostraban “¡PKG creado!” después de un error.
- Una carpeta de un proyecto de paquete recibía el nombre de su carpeta superior.

### PSX DVR

- En la versión 16, las páginas de la PSX no tenían ninguna función. Todas las funciones de la versión 15 están de vuelta, ahora también para Linux.
- La versión 15 usaba la primera unidad que parecía correcta. Ahora eliges tú la unidad, y el programa la vuelve a verificar antes de cada cambio.
- La instalación continuaba después de un error de un programa externo. Ahora se detiene y muestra el mensaje.

### PSP y PS Vita

- Los números de los archivos PARAM.SFO se leían mal, por ejemplo, la región.
- `pspdecrypt`, que necesitan los paquetes de PSP para la PS4, no se iniciaba en las distribuciones de Linux actuales.
- `pkg2zip` para Linux solo se iniciaba en distribuciones de 2023 o posteriores.
- En las Mac con procesador de Apple, `pkg2zip` y `rcomage` necesitaban Rosetta.

## Eliminado en la versión 17.0

- El explorador de NoPayStation con licencias automáticas y la búsqueda en línea de claves zRIF. El extractor de paquetes de PS Vita usa la clave zRIF que escribes tú.
- El parcheador DNAS para juegos de PS2.
- La página para las imágenes de copias de seguridad de PS Vita (`.psvimg`), que solo decía “Todavía no está lista”.
- Descargas que ya no existen en ningún lugar.
- Los programas ffplay, npcap y Chromium que venían incluidos. PS Multi Tools reproduce los sonidos por sí mismo y Npcap se descarga de su página oficial.
