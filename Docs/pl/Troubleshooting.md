<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Rozwiązywanie problemów

## Program się nie uruchamia

| System | Co zrobić |
| --- | --- |
| Windows | Najpierw rozpakuj całe archiwum. Nie uruchamiaj programu wewnątrz archiwum. |
| Linux | Uruchom skrypt instalacyjny dla swojej dystrybucji, zobacz [Instalacja](Installation.md). Uruchom program w terminalu, aby zobaczyć komunikat. `Couldn't find a valid ICU package` oznacza, że brakuje pakietu `libicu`. |
| macOS | „Rzecz PSMultiTools.app nie została otwarta”: naciśnij **Gotowe**, a potem **Otwórz mimo to** w menu **Ustawienia systemowe > Prywatność i ochrona**. „Rzecz PSMultiTools.app jest uszkodzona” pojawia się, gdy przed pierwszym uruchomieniem dodano pliki do programu. Usuń znacznik pobrania poleceniem `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Sprawdź poleceniem `kldstat`, czy moduł `linux64.ko` jest załadowany. Ładuje go `service linux start`. |
| Android | Aplikacja wymaga Androida 8 lub nowszego. „Aplikacja nie została zainstalowana, bo powoduje konflikt z istniejącym pakietem” oznacza, że na urządzeniu jest wersja z innym podpisem, na przykład twoja własna kompilacja. Najpierw odinstaluj tę wersję. |
| iPhone i iPad | „Niezaufany deweloper”: zaufaj swojemu kontu Apple w menu **Ustawienia > Ogólne > VPN i urządzenia zarządzane**. „Wymagany tryb dewelopera”: włącz go w menu **Ustawienia > Prywatność i ochrona**. „Nie można zweryfikować aplikacji”: połącz urządzenie z internetem i spróbuj ponownie. „Aplikacja PS Multi Tools nie jest już dostępna”: minęło 7 dni ważności twojego podpisu, [odnów aplikację](Installation.md#odnawianie-i-aktualizowanie-aplikacji). |

## Nie można zainstalować aplikacji na iPhonie lub iPadzie

| Problem | Co zrobić |
| --- | --- |
| Komputer nie znajduje urządzenia | Odblokuj urządzenie i dotknij **Zaufaj**. Spróbuj z innym kablem. W systemie Windows PS Multi Tools potrzebuje aplikacji „Urządzenia Apple” z Microsoft Store. Otwórz ją raz. Sideloadly potrzebuje zamiast niej iTunes i iCloud ze strony internetowej Apple. |
| „This device has reached the maximum number of installed apps using a free developer profile” | Bezpłatne konto Apple pozwala na trzy aplikacje zainstalowane przez sideloading na jednym urządzeniu. Usuń jedną z pozostałych. |
| „Your maximum App ID limit has been reached” | Bezpłatne konto Apple może podpisać dziesięć różnych aplikacji w ciągu 7 dni. Poczekaj kilka dni lub użyj innego konta Apple. |
| „Could not find AltServer” | Uruchom AltServer na komputerze. Urządzenie musi być w tej samej sieci Wi-Fi lub być podłączone kablem. |
| Nie udaje się zalogować na konto Apple | Sprawdź hasło na stronie [account.apple.com](https://account.apple.com). Potem zaktualizuj PS Multi Tools lub inny używany program. Apple od czasu do czasu zmienia sposób logowania. |
| „Apple zablokowało to konto” | Odblokuj je na stronie [iforgot.apple.com](https://iforgot.apple.com) lub użyj innego konta. Apple blokuje konta na przykład po wpisaniu błędnych haseł lub po długim czasie bez logowania. |
| „Żaden z serwerów, które identyfikują ten komputer wobec Apple, nie jest w tej chwili dostępny” | Te serwery prowadzą wolontariusze. Spróbuj ponownie później lub użyj innego programu. |
| Twoje konto ma za dużo certyfikatów | PS Multi Tools pokazuje certyfikaty twojego konta. Wybierz stary certyfikat, który program może zastąpić. Aplikacje zainstalowane za jego pomocą przestaną działać do czasu ponownej instalacji. |

Strona [Instalacja](Installation.md#iphone-i-ipad) opisuje każdy krok.

## Nie można zainstalować aplikacji na urządzeniu z Androidem za pomocą kabla

| Problem | Co zrobić |
| --- | --- |
| Komputer nie znajduje urządzenia | Włącz **Debugowanie USB** w opcjach programisty i użyj kabla, który przesyła też dane. Niektórzy producenci udostępniają na swojej stronie sterownik dla systemu Windows. |
| „Zezwól na debugowanie USB na urządzeniu” | Odblokuj urządzenie i potwierdź pytanie. Jeśli się nie pojawi, odłącz kabel i podłącz go ponownie. |
| „Twój użytkownik nie ma uprawnień do tego urządzenia” w systemie Linux | Zainstaluj pakiet z regułami udev, na przykład `android-sdk-platform-tools-common` w systemach Debian i Ubuntu lub `android-udev` w systemie Arch. Potem podłącz urządzenie ponownie. |
| „Urządzenie nie zezwoliło na instalację” | Potwierdź pytanie na urządzeniu. Na urządzeniach Xiaomi włącz w opcjach programisty **Zainstaluj przez USB**. |

## Narzędzie informuje, że brakuje programu lub pliku

Komunikat podaje nazwę pliku i jego folder. Skopiuj tam plik lub pobierz pełne wydanie, które zawiera więcej plików niż aktualizacja.
Niektóre programy należą do Sony i nie są częścią PS Multi Tools. Zobacz [Programy zewnętrzne](External-programs.md).

Program antywirusowy może usunąć niektóre programy, ponieważ zmieniają one pliki wykonywalne lub dyski. Przywróć plik i dodaj wyjątek dla folderu PS Multi Tools.

## Brak dźwięku lub wideo w systemach Linux i FreeBSD

W systemie Linux zainstaluj VLC, zobacz [Instalacja](Installation.md). PS Multi Tools używa jego bibliotek. Bez nich dźwięki są odtwarzane przez `mpv`, `ffplay` lub `cvlc`, jeśli któryś z tych programów jest zainstalowany.
W systemie FreeBSD zainstaluj `ffmpeg` lub `mpv`. Filmów nie można tam odtwarzać w programie.

## macOS informuje, że program potrzebuje Rosetty

Wine i niektóre emulatory są przeznaczone dla procesorów Intel. Wpisz raz w terminalu `softwareupdate --install-rosetta`.

## macOS uruchamia program z folderu tymczasowego

Dzieje się tak, dopóki nie przeniesiesz `PSMultiTools.app` za pomocą Findera. Zamknij program, przenieś go do folderu Aplikacje (`Applications`) i uruchom go stamtąd. W przeciwnym razie aktualizacje i pliki w `Tools` nie działają.

## Strony w programie pozostają puste

Te strony potrzebują systemowego komponentu WebView: WebView2 w systemie Windows (część Windows 11, do Windows 10 pobierzesz go od firmy [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)), WebKitGTK w systemie Linux. Bez niego, a w systemie FreeBSD zawsze, strona pokazuje przycisk, który otwiera twoją przeglądarkę.

## Pobieranie się nie udaje

- „Plik nie jest już dostępny na serwerze”: projekt usunął ten plik. Otwórz stronę projektu przyciskiem ze strzałką.
- „Ta kompilacja nie ma adresu serwera pobierania”: wpisz adres na stronie **Ustawienia > Pobieranie** lub użyj oficjalnego wydania.
- „Suma kontrolna pobranego pliku jest błędna”: plik został uszkodzony podczas pobierania. Rozpocznij je ponownie.

## Zgłaszanie problemu

1. Otwórz **O programie > Pliki dziennika**. Najnowszy plik ma dzisiejszą datę. W aplikacji na Androida możesz go zapisać lub udostępnić, a w aplikacji na iPhone'a i iPada udostępnić.
2. Otwórz **O programie > Zgłoś problem** i opisz kroki, swój system i wersję.
3. Dodaj plik dziennika. Zawiera on ścieżki twoich plików, więc usuń z niego to, czego nie chcesz udostępniać.
