<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Menedżer kopii gier i zestaw narzędzi do PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP i PS Vita. Działa w systemach Windows, Linux, macOS i FreeBSD, a jako aplikacja także w systemie Android oraz na iPhonie i iPadzie.

- Pokazuje twoje kopie gier z okładkami, szczegółami i muzyką
- Konwertuje, wypakowuje, tworzy i edytuje pliki wszystkich tych konsol
- Łączy się z twoją konsolą: pakiety, payloady, FTP, zrzuty ekranu, dzienniki, powiadomienia, webMAN MOD
- Pobiera homebrew, payloady i firmware z ich oficjalnych stron
- Nie wymaga instalowania .NET, kodeków ani programów wiersza poleceń
- Jest dostępny w 18 językach

Strona internetowa: [psmulti.tools](https://psmulti.tools)

![Strona główna](../images/home.png)

## Pobieranie

Pobierz najnowszą wersję ze [strony wydań](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| System | Wymagania |
| --- | --- |
| Windows | 64-bitowy Windows 10 lub 11 |
| Linux | 64-bitowy komputer PC, dystrybucja z 2019 roku lub nowsza |
| macOS | macOS 14 lub nowszy, Apple Silicon lub Intel |
| FreeBSD | FreeBSD 14 lub nowszy z warstwą zgodności z Linuksem |
| Android | Telefon, składany smartfon lub tablet z Androidem 8 lub nowszym |
| iPhone i iPad | iOS 17, iPadOS 17 lub nowszy, konto Apple i komputer do pierwszej instalacji |

Rozpakuj archiwum i uruchom `PSMultiTools`. W systemach Linux i FreeBSD uruchom najpierw skrypt dla swojego systemu z folderu `Installers`. W macOS zezwól raz w ustawieniach systemowych na otwarcie programu. W systemie Android otwórz plik `.apk` i zezwól na instalację. Szczegóły opisuje strona [Instalacja](Installation.md).

Aplikacji na iPhone'a i iPada nie ma w App Store, a jej plik `.ipa` nie ma podpisu. Trzeba ją zainstalować przez sideloading, używając własnego konta Apple. PS Multi Tools na komputerze zrobi to za ciebie: naciśnij **Zainstaluj aplikację** na stronie głównej programu. Działają też Sideloadly, AltStore i SideStore. Z bezpłatnym kontem odnawiasz aplikację co 7 dni. Rozdział [Instalacja na iPhonie i iPadzie](Installation.md#iphone-i-ipad) pokazuje każdy krok.

Aby uruchamiać kopie gier na komputerze, możesz też pobrać archiwum z emulatorami dla swojego systemu. Zobacz [Emulatory](Installation.md#emulatory).

Wersja 16 sama aktualizuje się do wersji 17 i zachowuje twoje ustawienia.

## Dokumentacja

Poradniki są dostępne także w twoim języku:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Strona | Zawartość |
| --- | --- |
| [Instalacja](Installation.md) | Wymagania, sterowniki, aktualizacja, usuwanie |
| [Pierwsze kroki](First-steps.md) | Okno, otwieranie plików, biblioteki, zadania |
| [Łączenie z konsolą](Connect-a-console.md) | Usługi, porty i co sprawdzić, gdy nic nie odpowiada |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Biblioteka i narzędzia każdej konsoli |
| [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md) | Pakiety, PARAM.SFO, FTP, wyszukiwanie konsol, zrzuty ekranu, zmiana nazw, nagrywanie płyt |
| [Android](Android.md) | Aplikacja na telefony, składane smartfony i tablety |
| [iPhone i iPad](iOS.md) | Aplikacja na iPhone'a, iPhone'a Duo i iPada |
| [Pobieranie](Downloads.md) | Skąd pochodzą pliki |
| [Ustawienia](Settings.md) | Wszystkie opcje |
| [Programy zewnętrzne](External-programs.md) | Programy, które uruchamia PS Multi Tools, i pliki, które możesz dodać |
| [Rozwiązywanie problemów](Troubleshooting.md) | Pomoc, gdy coś nie działa |
| [Zmiany w wersji 17](Changes-in-17.md) | Co jest nowe, a czego już nie ma |
| [Tłumaczenia](Translations.md) | Języki i poprawianie tłumaczeń |
| [Kompilacja](Building.md) | Kompilowanie i wydawanie programu z kodu źródłowego |

## Zrzuty ekranu

| | |
| --- | --- |
| ![Biblioteka PS5](../images/ps5-library.png) | ![Narzędzia PS3](../images/ps3-tools.png) |
| ![Informacje o pakiecie](../images/package-information.png) | ![Pobieranie](../images/downloads.png) |
| ![Aplikacja na Androida na zewnętrznym ekranie składanego smartfona](../images/android-phone.png) | ![Aplikacja na Androida na wewnętrznym ekranie składanego smartfona](../images/android-foldable.png) |
| ![Aplikacja na iPhonie](../images/ios-phone.png) | ![Aplikacja na wewnętrznym ekranie iPhone'a Duo](../images/ios-duo.png) |

## Podziękowania

<!-- credits -->
PS Multi Tools opiera się na pracy wielu osób. Dziękujemy.

### Dołączone programy

| Program | Autor |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), program dla PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Projekt Dokany |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself dla PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), odbiornik dla PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Zespół Cobra, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Biblioteki programistyczne

| Biblioteka programistyczna | Autor |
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
| [Ikony Lucide](https://lucide.dev) | Współtwórcy Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ dla Javy](https://tukaani.org/xz/java.html) | Lasse Collin i współtwórcy |

### Pierwowzory własnych funkcji

Wcześniejsze wersje używały większości tych programów. Dzięki pracy ich autorów i dokumentacji mogły powstać własne funkcje.

| Projekt | Autor | Funkcja |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | Aplikacja na telefon i tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | Konwerter BIN/CUE |
| [binmerge](https://github.com/putnam/binmerge) | putnam | Konwerter BIN/CUE |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | Konwerter BIN/CUE, pakiety PS Classics |
| [Łatka ESR](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | Łatka ESR |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | Wysyłanie PKG |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | Aplikacja na telefon i tablet |
| [Narzędzia ISO dla PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | Narzędzia ISO dla PS3 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | Zrzuty ekranu HDR z PS5 |
| [Narzędzia PS3 od KaKaRoTo i cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | Naprawa archiwów TAR, rozpakowywanie firmware'u PS3, narzędzia CoreOS |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | Konwerter CSO |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Scalanie podzielonych pakietów |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | Narzędzia ISO dla PS3 |
| ps3mca-tool | jimmikaelkael | System plików kart pamięci PS2 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Informacje o pakiecie |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | Rozpakowywanie PUP |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Informacje o pakiecie, trofea |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Zrzuty ekranu i filmy |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | Wysyłanie PKG |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Łatanie bibliotek |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | Edytor PARAM.SFO |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Pliki zasobów (RCO) |

Okładki gier PS1, PS2 i PS Vita znajdują się w repozytorium [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). Dane gier PS1 i PS2 pochodzą z [psxdatacenter.com](https://psxdatacenter.com). Ikony i nazwy konsol należą do Sony Interactive Entertainment. Ten projekt nie jest powiązany z Sony.
<!-- end of credits -->

## Ograniczenia dla AI: scraping, trenowanie i klonowanie

To repozytorium zawiera autorski, specjalistyczny kod źródłowy związany z PlayStation, który powstawał przez ponad dekadę. Wszelkie prawa dotyczące wykorzystania przez sztuczną inteligencję są ściśle zastrzeżone dla opiekunów repozytorium.

- **Zakaz nieautoryzowanego trenowania:** Osoby trzecie NIE otrzymują zgody na używanie tego oprogramowania jako danych treningowych dla modeli uczenia maszynowego, dużych modeli językowych (LLM) ani narzędzi do automatycznej syntezy kodu. To prawo jest zastrzeżone wyłącznie dla oficjalnych opiekunów repozytorium.
- **Zakaz nieautoryzowanego klonowania przez agentów:** Agentom AI osób trzecich, automatycznym scraperom i autonomicznym botom generującym kod surowo zabrania się scrapingu, indeksowania i klonowania tego repozytorium. Automatyczny scraping i klonowanie są dozwolone wyłącznie dla narzędzi wyraźnie autoryzowanych lub obsługiwanych przez opiekunów repozytorium.
- **Egzekwowanie i zgodność z AGPLv3:** Każde komercyjne narzędzie AI i każda usługa LLM osób trzecich, które udostępniają, generują lub podpowiadają fragmenty kodu pochodzące z tego repozytorium lub powstałe w wyniku trenowania na nim, zostaną uznane za naruszające klauzulę AGPLv3 o utworach zależnych. Nieprzestrzeganie tych zasad będzie traktowane jako rozpowszechnianie zmodyfikowanego oprogramowania AGPLv3 bez licencji.

## Historia

- Koniec 2010 roku: początek jako „PS3 Multi Tools”, bez publicznego kodu źródłowego i tylko dla PS3
- 2011–2013: obsługa PS2 i PSP
- 2013–2015: obsługa PS Vita
- Koniec 2016 roku: wstrzymanie rozwoju programu
- Początek 2023 roku: nowy start z obsługą PS4 i PS5. Wersja 13 była pierwszą z kodem źródłowym
- Od końca 2025 do początku 2026 roku: przejście na C# i platformę Avalonia, pierwsze wersje dla systemów macOS, Linux i FreeBSD
- Wersja 17: nowy interfejs użytkownika, większość programów zewnętrznych zastąpiona własnym kodem
- Wersja 17.1: aplikacje na Androida, iPhone'a i iPada

Wersje starsze niż 15 mają niedziałające łącza i nie należy ich już używać.

## Licencja

PS Multi Tools to wolne oprogramowanie na licencji [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation i nazwy konsol są znakami towarowymi Sony Interactive Entertainment. Ten projekt nie jest powiązany z Sony.
Używaj programu tylko z oprogramowaniem, które posiadasz.
