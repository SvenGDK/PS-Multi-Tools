<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Instalacja

PS Multi Tools działa w systemach Windows, Linux, macOS i FreeBSD, a jako aplikacja także w systemie Android oraz na iPhonie i iPadzie. Środowisko uruchomieniowe .NET jest częścią programu, więc nie musisz go instalować.

| System | Wymagania |
| --- | --- |
| Windows | 64-bitowy Windows 10 lub 11 |
| Linux | 64-bitowy komputer PC (x86-64) ze środowiskiem graficznym, dystrybucja z 2019 roku lub nowsza (glibc 2.28) |
| macOS | macOS 14 lub nowszy, Apple Silicon lub Intel |
| FreeBSD | FreeBSD 14 lub nowszy z warstwą zgodności z Linuksem |
| Android | Telefon, składany smartfon lub tablet z Androidem 8 lub nowszym |
| iPhone i iPad | iOS 17, iPadOS 17 lub nowszy, konto Apple i komputer do pierwszej instalacji |

## Windows

1. Pobierz najnowsze wydanie dla systemu Windows ze [strony wydań](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Rozpakuj archiwum do folderu, w którym możesz zapisywać pliki, na przykład `C:\PS Multi Tools`. Nie używaj folderu `C:\Program Files`, ponieważ aktualizacje wymagają prawa zapisu.
3. Uruchom `PSMultiTools.exe`.

Niektóre narzędzia potrzebują sterownika. Strona narzędzia informuje, gdy go brakuje:

| Sterownik | Do czego jest potrzebny |
| --- | --- |
| Adapter kart pamięci (instaluje go strona **Karty pamięci**) | Prawdziwe karty pamięci PS2 |
| [Npcap](https://npcap.com/#download) | PPPwn |
| Sterownik NBD (instaluje go strona **Projekty** konsoli PSX) | Dysk twardy PSX przez sieć |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Pokazywanie partycji PSX jako dysku |

Kilka programów zewnętrznych potrzebuje środowisk uruchomieniowych C++ firmy Microsoft. Pierwsze z nich jest już na większości komputerów:

| Środowisko uruchomieniowe | Do czego jest potrzebny |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Dysk twardy PSX przez sieć |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Odszyfrowywanie danych PS Vita |

## Linux

1. Pobierz najnowsze wydanie dla systemu Linux i rozpakuj je, na przykład do `~/PS Multi Tools`.
2. Uruchom raz skrypt instalacyjny dla swojej dystrybucji. Instaluje on pakiety, których potrzebuje program, i dodaje pozycję w menu aplikacji:

| Dystrybucja | Skrypt |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Uruchom `./PSMultiTools` lub użyj pozycji w menu aplikacji.

Skrypty mają dwie opcje. `--minimal` instaluje tylko to, czego program potrzebuje do uruchomienia. `--dry-run` pokazuje polecenia i niczego nie zmienia.
Jeśli w twoim systemie nie ma `sudo`, przełącz się na użytkownika root poleceniem `su` i uruchom skrypt. Program nadal należy do użytkownika, który jest właścicielem jego folderu.

Jeśli wolisz zainstalować pakiety samodzielnie, oto ich grupy:

| Przeznaczenie | Debian i Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Uruchomienie programu | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Dźwięk i wideo | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Strony internetowe w programie | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Nagrywanie płyt | xorriso | xorriso | libisoburn |
| Adapter kart pamięci do PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Odszyfrowywanie danych PS Vita | libcurl4 | libcurl | curl |
| Dysk PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Obrazy płyt jako napędy | udisks2 | udisks2 | udisks2 |
| Emulatory z archiwum wydania | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Japońskie, koreańskie i chińskie znaki | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Programy Windows | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Wszystko oprócz pierwszego wiersza jest opcjonalne. Bez danego pakietu brakuje tylko wymienionej funkcji.

Sam program uruchamia się w dystrybucjach od 2019 roku. Dwa programy zewnętrzne potrzebują nowszej:

| Funkcja | Najstarsze dystrybucje |
| --- | --- |
| Instalowanie gier na dysku PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Podpisywanie programów PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

Jeśli używasz przez Wine programów Windows, takich jak `at9tool`, uruchom raz `./Installers/WineVCRuntimes.sh` bez sudo. Skrypt instaluje środowiska uruchomieniowe C++, których potrzebują te programy.

## macOS

1. Pobierz wydanie dla swojego Maca: `osx-arm64` dla Apple Silicon, `osx-x64` dla procesora Intel.
2. Rozpakuj je i przenieś `PSMultiTools.app` do folderu Aplikacje (`Applications`). Tylko tam działają aktualizacje i własne pliki.
3. Uruchom program. Nie ma on płatnego certyfikatu Apple, więc macOS informuje, że nie może go zweryfikować. Naciśnij **Gotowe**.
4. Otwórz **Ustawienia systemowe > Prywatność i ochrona**, przewiń w dół i naciśnij **Otwórz mimo to**. Wystarczy to zrobić raz.
5. macOS pyta, czy program może znajdować urządzenia w sieci lokalnej. Zezwól na to, w przeciwnym razie nie połączysz się z żadną konsolą.

Zamiast kroków 3 i 4 możesz usunąć znacznik pobrania w terminalu:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Niektóre funkcje używają pakietów [Homebrew](https://brew.sh):

| Pakiet Homebrew | Do czego jest potrzebny |
| --- | --- |
| `brew install libusb libusb-compat` | Adapter kart pamięci do PS3 |
| `brew install openssl@3` | Odszyfrowywanie programów PSP |
| `brew install --cask macfuse` | Pokazywanie partycji PSX jako folderu |
| `brew install --cask wine-stable` | Programy Windows, takie jak `at9tool` |

Wszystkie dołączone programy działają na procesorach Apple i Intel. Wine i niektóre emulatory potrzebują na procesorach Apple Rosetty, którą zainstalujesz poleceniem `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools dla FreeBSD to program dla systemu Linux. Działa w warstwie zgodności z Linuksem.

1. Pobierz wydanie dla systemu Linux i rozpakuj je.
2. Przełącz się na użytkownika root poleceniem `su` albo użyj `sudo` lub `doas` i uruchom `./Installers/FreeBSD_Installer.sh`. Skrypt włącza warstwę zgodności z Linuksem i instaluje potrzebne pakiety. Pakiety, które już masz, pozostają bez zmian.
3. Uruchom `./PSMultiTools` jako zwykły użytkownik lub użyj pozycji w menu aplikacji.

Jeśli potrzebujesz japońskich, koreańskich lub chińskich znaków, zainstaluj `noto-jp`, `noto-kr`, `noto-sc` lub `noto-tc`.

Jeśli `pkg` zapyta o nowszą wersję FreeBSD, odpowiedz `n` i najpierw zaktualizuj system za pomocą `freebsd-update`. Pakiety nowszej wersji mogą nie działać w twojej.

Te funkcje nie działają w systemie FreeBSD, ponieważ jego warstwa Linuksa nie ma dostępu do sprzętu lub brakuje w niej biblioteki. Strony o tym informują:

- Dysk PSX
- Adapter kart pamięci do PS3. Pliki obrazów kart pamięci działają
- PPPwn
- Podpisywanie programów PS5
- Strony internetowe i filmy w programie. Strony internetowe otwierają się w twojej przeglądarce

## Android

1. Otwórz na urządzeniu [stronę wydań](https://github.com/SvenGDK/PS-Multi-Tools/releases) i pobierz plik, którego nazwa kończy się na `android.apk`.
2. Otwórz plik. Android zapyta, czy przeglądarka może instalować aplikacje. Zezwól na to.
3. Uruchom **PS Multi Tools**.

PS Multi Tools na komputerze też może [zainstalować aplikację](Tools-for-all-consoles.md#aplikacja-na-telefon-i-tablet) za pomocą kabla. Bez kabla pokazuje kod QR, który możesz zeskanować zamiast kroku 1.

Aplikacja prosi o uprawnienie, gdy narzędzie potrzebuje go po raz pierwszy:

| Uprawnienie | Do czego jest potrzebny |
| --- | --- |
| Urządzenia w pobliżu, od Androida 17 | Wszystko, co łączy się z konsolą w twojej sieci |
| Powiadomienia, od Androida 13 | Postęp przesyłania i pobierania, gdy używasz innej aplikacji |
| Pliki, tylko Android od 8 do 10 | Zapisywanie plików w folderze `Download/PS Multi Tools` |
| Dostęp do dysku USB, osobno dla każdego dysku | Zapis obrazu na dysk USB |

Strona [Android](Android.md) opisuje aplikację i jej narzędzia.

## iPhone i iPad

Aplikacji nie ma w App Store, a jej plik nie ma podpisu. iOS uruchamia tylko podpisane aplikacje, więc podpisujesz ją samodzielnie: program na komputerze robi to za pomocą twojego konta Apple i instaluje aplikację. Nazywa się to sideloading. Wystarczy bezpłatne konto Apple.

### Instalacja za pomocą PS Multi Tools

PS Multi Tools dla systemów Windows, macOS i Linux sam podpisuje i instaluje aplikację. Potrzebujesz kabla USB.

1. W systemie Windows zainstaluj z Microsoft Store bezpłatną aplikację [Urządzenia Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) i otwórz ją raz. W systemie Linux zainstaluj pakiet `usbmuxd`. Na Macu nie musisz niczego instalować.
2. Uruchom PS Multi Tools i naciśnij **Zainstaluj aplikację** na stronie głównej.
3. Podłącz urządzenie kablem i odblokuj je. Pojawi się na liście.
4. Naciśnij **Zainstaluj**. Gdy urządzenie zapyta, czy może ufać komputerowi, dotknij **Zaufaj** i wpisz kod urządzenia.
5. Wpisz swoje konto Apple i jego hasło. Potem wpisz kod, który Apple wyśle na twoje inne urządzenia lub SMS-em.
6. Przejdź do rozdziału [Pierwsze uruchomienie](#pierwsze-uruchomienie). Po instalacji te kroki pokazuje też strona w programie.

Program pobiera najnowszą wersję z GitHuba i sprawdza jej wartość SHA-256. Od Apple otrzymuje certyfikat, identyfikator aplikacji (App ID) i profil, podpisuje nimi aplikację i kopiuje ją na urządzenie. Następnym razem wystarczy nacisnąć **Zainstaluj ponownie**.

Twoje hasło sprawdza tylko Apple, a program nigdy go nie zapisuje. Jeśli nie chcesz używać do tego własnego konta, utwórz drugie. Nie musi to być konto używane na urządzeniu. Rozdział [Aplikacja na telefon i tablet](Tools-for-all-consoles.md#aplikacja-na-telefon-i-tablet) pokazuje, kto jakie dane otrzymuje.

### Instalacja za pomocą innego programu

Aplikację instalują też poniższe programy. AltStore i SideStore mogą ją odnawiać bez kabla:

| Program | Komputer | Jak odnawia się aplikację |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Co 7 dni instalujesz aplikację ponownie. Sideloadly może to zrobić za ciebie, gdy urządzenie jest podłączone lub jest w tej samej sieci Wi-Fi |
| [AltStore Classic](https://altstore.io) | Windows, macOS | Aplikację odnawia AltStore na urządzeniu. Komputer musi być włączony i w tej samej sieci Wi-Fi |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | Aplikację odnawia SideStore na urządzeniu. Komputer jest potrzebny tylko do pierwszej instalacji |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Dla deweloperów. Kompiluje aplikację z kodu źródłowego, zobacz [Kompilacja](Building.md#aplikacja-na-ios) |

Te programy należą do innych deweloperów, więc pobieraj je tylko ze stron, do których prowadzą podane łącza. One też proszą o twoje konto Apple i jego hasło.

### Instalacja za pomocą Sideloadly

1. W systemie Windows zainstaluj iTunes i iCloud ze strony internetowej Apple. Wersje z Microsoft Store nie działają. Łącza do właściwych wersji są na stronie pobierania Sideloadly.
2. Zainstaluj [Sideloadly](https://sideloadly.io) i uruchom ten program.
3. Otwórz na komputerze [stronę wydań](https://github.com/SvenGDK/PS-Multi-Tools/releases) i pobierz plik, którego nazwa kończy się na `ios.ipa`.
4. Podłącz urządzenie kablem, odblokuj je i dotknij **Zaufaj**.
5. Przeciągnij plik do okna Sideloadly, wpisz swoje konto Apple i naciśnij **Start**. Wpisz kod, który wyśle ci Apple.
6. Przejdź do rozdziału [Pierwsze uruchomienie](#pierwsze-uruchomienie).

### Instalacja za pomocą AltStore

1. Zainstaluj AltServer na komputerze i AltStore na urządzeniu. AltStore pokazuje każdy krok dla systemów [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) i [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Użyj AltStore Classic. AltStore PAL instaluje tylko aplikacje sprawdzone przez Apple.
2. Otwórz na urządzeniu [stronę wydań](https://github.com/SvenGDK/PS-Multi-Tools/releases) i pobierz plik, którego nazwa kończy się na `ios.ipa`.
3. Otwórz AltStore, przejdź do **My Apps**, naciśnij **+** i wybierz plik. Na komputerze musi działać AltServer.
4. Przejdź do rozdziału [Pierwsze uruchomienie](#pierwsze-uruchomienie).

AltStore wymaga iOS 17.4 lub nowszego.

### Instalacja za pomocą SideStore

1. Zainstaluj SideStore za pomocą programu iloader na komputerze. SideStore pokazuje [każdy krok](https://docs.sidestore.io/docs/installation/prerequisites) dla systemów Windows, macOS i Linux.
2. Otwórz na urządzeniu [stronę wydań](https://github.com/SvenGDK/PS-Multi-Tools/releases) i pobierz plik, którego nazwa kończy się na `ios.ipa`.
3. Włącz VPN z konfiguracji SideStore. Prowadzi on tylko z powrotem do twojego urządzenia i nie używa żadnego serwera.
4. Otwórz SideStore, przejdź do **My Apps**, naciśnij **+** i wybierz plik.
5. Przejdź do rozdziału [Pierwsze uruchomienie](#pierwsze-uruchomienie).

SideStore to wciąż wersja beta. W systemie Linux [iloader](https://iloader.app) może też zainstalować plik bezpośrednio. Wtedy powtarzasz to co 7 dni.

### Pierwsze uruchomienie

1. Otwórz na urządzeniu **Ustawienia > Ogólne > VPN i urządzenia zarządzane**, dotknij swojego konta Apple, a potem **Ufaj**. Od iOS 18 urządzenie uruchamia się przy tym ponownie: potwierdź przyciskiem **Pozwól i uruchom ponownie**.
2. Otwórz **Ustawienia > Prywatność i ochrona > Tryb dewelopera**, włącz go i uruchom urządzenie ponownie. Potem potwierdź pytanie i wpisz kod urządzenia. iOS informuje, że obniża to bezpieczeństwo urządzenia. Bez trybu dewelopera system nie uruchomi żadnej aplikacji zainstalowanej przez sideloading.
3. Uruchom **PS Multi Tools**. Gdy pierwszy raz łączysz się z konsolą, iOS pyta, czy aplikacja może znajdować urządzenia w twojej sieci lokalnej. Zezwól na to, w przeciwnym razie nie połączysz się z żadną konsolą.

Kroki 1 i 2 są potrzebne tylko raz. AltStore i SideStore proszą o nie podczas własnej instalacji.

| Uprawnienie | Do czego jest potrzebny |
| --- | --- |
| Sieć lokalna | Wszystko, co łączy się z konsolą |
| Powiadomienia | Komunikaty o twoich zadaniach, gdy używasz innej aplikacji |
| Zdjęcia, tylko dodawanie | Zapisywanie zrzutów ekranu i filmów z konsoli w bibliotece zdjęć |

### Odnawianie i aktualizowanie aplikacji

- Po 7 dniach iOS nie uruchamia już aplikacji i informuje, że nie jest już dostępna. Zainstaluj plik ponownie tym samym programem i z tym samym kontem Apple.
- AltStore i SideStore odnawiają aplikację w tle. Jeśli to się nie uda, otwórz AltStore lub SideStore i naciśnij **Refresh All**.
- Aplikacja informuje o nowej wersji. Naciśnij **Pobierz** na stronie **O programie** i zainstaluj nowy plik tak samo jak pierwszy.

Nie usuwaj aplikacji przed jej odnowieniem lub aktualizacją. Dzięki temu twoje ustawienia i pliki pozostaną.

### Limity bezpłatnego konta Apple

[Apple ustala te limity](https://developer.apple.com/help/account/basics/about-your-developer-account) łącznie dla wszystkich aplikacji zainstalowanych przez sideloading:

| Limit | Znaczenie |
| --- | --- |
| 7 dni | Aplikacja działa przez 7 dni. Potem ją odnawiasz |
| 3 aplikacje na urządzeniu | AltStore i SideStore też się liczą |
| 10 identyfikatorów aplikacji (App ID) w ciągu 7 dni | Każda aplikacja zainstalowana przez sideloading potrzebuje co najmniej jednego. PS Multi Tools potrzebuje jednego |
| 3 urządzenia w ciągu 7 dni | Możesz instalować aplikacje na maksymalnie trzech urządzeniach |

Z płatnym członkostwem w [Apple Developer Program](https://developer.apple.com/programs/) aplikacja działa maksymalnie rok.

Strona [iPhone i iPad](iOS.md) opisuje aplikację i jej narzędzia.

## Emulatory

Wydanie zawiera też archiwum z emulatorami dla twojego systemu, na przykład `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Potrzebujesz go tylko do uruchamiania kopii gier na komputerze.

| System | Emulatory | Co zrobić |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Rozpakuj archiwum do folderu PS Multi Tools. Folder `Emulators` będzie wtedy obok `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Rozpakuj archiwum do folderu PS Multi Tools. Folder `Emulators` będzie wtedy obok `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Przenieś emulatory do folderu Aplikacje (`Applications`) |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Przenieś emulatory do folderu Aplikacje (`Applications`) |

Do gier PS1 w systemach Linux i macOS zainstaluj samodzielnie [DuckStation](https://www.duckstation.org). Jego licencja nie pozwala innym go rozpowszechniać. Strona **Emulatory** pokazuje, które emulatory zostały znalezione. Uwzględnia też emulatory zainstalowane samodzielnie. W systemie FreeBSD zainstaluj je za pomocą `pkg`.

## Aktualizacja

Program sprawdza przy uruchamianiu, czy jest nowa wersja. Możesz to wyłączyć w ustawieniach.

1. Otwórz **O programie** i naciśnij **Sprawdź aktualizacje**.
2. Naciśnij **Zainstaluj i uruchom ponownie**. Program pobiera pakiet, sprawdza jego wartość SHA-256, zastępuje swoje pliki i uruchamia się ponownie. Twoje ustawienia i własne pliki w `Tools` pozostają.

Jeśli nie można zastąpić któregoś pliku, stara wersja pozostaje kompletna i po ponownym uruchomieniu podaje przyczynę.

Wersje starsze niż 17 aktualizują się własną funkcją. Pobiera ona wersję 17 i przy pierwszym uruchomieniu usuwa około 300 plików starej wersji.

Aplikacja na Androida też informuje o nowej wersji. Naciśnij **Pobierz** na stronie **O programie** i otwórz pobrany plik. Twoje ustawienia pozostają.

Aplikacja na iPhone'a i iPada też informuje o nowej wersji. [Instalujesz ją bez usuwania starej](#odnawianie-i-aktualizowanie-aplikacji).

## Gdzie program przechowuje swoje pliki

| | Windows | Linux i FreeBSD | macOS |
| --- | --- | --- | --- |
| Ustawienia i dzienniki | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Okładki i pliki tymczasowe | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Ustawienia wersji 16 (`psmt-config.ini`) są przejmowane przy pierwszym uruchomieniu.

Po instalacji na iPhonie lub iPadzie w folderze z ustawieniami jest też plik `apple.dat`. Zawiera on twoje zapisane logowanie i klucz do podpisu, ale nie hasło. Może go odczytać tylko twój użytkownik. Przycisk **Wyloguj się** na stronie **Aplikacja na telefon i tablet** usuwa zapisane logowanie.

W systemie Android ustawienia, okładki i pliki tymczasowe są wewnątrz aplikacji. Pliki utworzone przez narzędzia są w `Download/PS Multi Tools`. Inny folder możesz wybrać w ustawieniach.

Na iPhonie i iPadzie ustawienia, okładki i pliki tymczasowe też są wewnątrz aplikacji. Pliki utworzone przez narzędzia znajdziesz w aplikacji Pliki: **Na moim iPhonie > PS Multi Tools** lub **Na moim iPadzie > PS Multi Tools**. Inny folder możesz wybrać w ustawieniach.

## Usuwanie programu

Usuń folder programu i dwa foldery z tabeli powyżej. W systemie Linux usuń też `~/.local/share/applications/ps-multi-tools.desktop`.
Jeśli pliki `.pkg` otwierały się w PS Multi Tools, najpierw wyłącz to w ustawieniach.

W systemie Android odinstaluj aplikację jak każdą inną. Pliki w `Download/PS Multi Tools` pozostają.

Na iPhonie i iPadzie usuń aplikację jak każdą inną. iOS usuwa też jej folder w aplikacji Pliki, więc najpierw przenieś w inne miejsce pliki, które chcesz zachować.
