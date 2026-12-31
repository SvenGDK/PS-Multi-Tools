<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Back-upmanager en toolbox voor PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP en PS Vita. Werkt op Windows, Linux, macOS en FreeBSD, en als app op Android, iPhone en iPad.

- Toont je back-ups met covers, details en muziek
- Converteert, maakt en bewerkt de bestanden van al deze consoles en pakt ze uit
- Maakt verbinding met je console: pakketten, payloads, FTP, screenshots, logboeken, meldingen, webMAN MOD
- Downloadt homebrew, payloads en firmware van hun officiële pagina's
- Werkt zonder aparte installatie van .NET, codecs of opdrachtregelprogramma's
- Spreekt 18 talen

Website: [psmulti.tools](https://psmulti.tools)

![Startpagina](../images/home.png)

## Downloaden

Download de nieuwste versie van de [releasepagina](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| Systeem | Vereiste |
| --- | --- |
| Windows | Windows 10 of 11, 64-bits |
| Linux | 64-bits pc, distributie uit 2019 of later |
| macOS | macOS 14 of nieuwer, Apple Silicon of Intel |
| FreeBSD | FreeBSD 14 of nieuwer met de Linux-compatibiliteitslaag |
| Android | Telefoon, vouwbaar toestel of tablet met Android 8 of nieuwer |
| iPhone en iPad | iOS 17, iPadOS 17 of nieuwer, een Apple Account en een computer voor de eerste installatie |

Pak het archief uit en start `PSMultiTools`. Start op Linux en FreeBSD eerst het script voor je systeem in de map `Installers`. Sta het programma op macOS één keer toe in de systeeminstellingen. Open op Android het `.apk`-bestand en sta de installatie toe. De details staan in [Installatie](Installation.md).

De app voor iPhone en iPad staat niet in de App Store, en het `.ipa`-bestand is niet ondertekend. Je moet de app sideloaden met je eigen Apple Account. PS Multi Tools op je computer doet dat voor je: klik op de startpagina op **App installeren**. Het kan ook met Sideloadly, AltStore en SideStore. Met een gratis account vernieuw je de app elke 7 dagen. [Installatie op iPhone en iPad](Installation.md#iphone-en-ipad) beschrijft elke stap.

Wil je back-ups op je computer spelen, dan kun je ook het archief met emulators voor je systeem downloaden. Zie [Emulators](Installation.md#emulators).

Versie 16 werkt zichzelf bij naar versie 17 en behoudt je instellingen.

## Documentatie

De handleidingen zijn ook in jouw taal beschikbaar:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Pagina | Inhoud |
| --- | --- |
| [Installatie](Installation.md) | Vereisten, stuurprogramma's, bijwerken, verwijderen |
| [Eerste stappen](First-steps.md) | Het venster, bestanden openen, bibliotheken, taken |
| [Console verbinden](Connect-a-console.md) | Services, poorten en wat je kunt controleren als niets antwoordt |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Bibliotheek en tools van elke console |
| [Tools voor alle consoles](Tools-for-all-consoles.md) | Pakketten, PARAM.SFO, FTP, consoles zoeken, screenshots, hernoemen, branden |
| [Android](Android.md) | De app voor telefoons, vouwbare toestellen en tablets |
| [iPhone en iPad](iOS.md) | De app voor iPhone, iPhone Duo en iPad |
| [Downloads](Downloads.md) | Waar de bestanden vandaan komen |
| [Instellingen](Settings.md) | Alle opties |
| [Externe programma's](External-programs.md) | Programma's die PS Multi Tools start, en bestanden die je kunt toevoegen |
| [Problemen oplossen](Troubleshooting.md) | Hulp als iets niet werkt |
| [Wijzigingen in versie 17](Changes-in-17.md) | Wat er nieuw is en wat er is verdwenen |
| [Vertalingen](Translations.md) | Talen, en hoe je een vertaling verbetert |
| [Bouwen](Building.md) | Bouwen en uitbrengen vanuit de broncode |

## Screenshots

| | |
| --- | --- |
| ![PS5-bibliotheek](../images/ps5-library.png) | ![PS3-tools](../images/ps3-tools.png) |
| ![Pakketinfo](../images/package-information.png) | ![Downloads](../images/downloads.png) |
| ![Android-app op het buitenscherm van een vouwbaar toestel](../images/android-phone.png) | ![Android-app op het binnenscherm van een vouwbaar toestel](../images/android-foldable.png) |
| ![App op een iPhone](../images/ios-phone.png) | ![App op het binnenscherm van de iPhone Duo](../images/ios-duo.png) |

## Credits

<!-- credits -->
PS Multi Tools bouwt voort op het werk van veel mensen. Hartelijk dank.

### Meegeleverde programma's

| Programma | Maker |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), het programma voor de PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany-project |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself voor PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), de ontvanger voor de PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra-team, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Softwarebibliotheken

| Softwarebibliotheek | Maker |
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
| [Lucide-pictogrammen](https://lucide.dev) | Bijdragers van Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin en bijdragers |

### Voorbeelden voor eigen functies

Eerdere versies gebruikten de meeste van deze programma's. Het werk en de documentatie van de makers hebben de eigen functies mogelijk gemaakt.

| Project | Maker | Functie |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | App voor telefoon en tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | BIN/CUE-converter |
| [binmerge](https://github.com/putnam/binmerge) | putnam | BIN/CUE-converter |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | BIN/CUE-converter, PS Classics-pakketten |
| [ESR-patcher](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | ESR-patcher |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | PKG's verzenden |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | App voor telefoon en tablet |
| [ISO-tools voor PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | PS3-ISO-tools |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | HDR-screenshots van de PS5 |
| [PS3-hulpprogramma's van KaKaRoTo en cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | TAR-archieven repareren, PS3-firmware uitpakken, CoreOS-tools |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | CSO-converter |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Gesplitste pakketten samenvoegen |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | PS3-ISO-tools |
| ps3mca-tool | jimmikaelkael | Bestandssysteem van PS2-geheugenkaarten |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Pakketinfo |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | PUP-bestanden uitpakken |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Pakketinfo, trofeeën |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Screenshots en video's |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | PKG's verzenden |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Bibliotheken patchen |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | PARAM.SFO-editor |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Resourcebestanden (RCO) |

De covers van PS1-, PS2- en PS Vita-games staan in de repository [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). De gegevens van PS1- en PS2-games komen van [psxdatacenter.com](https://psxdatacenter.com). De pictogrammen en namen van de consoles zijn eigendom van Sony Interactive Entertainment. Dit project is niet verbonden aan Sony.
<!-- end of credits -->

## AI: beperkingen voor scrapen, trainen en klonen

Deze repository bevat meer dan tien jaar aan zelfgeschreven, specifieke broncode rond PlayStation. Alle rechten met betrekking tot het gebruik van kunstmatige intelligentie zijn strikt voorbehouden aan de beheerder(s) van de repository.

- **Geen training zonder toestemming:** Derden krijgen GEEN toestemming om deze software te gebruiken als trainingsdata voor machinelearningmodellen, grote taalmodellen (LLM's) of tools die automatisch code genereren. Dit recht is uitsluitend voorbehouden aan de officiële beheerder(s) van de repository.
- **Geen klonen door AI-agents zonder toestemming:** AI-agents van derden, automatische scrapers en autonome bots die code genereren, mogen deze repository in geen geval scrapen, indexeren of klonen. Geautomatiseerd scrapen en klonen is alleen toegestaan met tools die de beheerder(s) van de repository uitdrukkelijk hebben goedgekeurd of zelf gebruiken.
- **Handhaving en naleving van de AGPLv3:** Elke commerciële AI-tool of LLM-dienst van derden die codefragmenten blijkt aan te bieden, te genereren of voor te stellen die van deze repository zijn afgeleid of daarop zijn getraind, wordt geacht in strijd te handelen met de bepaling over afgeleide werken in de AGPLv3. Niet-naleving wordt behandeld als verspreiding van gewijzigde AGPLv3-software zonder licentie.

## Geschiedenis

- Eind 2010: begonnen als “PS3 Multi Tools”, zonder openbare broncode en alleen voor de PS3
- 2011 tot 2013: ondersteuning voor PS2 en PSP
- 2013 tot 2015: ondersteuning voor PS Vita
- Eind 2016: ontwikkeling gestopt
- Begin 2023: nieuwe start met ondersteuning voor PS4 en PS5. Versie 13 was de eerste met broncode
- Eind 2025 tot begin 2026: overstap naar C# en Avalonia, eerste versies voor macOS, Linux en FreeBSD
- Versie 17: nieuwe gebruikersinterface, de meeste externe programma's vervangen door eigen code
- Versie 17.1: apps voor Android, iPhone en iPad

Versies vóór 15 bevatten niet-werkende links. Gebruik die versies niet meer.

## Licentie

PS Multi Tools is vrije software onder de [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation en de namen van de consoles zijn handelsmerken van Sony Interactive Entertainment. Dit project is niet verbonden aan Sony.
Gebruik het programma alleen met software die van jou is.
