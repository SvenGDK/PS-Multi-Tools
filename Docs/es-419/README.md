<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Administrador de backups y caja de herramientas para PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP y PS Vita. Funciona en Windows, Linux, macOS y FreeBSD, y como aplicación en Android, iPhone y iPad.

- Muestra tus backups con carátulas, detalles y música
- Convierte, extrae, crea y edita los archivos de todas estas consolas
- Se conecta a tu consola: paquetes, payloads, FTP, capturas de pantalla, registros, notificaciones, webMAN MOD
- Descarga homebrew, payloads y firmware desde sus páginas oficiales
- No hace falta instalar .NET, códecs ni programas de línea de comandos
- Está disponible en 18 idiomas

Sitio web: [psmulti.tools](https://psmulti.tools)

![Página de inicio](../images/home.png)

## Descarga

Descarga la versión más reciente desde la [página de versiones](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| Sistema | Requisitos |
| --- | --- |
| Windows | Windows 10 u 11 de 64 bits |
| Linux | PC de 64 bits, distribución de 2019 o posterior |
| macOS | macOS 14 o posterior, Apple Silicon o Intel |
| FreeBSD | FreeBSD 14 o posterior con la capa de compatibilidad con Linux |
| Android | Teléfono, plegable o tablet con Android 8 o posterior |
| iPhone y iPad | iOS 17, iPadOS 17 o posterior, una cuenta de Apple y una computadora para la primera instalación |

Descomprime el archivo e inicia `PSMultiTools`. En Linux y FreeBSD, ejecuta primero el script para tu sistema que está en la carpeta `Installers`. En macOS, permite el programa una vez en la configuración del sistema. En Android, abre el archivo `.apk` y permite la instalación. Los detalles están en [Instalación](Installation.md).

La aplicación para iPhone y iPad no está en el App Store y su archivo `.ipa` no tiene firma. Tienes que instalarla mediante sideloading con tu propia cuenta de Apple. PS Multi Tools lo hace por ti desde tu computadora: presiona **Instalar la aplicación** en su página de inicio. También funcionan Sideloadly, AltStore y SideStore. Con una cuenta gratuita, tienes que renovar la aplicación cada 7 días. En [Instalación en iPhone y iPad](Installation.md#iphone-y-ipad) se explican todos los pasos.

Para jugar los backups en tu computadora, también puedes descargar el archivo comprimido con los emuladores para tu sistema. Consulta [Emuladores](Installation.md#emuladores).

La versión 16 se actualiza por sí misma a la versión 17 y conserva tu configuración.

## Documentación

Las guías también están disponibles en tu idioma:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Página | Contenido |
| --- | --- |
| [Instalación](Installation.md) | Requisitos, controladores, actualización, desinstalación |
| [Primeros pasos](First-steps.md) | La ventana, abrir archivos, bibliotecas, tareas |
| [Conectar una consola](Connect-a-console.md) | Servicios, puertos y qué revisar cuando nada responde |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Biblioteca y herramientas de cada consola |
| [Herramientas para todas las consolas](Tools-for-all-consoles.md) | Paquetes, PARAM.SFO, FTP, buscar consolas, capturas de pantalla, renombrar, grabar discos |
| [Android](Android.md) | La aplicación para teléfonos, plegables y tablets |
| [iPhone y iPad](iOS.md) | La aplicación para iPhone, iPhone Duo y iPad |
| [Descargas](Downloads.md) | De dónde vienen los archivos |
| [Configuración](Settings.md) | Todas las opciones |
| [Programas externos](External-programs.md) | Programas que inicia PS Multi Tools y archivos que puedes agregar |
| [Solución de problemas](Troubleshooting.md) | Ayuda cuando algo no funciona |
| [Cambios en la versión 17](Changes-in-17.md) | Qué hay de nuevo y qué se quitó |
| [Traducciones](Translations.md) | Idiomas y cómo corregir una traducción |
| [Compilación](Building.md) | Compilar y publicar a partir del código fuente |

## Capturas de pantalla

| | |
| --- | --- |
| ![Biblioteca de PS5](../images/ps5-library.png) | ![Herramientas de PS3](../images/ps3-tools.png) |
| ![Información del paquete](../images/package-information.png) | ![Descargas](../images/downloads.png) |
| ![Aplicación para Android en la pantalla exterior de un plegable](../images/android-phone.png) | ![Aplicación para Android en la pantalla interior de un plegable](../images/android-foldable.png) |
| ![Aplicación en un iPhone](../images/ios-phone.png) | ![Aplicación en la pantalla interior del iPhone Duo](../images/ios-duo.png) |

## Créditos

<!-- credits -->
PS Multi Tools se basa en el trabajo de muchas personas. Gracias.

### Programas incluidos

| Programa | Autores |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), el programa para la PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Proyecto Dokany |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself para PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), el receptor para la PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Equipo Cobra, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Bibliotecas de software

| Biblioteca de software | Autores |
| --- | --- |
| [AndroidX, Jetpack Compose](https://developer.android.com/jetpack/androidx) | The Android Open Source Project |
| [Apache Commons Compress](https://commons.apache.org/proper/commons-compress/) | The Apache Software Foundation |
| [Avalonia, AvaloniaEdit](https://github.com/AvaloniaUI/Avalonia) | AvaloniaUI |
| [BCnEncoder.NET](https://github.com/Nominom/BCnEncoder.NET) | Nominom |
| [CommunityToolkit.Mvvm](https://github.com/CommunityToolkit/dotnet) | .NET Foundation |
| [DiscUtils](https://github.com/LTRData/DiscUtils) | LTRData |
| [FluentFTP](https://github.com/robinrodricks/FluentFTP) | Robin Rodricks |
| [HtmlAgilityPack](https://github.com/zzzprojects/html-agility-pack) | ZZZ Projects |
| [Kotlin](https://kotlinlang.org) | JetBrains |
| [LibAtrac9](https://github.com/Thealexbarney/LibAtrac9) | Alex Barney |
| [LibOrbisPkg](https://github.com/OpenOrbis/LibOrbisPkg) | maxton, OpenOrbis |
| [LibProsperoPKG](https://github.com/SvenGDK/LibProsperoPKG) | SvenGDK |
| [LibVLCSharp, VLC](https://code.videolan.org/videolan/LibVLCSharp) | VideoLAN |
| [Íconos de Lucide](https://lucide.dev) | Colaboradores de Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin y colaboradores |

### Modelos para las funciones propias

Las versiones anteriores usaban la mayoría de estos programas. El trabajo y la documentación de sus autores hicieron posibles las funciones propias.

| Proyecto | Autores | Función |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | Aplicación para teléfono y tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | Convertidor de BIN/CUE |
| [binmerge](https://github.com/putnam/binmerge) | putnam | Convertidor de BIN/CUE |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | Convertidor de BIN/CUE, paquetes de PS Classics |
| [Parcheador ESR](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | Parcheador ESR |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | Enviar PKG |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | Aplicación para teléfono y tablet |
| [Herramientas ISO para PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | Herramientas ISO de PS3 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | Capturas de pantalla HDR de la PS5 |
| [Utilidades de PS3 de KaKaRoTo y cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | Corrector de TAR, desempaquetador de firmware de PS3, herramientas de CoreOS |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | Convertidor de CSO |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Combinar paquetes divididos |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | Herramientas ISO de PS3 |
| ps3mca-tool | jimmikaelkael | Sistema de archivos de las tarjetas de memoria de PS2 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Información del paquete |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | Desempaquetador de PUP |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Información del paquete, trofeos |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Capturas de pantalla y videos |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | Enviar PKG |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Parcheador de bibliotecas |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | Editor de PARAM.SFO |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Archivos de recursos (RCO) |

Las carátulas de los juegos de PS1, PS2 y PS Vita están en el repositorio [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). Los datos de los juegos de PS1 y PS2 vienen de [psxdatacenter.com](https://psxdatacenter.com). Los íconos y los nombres de las consolas pertenecen a Sony Interactive Entertainment. Este proyecto no tiene ninguna relación con Sony.
<!-- end of credits -->

## Restricciones sobre la extracción de datos, el entrenamiento y la clonación con IA

Este repositorio contiene más de una década de código fuente propio y específico relacionado con PlayStation. Todos los derechos relativos al uso con inteligencia artificial quedan estrictamente reservados a quienes mantienen el repositorio.

- **Prohibido el entrenamiento no autorizado:** NO se concede permiso a ningún tercero para usar este software como datos de entrenamiento de modelos de aprendizaje automático, grandes modelos de lenguaje (LLM) o herramientas de síntesis automática de código. Este derecho queda reservado en exclusiva a quienes mantienen oficialmente el repositorio.
- **Prohibida la clonación no autorizada mediante agentes:** Queda terminantemente prohibido que agentes de IA de terceros, programas automáticos de extracción de datos y bots autónomos de generación de código extraigan datos de este repositorio, lo indexen o lo clonen. El acceso automatizado para extraer datos y clonar se limita exclusivamente a las herramientas autorizadas de forma explícita u operadas por quienes mantienen el repositorio.
- **Aplicación y cumplimiento de la AGPLv3:** Se considerará que infringe la cláusula de obras derivadas de la AGPLv3 toda herramienta comercial de IA o servicio de LLM de terceros que ofrezca, genere o sugiera fragmentos de código derivados de este repositorio o de un entrenamiento con él. El incumplimiento se tratará como distribución sin licencia de software AGPLv3 modificado.

## Historia

- Finales de 2010: comienza como “PS3 Multi Tools”, sin código fuente público y solo para la PS3
- De 2011 a 2013: compatibilidad con PS2 y PSP
- De 2013 a 2015: compatibilidad con PS Vita
- Finales de 2016: se detiene el desarrollo
- Principios de 2023: nuevo comienzo, compatible con PS4 y PS5. La versión 13 fue la primera con código fuente
- De finales de 2025 a principios de 2026: cambio a C# y Avalonia, primeras versiones para macOS, Linux y FreeBSD
- Versión 17: nueva interfaz de usuario, la mayoría de los programas externos se sustituyen por código propio
- Versión 17.1: aplicaciones para Android, iPhone y iPad

Las versiones anteriores a la 15 tienen enlaces rotos y ya no se deben usar.

## Licencia

PS Multi Tools es software libre con la licencia [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation y los nombres de las consolas son marcas comerciales de Sony Interactive Entertainment. Este proyecto no está vinculado con Sony.
Úsalo solo con software de tu propiedad.
