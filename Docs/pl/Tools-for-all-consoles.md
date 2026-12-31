<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Narzędzia dla wszystkich konsol

## Aplikacja na telefon i tablet

Instaluje PS Multi Tools na twoim [iPhonie lub iPadzie](iOS.md) albo [urządzeniu z Androidem](Android.md). To narzędzie otworzysz przyciskiem **Zainstaluj aplikację** na stronie głównej. Znajdziesz je też przez wyszukiwanie.

![Instalowanie aplikacji na telefonie](../images/install-app.png)

| Urządzenie | Czego potrzebujesz |
| --- | --- |
| iPhone i iPad | Kabel i konto Apple, wystarczy bezpłatne. Strona [Instalacja](Installation.md#instalacja-za-pomocą-ps-multi-tools) pokazuje każdy krok |
| Android z kablem | Debugowanie USB: otwórz **Ustawienia > Informacje o telefonie** i dotknij siedem razy numeru kompilacji. Urządzenia Samsung pokazują go w sekcji **Informacje o oprogramowaniu**. Potem włącz **Debugowanie USB** w opcjach programisty, podłącz urządzenie i zezwól na nim na debugowanie z tego komputera |
| Android bez kabla | Aparat: zeskanuj kod QR ze strony. Przeglądarka urządzenia pobierze aplikację z GitHuba |

Do obsługi urządzeń z Androidem podłączonych kablem PS Multi Tools używa programu `adb` firmy Google. Jeśli nie ma go na twoim komputerze, strona pobierze go od Google za twoją zgodą.

Strona zawsze instaluje najnowszą wersję. **Wybierz plik** pozwala zainstalować plik `.ipa` lub `.apk` z twojego komputera. Twoje ustawienia pozostają, gdy instalujesz nową wersję bez usuwania starej.

iPhone i iPad uruchamiają tylko podpisane aplikacje. PS Multi Tools podpisuje aplikację certyfikatem, który Apple tworzy dla twojego konta. Biorą w tym udział następujące serwery:

| Serwer | Co otrzymuje |
| --- | --- |
| Apple | Twoje konto, dowód na to, że znasz hasło, oraz identyfikator i nazwę twojego urządzenia. Apple tworzy na twoim koncie jeden certyfikat i jeden identyfikator aplikacji (App ID) |
| Serwer prowadzony przez wolontariuszy, na przykład ani.iloader.app lub ani.sidestore.io | Losową liczbę dla tego komputera. Serwer oblicza kody, które Mac wysłałby przy logowaniu. Nie otrzymuje ani danych twojego konta, ani hasła |

Logowanie pozostaje zapisane na twoim komputerze, więc następna instalacja nie wymaga hasła. Usuwa je przycisk **Wyloguj się**. Jeśli chcesz, z twojego konta znikną też certyfikat i identyfikator aplikacji. Aplikacja na twoich urządzeniach już się wtedy nie uruchomi.

## Informacje o pakiecie

Otwiera pakiety PS3, PS4, PS5, PSP i PS Vita, `EBOOT.PBP`, `PARAM.SFO` i foldery z grami.

| Karta | Zawartość |
| --- | --- |
| Szczegóły | Tytuł, ID, wersje, wymagany firmware, typ, region, rozmiar, języki. Każdą wartość można skopiować |
| Pliki | Wszystkie pliki pakietu z rozmiarem. Można zapisać pojedyncze pliki lub wszystkie |
| PARAM.SFO lub param.json | Wszystkie parametry. Można je zapisać lub otworzyć w edytorze |
| Grafiki | Ikona i tła, zapisywane jako PNG |
| Trofea | Trofea z grafikami, jeśli są w pakiecie |
| Zmiany | Tekst o zmianach w aktualizacji (PS4) |
| Sumy kontrolne | CRC-32, MD5, SHA-1 i SHA-256 oraz pole do porównania ich ze znaną wartością |

**Otwórz za pomocą** przekazuje plik innym narzędziom dla tej konsoli.

Część zawartości pozostaje niedostępna: pliki pakietów PS Vita wymagają licencji gry, a nazwy trofeów PS4 są zaszyfrowane.

## Edytor PARAM.SFO

Tworzy i edytuje pliki PARAM.SFO dla PS3, PS4, PSP i PS Vita.

1. Otwórz plik lub wybierz typ w menu **Nowy**.
2. **Formularz** pokazuje znane parametry z ich znaczeniem. Krzyżyk usuwa parametr z pliku, a wpisanie wartości go dodaje.
3. **Wszystkie parametry** pokazują całą zawartość pliku jako tabelę, z typem i rozmiarem pola.
4. **Zapisz** zastępuje plik, a **Zapisz jako** tworzy nowy.

Liczba za polem pokazuje, ile jego bajtów jest zajętych. Edytor ostrzega przed wartościami, których konsola nie przyjmie. Parametry, których nie zna, pozostają w pliku bez zmian.

## Przeglądarka FTP

Pokazuje obok siebie pliki tego komputera i konsoli.

1. Wybierz PS3, PS4 lub PS5, sprawdź adres i naciśnij **Połącz**.
2. Zaznacz pliki lub foldery i naciśnij **Wyślij** lub **Pobierz**. Możesz też przeciągnąć pliki z pulpitu.
3. Przyciski nad listami tworzą foldery, zmieniają nazwy i usuwają. Przed usunięciem program pyta o zgodę i podaje nazwy plików.

Gdy folder już istnieje, wybierasz między scaleniem, zastąpieniem a anulowaniem.

W menu po prawej jest więcej poleceń. Na PS4 i PS5 użyj polecenia **Odblokuj zapis w folderach systemowych**, zanim zmienisz pliki w folderach systemowych. Błędne zmiany w tych folderach mogą sprawić, że konsola przestanie działać, więc zachowaj kopię każdego pliku, który zastępujesz.

## Znajdź konsole

Wyszukuje w twojej sieci PS3, PS4 lub PS5 i zapisuje jej adres dla wszystkich narzędzi. To samo wyszukiwanie ma każde pole adresu, pod przyciskiem z anteną.

- PS4 i PS5 podają swoją nazwę i oprogramowanie systemu, także w trybie spoczynku.
- Wyszukiwanie rozpoznaje PS3 po interfejsie WWW lub serwerze FTP webMAN MOD.
- Urządzenie, które ma tylko otwarte porty, pojawia się jako nieznane. Wtedy wybierasz, która to konsola.

## Zrzuty ekranu i filmy

Kopiuje zrzuty ekranu i filmy z PS4 lub PS5 na ten komputer. Konsola potrzebuje serwera FTP, na przykład GoldHEN, etaHEN lub ftpsrv. Pliki na konsoli pozostają bez zmian.

1. Wybierz konsolę i naciśnij **Odczytaj listę**.
2. Wybierz grę lub pliki, które chcesz skopiować.
3. Naciśnij **Kopiuj**.

Każda gra otrzymuje własny folder w `Captures`. Narzędzie pomija pliki, które już tam są, więc możesz powtarzać kopiowanie po każdej sesji.

PS5 zapisuje zrzuty ekranu HDR jako JPEG XR (`.jxr`). PS Multi Tools pokazuje je i zapisuje jako JPG. Wyłącz **Zapisuj zrzuty ekranu HDR jako JPG**, aby zachować oryginalne pliki.

## Zmiana nazw kopii gier

Nadaje kopiom gier nazwy według jednego wzorca, na przykład `Title [BLES01234]`.

1. Wybierz folder. Narzędzie znajduje foldery, pakiety i obrazy płyt, na życzenie także we wszystkich podfolderach.
2. Wybierz wzorzec lub wpisz własny. Przyciski wstawiają pola:

| Pole | Zawartość |
| --- | --- |
| `{Title}` | Tytuł gry |
| `{Id}` | ID tytułu |
| `{Region}` | Region: Europe, USA, Japan, Asia, Korea lub China |
| `{Version}` | Wersja gry |
| `{Type}` | Rodzaj: Game, Update lub Add-on |
| `{Console}` | PS3, PS4 i tak dalej |
| `{ContentId}` | ID zawartości pakietu |
| `{Firmware}` | Najniższy firmware |
| `{Redump}` | Nazwa płyty w bazie danych Redump, dla obrazów PS3 |
| `{Name}` | Obecna nazwa |

3. Lista pokazuje każdą nową nazwę, zanim cokolwiek się zmieni. Nazwy, które już istnieją, są oznaczone i pomijane.
4. Naciśnij **Zmień nazwę**.

Gdy włączysz **Zmieniaj też nazwy okładek i kluczy**, nową nazwę otrzymają też inne pliki o tej samej nazwie. Pliki CUE są zmieniane tak, aby nadal znajdowały swoje pliki BIN. **Cofnij ostatnią operację** przywraca stare nazwy wszystkich pozycji, także po ponownym uruchomieniu programu.

## Nagrywanie płyt

Nagrywa obrazy ISO na płyty CD, DVD i Blu-ray.

1. Włóż pustą płytę lub płytę wielokrotnego zapisu i wybierz napęd.
2. Wybierz obraz. Strona pokazuje, czy mieści się on na płycie.
3. Naciśnij **Nagraj płytę**.

| Opcja | Znaczenie |
| --- | --- |
| Sprawdź płytę po nagraniu | Ponownie odczytuje płytę i porównuje ją z obrazem. Trwa to mniej więcej tyle co nagrywanie |
| Sfinalizuj płytę | Później nie można niczego dodać. Sfinalizowane płyty odczytuje więcej odtwarzaczy i konsol |
| Prędkość | Mniejsza prędkość pomaga, gdy płyty źle się odczytują |

Płyty wielokrotnego zapisu, które coś zawierają, są po potwierdzeniu wymazywane. **Wymaż płytę** robi tylko to.

Windows i macOS nagrywają własnymi funkcjami. Linux i FreeBSD potrzebują pakietu `xorriso`.

## Pakiety PS Classics

Tworzy pakiet dla PS4 lub PS5 z własnej gry PS1, PS2 lub PSP. Pakiet zawiera emulator, który nie jest częścią kodu źródłowego. Strona podaje folder, w którym powinien się on znajdować: `Tools/PS4/emus`.

1. Wybierz konsolę gry i dodaj płyty we właściwej kolejności.
2. Tytuł i ID tytułu pochodzą z płyty. W razie potrzeby zmień je. Dwa pakiety z tym samym ID tytułu zastępują się nawzajem na konsoli.
3. Wybierz ikonę i tło lub pozostaw grafiki emulatora.
4. Zmieniaj ustawienia emulatora tylko wtedy, gdy gra tego wymaga. Dla wielu gier PS2 strona proponuje ustawienia z bazy danych.
5. Wybierz folder docelowy i naciśnij **Utwórz pakiet**.

Konsola musi przyjmować fałszywe pakiety, na przykład dzięki GoldHEN na PS4.

| Opcja | Zastosowanie |
| --- | --- |
| Kompresuj pakiet | Mniejszy pakiet. Wyłącz tę opcję, gdy gra się nie uruchamia |
| Wartość LibCrypt (PS1) | Europejskie gry PS1 z tym zabezpieczeniem przed kopiowaniem. Znane wartości są wpisywane automatycznie |
| Karta pamięci (PS2) | Twoje własne zapisy na kartach pamięci tej gry |
| Łatka obrazu panoramicznego (PS2) | Obraz 16:9 w grach, które mają łatkę w bazie danych |
| Odszyfruj EBOOT.BIN (PSP) | Większość gier PSP. Emulator uruchamia tylko programy, które nie są zaszyfrowane |

## Emulatory

Pokazuje emulatory dla każdej konsoli i program, który jest dla niej używany. PS Multi Tools sam znajduje zainstalowane emulatory i te z [archiwum z emulatorami](Installation.md#emulatory). **Wybierz program** ustawia inny.

Niektóre emulatory potrzebują plików z twojej własnej konsoli, zanim uruchomią gry. **Dodaj plik BIOS** kopiuje BIOS PS1 lub PS2 do właściwego folderu. Firmware PS3 i PS Vita jest instalowany, gdy pierwszy raz uruchamiasz grę.
