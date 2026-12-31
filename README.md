<p align="center">
  <img src="Docs/images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Backup manager and toolbox for PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP and PS Vita. It runs on Windows, Linux, macOS and FreeBSD, and as an app on Android, iPhone and iPad.

- Lists your backups with covers, details and music
- Converts, extracts, builds and edits the files of all these consoles
- Connects to your console: packages, payloads, FTP, screenshots, logs, notifications, webMAN MOD
- Loads homebrew, payloads and firmware from their official pages
- Needs no installation of .NET, codecs or command-line programs
- Speaks 18 languages

Website: [psmulti.tools](https://psmulti.tools)

![Home page](Docs/images/home.png)

## Download

Get the newest version from the [releases page](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| System | Requirement |
| --- | --- |
| Windows | Windows 10 or 11, 64-bit |
| Linux | 64-bit PC, distribution from 2019 or later |
| macOS | macOS 14 or later, Apple Silicon or Intel |
| FreeBSD | FreeBSD 14 or later with the Linux compatibility layer |
| Android | Phone, foldable or tablet with Android 8 or later |
| iPhone and iPad | iOS 17 or iPadOS 17 or later, an Apple Account and a computer for the first installation |

Extract the archive and start `PSMultiTools`. On Linux and FreeBSD run the script for your system from the folder `Installers` first. On macOS allow the program once in the system settings. On Android open the `.apk` file and allow the installation. The details are in [Installation](Docs/Installation.md).

The app for iPhone and iPad is not in the App Store, and its `.ipa` file has no signature. You have to sideload it with your own Apple Account. PS Multi Tools on your computer does this for you: press **Install the app** on its start page. Sideloadly, AltStore and SideStore work, too. With a free account you renew the app every 7 days. [Installation on iPhone and iPad](Docs/Installation.md#iphone-and-ipad) shows every step.

To play backups on your computer, you can also load the archive with emulators for your system. See [Emulators](Docs/Installation.md#emulators).

Version 16 updates itself to version 17 and keeps your settings.

## Documentation

The guides are also available in your language:

[Deutsch](Docs/de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](Docs/es/README.md) · [Español (Latinoamérica)](Docs/es-419/README.md) · [Français](Docs/fr/README.md) · [Italiano](Docs/it/README.md) · [Nederlands](Docs/nl/README.md) · [Polski](Docs/pl/README.md) · [Português (Brasil)](Docs/pt-BR/README.md) · [Português (Portugal)](Docs/pt-PT/README.md) · [Türkçe](Docs/tr/README.md) · [Русский](Docs/ru/README.md) · [العربية](Docs/ar/README.md) · [فارسی](Docs/fa/README.md) · [한국어](Docs/ko/README.md) · [日本語](Docs/ja/README.md) · [简体中文](Docs/zh-Hans/README.md) · [繁體中文](Docs/zh-Hant/README.md)

| Page | Content |
| --- | --- |
| [Installation](Docs/Installation.md) | Requirements, drivers, update, removal |
| [First steps](Docs/First-steps.md) | The window, opening files, libraries, jobs |
| [Connect a console](Docs/Connect-a-console.md) | Services, ports and what to check when nothing answers |
| [PS1](Docs/PS1.md), [PS2](Docs/PS2.md), [PSX](Docs/PSX.md), [PS3](Docs/PS3.md), [PS4](Docs/PS4.md), [PS5](Docs/PS5.md), [PSP](Docs/PSP.md), [PS Vita](Docs/PS-Vita.md) | Library and tools of each console |
| [Tools for all consoles](Docs/Tools-for-all-consoles.md) | Packages, PARAM.SFO, FTP, finding consoles, screenshots, renaming, burning |
| [Android](Docs/Android.md) | The app for phones, foldables and tablets |
| [iPhone and iPad](Docs/iOS.md) | The app for iPhone, iPhone Duo and iPad |
| [Downloads](Docs/Downloads.md) | Where the files come from |
| [Settings](Docs/Settings.md) | All options |
| [External programs](Docs/External-programs.md) | Programs that PS Multi Tools starts, and files you can add |
| [Troubleshooting](Docs/Troubleshooting.md) | Help when something does not work |
| [Changes in version 17](Docs/Changes-in-17.md) | What is new and what is gone |
| [Translations](Docs/Translations.md) | Languages, and how to correct a translation |
| [Building](Docs/Building.md) | Build and release from source |

## Screenshots

| | |
| --- | --- |
| ![PS5 library](Docs/images/ps5-library.png) | ![PS3 tools](Docs/images/ps3-tools.png) |
| ![Package information](Docs/images/package-information.png) | ![Downloads](Docs/images/downloads.png) |
| ![Android app on the outer display of a foldable](Docs/images/android-phone.png) | ![Android app on the inner display of a foldable](Docs/images/android-foldable.png) |
| ![App on an iPhone](Docs/images/ios-phone.png) | ![App on the inner display of the iPhone Duo](Docs/images/ios-duo.png) |

## Credits

<!-- credits -->
PS Multi Tools builds on the work of many people. Thank you.

### Included programs

| Program | By |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), the program for the PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany project |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself for PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), the receiver for the PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Software libraries

| Software library | By |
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
| [Lucide icons](https://lucide.dev) | Lucide contributors |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin and contributors |

### Models for own functions

Earlier versions used most of these programs. Their work and documentation made the own functions possible.

| Project | By | Function |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | App for phone and tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | BIN/CUE converter |
| [binmerge](https://github.com/putnam/binmerge) | putnam | BIN/CUE converter |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | BIN/CUE converter, PS Classics packages |
| [ESR patcher](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | ESR patcher |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | PKG sender |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | App for phone and tablet |
| [ISO tools for PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | PS3 ISO tools |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | HDR screenshots of the PS5 |
| [KaKaRoTo's and cfwprophet's PS3 utilities](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | TAR fixer, PS3 firmware unpacker, CoreOS tools |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | CSO converter |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Merge split packages |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | PS3 ISO tools |
| ps3mca-tool | jimmikaelkael | File system of PS2 memory cards |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Package info |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | PUP unpacker |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Package info, trophies |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Screenshots and videos |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | PKG sender |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Library patcher |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | PARAM.SFO editor |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Resource files (RCO) |

The covers of PS1, PS2 and PS Vita games are in the repository [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). Game data of PS1 and PS2 games comes from [psxdatacenter.com](https://psxdatacenter.com). The icons and names of the consoles belong to Sony Interactive Entertainment. This project has no connection to Sony.
<!-- end of credits -->

## AI Scraping, Training and Cloning Restrictions

This repository contains over a decade of custom and specific PlayStation-related source code. All rights regarding artificial intelligence utilization are strictly reserved by the repository maintainer(s).

- **No Unauthorized Training:** Permission is NOT granted for any third party to use this software as training data for machine learning models, large language models (LLMs), or automated code synthesis tools. This right is exclusively reserved for the official repository maintainer(s).
- **No Unauthorized Agentic Cloning:** Third-party AI agents, automated scrapers, and autonomous code-generation bots are strictly forbidden from scraping, indexing, or cloning this repository. Automated scraping and cloning access is restricted solely to tools explicitly authorized or operated by the repository maintainer(s).
- **Enforcement and AGPLv3 Compliance:** Any third-party commercial AI tool or LLM service found serving, generating, or suggesting code snippets derived from or trained on this repository will be considered in violation of the AGPLv3 derivative works clause. Non-compliance will be treated as an unlicenced distribution of modified AGPLv3 software.

## History

- Late 2010: started as "PS3 Multi Tools", without public source code and for the PS3 only
- 2011 to 2013: support for PS2 and PSP
- 2013 to 2015: support for PS Vita
- Late 2016: development stopped
- Early 2023: new start with support for PS4 and PS5. Version 13 was the first one with source code
- Late 2025 to early 2026: change to C# and Avalonia, first versions for macOS, Linux and FreeBSD
- Version 17: new user interface, most external programs replaced by own code
- Version 17.1: apps for Android, iPhone and iPad

Versions before 15 have broken links and should not be used any more.

## License

PS Multi Tools is free software under the [GNU Affero General Public License 3.0](LICENSE).
PlayStation and the names of the consoles are trademarks of Sony Interactive Entertainment. This project is not connected with Sony.
Use it only with software that you own.
