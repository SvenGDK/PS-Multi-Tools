<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Backup manager e raccolta di strumenti per PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP e PS Vita. Funziona su Windows, Linux, macOS e FreeBSD e, come app, su Android, iPhone e iPad.

- Elenca i tuoi backup con copertine, dettagli e musica
- Converte, estrae, crea e modifica i file di tutte queste console
- Si collega alla tua console: pacchetti, payload, FTP, screenshot, log, notifiche, webMAN MOD
- Scarica homebrew, payload e firmware dalle loro pagine ufficiali
- Non richiede l'installazione di .NET, codec o programmi da riga di comando
- È disponibile in 18 lingue

Sito web: [psmulti.tools](https://psmulti.tools)

![Pagina Home](../images/home.png)

## Download

Scarica la versione più recente dalla [pagina delle release](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| Sistema | Requisiti |
| --- | --- |
| Windows | Windows 10 o 11, a 64 bit |
| Linux | PC a 64 bit, distribuzione del 2019 o successiva |
| macOS | macOS 14 o versioni successive, Apple Silicon o Intel |
| FreeBSD | FreeBSD 14 o versioni successive con il livello di compatibilità Linux |
| Android | Telefono, pieghevole o tablet con Android 8 o versioni successive |
| iPhone e iPad | iOS 17, iPadOS 17 o versioni successive, un account Apple e un computer per la prima installazione |

Estrai l'archivio e avvia `PSMultiTools`. Su Linux e FreeBSD esegui prima lo script per il tuo sistema nella cartella `Installers`. Su macOS autorizza il programma una sola volta nelle impostazioni di sistema. Su Android apri il file `.apk` e consenti l'installazione. I dettagli sono in [Installazione](Installation.md).

L'app per iPhone e iPad non è disponibile su App Store e il suo file `.ipa` non è firmato. Devi installarla tramite sideloading con il tuo account Apple. PS Multi Tools lo fa per te dal computer: premi **Installa l'app** nella pagina iniziale. Funzionano anche Sideloadly, AltStore e SideStore. Con un account gratuito devi rinnovare l'app ogni 7 giorni. [Installazione su iPhone e iPad](Installation.md#iphone-e-ipad) mostra tutti i passaggi.

Per giocare ai backup sul computer, puoi scaricare anche l'archivio con gli emulatori per il tuo sistema. Vedi [Emulatori](Installation.md#emulatori).

La versione 16 si aggiorna da sola alla versione 17 e mantiene le tue impostazioni.

## Documentazione

Le guide sono disponibili anche nella tua lingua:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Pagina | Contenuto |
| --- | --- |
| [Installazione](Installation.md) | Requisiti, driver, aggiornamento, rimozione |
| [Primi passi](First-steps.md) | La finestra, l'apertura dei file, le raccolte, le operazioni |
| [Collegare una console](Connect-a-console.md) | Servizi, porte e che cosa controllare se non risponde nulla |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Raccolta e strumenti di ogni console |
| [Strumenti per tutte le console](Tools-for-all-consoles.md) | Pacchetti, PARAM.SFO, FTP, ricerca delle console, screenshot, rinomina, masterizzazione |
| [Android](Android.md) | L'app per telefoni, pieghevoli e tablet |
| [iPhone e iPad](iOS.md) | L'app per iPhone, iPhone Duo e iPad |
| [Download](Downloads.md) | Da dove provengono i file |
| [Impostazioni](Settings.md) | Tutte le opzioni |
| [Programmi esterni](External-programs.md) | I programmi avviati da PS Multi Tools e i file che puoi aggiungere |
| [Risoluzione dei problemi](Troubleshooting.md) | Aiuto quando qualcosa non funziona |
| [Modifiche nella versione 17](Changes-in-17.md) | Che cosa c'è di nuovo e che cosa non c'è più |
| [Traduzioni](Translations.md) | Le lingue e come correggere una traduzione |
| [Compilazione](Building.md) | Compilazione e release dal codice sorgente |

## Screenshot

| | |
| --- | --- |
| ![Raccolta PS5](../images/ps5-library.png) | ![Strumenti PS3](../images/ps3-tools.png) |
| ![Informazioni su un pacchetto](../images/package-information.png) | ![Download](../images/downloads.png) |
| ![App Android sullo schermo esterno di un pieghevole](../images/android-phone.png) | ![App Android sullo schermo interno di un pieghevole](../images/android-foldable.png) |
| ![App su un iPhone](../images/ios-phone.png) | ![App sullo schermo interno dell'iPhone Duo](../images/ios-duo.png) |

## Ringraziamenti

<!-- credits -->
PS Multi Tools si basa sul lavoro di molte persone. Grazie.

### Programmi inclusi

| Programma | Autore |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), il programma per la PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Progetto Dokany |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself per PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), il ricevitore per la PS5 | Loopayeh |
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

### Librerie software

| Libreria software | Autore |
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
| [Icone Lucide](https://lucide.dev) | Collaboratori di Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin e collaboratori |

### Progetti di riferimento per le funzioni del programma

Le versioni precedenti usavano la maggior parte di questi programmi. Il lavoro e la documentazione di questi progetti hanno reso possibili le funzioni integrate di PS Multi Tools.

| Progetto | Autore | Funzione |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | App per telefono e tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | Convertitore BIN/CUE |
| [binmerge](https://github.com/putnam/binmerge) | putnam | Convertitore BIN/CUE |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | Convertitore BIN/CUE, Pacchetti PS Classics |
| [Patch ESR](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | Patch ESR |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | Invio PKG |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | App per telefono e tablet |
| [Strumenti ISO per PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | Strumenti ISO PS3 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | Screenshot HDR della PS5 |
| [Utilità PS3 di KaKaRoTo e cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | Correzione TAR, Estrattore firmware PS3, Strumenti CoreOS |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | Convertitore CSO |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Unisci pacchetti divisi |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | Strumenti ISO PS3 |
| ps3mca-tool | jimmikaelkael | File system delle memory card PS2 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Informazioni pacchetto |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | Estrattore PUP |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Informazioni pacchetto, trofei |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Screenshot e video |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | Invio PKG |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Patch librerie |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | Editor PARAM.SFO |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | File di risorse (RCO) |

Le copertine dei giochi PS1, PS2 e PS Vita si trovano nel repository [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). I dati dei giochi PS1 e PS2 provengono da [psxdatacenter.com](https://psxdatacenter.com). Le icone e i nomi delle console appartengono a Sony Interactive Entertainment. Questo progetto non ha alcun legame con Sony.
<!-- end of credits -->

## Restrizioni su scraping, addestramento e clonazione tramite IA

Questo repository contiene oltre un decennio di codice sorgente specifico per PlayStation, sviluppato su misura. Tutti i diritti relativi all'uso dell'intelligenza artificiale sono strettamente riservati al maintainer o ai maintainer del repository.

- **Nessun addestramento non autorizzato:** NON è concesso a terzi il permesso di usare questo software come dati di addestramento per modelli di machine learning, modelli linguistici di grandi dimensioni (LLM) o strumenti di sintesi automatica del codice. Questo diritto è riservato esclusivamente al maintainer o ai maintainer ufficiali del repository.
- **Nessuna clonazione non autorizzata tramite agenti:** ad agenti IA di terzi, scraper automatici e bot autonomi per la generazione di codice è severamente vietato eseguire lo scraping di questo repository, indicizzarlo o clonarlo. Lo scraping e la clonazione automatici sono consentiti soltanto agli strumenti autorizzati espressamente o gestiti dal maintainer o dai maintainer del repository.
- **Applicazione e conformità alla AGPLv3:** qualsiasi strumento IA commerciale o servizio LLM di terzi che fornisca, generi o suggerisca frammenti di codice derivati da questo repository o ottenuti addestrandosi su di esso sarà considerato in violazione della clausola della AGPLv3 sulle opere derivate. L'inosservanza sarà trattata come distribuzione senza licenza di software AGPLv3 modificato.

## Storia

- Fine 2010: nasce come “PS3 Multi Tools”, senza codice sorgente pubblico e solo per la PS3
- Dal 2011 al 2013: supporto per PS2 e PSP
- Dal 2013 al 2015: supporto per PS Vita
- Fine 2016: lo sviluppo si ferma
- Inizio 2023: il progetto riparte con il supporto per PS4 e PS5. La versione 13 è la prima con il codice sorgente
- Da fine 2025 a inizio 2026: passaggio a C# e Avalonia, prime versioni per macOS, Linux e FreeBSD
- Versione 17: nuova interfaccia utente, la maggior parte dei programmi esterni sostituita da codice proprio
- Versione 17.1: app per Android, iPhone e iPad

Le versioni precedenti alla 15 contengono link non funzionanti e non vanno più usate.

## Licenza

PS Multi Tools è software libero con licenza [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation e i nomi delle console sono marchi di Sony Interactive Entertainment. Questo progetto non è collegato a Sony.
Usalo solo con software che possiedi.
