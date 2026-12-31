<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Compilación

## Requisitos

- [SDK de .NET 10](https://dotnet.microsoft.com/download) o posterior
- PowerShell 7.4 o posterior para el script de publicación
- Visual Studio con la carga de trabajo “Desarrollo para el escritorio con C++”, solo para `PSMT-Update.exe`
- El SDK de Android, solo para la aplicación de Android. [Android Studio](https://developer.android.com/studio) lo instala. La compilación descarga la plataforma y las herramientas de compilación que necesita. También busca o descarga la versión adecuada de Java
- Una Mac con Xcode 26 o posterior, solo para la aplicación de iPhone y iPad

## Proyectos

| Carpeta | Contenido |
| --- | --- |
| `PSMultiTools` | El programa: ventana, temas, páginas |
| `PSMultiTools.Core` | Formatos de archivo, conexiones con las consolas, lectura de las bibliotecas, descargas, configuración. No usa la interfaz de usuario |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, que actualiza en Windows las versiones anteriores a la 17 |
| `PSMultiTools.Android` | La aplicación para Android (consulta [Aplicación para Android](#aplicación-para-android)) |
| `PSMultiTools.iOS` | La aplicación para iPhone y iPad (consulta [Aplicación para iOS](#aplicación-para-ios)) |
| `Libraries/Managed` | LibOrbisPkg y LibProsperoPkg, compiladas a partir de su código fuente público |
| `Tools`, `Libraries`, `Drivers` | Programas externos con sus bibliotecas y controladores, una carpeta por sistema. `Tools/Common` es para todos los sistemas |
| `Translations` | Los textos del programa y de las guías en todos los idiomas (consulta [Traducciones](Translations.md)) |
| `www` | El sitio web [psmulti.tools](https://psmulti.tools) (consulta `www/README.md`) |
| `Build` | Scripts de publicación y archivos para macOS y Linux |
| `Build/MacSignature` | Firma la versión para macOS. No necesita una Mac |
| `Build/Translations` | Escribe los textos del programa, de las aplicaciones y de las guías en los archivos para los traductores, los verifica y crea las guías traducidas |
| `Build/Website` | Escribe los nombres y las descripciones de las herramientas en el sitio web |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Empaquetan los emuladores para la versión publicada |
| `Build/macOS/Tools` | Script y cambios para `fwpkg`, `pkg2zip` y `rcomage` en macOS |
| `Installers` | Scripts que instalan los paquetes necesarios en Linux y FreeBSD |
| `.github/workflows` | Publican el sitio web y ofrecen una versión nueva a los programas instalados (consulta [Publicar una versión](#publicar-una-versión)) |

Cada consola tiene su propia carpeta en `PSMultiTools/Features`. Una clase de módulo registra allí la biblioteca, las herramientas y sus páginas.
Todos los colores vienen de `PSMultiTools/Theme/Palettes.axaml`.

## Compilar e iniciar

```
dotnet build
dotnet run --project PSMultiTools
```

La compilación copia los programas externos de tu sistema en la carpeta de salida. `-p:CopyTools=false` omite este paso.

## Aplicación para Android

La aplicación usa Kotlin y Jetpack Compose. Abre la carpeta `PSMultiTools.Android` en Android Studio, o compila la aplicación en la línea de comandos e iníciala en un dispositivo conectado:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Carpeta | Contenido |
| --- | --- |
| `core` | Formatos de archivo, conexiones con las consolas, descargas y configuración de las herramientas. No usa Android, así que sus pruebas se ejecutan en la computadora |
| `app` | Las páginas, el almacenamiento, las notificaciones y todo lo demás que necesita Android |
| `buildSrc` | Toma los textos, los íconos, los colores, las imágenes, las licencias y el catálogo de descargas de los archivos del programa de escritorio |

La aplicación y el programa de escritorio comparten estos archivos. Solo tienes que agregar una vez cada traducción, ícono o descarga. La aplicación también toma su número de versión de `Directory.Build.props`.

| Comando | Efecto |
| --- | --- |
| `./gradlew :core:test` | Ejecuta las pruebas de los formatos de archivo y las conexiones |
| `./gradlew :app:connectedDebugAndroidTest` | Ejecuta las pruebas de almacenamiento, bases de datos, imágenes y páginas en un dispositivo conectado. Después, Gradle elimina del dispositivo la versión de depuración |
| `./gradlew :app:lintRelease` | Busca errores en la aplicación |
| `./gradlew :app:assembleRelease -PtestSigning` | Compila la versión de lanzamiento con una clave de prueba para tus propios dispositivos |

La versión de depuración se llama `com.psmultitools.debug`, así que puede estar en un dispositivo junto a la versión de lanzamiento `com.psmultitools`.

### Clave de firma

Android solo instala una actualización si tiene la misma firma que la versión instalada. Crea una sola clave para todas las versiones y guarda una copia en un lugar seguro. Sin esta clave ya no podrás actualizar la aplicación.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Pon el archivo en `PSMultiTools.Android` y crea `keystore.properties` junto a él. git ignora ambos archivos:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## Aplicación para iOS

La aplicación para iPhone y iPad usa Swift y SwiftUI, sin paquetes de otros desarrolladores. Abre `PSMultiTools.iOS/PSMultiTools.xcodeproj` en Xcode, elige un simulador junto al esquema `PSMultiTools` y presiona **Run**.

En tu propio dispositivo, la aplicación necesita tu firma. Basta con una cuenta de Apple gratuita:

1. Inicia sesión con tu cuenta de Apple en la configuración de Xcode.
2. Selecciona el proyecto y, después, el target `PSMultiTools` y **Signing & Capabilities**. Elige tu equipo y escribe un identificador de paquete (bundle identifier) propio, por ejemplo, `com.example.psmultitools`.
3. Conecta el dispositivo, elígelo junto al esquema y presiona **Run**.
4. Confía en tu cuenta en el dispositivo y activa el modo de desarrollador (consulta [Primer inicio](Installation.md#primer-inicio)).

| Carpeta | Contenido |
| --- | --- |
| `Core` | Formatos de archivo, conexiones con las consolas, biblioteca y descargas. No usa la interfaz de usuario, así que sus pruebas de `CoreTests` se ejecutan en la Mac |
| `App` | Las páginas, la configuración, el almacenamiento, el trabajo en segundo plano y todo lo demás que necesita iOS |
| `UITests` | Pruebas que usan la aplicación como lo haría una persona |
| `Scripts` | `prepare.sh` toma los textos, los íconos, los colores, las imágenes, las licencias y los datos de los archivos del programa de escritorio. Xcode lo ejecuta antes de cada compilación |

La aplicación comparte estos archivos con el programa de escritorio y con la aplicación para Android. También toma su número de versión de `Directory.Build.props`.

| Comando | Efecto |
| --- | --- |
| `swift test` en `PSMultiTools.iOS` | Ejecuta en la Mac las pruebas de los formatos de archivo y las conexiones. Solo este comando necesita `Package.swift` |
| **Product > Test** en Xcode | Ejecuta las pruebas de la interfaz en el simulador o dispositivo elegido. El esquema es `PSMultiTools` |
| `./Build/iOS.sh` | Ejecuta las pruebas de `Core` y crea el archivo para publicar `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

El archivo publicado no tiene firma. Los usuarios lo firman con su propia cuenta de Apple cuando lo [instalan](Installation.md#iphone-y-ipad).

| Opción de `Build/iOS.sh` | Efecto |
| --- | --- |
| `--lists <folder>` | Agrega a la aplicación `ps1ids.txt`, `ps2ids.txt` y `dkeydb.html` de esta carpeta |
| `--output <folder>` | Guarda en otra carpeta el archivo para publicar |
| `--no-tests` | No ejecuta las pruebas |

## Preparar una versión

```
./Build/Publish.ps1
```

El script crea en la carpeta `artifacts`:

- una carpeta por sistema con el programa listo para iniciarse
- `packages` con los paquetes de actualización, las aplicaciones `AndroidUpdate.apk` e `iOSUpdate.ipa`, sus valores SHA-256 en `LatestBuild.json`, y `PSMT-Update.exe`

Primero verifica las traducciones y se detiene si falta alguna. Para la aplicación de Android necesita la [clave de firma](#clave-de-firma). La aplicación de iOS solo se puede compilar en una Mac: ejecuta allí `./Build/iOS.sh` e indica su archivo con `-IosPackage`.

La versión para macOS recibe una firma sin certificado. La firma abarca todos los archivos, así que macOS pregunta al usuario en lugar de decir que el programa está dañado. Para ello, en `Contents/MacOS` solo puede haber programas. Todo lo demás está en `Contents/Resources`, y unos enlaces lo mantienen accesible en su lugar habitual. Con un certificado de desarrollador de Apple puedes volver a firmar `PSMultiTools.app` y hacer que Apple lo verifique. Entonces la pregunta no aparece.

| Opción | Efecto |
| --- | --- |
| `-Targets win-x64` | Compila solo los sistemas indicados. `android` e `ios` son las aplicaciones |
| `-IosPackage <file>` | El archivo `.ipa` que `Build/iOS.sh` creó en una Mac. Si ejecutas el script en una Mac, el propio script compila la aplicación |
| `-DataFolder <folder>` | Agrega archivos que no forman parte del repositorio y crea versiones completas en `artifacts/release`, para macOS como `PSMultiTools.app`. Las aplicaciones son `PS-Multi-Tools-<version>-android.apk` y `PS-Multi-Tools-<version>-ios.ipa`, en la misma carpeta |
| `-PackageAddress <address>` | La carpeta de internet desde la que los programas instalados descargan los paquetes. Sin esta opción, los paquetes vienen del repositorio. Consulta [Publicar una versión](#publicar-una-versión) |
| `-UpdateRepository` | Copia los paquetes en la raíz del repositorio, para versiones que no están en una release de GitHub |
| `-Notes "..."` | Un texto breve sobre la versión |

El número de versión está en `Directory.Build.props`.

### Publicar una versión

Los paquetes de la versión 17.1.0 y posteriores están en la release de GitHub y no en el repositorio, porque en su historial quedarían más de 400 MB por versión.

1. Indica el número de versión en `Directory.Build.props` y ejecuta `dotnet run --project Build/Website`.
2. Ejecuta `./Build/iOS.sh --lists <folder>` en una Mac.
3. Ejecuta el script de publicación con la dirección de la nueva release:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Crea una release en GitHub como **borrador**, con la etiqueta `v17.1.0`. Sube los archivos de `artifacts/release` y `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` y `PSMT-Update.exe` son solo para versiones anteriores a la 17 y no deben incluirse.
5. Publica la release cuando estén todos los archivos.

Al publicar la release, la actualización queda disponible. Los programas instalados consultan `LatestBuild.json` en la rama `main`. El workflow **Update** toma este archivo de la release publicada, verifica que todos los paquetes estén allí con el tamaño correcto y lo escribe en `main`. A partir de entonces, todas las versiones 17 ofrecen la nueva. Un borrador o una versión preliminar no cambian nada. También se inicia el workflow **Website**, así que la página de descargas muestra los archivos nuevos.

Las versiones anteriores a la 17 descargan `PSMT-Update.exe` o `PSMTUpdate.sh` del repositorio. Ambos instalan la versión que indica `LatestBuild.json`. Una copia más antigua de estos dos archivos usa en su lugar los paquetes del repositorio. Estos se quedan en la versión 17.0.0, que encuentra después la más reciente.

### Archivos para versiones completas

Algunas funciones necesitan archivos que no forman parte del repositorio, porque pertenecen a otros desarrolladores o son muy grandes. Ponlos en una carpeta de datos e inicia el script con `-DataFolder`. La subcarpeta `Common` es para todos los sistemas; `Windows`, `Linux` y `macOS` son para uno de ellos. Dentro, los archivos ocupan el mismo lugar que en `Tools`:

| Archivo o carpeta | Función |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Títulos de juegos de PS1 y PS2 |
| `libcrypt.txt` | Paquetes de PS Classics para juegos europeos de PS1 |
| `dkeydb.html` | Claves de disco de imágenes de PS3, nombres de la base de datos de Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Creador de KELF, proyectos para la PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Proyectos para la PSX |
| `PS2/FMCB` | Instalar FreeMcBoot en una tarjeta de memoria |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | Paquetes de PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Información de la consola y acciones rápidas |
| `NPXS40169`, `NPXS20102` | Instalador del navegador web |

Si falta un archivo, solo afecta a su función. La página indica el archivo y la carpeta.

Las aplicaciones toman `ps1ids.txt`, `ps2ids.txt` y `dkeydb.html` de la subcarpeta `Common`. Para la aplicación de iOS, indica esta subcarpeta con la opción `--lists` de `Build/iOS.sh`. En una aplicación sin estos archivos, los usuarios agregan los suyos en la configuración.

### Emuladores

Los emuladores no forman parte del programa. Estos scripts descargan los más recientes de las páginas de sus proyectos, los verifican y crean un archivo comprimido por sistema en `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

El primero crea los archivos comprimidos para Windows y Linux; el segundo crea los de macOS y necesita una Mac. Sube los archivos comprimidos junto con la release. El sitio web los ofrece si sus nombres contienen `Emulators` y terminan como los archivos del programa, por ejemplo, `Emulators-win-x64.zip`.

## Dirección del servidor de descargas

Algunos archivos antiguos no tienen página oficial. El programa los descarga del servidor del autor. Su dirección no forma parte del código fuente. La compilación de lanzamiento del programa y de las aplicaciones la lee de `PSMultiTools.Core/Data/mirror.txt`, un archivo de una sola línea que git ignora. Sin este archivo también funcionan todos, y puedes escribir una dirección en la configuración.
