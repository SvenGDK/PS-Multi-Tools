<!-- This guide comes from Translations/Guides/es.po. Change its texts there, see Docs/Translations.md. -->

# Solución de problemas

## El programa no se inicia

| Sistema | Qué hacer |
| --- | --- |
| Windows | Descomprime primero el archivo completo. No inicies el programa dentro del archivo comprimido. |
| Linux | Ejecuta el instalador para tu distribución (consulta [Instalación](Installation.md)). Inicia el programa en una terminal para ver el mensaje. `Couldn't find a valid ICU package` significa que falta el paquete `libicu`. |
| macOS | “No se ha abierto PSMultiTools.app”: pulsa **Aceptar** y, después, **Abrir igualmente** en **Ajustes del Sistema > Privacidad y seguridad**. “PSMultiTools.app está dañado” aparece cuando se han añadido archivos al programa antes de su primer inicio. Quita la marca de descarga con `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Comprueba con `kldstat` que el módulo `linux64.ko` esté cargado. `service linux start` lo carga. |
| Android | La aplicación necesita Android 8 o posterior. “La aplicación no se ha instalado debido a un conflicto con un paquete” significa que el dispositivo tiene una versión con otra firma, por ejemplo, tu propia compilación. Desinstala primero esa versión. |
| iPhone y iPad | “Desarrollador no fiable”: confía en tu cuenta de Apple en **Ajustes > General > VPN y gestión de dispositivos**. “Se requiere el modo de desarrollador”: actívalo en **Ajustes > Privacidad y seguridad**. “Imposible verificar la app”: conecta el dispositivo a internet e inténtalo de nuevo. “PS Multi Tools ya no está disponible”: los 7 días de tu firma han terminado; [renueva la aplicación](Installation.md#renovar-o-actualizar-la-aplicación). |

## La aplicación no se puede instalar en un iPhone o iPad

| Problema | Qué hacer |
| --- | --- |
| El ordenador no encuentra el dispositivo | Desbloquea el dispositivo y toca **Confiar**. Prueba con otro cable. En Windows, PS Multi Tools necesita la aplicación Dispositivos Apple (Apple Devices) de Microsoft Store. Ábrela una vez. Sideloadly, en cambio, necesita iTunes y iCloud de la página web de Apple. |
| “This device has reached the maximum number of installed apps using a free developer profile” | Una cuenta de Apple gratuita permite tres aplicaciones instaladas mediante sideloading en un dispositivo. Elimina una de las otras. |
| “Your maximum App ID limit has been reached” | Una cuenta de Apple gratuita puede firmar diez aplicaciones distintas en 7 días. Espera unos días o usa otra cuenta de Apple. |
| “Could not find AltServer” | Inicia AltServer en el ordenador. El dispositivo tiene que estar en la misma red Wi-Fi o conectado con un cable. |
| Falla el inicio de sesión con tu cuenta de Apple | Comprueba la contraseña en [account.apple.com](https://account.apple.com). Después, actualiza PS Multi Tools o el otro programa. Apple cambia su inicio de sesión de vez en cuando. |
| “Apple ha bloqueado esta cuenta” | Desbloquéala en [iforgot.apple.com](https://iforgot.apple.com) o usa otra cuenta. Apple bloquea cuentas, por ejemplo, después de varias contraseñas incorrectas o de mucho tiempo sin iniciar sesión. |
| “Ninguno de los servidores que identifican este ordenador ante Apple está disponible en este momento” | Estos servidores los gestionan voluntarios. Inténtalo más tarde o usa otro programa. |
| Tu cuenta tiene demasiados certificados | PS Multi Tools muestra los certificados de tu cuenta. Elige uno antiguo que se pueda reemplazar. Las aplicaciones instaladas con él dejarán de funcionar hasta que vuelvas a instalarlas. |

[Instalación](Installation.md#iphone-y-ipad) describe todos los pasos.

## La aplicación no se puede instalar con cable en un dispositivo Android

| Problema | Qué hacer |
| --- | --- |
| El ordenador no encuentra el dispositivo | Activa **Depuración por USB** en las opciones para desarrolladores y usa un cable que también transfiera datos. Algunos fabricantes ofrecen un controlador para Windows en su página web. |
| “Permite la depuración por USB en el dispositivo” | Desbloquea el dispositivo y confirma la pregunta. Si no aparece, desconecta el cable y vuelve a conectarlo. |
| “Tu usuario no tiene permisos para este dispositivo” en Linux | Instala el paquete con las reglas de udev, por ejemplo, `android-sdk-platform-tools-common` en Debian y Ubuntu o `android-udev` en Arch. Después, vuelve a conectar el dispositivo. |
| “El dispositivo no ha permitido la instalación” | Confirma la pregunta en el dispositivo. En los dispositivos de Xiaomi, activa **Instalar vía USB** en las opciones para desarrolladores. |

## Una herramienta dice que falta un programa o un archivo

El mensaje indica el archivo y su carpeta. Copia allí el archivo o descarga la versión completa, que contiene más archivos que una actualización.
Algunos programas pertenecen a Sony y no forman parte de PS Multi Tools. Consulta [Programas externos](External-programs.md).

Un antivirus puede eliminar algunos de los programas porque modifican archivos ejecutables o unidades. Restaura el archivo y añade una excepción para la carpeta de PS Multi Tools.

## Sin sonido ni vídeo en Linux y FreeBSD

En Linux, instala VLC (consulta [Instalación](Installation.md)). PS Multi Tools usa sus bibliotecas. Sin ellas, los sonidos se reproducen con `mpv`, `ffplay` o `cvlc` si alguno de ellos está instalado.
En FreeBSD, instala `ffmpeg` o `mpv`. Allí no se pueden reproducir vídeos dentro del programa.

## macOS dice que un programa necesita Rosetta

Wine y algunos emuladores están hechos para procesadores Intel. Escribe una vez `softwareupdate --install-rosetta` en el Terminal.

## macOS inicia el programa desde una carpeta temporal

Esto ocurre hasta que mueves `PSMultiTools.app` con el Finder. Sal del programa, muévelo a la carpeta Aplicaciones (`Applications`) e inícialo allí. De lo contrario, las actualizaciones y los archivos de `Tools` no funcionan.

## Las páginas dentro del programa se quedan vacías

Estas páginas necesitan la vista web del sistema: WebView2 en Windows (incluido en Windows 11; para Windows 10, descárgalo de [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)) y WebKitGTK en Linux. Sin ella, y siempre en FreeBSD, la página muestra un botón que abre tu navegador.

## Falla una descarga

- “El archivo ya no está disponible en el servidor”: el proyecto ha quitado el archivo. Abre la página del proyecto con el botón de la flecha.
- “Esta compilación no tiene ninguna dirección para el servidor de descargas”: escribe una dirección en **Ajustes > Descargas** o usa la versión oficial.
- “La suma de verificación del archivo descargado es incorrecta”: la transferencia se ha dañado. Iníciala de nuevo.

## Informar de un problema

1. Abre **Acerca de > Archivos de registro**. El archivo más reciente tiene la fecha de hoy. La aplicación para Android te permite guardarlo o compartirlo; la de iPhone y iPad, compartirlo.
2. Abre **Acerca de > Informar de un problema** y describe los pasos, tu sistema y la versión.
3. Adjunta el archivo de registro. Contiene rutas de tus archivos, así que quita lo que no quieras compartir.
