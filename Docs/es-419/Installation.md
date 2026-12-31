<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Instalación

PS Multi Tools funciona en Windows, Linux, macOS y FreeBSD, y como aplicación en Android, iPhone y iPad. El entorno de ejecución de .NET forma parte del programa, así que no tienes que instalarlo.

| Sistema | Requisitos |
| --- | --- |
| Windows | Windows 10 u 11 de 64 bits |
| Linux | PC de 64 bits (x86-64) con escritorio, una distribución de 2019 o posterior (glibc 2.28) |
| macOS | macOS 14 o posterior, Apple Silicon o Intel |
| FreeBSD | FreeBSD 14 o posterior con la capa de compatibilidad con Linux |
| Android | Teléfono, plegable o tablet con Android 8 o posterior |
| iPhone y iPad | iOS 17, iPadOS 17 o posterior, una cuenta de Apple y una computadora para la primera instalación |

## Windows

1. Descarga la versión más reciente para Windows desde la [página de versiones](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Descomprime el archivo en una carpeta en la que puedas escribir, por ejemplo, `C:\PS Multi Tools`. No uses `C:\Program Files`, porque las actualizaciones necesitan permiso de escritura.
3. Inicia `PSMultiTools.exe`.

Algunas herramientas necesitan un controlador. La página de la herramienta te avisa si falta:

| Controlador | Necesario para |
| --- | --- |
| Adaptador de tarjetas de memoria (lo instala la página **Tarjetas de memoria**) | Tarjetas de memoria físicas de PS2 |
| [Npcap](https://npcap.com/#download) | PPPwn |
| Controlador NBD (lo instala la página **Proyectos** de la PSX) | Disco duro de la PSX por la red |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Mostrar una partición de la PSX como unidad |

Algunos programas externos necesitan un entorno de ejecución de C++ de Microsoft. La mayoría de las computadoras ya tienen el primero:

| Entorno de ejecución | Necesario para |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Disco duro de la PSX por la red |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Descifrar contenido de la PS Vita |

## Linux

1. Descarga la versión más reciente para Linux y descomprímela, por ejemplo, en `~/PS Multi Tools`.
2. Ejecuta una vez el instalador para tu distribución. Instala los paquetes que necesita el programa y agrega una entrada al menú de aplicaciones:

| Distribución | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Inicia `./PSMultiTools` o usa la entrada del menú de aplicaciones.

Los scripts admiten dos opciones. `--minimal` instala solo lo que el programa necesita para iniciarse. `--dry-run` muestra los comandos y no cambia nada.
Si tu sistema no tiene `sudo`, inicia una sesión de root con `su` y ejecuta el script. El programa sigue perteneciendo al usuario propietario de su carpeta.

Si prefieres instalar los paquetes por tu cuenta, estos son los grupos:

| Finalidad | Debian y Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Inicio del programa | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Sonido y video | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Páginas web dentro del programa | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Grabar discos | xorriso | xorriso | libisoburn |
| Adaptador de tarjetas de memoria de la PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Descifrar contenido de la PS Vita | libcurl4 | libcurl | curl |
| Unidad de la PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Imágenes de disco como unidades | udisks2 | udisks2 | udisks2 |
| Emuladores del archivo comprimido de la versión | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Caracteres japoneses, coreanos y chinos | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Programas de Windows | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Todo es opcional excepto la primera fila. Si falta un paquete, solo falta la función indicada.

El propio programa se inicia en distribuciones de 2019 o posteriores. Dos programas externos necesitan una más reciente:

| Función | Distribuciones más antiguas compatibles |
| --- | --- |
| Instalar juegos en la unidad de la PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Firmar programas de la PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

Si usas programas de Windows, como `at9tool`, con Wine, ejecuta una vez `./Installers/WineVCRuntimes.sh` sin sudo. Instala los entornos de ejecución de C++ que necesitan estos programas.

## macOS

1. Descarga la versión para tu Mac: `osx-arm64` para Apple Silicon, `osx-x64` para Intel.
2. Descomprímela y mueve `PSMultiTools.app` a la carpeta Aplicaciones (`Applications`). Las actualizaciones y los archivos propios solo funcionan allí.
3. Inicia el programa. No tiene un certificado de pago de Apple, así que macOS dice que no pudo verificarlo. Presiona **Listo**.
4. Abre **Configuración del Sistema > Privacidad y seguridad**, desplázate hacia abajo y presiona **Abrir de todos modos**. Solo tienes que hacerlo una vez.
5. macOS pregunta si el programa puede buscar dispositivos en la red local. Permítelo. De lo contrario, no podrá conectarse a ninguna consola.

En lugar de los pasos 3 y 4, puedes quitar la marca de descarga en la Terminal:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Algunas funciones usan paquetes de [Homebrew](https://brew.sh):

| Paquete de Homebrew | Necesario para |
| --- | --- |
| `brew install libusb libusb-compat` | Adaptador de tarjetas de memoria de la PS3 |
| `brew install openssl@3` | Descifrar programas de la PSP |
| `brew install --cask macfuse` | Mostrar una partición de la PSX como carpeta |
| `brew install --cask wine-stable` | Programas de Windows, como `at9tool` |

Todos los programas incluidos funcionan en procesadores de Apple y de Intel. En los procesadores de Apple, Wine y algunos emuladores necesitan Rosetta, que se instala con `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools para FreeBSD es el programa para Linux. Se ejecuta en la capa de compatibilidad con Linux.

1. Descarga la versión para Linux y descomprímela.
2. Inicia una sesión de root con `su`, o usa `sudo` o `doas`, y ejecuta `./Installers/FreeBSD_Installer.sh`. El script activa la capa de compatibilidad con Linux e instala los paquetes necesarios. Los paquetes que ya tienes no se modifican.
3. Inicia `./PSMultiTools` con tu usuario normal o usa la entrada del menú de aplicaciones.

Para los caracteres japoneses, coreanos o chinos, instala `noto-jp`, `noto-kr`, `noto-sc` o `noto-tc`.

Si `pkg` pregunta por una versión más reciente de FreeBSD, responde `n` y actualiza primero el sistema con `freebsd-update`. Es posible que los paquetes de esa versión no se inicien en la tuya.

Estas funciones no están disponibles en FreeBSD, porque su capa de Linux no tiene acceso al hardware o le falta una biblioteca. Las páginas lo indican:

- Unidad de la PSX
- Adaptador de tarjetas de memoria de la PS3. Los archivos de imagen de tarjetas de memoria sí funcionan
- PPPwn
- Firmar programas de la PS5
- Páginas web y videos dentro del programa. Las páginas web se abren en tu navegador

## Android

1. Abre la [página de versiones](https://github.com/SvenGDK/PS-Multi-Tools/releases) en tu dispositivo y descarga el archivo cuyo nombre termina en `android.apk`.
2. Abre el archivo. Android pregunta si tu navegador puede instalar aplicaciones. Permítelo.
3. Inicia **PS Multi Tools**.

PS Multi Tools también puede [instalar la aplicación](Tools-for-all-consoles.md#aplicación-para-teléfono-y-tablet) desde tu computadora con un cable. Sin cable, muestra un código QR que puedes escanear en lugar del paso 1.

La aplicación pide un permiso cuando una herramienta lo necesita por primera vez:

| Permiso | Necesario para |
| --- | --- |
| Dispositivos cercanos, desde Android 17 | Todo lo que se conecta a una consola de tu red |
| Notificaciones, desde Android 13 | Progreso de las transferencias y descargas mientras usas otra aplicación |
| Archivos, solo de Android 8 a 10 | Guardar archivos en la carpeta `Download/PS Multi Tools` |
| Acceso a una unidad USB, para cada unidad por separado | El grabador de unidades USB |

[Android](Android.md) describe la aplicación y enumera sus herramientas.

## iPhone y iPad

La aplicación no está en el App Store y su archivo no tiene firma. iOS solo inicia aplicaciones firmadas, así que tienes que firmarla tú: un programa de tu computadora lo hace con tu cuenta de Apple e instala la aplicación. Esto se llama sideloading. Basta con una cuenta de Apple gratuita.

### Instalar con PS Multi Tools

PS Multi Tools para Windows, macOS y Linux firma e instala la aplicación por sí mismo. Necesitas un cable USB.

1. En Windows, instala la aplicación gratuita [Apple Devices](https://apps.microsoft.com/detail/9np83lwlpz9k) desde Microsoft Store y ábrela una vez. En Linux, instala el paquete `usbmuxd`. En una Mac no es necesario instalar nada.
2. Inicia PS Multi Tools y presiona **Instalar la aplicación** en la página de inicio.
3. Conecta el dispositivo con el cable y desbloquéalo. Aparecerá en la lista.
4. Presiona **Instalar**. Cuando el dispositivo pregunte si puede confiar en la computadora, toca **Confiar** e ingresa su código.
5. Escribe tu cuenta de Apple y su contraseña. Después, escribe el código que Apple envía a tus otros dispositivos o por mensaje de texto.
6. Continúa con el [primer inicio](#primer-inicio). La página también muestra estos pasos después de la instalación.

El programa descarga la versión más reciente de GitHub y verifica su valor SHA-256. Obtiene de Apple un certificado, un ID de aplicación y un perfil, firma la aplicación con ellos y la copia al dispositivo. La próxima vez solo tienes que presionar **Volver a instalar**.

Solo Apple verifica tu contraseña, y el programa nunca la guarda. Si no quieres usar tu propia cuenta para esto, crea una segunda. No tiene que ser la cuenta del dispositivo. En [Aplicación para teléfono y tablet](Tools-for-all-consoles.md#aplicación-para-teléfono-y-tablet) se indica quién recibe qué datos.

### Instalar con otro programa

Estos programas también instalan la aplicación. AltStore y SideStore pueden renovarla sin el cable:

| Programa | Computadora | Cómo se mantiene válida la aplicación |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Tienes que volver a instalar la aplicación cada 7 días. Sideloadly puede hacerlo por ti si el dispositivo está conectado o en la misma red Wi-Fi |
| [AltStore Classic](https://altstore.io) | Windows, macOS | AltStore renueva la aplicación en el dispositivo. Tu computadora tiene que estar encendida y en la misma red Wi-Fi |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | SideStore renueva la aplicación en el dispositivo. Solo necesitas la computadora para la primera instalación |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Para desarrolladores. Compila la aplicación a partir del código fuente (consulta [Compilación](Building.md#aplicación-para-ios)) |

Estos programas son de otros desarrolladores, así que descárgalos solo desde las páginas enlazadas. También piden tu cuenta de Apple y su contraseña.

### Instalar con Sideloadly

1. En Windows, instala iTunes y iCloud desde la página web de Apple. Las versiones de Microsoft Store no sirven. La página de descarga de Sideloadly enlaza a las correctas.
2. Instala [Sideloadly](https://sideloadly.io) e inícialo.
3. Abre la [página de versiones](https://github.com/SvenGDK/PS-Multi-Tools/releases) en la computadora y descarga el archivo cuyo nombre termina en `ios.ipa`.
4. Conecta el dispositivo con el cable, desbloquéalo y toca **Confiar**.
5. Arrastra el archivo a la ventana de Sideloadly, escribe tu cuenta de Apple y presiona **Start**. Escribe el código que te envía Apple.
6. Continúa con el [primer inicio](#primer-inicio).

### Instalar con AltStore

1. Instala AltServer en la computadora y AltStore en el dispositivo. AltStore muestra todos los pasos para [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) y [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Usa AltStore Classic. AltStore PAL solo instala aplicaciones verificadas por Apple.
2. Abre la [página de versiones](https://github.com/SvenGDK/PS-Multi-Tools/releases) en el dispositivo y descarga el archivo cuyo nombre termina en `ios.ipa`.
3. Abre AltStore, ve a **My Apps**, presiona **+** y elige el archivo. AltServer tiene que estar en ejecución en la computadora.
4. Continúa con el [primer inicio](#primer-inicio).

AltStore necesita iOS 17.4 o posterior.

### Instalar con SideStore

1. Instala SideStore con el programa iloader en la computadora. SideStore muestra [todos los pasos](https://docs.sidestore.io/docs/installation/prerequisites) para Windows, macOS y Linux.
2. Abre la [página de versiones](https://github.com/SvenGDK/PS-Multi-Tools/releases) en el dispositivo y descarga el archivo cuyo nombre termina en `ios.ipa`.
3. Activa la VPN que configuraste al instalar SideStore. Solo lleva de vuelta a tu propio dispositivo y no usa ningún servidor.
4. Abre SideStore, ve a **My Apps**, presiona **+** y elige el archivo.
5. Continúa con el [primer inicio](#primer-inicio).

SideStore todavía es una versión beta. En Linux, [iloader](https://iloader.app) también puede instalar el archivo directamente. En ese caso, tienes que repetirlo cada 7 días.

### Primer inicio

1. Abre **Configuración > General > Admón. de dispositivos y VPN** en el dispositivo, toca tu cuenta de Apple y después **Confiar**. Desde iOS 18, el dispositivo se reinicia para ello: confirma con **Permitir y reiniciar**.
2. Abre **Configuración > Privacidad y seguridad > Modo de desarrollador**, actívalo y reinicia el dispositivo. Después del reinicio, confirma la pregunta e ingresa tu código. iOS te avisa que esto reduce la seguridad del dispositivo. Sin el modo de desarrollador, iOS no inicia ninguna aplicación instalada mediante sideloading.
3. Inicia **PS Multi Tools**. La primera vez que te conectas a una consola, iOS pregunta si la aplicación puede buscar dispositivos en tu red local. Permítelo. De lo contrario, no podrá conectarse a ninguna consola.

Los pasos 1 y 2 solo hacen falta una vez. AltStore y SideStore los piden durante su propia instalación.

| Permiso | Necesario para |
| --- | --- |
| Red local | Todo lo que se conecta a una consola |
| Notificaciones | Mensajes sobre tus tareas mientras usas otra aplicación |
| Fotos, solo para agregar | Guardar capturas de pantalla y videos de una consola en tu fototeca |

### Renovar o actualizar la aplicación

- Después de 7 días, iOS deja de iniciar la aplicación y dice que ya no está disponible. Vuelve a instalar el archivo con el mismo programa y la misma cuenta de Apple.
- AltStore y SideStore renuevan la aplicación en segundo plano. Si no funcionó, ábrelos y presiona **Refresh All**.
- La aplicación te avisa cuando hay una versión nueva. Presiona **Descargar** en la página **Acerca de** e instala el archivo nuevo de la misma forma que el primero.

No elimines la aplicación antes de renovarla o actualizarla. Así se conservan tu configuración y tus archivos.

### Límites de una cuenta de Apple gratuita

[Apple establece estos límites](https://developer.apple.com/help/account/basics/about-your-developer-account) para el conjunto de las aplicaciones instaladas mediante sideloading:

| Límite | Significado |
| --- | --- |
| 7 días | La aplicación se inicia durante 7 días. Después tienes que renovarla |
| 3 aplicaciones en un dispositivo | AltStore y SideStore también cuentan |
| 10 ID de aplicación en 7 días | Cada aplicación instalada mediante sideloading necesita al menos uno. PS Multi Tools necesita uno |
| 3 dispositivos en 7 días | Puedes instalar aplicaciones en un máximo de tres dispositivos |

Con una membresía de pago del [Apple Developer Program](https://developer.apple.com/programs/), la aplicación funciona hasta un año.

[iPhone y iPad](iOS.md) describe la aplicación y enumera sus herramientas.

## Emuladores

La versión publicada incluye también un archivo comprimido con emuladores para tu sistema, por ejemplo, `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Solo lo necesitas para jugar los backups en tu computadora.

| Sistema | Emuladores | Qué hacer |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Descomprime el archivo en la carpeta de PS Multi Tools. La carpeta `Emulators` queda entonces junto a `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Descomprime el archivo en la carpeta de PS Multi Tools. La carpeta `Emulators` queda entonces junto a `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Mueve los emuladores a la carpeta Aplicaciones (`Applications`) |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Mueve los emuladores a la carpeta Aplicaciones (`Applications`) |

Para los juegos de PS1 en Linux y macOS, instala [DuckStation](https://www.duckstation.org) por tu cuenta. Su licencia no permite que otros lo distribuyan. La página **Emuladores** muestra qué emuladores se encontraron. También usa los emuladores que hayas instalado por tu cuenta. En FreeBSD, instálalos con `pkg`.

## Actualización

El programa busca una versión nueva al iniciarse. Puedes desactivar esta búsqueda en la configuración.

1. Abre **Acerca de** y presiona **Buscar actualizaciones**.
2. Presiona **Instalar y reiniciar**. El programa descarga el paquete, verifica su valor SHA-256, reemplaza sus archivos y se vuelve a iniciar. Se conservan tu configuración y tus propios archivos de `Tools`.

Si un archivo no se puede reemplazar, la versión anterior queda intacta y te indica el motivo después del reinicio.

Las versiones anteriores a la 17 se actualizan con su propia función. Esta función descarga la versión 17 y, en el primer inicio, elimina unos 300 archivos de la versión anterior.

La aplicación para Android también te avisa cuando hay una versión nueva. Presiona **Descargar** en la página **Acerca de** y abre el archivo descargado. Tu configuración se conserva.

La aplicación para iPhone y iPad también te avisa cuando hay una versión nueva. La [instalas sobre la anterior](#renovar-o-actualizar-la-aplicación).

## Dónde guarda el programa sus archivos

| | Windows | Linux y FreeBSD | macOS |
| --- | --- | --- | --- |
| Configuración y registros | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Carátulas y archivos temporales | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

La configuración de la versión 16 (`psmt-config.ini`) se importa en el primer inicio.

Después de una instalación en un iPhone o iPad, la carpeta de configuración también contiene el archivo `apple.dat`. Este archivo guarda tu sesión y la clave para la firma, pero no tu contraseña. Solo puede leerlo tu propio usuario. Si presionas **Cerrar sesión** en la página **Aplicación para teléfono y tablet**, la sesión se elimina.

En Android, la configuración, las carátulas y los archivos temporales están dentro de la aplicación. Los archivos que crean las herramientas están en `Download/PS Multi Tools`. Puedes elegir otra carpeta en la configuración.

En iPhone y iPad, la configuración, las carátulas y los archivos temporales también están dentro de la aplicación. Los archivos que crean las herramientas están en la aplicación Archivos, dentro de **En mi iPhone > PS Multi Tools** o **En mi iPad > PS Multi Tools**. Puedes elegir otra carpeta en la configuración.

## Desinstalar el programa

Elimina la carpeta del programa y las dos carpetas de la tabla anterior. En Linux, elimina también `~/.local/share/applications/ps-multi-tools.desktop`.
Si los archivos `.pkg` se abren con PS Multi Tools, desactiva antes esta opción en la configuración.

En Android, desinstala la aplicación como cualquier otra. Los archivos de `Download/PS Multi Tools` se conservan.

En iPhone y iPad, elimina la aplicación como cualquier otra. iOS también elimina su carpeta en la aplicación Archivos, así que mueve antes a otro lugar los archivos que quieras conservar.
