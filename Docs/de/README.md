<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Backup-Manager und Toolbox für PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP und PS Vita. Das Programm läuft unter Windows, Linux, macOS und FreeBSD. Für Android, iPhone und iPad gibt es eine App.

- Zeigt deine Backups mit Covern, Details und Musik
- Konvertiert, entpackt, erstellt und bearbeitet die Dateien all dieser Konsolen
- Verbindet sich mit deiner Konsole: Pakete, Payloads, FTP, Screenshots, Logs, Mitteilungen, webMAN MOD
- Lädt Homebrew, Payloads und Firmware von ihren offiziellen Seiten herunter
- Kommt ohne Installation von .NET, Codecs oder Kommandozeilenprogrammen aus
- Spricht 18 Sprachen

Website: [psmulti.tools](https://psmulti.tools)

![Startseite](../images/home.png)

## Download

Die neueste Version findest du auf der [Release-Seite](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| System | Voraussetzung |
| --- | --- |
| Windows | Windows 10 oder 11, 64 Bit |
| Linux | 64-Bit-PC, Distribution ab 2019 |
| macOS | macOS 14 oder neuer, Apple Silicon oder Intel |
| FreeBSD | FreeBSD 14 oder neuer mit der Linux-Kompatibilitätsschicht |
| Android | Smartphone, Faltgerät oder Tablet mit Android 8 oder neuer |
| iPhone und iPad | iOS 17, iPadOS 17 oder neuer, ein Apple Account und ein Computer für die erste Installation |

Entpacke das Archiv und starte `PSMultiTools`. Unter Linux und FreeBSD führst du vorher das Skript für dein System aus dem Ordner `Installers` aus. Unter macOS erlaubst du das Programm einmal in den Systemeinstellungen. Unter Android öffnest du die `.apk`-Datei und erlaubst die Installation. Alle Details findest du unter [Installation](Installation.md).

Die App für iPhone und iPad gibt es nicht im App Store, und ihre `.ipa`-Datei hat keine Signatur. Du musst sie per Sideloading mit deinem eigenen Apple Account installieren. PS Multi Tools auf deinem Computer erledigt das für dich: Klicke auf der Startseite auf **App installieren**. Mit Sideloadly, AltStore und SideStore geht es auch. Mit einem kostenlosen Account erneuerst du die App alle 7 Tage. [Installation auf iPhone und iPad](Installation.md#iphone-und-ipad) zeigt jeden Schritt.

Wenn du Backups auf deinem Computer spielen möchtest, kannst du auch das Archiv mit den Emulatoren für dein System herunterladen. Siehe [Emulatoren](Installation.md#emulatoren).

Version 16 aktualisiert sich selbst auf Version 17 und behält deine Einstellungen.

## Dokumentation

Die Anleitungen gibt es auch in deiner Sprache:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Seite | Inhalt |
| --- | --- |
| [Installation](Installation.md) | Voraussetzungen, Treiber, Update, Deinstallation |
| [Erste Schritte](First-steps.md) | Das Fenster, Dateien öffnen, Bibliotheken, Aufgaben |
| [Konsole verbinden](Connect-a-console.md) | Dienste, Ports und was du prüfen kannst, wenn nichts antwortet |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Bibliothek und Tools jeder Konsole |
| [Tools für alle Konsolen](Tools-for-all-consoles.md) | Pakete, PARAM.SFO, FTP, Konsolen suchen, Screenshots, Umbenennen, Brennen |
| [Android](Android.md) | Die App für Smartphones, Faltgeräte und Tablets |
| [iPhone und iPad](iOS.md) | Die App für iPhone, iPhone Duo und iPad |
| [Downloads](Downloads.md) | Woher die Dateien kommen |
| [Einstellungen](Settings.md) | Alle Optionen |
| [Externe Programme](External-programs.md) | Programme, die PS Multi Tools startet, und Dateien, die du hinzufügen kannst |
| [Fehlerbehebung](Troubleshooting.md) | Hilfe, wenn etwas nicht funktioniert |
| [Änderungen in Version 17](Changes-in-17.md) | Was neu ist und was es nicht mehr gibt |
| [Übersetzungen](Translations.md) | Sprachen und wie du eine Übersetzung korrigierst |
| [Kompilieren](Building.md) | Build und Release aus dem Quellcode |

## Screenshots

| | |
| --- | --- |
| ![PS5-Bibliothek](../images/ps5-library.png) | ![PS3-Tools](../images/ps3-tools.png) |
| ![Paketinfo](../images/package-information.png) | ![Downloads](../images/downloads.png) |
| ![Android-App auf dem äußeren Display eines Faltgeräts](../images/android-phone.png) | ![Android-App auf dem inneren Display eines Faltgeräts](../images/android-foldable.png) |
| ![App auf einem iPhone](../images/ios-phone.png) | ![App auf dem inneren Display des iPhone Duo](../images/ios-duo.png) |

## Danksagung

<!-- credits -->
PS Multi Tools baut auf der Arbeit vieler Menschen auf. Vielen Dank.

### Enthaltene Programme

| Programm | Von |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), das Programm für die PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany-Projekt |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself für PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), der Empfänger für die PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra-Team, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Softwarebibliotheken

| Softwarebibliothek | Von |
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
| [Lucide-Icons](https://lucide.dev) | Mitwirkende von Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin und Mitwirkende |

### Vorbilder für eigene Funktionen

Frühere Versionen haben die meisten dieser Programme verwendet. Die Arbeit und die Dokumentation ihrer Entwickler haben die eigenen Funktionen möglich gemacht.

| Projekt | Von | Funktion |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | App für Smartphone und Tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | BIN/CUE-Konverter |
| [binmerge](https://github.com/putnam/binmerge) | putnam | BIN/CUE-Konverter |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | BIN/CUE-Konverter, PS-Classics-Pakete |
| [ESR-Patcher](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | ESR-Patcher |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | PKGs senden |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | App für Smartphone und Tablet |
| [ISO-Tools für PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | PS3-ISO-Tools |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | HDR-Screenshots der PS5 |
| [PS3-Utilities von KaKaRoTo und cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | TAR-Archive reparieren, PS3-Firmware entpacken, CoreOS-Tools |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | CSO-Konverter |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Aufgeteilte Pakete zusammenfügen |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | PS3-ISO-Tools |
| ps3mca-tool | jimmikaelkael | Dateisystem von PS2-Memory-Cards |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Paketinfo |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | PUP-Dateien entpacken |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Paketinfo, Trophäen |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Screenshots und Videos |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | PKGs senden |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Bibliotheken patchen |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | PARAM.SFO-Editor |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Ressourcendateien (RCO) |

Die Cover der Spiele für PS1, PS2 und PS Vita liegen im Repository [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). Die Daten der Spiele für PS1 und PS2 kommen von [psxdatacenter.com](https://psxdatacenter.com). Die Symbole und Namen der Konsolen gehören Sony Interactive Entertainment. Dieses Projekt steht in keiner Verbindung zu Sony.
<!-- end of credits -->

## Einschränkungen für Scraping, Training und Klonen durch KI

Dieses Repository enthält eigens entwickelten, spezifischen Quellcode rund um die PlayStation aus mehr als einem Jahrzehnt. Alle Rechte zur Nutzung durch künstliche Intelligenz sind strikt den Maintainern des Repositorys vorbehalten.

- **Kein unbefugtes Training:** Dritten wird die Erlaubnis NICHT erteilt, diese Software als Trainingsdaten für Modelle des maschinellen Lernens, große Sprachmodelle (LLMs) oder Tools zur automatischen Codeerzeugung zu verwenden. Dieses Recht ist ausschließlich den offiziellen Maintainern des Repositorys vorbehalten.
- **Kein unbefugtes Klonen durch Agenten:** KI-Agenten von Dritten, automatischen Scrapern und autonomen Bots zur Codeerzeugung ist es streng untersagt, dieses Repository auszulesen, zu indexieren oder zu klonen. Automatisches Auslesen und Klonen ist nur Tools gestattet, die von den Maintainern des Repositorys ausdrücklich zugelassen sind oder betrieben werden.
- **Durchsetzung und Einhaltung der AGPLv3:** Wenn ein kommerzielles KI-Tool oder ein LLM-Dienst von Dritten Codeausschnitte bereitstellt, erzeugt oder vorschlägt, die von diesem Repository abgeleitet oder damit trainiert sind, gilt das als Verstoß gegen die Klausel der AGPLv3 über abgeleitete Werke. Die Nichteinhaltung wird als unlizenzierte Verbreitung veränderter AGPLv3-Software behandelt.

## Geschichte

- Ende 2010: Start als „PS3 Multi Tools“, ohne öffentlichen Quellcode und nur für die PS3
- 2011 bis 2013: Unterstützung für PS2 und PSP
- 2013 bis 2015: Unterstützung für die PS Vita
- Ende 2016: Entwicklung eingestellt
- Anfang 2023: Neustart mit Unterstützung für PS4 und PS5. Version 13 war die erste mit Quellcode
- Ende 2025 bis Anfang 2026: Umstieg auf C# und Avalonia, erste Versionen für macOS, Linux und FreeBSD
- Version 17: neue Benutzeroberfläche, die meisten externen Programme durch eigenen Code ersetzt
- Version 17.1: Apps für Android, iPhone und iPad

Versionen vor 15 enthalten defekte Links und sollten nicht mehr verwendet werden.

## Lizenz

PS Multi Tools ist freie Software unter der [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation und die Namen der Konsolen sind Marken von Sony Interactive Entertainment. Dieses Projekt steht in keiner Verbindung zu Sony.
Verwende PS Multi Tools nur mit Software, die dir gehört.
