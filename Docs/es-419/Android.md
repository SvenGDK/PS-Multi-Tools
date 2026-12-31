<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Android

PS Multi Tools funciona en teléfonos, plegables y tablets con Android 8 o posterior. Ofrece la mayoría de las herramientas del programa de escritorio, todas las descargas y guías y los mismos 18 idiomas. En [Instalación](Installation.md#android) se explican los pasos y los permisos.

![Página de inicio, herramientas y descargas en la pantalla exterior de un plegable](../images/android-phone.png)

## Primeros pasos

- **Inicio** contiene las acciones más habituales, el botón para abrir archivos, tu biblioteca y las consolas.
- **Herramientas** lo muestra todo ordenado por finalidad, **Descargas** contiene homebrew, payloads y firmware, y **Actividad** muestra las tareas en curso y las terminadas.
- La página de cada consola contiene su dirección, sus herramientas, sus descargas y sus guías.
- La búsqueda encuentra herramientas, descargas y consolas, por ejemplo, “webman”, “iso” o “kstuff”.
- Mantén presionado el ícono de la aplicación en la pantalla de inicio para abrir directamente **Enviar paquetes**, **Envío de payloads**, **Archivos de la consola** o **Compartir juegos**.

En los teléfonos, las páginas principales están en la parte inferior. En las pantallas anchas están a un costado y el contenido se reparte en dos columnas: a la izquierda, los datos que ingresas; a la derecha, el progreso y los resultados. Todo lo que hayas escrito se conserva si pliegas el dispositivo, lo giras o abres otra página.

![Página de inicio y descargas en la pantalla interior de un plegable](../images/android-foldable.png)

## Enviar paquetes

La herramienta [Enviar PKG](PS5.md#enviar-pkg) instala juegos, actualizaciones y complementos en una PS4 o PS5. El dispositivo y la consola tienen que estar en la misma red.

1. Inicia un instalador en la consola, por ejemplo, Remote Package Installer en la PS4 o etaHEN en la PS5. En la [tabla](PS5.md#enviar-pkg) aparecen todos.
2. Abre **Enviar paquetes** y escribe una vez la dirección de la consola. El botón con la antena parabólica la encuentra.
3. Presiona **Agregar archivos** y elige paquetes del dispositivo, de una unidad USB o de la nube. También puedes compartir paquetes con PS Multi Tools desde un administrador de archivos.
4. Presiona **Enviar**.

La transferencia continúa aunque uses otra aplicación o apagues la pantalla. Una notificación muestra el progreso. La consola descarga los paquetes del dispositivo, así que no te desconectes de la red hasta que la página muestre **Enviado**.

## Abrir un archivo

| Desde | Cómo |
| --- | --- |
| PS Multi Tools | **Abrir archivo** o **Abrir carpeta** en la página de inicio |
| Un administrador de archivos o navegador | **Compartir** o **Abrir con** y después **PS Multi Tools** |
| Una segunda ventana en la pantalla | Arrastra los archivos a la ventana de PS Multi Tools |

La aplicación examina el contenido del archivo y abre la herramienta adecuada. Si hay varias posibles, eliges una.

## Dónde se guardan los archivos

- Los archivos nuevos se guardan en `Download/PS Multi Tools`. En **Configuración > Archivos** puedes cambiar la carpeta, por ejemplo, a una tarjeta de memoria.
- Cada resultado tiene botones para abrir la carpeta, compartir el archivo y abrirlo con otra herramienta.
- La aplicación solo ve los archivos y las carpetas que eliges en el diálogo de Android. Recuerda las carpetas de la biblioteca y del servidor de red hasta que las quites.
- Antes de reemplazar un archivo, la herramienta pregunta.
- Desde Android 11, una aplicación no puede modificar los archivos que otra aplicación guardó en `Download`. En ese caso, PS Multi Tools usa un nombre libre, como `game (2).pkg`. Lo mismo ocurre con los archivos de una instalación anterior de PS Multi Tools.

## Biblioteca

La biblioteca muestra en un solo lugar los juegos, los paquetes y las imágenes de disco de todas las consolas, con carátulas, ID, versiones y tamaños. Presiona **Agregar carpeta** y elige una carpeta del dispositivo, de una tarjeta de memoria o de una unidad USB. La aplicación también lee las subcarpetas.

- Los botones de la parte superior filtran por consola y grupo; el campo filtra por título o ID.
- Toca una carátula para ver los detalles y las herramientas adecuadas, por ejemplo, Enviar PKG.
- En los detalles, **Abrir con** pasa un juego de PS1, PS2 o PSP a otra aplicación, por ejemplo, un emulador.
- Los juegos de PS1 y PS2 obtienen sus títulos de los archivos `ps1ids.txt` y `ps2ids.txt`. Si en **Configuración > Listas de títulos** no aparece ningún número de juegos para ellos, agrega allí tus propios archivos. La versión completa del programa de escritorio los tiene en su carpeta `Tools`.

## Tareas

Las transferencias, las descargas y las conversiones continúan cuando sales de la página o de la aplicación. La notificación muestra el progreso y tiene un botón para cancelar. Android finaliza las descargas y conversiones que pasan más de seis horas en segundo plano. En ese caso, abre la aplicación y presiona **Reintentar**: las descargas continúan donde se detuvieron.

Algunos fabricantes detienen las aplicaciones en segundo plano para ahorrar energía. Si una transferencia larga se interrumpe con la pantalla apagada, abre la configuración del sistema para PS Multi Tools y permite el uso de la batería sin restricciones.

La aplicación anota todos los errores en un archivo de registro. En **Configuración > Acerca de PS Multi Tools > Archivos de registro** puedes guardarlo o compartirlo para [reportar un problema](Troubleshooting.md#reportar-un-problema).

## Herramientas

Los enlaces llevan a la descripción de cada herramienta. Los pasos son los mismos que en una computadora.

### Conexión con la consola

| Herramienta | Consolas | Función |
| --- | --- | --- |
| [Buscar consolas](Tools-for-all-consoles.md#buscar-consolas) | PS3, PS4, PS5 | Busca en la red y guarda las direcciones para todas las herramientas |
| [Enviar PKG](PS5.md#enviar-pkg) | PS4, PS5 | Instala paquetes a través de la red |
| [Enviar payloads](PS5.md#enviar-payloads) | PS4, PS5 | Envía payloads, y juegos de PS2 al cargador de mast1c0re |
| [Explorador FTP](Tools-for-all-consoles.md#explorador-ftp) | PS3, PS4, PS5 | Copia, renombra y elimina archivos de la consola |
| [Capturas de pantalla y videos](Tools-for-all-consoles.md#capturas-de-pantalla-y-videos) | PS4, PS5 | Los copia al dispositivo y guarda las imágenes HDR como JPG |
| [Compartir con la PS3](PS3.md#compartir-con-la-ps3) | PS3 | Permite jugar en la PS3 los backups del dispositivo |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Inicia y expulsa juegos, instala paquetes y abre la interfaz web |
| [Información de la consola y acciones rápidas](PS5.md#herramientas-para-la-consola) | PS5 | Lee versiones y temperaturas, desactiva y activa kstuff |
| [Verificación de puertos](PS5.md#herramientas-para-la-consola) | PS5 | Muestra qué servicios responden |
| [Registro del kernel](PS5.md#herramientas-para-la-consola) | PS5 | Muestra el registro en tiempo real, con filtros |
| [Volcado por FTP](PS5.md#herramientas-para-la-consola) | PS5 | Copia el juego en ejecución, un disco, cualquier carpeta o las bibliotecas del sistema |
| [Administrador de homebrew](PS5.md#administrador-de-homebrew) | PS5 | Instala y edita el homebrew del payload websrv |
| [Administrador de notificaciones](PS5.md#funciones-que-modifican-bases-de-datos) | PS5 | Agrega accesos directos a las notificaciones |
| [Configuración de etaHEN](PS5.md#herramientas-para-la-consola) | PS5 | Cambia la configuración de etaHEN |
| [Bloquear actualizaciones de aplicaciones](PS5.md#funciones-que-modifican-bases-de-datos) | PS5 | Evita que la PS5 pida la actualización de una aplicación |
| [Herramientas de YouTube](PS5.md#herramientas-para-la-consola) | PS5 | Archivo de datos, actualización por USB, instalación y payloads para Y2JB |
| [Instalador del navegador web](PS5.md#funciones-que-modifican-bases-de-datos) | PS5 | Agrega el navegador web a la pantalla de inicio |
| [Descifrador de SELF](PS5.md#descifrador-de-self) | PS5 | Envía un payload de descifrado y muestra sus mensajes |
| [Compilador de payloads](PS5.md#compilador-de-payloads) | PS5 | Compila dos payloads con tu configuración en GitHub |

### Paquetes

| Herramienta | Consolas | Función |
| --- | --- | --- |
| [Información del paquete](Tools-for-all-consoles.md#información-del-paquete) | Todas | Muestra el título, las versiones, las imágenes, los archivos y los trofeos |
| [Combinar paquetes divididos](PS5.md#combinar-paquetes-divididos) | PS4, PS5 | Une las partes de un juego o de una actualización |
| [Crear paquete de PS5](PS5.md#crear-paquete-de-ps5) | PS5 | Empaqueta la carpeta de una aplicación como paquete con firma falsa |
| [Acceso directo en la pantalla de inicio](PS5.md#acceso-directo-en-la-pantalla-de-inicio) | PS5 | Crea un paquete que abre una página web o una aplicación |
| [Visor de paquetes de PS5](PS5.md#visor-de-paquetes-de-ps5) | PS5 | Muestra el contenido de un paquete y guarda partes de él |
| [Extraer paquete de PS5](PS5.md#extraer-paquete-de-ps5) | PS5 | Extrae paquetes con firma falsa y otros con su código de acceso |
| [Verificar paquete de PS5](PS5.md#verificar-paquete-de-ps5) | PS5 | Muestra si kstuff acepta un paquete |
| [Verificar aplicación de PS5](PS5.md#verificar-aplicación-de-ps5) | PS5 | Muestra qué impide que se inicie una aplicación |
| [Backup de disco de PS5](PS5.md#backup-de-disco-de-ps5) | PS5 | Une las partes de un disco en un solo paquete |
| [Actualizaciones de juegos](PS5.md#actualizaciones-de-juegos) | PS5 | Busca, descarga y combina actualizaciones oficiales |
| [Extractor de paquetes de PS4](PS4.md#extractor-de-paquetes-de-ps4) | PS4 | Extrae paquetes con firma falsa y otros con su código de acceso |
| [Detalles de la tienda](PS4.md#detalles-de-la-tienda) | PS4 | Muestra la página de un paquete en la tienda |
| [Extractor de paquetes de PS3 y PSP](PS3.md#extractor-de-paquetes-de-ps3-y-psp) | PS3, PSP | Extrae todos los archivos |
| [Extractor de paquetes de PS Vita](PS-Vita.md#extractor-de-paquetes-de-ps-vita) | PS Vita | Extrae juegos, actualizaciones, complementos y temas |
| [Empaquetador de PBP](PSP.md#empaquetador-de-pbp) | PSP | Separa un archivo PBP en sus partes y crea uno nuevo |
| [Archivos PAK y paquetes STAR](PS2.md#archivos-pak-y-paquetes-star) | PS2, PSX | Los muestra, los extrae y los crea |

### Imágenes de disco y editores

| Herramienta | Consolas | Función |
| --- | --- | --- |
| [Convertidor de BIN/CUE](PS1.md#convertidor-de-bincue) | PS1, PS2 | Convierte a ISO y WAV, combina y divide pistas |
| [Convertidor para POPS](PS1.md#convertidor-para-pops) | PS1, PS2 | Convierte imágenes de PS1 en archivos VCD, y viceversa |
| [Convertidor de CSO](PSP.md#convertidor-de-cso) | PSP | Comprime imágenes a CSO o ZSO y las vuelve a descomprimir |
| [Parcheador ESR](PS2.md#parcheador-esr) | PS2 | Prepara imágenes de DVD para ESR |
| [Herramientas ISO de PS3](PS3.md#herramientas-iso-de-ps3) | PS3 | Crea, extrae, parchea, divide, une y descifra imágenes |
| [Editor de PARAM.SFO](Tools-for-all-consoles.md#editor-de-paramsfo) | PS3, PS4, PSP, PS Vita | Crea y edita archivos PARAM.SFO |
| [Editor de param.json y editor de manifest.json](PS5.md#editor-de-paramjson-y-editor-de-manifestjson) | PS5 | Crea y edita ambos archivos |
| [Convertidor de trucos](PS2.md#convertidor-de-trucos) | PS2 | Convierte trucos PNACH en códigos RAW, y viceversa |

### Archivos, unidades y archivos del sistema

| Herramienta | Consolas | Función |
| --- | --- | --- |
| [Renombrar backups](Tools-for-all-consoles.md#renombrar-backups) | Todas | Renombra carpetas, paquetes e imágenes según un patrón |
| [Multimedia de juegos](PS5.md#multimedia-de-juegos) | PS5 | Muestra y reproduce los videos, los sonidos, las imágenes y las fuentes de un juego |
| [Sonidos AT9](PS5.md#convertidor-de-at9) | PS4, PS5 | Reproduce archivos AT9 y los guarda como WAV |
| [Archivos de recursos (RCO)](PS5.md#archivos-de-recursos-rco) | PS4, PS5, PS Vita | Muestra y guarda imágenes, sonidos y textos |
| [Tarjetas de memoria](PS2.md#tarjetas-de-memoria) | PS2 | Abre, crea y modifica imágenes de tarjetas de memoria |
| [Grabador de unidades USB](PS4.md#grabador-de-unidades-usb) | PS4, PS5 | Graba una imagen en una unidad USB y compara el resultado |
| [Backport](PS5.md#backport) | PS5 | Reduce la versión del SDK para que un juego se inicie en un firmware anterior |
| [Firma falsa de programas](PS5.md#firma-falsa-de-programas) | PS5 | Firma programas descifrados para activadores de homebrew |
| [Parcheador de bibliotecas](PS5.md#parcheador-de-bibliotecas) | PS5 | Aplica y crea parches BPS |
| [Desempaquetador de PUP](PS4.md#desempaquetador-de-pup) | PS4, PS5 | Divide una actualización descifrada en sus partes |
| [Desempaquetador de firmware de PS3, corrector de TAR y lector de SELF](PS3.md#más-herramientas) | PS3 | Extrae actualizaciones, corrige archivos TAR y muestra el encabezado de los programas |

## Lo que solo puede hacer el programa de escritorio

| Función | Motivo |
| --- | --- |
| Grabador de discos | Android no tiene funciones para unidades de disco |
| Disco duro y menú de la PSX | Los programas para este disco duro no existen para Android |
| PPPwn | Envía tramas Ethernet. Android no permite que las aplicaciones lo hagan |
| Emuladores | PS Multi Tools inicia emuladores para computadoras. En la biblioteca de la aplicación, **Abrir con** pasa un juego de PS1, PS2 o PSP a una aplicación de emulación |
| Editor de proyectos de paquetes | Un proyecto GP5 describe carpetas de una computadora |
| Paquetes de PS Classics | Necesitan archivos de emuladores que solo incluye la versión completa del programa de escritorio |
| Creador de KELF, herramientas de CoreOS, archivos de recursos de la PS3, contenido PFS de la PS Vita, convertidor de PBP e ISO | Estas herramientas inician programas que no existen para Android |
| Crear sonidos AT9 | El codificador es un programa para Windows. La aplicación reproduce archivos AT9 y los convierte a WAV |
| Adaptador de tarjetas de memoria de la PS3 | Sus programas no existen para Android. La aplicación trabaja con imágenes de tarjetas de memoria |
| Extraer archivos RAR | La licencia del código de RAR no es compatible con la licencia de la aplicación |
| Música, fondos y exportación de la lista en la biblioteca, backups en la consola | La biblioteca de la aplicación muestra los archivos de tu dispositivo y se mantiene sencilla para las pantallas pequeñas |
