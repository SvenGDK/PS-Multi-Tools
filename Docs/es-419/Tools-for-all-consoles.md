<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Herramientas para todas las consolas

## Aplicación para teléfono y tablet

Instala PS Multi Tools en tu [iPhone o iPad](iOS.md) o en tu [dispositivo Android](Android.md). Puedes abrir esta herramienta con **Instalar la aplicación** en la página de inicio o encontrarla con la búsqueda.

![Instalación de la aplicación en un teléfono](../images/install-app.png)

| Dispositivo | Qué necesitas |
| --- | --- |
| iPhone y iPad | Un cable y una cuenta de Apple; basta con una gratuita. En [Instalación](Installation.md#instalar-con-ps-multi-tools) se explican todos los pasos |
| Android con cable | Depuración por USB: abre **Configuración > Acerca del teléfono** y toca siete veces el número de compilación. Los dispositivos Samsung lo muestran en **Información de software**. Después, activa **Depuración por USB** en las opciones para desarrolladores, conecta el dispositivo y autoriza en él esta computadora |
| Android sin cable | La cámara: escanea el código QR de la página. El navegador del dispositivo descarga la aplicación de GitHub |

Para los dispositivos Android conectados con un cable, PS Multi Tools usa el programa `adb` de Google. Si tu computadora no lo tiene, la página lo descarga de Google cuando lo autorizas.

La página siempre instala la versión más reciente. Con **Elegir un archivo** instalas un archivo `.ipa` o `.apk` de tu computadora. Tu configuración se conserva al instalar una versión nueva sobre la anterior.

Un iPhone o iPad solo inicia aplicaciones firmadas. PS Multi Tools firma la aplicación con un certificado que Apple crea para tu cuenta. En este proceso intervienen estos servidores:

| Servidor | Qué recibe |
| --- | --- |
| Apple | Tu cuenta, una prueba de que conoces la contraseña, y el identificador y el nombre de tu dispositivo. Apple crea un certificado y un ID de aplicación en tu cuenta |
| Un servidor administrado por voluntarios, por ejemplo, ani.iloader.app o ani.sidestore.io | Un número aleatorio para esta computadora. El servidor calcula los códigos que una Mac enviaría al iniciar sesión. No recibe ni tu cuenta ni tu contraseña |

La sesión queda guardada en tu computadora, así que la próxima instalación no necesita la contraseña. **Cerrar sesión** la elimina. Si quieres, también se eliminan de tu cuenta el certificado y el ID de aplicación. En ese caso, la aplicación ya no se inicia en tus dispositivos.

## Información del paquete

Abre paquetes de PS3, PS4, PS5, PSP y PS Vita, `EBOOT.PBP`, `PARAM.SFO` y carpetas con juegos.

| Pestaña | Contenido |
| --- | --- |
| Detalles | Título, ID, versiones, firmware necesario, tipo, región, tamaño, idiomas. Se puede copiar cualquier valor |
| Archivos | Todos los archivos del paquete con su tamaño. Se pueden guardar archivos individuales o todos los archivos |
| PARAM.SFO o param.json | Todos los parámetros. Se pueden guardar o abrir en el editor |
| Imágenes | Ícono y fondos. Se guardan como PNG |
| Trofeos | Trofeos con sus imágenes, si el paquete los tiene |
| Cambios | Texto sobre los cambios de una actualización (PS4) |
| Sumas de verificación | CRC-32, MD5, SHA-1 y SHA-256, y un campo para compararlas con un valor conocido |

**Abrir con** pasa el archivo a las demás herramientas para esta consola.

Parte del contenido no se puede ver: los archivos de los paquetes de PS Vita necesitan la licencia del juego y los nombres de los trofeos de PS4 están cifrados.

## Editor de PARAM.SFO

Crea y edita archivos PARAM.SFO de PS3, PS4, PSP y PS Vita.

1. Abre un archivo o elige un tipo en **Nuevo**.
2. **Formulario** muestra los parámetros conocidos con su significado. Una cruz quita un parámetro del archivo; si escribes un valor, se agrega.
3. **Todos los parámetros** muestra todo el contenido del archivo como tabla, con el tipo y el tamaño del campo.
4. **Guardar** reemplaza el archivo; **Guardar como** crea uno nuevo.

El número que está junto a un campo indica cuántos de sus bytes se usan. El editor avisa de los valores que la consola no aceptaría. Los parámetros que no conoce se quedan en el archivo sin cambios.

## Explorador FTP

Muestra los archivos de esta computadora y los de la consola, unos al lado de otros.

1. Elige PS3, PS4 o PS5, verifica la dirección y presiona **Conectar**.
2. Selecciona archivos o carpetas y presiona **Subir** o **Descargar**. También puedes arrastrar archivos desde el escritorio.
3. Los botones que están encima de las listas crean carpetas, renombran y eliminan. Antes de eliminar, el programa pregunta e indica los nombres de los archivos.

Si una carpeta ya existe, eliges entre combinar, reemplazar y cancelar.

El menú de la derecha contiene más comandos. En la PS4 y la PS5, usa **Permitir escritura en carpetas del sistema** antes de modificar archivos de esas carpetas. Un cambio erróneo en ellas puede dejar inservible la consola, así que conserva una copia de cada archivo que reemplaces.

## Buscar consolas

Busca una PS3, PS4 o PS5 en tu red y guarda su dirección para todas las herramientas. Todos los campos para direcciones ofrecen la misma búsqueda con el botón de la antena parabólica.

- La PS4 y la PS5 responden con su nombre y su software del sistema, también en modo de reposo.
- La búsqueda reconoce una PS3 por la interfaz web o el servidor FTP de webMAN MOD.
- Un dispositivo que solo tiene puertos abiertos aparece como desconocido. En ese caso, eliges tú qué consola es.

## Capturas de pantalla y videos

Copia las capturas de pantalla y los videos de una PS4 o PS5 a esta computadora. La consola necesita un servidor FTP, por ejemplo, GoldHEN, etaHEN o ftpsrv. Los archivos de la consola no se modifican.

1. Elige la consola y presiona **Leer la lista**.
2. Elige un juego o los archivos que quieras.
3. Presiona **Copiar**.

Cada juego recibe su propia carpeta en `Captures`. La herramienta omite los archivos que ya están allí, así que puedes repetir la copia después de cada sesión.

La PS5 guarda las capturas de pantalla HDR como JPEG XR (`.jxr`). PS Multi Tools las muestra y las guarda como JPG. Desactiva **Guardar las capturas HDR como JPG** para conservar los archivos originales.

## Renombrar backups

Da a los backups nombres que siguen un mismo patrón, por ejemplo, `Title [BLES01234]`.

1. Elige una carpeta. El programa encuentra carpetas, paquetes e imágenes de disco; si quieres, también en todas las subcarpetas.
2. Elige un patrón o escribe el tuyo. Los botones insertan los campos:

| Campo | Contenido |
| --- | --- |
| `{Title}` | Título del juego |
| `{Id}` | ID de título |
| `{Region}` | En inglés: Europe, USA, Japan, Asia, Korea o China |
| `{Version}` | Versión del juego |
| `{Type}` | En inglés: Game, Update o Add-on |
| `{Console}` | PS3, PS4, etc. |
| `{ContentId}` | ID de contenido de un paquete |
| `{Firmware}` | Firmware mínimo |
| `{Redump}` | Nombre del disco en la base de datos de Redump, para imágenes de PS3 |
| `{Name}` | El nombre actual |

3. La lista muestra todos los nombres nuevos antes de que se cambie nada. Los nombres que ya existen se marcan y se omiten.
4. Presiona **Renombrar**.

Con **Renombrar también carátulas y claves**, los archivos con el mismo nombre también reciben el nombre nuevo. Los archivos CUE se modifican para que sigan encontrando sus archivos BIN. **Deshacer últimos cambios** devuelve a todos los elementos sus nombres anteriores, también después de reiniciar el programa.

## Grabador de discos

Graba imágenes ISO en discos CD, DVD y Blu-ray.

1. Inserta un disco vacío o regrabable y elige la unidad.
2. Elige la imagen. La página muestra si cabe en el disco.
3. Presiona **Grabar disco**.

| Opción | Significado |
| --- | --- |
| Verificar el disco después de grabarlo | Vuelve a leer el disco y lo compara con la imagen. Tarda más o menos lo mismo que la grabación |
| Finalizar el disco | Después no se puede agregar nada más. Los discos finalizados funcionan en más reproductores y consolas |
| Velocidad | Una velocidad menor ayuda cuando los discos se leen mal |

Los discos regrabables con contenido se borran después de preguntar. **Borrar disco** solo hace eso.

Windows y macOS graban con sus propias funciones. Linux y FreeBSD necesitan el paquete `xorriso`.

## Paquetes de PS Classics

Crea un paquete para la PS4 o la PS5 a partir de un juego propio de PS1, PS2 o PSP. El paquete contiene un emulador, que no forma parte del código fuente. La página indica la carpeta en la que tiene que estar: `Tools/PS4/emus`.

1. Elige la consola del juego y agrega los discos en orden.
2. El título y el ID de título vienen del disco. Cámbialos si hace falta. En la consola, dos paquetes con el mismo ID de título se reemplazan entre sí.
3. Elige el ícono y el fondo o conserva las imágenes del emulador.
4. Cambia la configuración del emulador solo si el juego lo necesita. Para muchos juegos de PS2, la página ofrece configuraciones de una base de datos.
5. Elige una carpeta de destino y presiona **Crear paquete**.

La consola tiene que aceptar paquetes con firma falsa, por ejemplo, con GoldHEN en la PS4.

| Opción | Se usa para |
| --- | --- |
| Comprimir el paquete | Un paquete más pequeño. Desactívalo si el juego no se inicia |
| Valor de LibCrypt (PS1) | Juegos europeos de PS1 con esta protección contra copia. Los valores conocidos se completan automáticamente |
| Tarjeta de memoria (PS2) | Tus propias partidas guardadas en las tarjetas de memoria del juego |
| Parche de pantalla panorámica (PS2) | Imagen en 16:9 para los juegos que tienen un parche en la base de datos |
| Descifrar EBOOT.BIN (PSP) | La mayoría de los juegos de PSP. El emulador solo inicia programas sin cifrar |

## Emuladores

Muestra los emuladores para cada consola y el programa que se usa para ella. PS Multi Tools encuentra por sí mismo los emuladores instalados y los del [archivo comprimido con emuladores](Installation.md#emuladores). Con **Elegir programa** puedes usar otro.

Algunos emuladores necesitan archivos de tu propia consola antes de iniciar juegos. **Agregar archivo de BIOS** copia un archivo de BIOS de PS1 o PS2 en la carpeta correcta. El firmware de la PS3 y de la PS Vita se instala la primera vez que inicias un juego.
