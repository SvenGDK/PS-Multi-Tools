<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Zmiany w wersji 17

## Wersja 17.1

### Nowości

- [Aplikacja na iPhone'a i iPada](iOS.md) udostępnia większość narzędzi, wszystkie pliki do pobrania i wszystkie poradniki w iOS 17 i nowszych. Jest też dostosowana do iPhone'a Duo. Aplikacji nie ma w App Store, [instalujesz ją za pomocą własnego konta Apple](Installation.md#iphone-i-ipad).
- [Aplikacja na Androida](Android.md) udostępnia je na telefonach, składanych smartfonach i tabletach z Androidem 8 i nowszym.
- PS Multi Tools [instaluje te aplikacje](Tools-for-all-consoles.md#aplikacja-na-telefon-i-tablet) na twoim urządzeniu. Aplikację na iPhone'a i iPada podpisuje za pomocą twojego konta Apple, więc nie potrzebujesz innego programu. W przypadku urządzeń z Androidem wystarczy kabel lub kod QR.
- Narzędzie [Wysyłanie PKG](PS5.md#wysyłanie-pkg) instaluje pakiety także na PS4. Współpracuje z Remote Package Installer, GoldHEN, etaHEN, ezRemote i odbiornikiem pkg-sender. Wysyła kilka pakietów po kolei i scala przy tym podzielone pakiety.
- Narzędzie [Znajdź konsole](Tools-for-all-consoles.md#znajdź-konsole) wyszukuje w twojej sieci PS3, PS4 lub PS5 i wpisuje jej adres.
- Narzędzie [Zrzuty ekranu i filmy](Tools-for-all-consoles.md#zrzuty-ekranu-i-filmy) kopiuje twoje zrzuty i nagrania z PS4 lub PS5 i zamienia zrzuty ekranu HDR na JPG.
- PS Multi Tools pokazuje grafiki JPEG XR (`.jxr`).
- Wszystkie poradniki są dostępne w 18 językach, w tym repozytorium i na stronie [psmulti.tools](https://psmulti.tools).
- Skrypty instalacyjne dla systemów Linux i FreeBSD wyświetlają komunikaty w języku twojego systemu.

### Naprawione błędy

PS5 i PS4:

- Biblioteka PS5 otwiera **Więcej akcji** dla folderów gier. Wcześniej program kończył w tym miejscu działanie. [moisesbueno](https://github.com/moisesbueno) znalazł ten błąd i przysłał poprawkę.
- **Budowanie pakietu PS5** pakuje wszystkie pliki z folderu. Wcześniej w pakiecie brakowało plików leżących obok programu, który ma czytelną kopię w folderze `decrypted`.
- **Wypakowywanie pakietu PS5** odczytuje jeszcze jedną postać skompresowanych plików, która może występować w pakietach z innych narzędzi.
- **Sprawdzanie pakietu PS5** pokazuje raport także wtedy, gdy ID zawartości pakietu jest uszkodzone.
- **Scalanie podzielonych pakietów** znajduje w folderze wszystkie pozostałe pakiety, gdy jeden z nich jest uszkodzony, i rozpoznaje każdą niekompletną ostatnią część.
- **Aktualizacje gier** i **Scalanie podzielonych pakietów** scalają też aktualizacje, które mają tylko dwa pliki, na przykład aktualizację YouTube.
- Biblioteka PS5 i **Zmiana nazw kopii gier** nie rozdzielają dwóch plików takiej aktualizacji.
- **Aktualizacje gier** pytają ponownie, gdy serwer pokazuje inny certyfikat niż zaakceptowany wcześniej.
- **Menedżer homebrew** odczytuje i zapisuje w `homebrew.js` ścieżki takie jak `${window.workingDir}/media`. Pokazuje też zmienne środowiskowe skryptów, które nazywają je `ENV`. ROM-y i pliki multimedialne mogą być poza folderem homebrew, na przykład w `/mnt/usb0/roms`. Komentarze w argumentach nie psują już skryptu podczas zapisywania.
- **Edytor param.json** i **Edytor manifest.json** podpowiadają, co zrobić, gdy plik ma tekst w miejscu listy. Pytają też, zanim nowy plik zajmie miejsce innego.
- **Dziennik jądra** filtruje tylko według tekstu, który widzisz. Ukryte numery priorytetu nie są już uwzględniane.
- **Budowanie payloadów** czeka, gdy GitHub ma krótkie zakłócenia. Wcześniej narzędzie zgłaszało błąd, chociaż kompilacja trwała dalej.
- **Rozpakowywanie PUP** zgłasza każdą część z błędną sumą kontrolną.
- **Pliki zasobów (RCO)** podają uszkodzone wpisy i je pomijają. Wcześniej narzędzie bez żadnego komunikatu zapisywało ich spakowane bajty.

Inne konsole:

- **Narzędzia ISO dla PS3** podają brakującą część podzielonego pliku, gdy tworzysz obraz lub scalasz jego części. Wcześniej nowy obraz był niekompletny, a komunikat się nie pojawiał.
- **Narzędzia ISO dla PS3** odszyfrowują obrazy bez programu ps3dec. W systemie Windows uszkadzał on pojedyncze sektory poza zaszyfrowanymi obszarami. Strona pokazuje teraz postęp i wykrywa błędny klucz, zanim zapisze obraz.
- **Narzędzia ISO dla PS3** usuwają stare części lub stary cały plik, gdy wypakowują plik o tej samej nazwie. Wcześniej stare i nowe fragmenty się mieszały. Nowy obraz nie zawiera już dwóch plików o tej samej nazwie.
- **Naprawa archiwów TAR** zapisuje takiego właściciela, jakiego mają archiwa Sony. Wcześniej ID użytkownika było błędne.
- **webMAN MOD** nie pokazuje już pod nowym adresem temperatur innej konsoli.
- **Konwerter BIN/CUE** informuje, gdy jego opcje nie pasują do żadnej ścieżki płyty, i przechodzi do następnej płyty.
- **Konwerter BIN/CUE** i **Konwerter POPS** traktują plik CUE i leżące obok niego pliki BIN jako jedną płytę, gdy dodasz je razem. Wcześniej każdy plik stawał się osobnym zadaniem.
- **Konwerter CSO** wybiera właściwy kierunek, gdy upuścisz plik na stronę.
- **Karty pamięci** poprawnie obliczają i zwalniają miejsce na uszkodzonych kartach, gdy dwa wpisy prowadzą do tego samego folderu. Nazwy ze spacją na początku lub na końcu prowadzą do właściwego pliku.
- **Przeglądarka FTP** zachowuje spacje na końcu nazwy. Usunięcie `/data/a ` nie narusza już `/data/a`. Zmiana nazwy pliku nigdy nie zastępuje innego pliku.
- Przy uszkodzonych obrazach DAX, płytach UDF, archiwach PAK i plikach CUE pojawia się zrozumiały komunikat.

Wszystkie strony:

- Plik upuszczony na listę dwa razy nie usuwa już z niej pozostałych plików.
- Gdy nazwę nowego pliku ma już jakiś folder, pojawia się zrozumiały komunikat.
- Pola plików i folderów przyjmują ścieżki zakończone spacją, co ma znaczenie w systemach Linux i macOS.
- Biblioteki pokazują okładki od razu po włączeniu ich w ustawieniach.
- Przycisk **Testuj** obok adresu konsoli pokazuje odpowiedź tylko dla adresu, który widzisz.

## Nowości w wersji 17.0

- Jedno okno z paskiem bocznym zamiast wielu osobnych okien. Każda konsola ma na jednej stronie swoją bibliotekę, narzędzia, pliki do pobrania, połączenie i poradniki.
- 18 języków, także pisanych od prawej do lewej. Program uruchamia się w języku systemu.
- Cztery motywy: Północ, Grafit, Głęboki błękit i Jasny.
- Wyszukiwanie wśród wszystkich narzędzi, plików do pobrania i konsol skrótem Ctrl+K, a w macOS Cmd+K.
- Pliki i foldery można upuścić w dowolnym miejscu. Program rozpoznaje je po zawartości.
- Każde zadanie pokazuje postęp, dziennik i przycisk anulowania. Strona „Aktywność” zawiera wszystkie zadania i pobierane pliki.
- Pobieranie korzysta z najnowszego wydania na GitHubie i jest kontynuowane po przerwaniu. Pobrane pliki są sprawdzane za pomocą SHA-256.
- Najnowsze oprogramowanie systemu dla PS3, PS4, PS5 i PS Vita bezpośrednio od Sony.
- Biblioteki pamiętają swoje foldery, zapisują okładki obok kopii gier dla webMAN MOD i zapisują listę jako tabelę.
- Dowiązania do plików i folderów, na przykład do gier na innym dysku, działają we wszystkich bibliotekach i narzędziach.
- Pliki `.pkg` można otwierać podwójnym kliknięciem.
- Osobne archiwum z emulatorami dla systemów Windows, Linux i macOS.
- Pakiety PS5 są budowane bez narzędzi do publikowania. Mają fałszywy podpis dla konsol z `kstuff`, tak samo jak wszystkie zawarte w nich programy.
- Pakiety PS5 i foldery aplikacji można sprawdzić, zanim trafią na konsolę. Narzędzie wymienia programy, które nie mogą się uruchomić, i znajduje uszkodzone pliki.
- Części płyty PS5 są scalane w jeden pakiet i sprawdzane za pomocą sum kontrolnych płyty.
- Strona internetowa [psmulti.tools](https://psmulti.tools) pokazuje wszystkie narzędzia i dokumentację.
- Program aktualizuje się sam we wszystkich systemach. Gdy coś pójdzie nie tak, stara wersja pozostaje kompletna.

## Zmiany techniczne w wersji 17.0

- .NET 10 z C# 14 i platformą Avalonia 12.
- Środowisko uruchomieniowe .NET jest częścią programu. W systemach Windows i macOS nie trzeba niczego instalować przed pierwszym uruchomieniem.
- Większość programów zewnętrznych została zastąpiona własnym kodem, pozostałe opisuje strona [Programy zewnętrzne](External-programs.md). Dzięki własnemu kodowi funkcje działają też tak samo w każdym systemie.
- Nie ma już wbudowanej przeglądarki Chromium. Strony korzystają z systemowego komponentu WebView.
- Ustawienia są w folderze użytkownika, a nie obok programu. Stare ustawienia są przejmowane.

## Naprawione błędy w wersji 17.0

| Zgłoszenie | Rozwiązanie |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Okładki i foldery sieciowe na PS3 | Biblioteki zapisują okładki jako grafiki obok kopii gier. Biblioteka PS3 odczytuje z konsoli dysk twardy, dyski USB i foldery sieciowe ps3netsrv. Nowa strona zmienia nazwy kopii gier |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) Narzędzie do tworzenia pakietów PS Classics ulega awarii | Narzędzie zostało napisane od nowa i nie potrzebuje programu `crc` |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) Wersja dla macOS się nie uruchamia | Wersja dla macOS używała części przeznaczonych dla systemu Linux. Teraz to pełna aplikacja na Maca, dla Apple Silicon i Intel, z podpisem, własnym menu i skrótami klawiszowymi macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) Pakiety PS5 w formacie FIH | Obsługiwane w bibliotece, przeglądarce pakietów i informacjach o pakiecie |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Niejasne pola przy odszyfrowywaniu obrazu PS3 | Każda operacja ma własną stronę z opisanymi polami |

### Cały program

- Sprawdzanie aktualizacji zawsze pokazywało „Update found” (znaleziono aktualizację), a bez połączenia „up to date” (wersja jest aktualna).
- Pliki, foldery i plik ustawień były znajdowane tylko wtedy, gdy program uruchomiono z jego własnego folderu.
- Jeden nieczytelny folder lub uszkodzony plik kończył działanie programu podczas wczytywania biblioteki. Teraz takie pozycje są wymienione jako pominięte, z podaniem powodu.
- Kopiowanie kopii gry zawsze zgłaszało powodzenie („success”), także po błędzie. W systemach Linux i macOS kopia trafiała w złe miejsce.
- Wczytywanie bibliotek, wyszukiwanie pakietów i przesyłanie przez FTP blokowały okno na sekundy lub minuty.
- Muzyka grała dalej po zamknięciu okna, a brak odtwarzacza kończył działanie programu.
- Po zamknięciu okna pobieranie niewidocznie trwało dalej lub zastępowało plik bez pytania.
- Zmienione ustawienia przepadały, gdy plik ustawień jeszcze nie istniał.
- W systemach Linux i macOS programy nie miały po aktualizacji uprawnienia do wykonywania.
- W systemie FreeBSD program nie miał dźwięku, a jego strony podawały pakiety, których FreeBSD nie ma. Dźwięk, dyski USB, nagrywanie płyt, serwer sieciowy dla PS3 i programy Windows już tam działają.

### PS1, PS2 i karty pamięci

- Rozszerzone wyszukiwanie ID tytułów nigdy niczego nie znajdowało. Płyty z innymi nazwami folderów lub z japońskimi, koreańskimi i azjatyckimi ID pozostawały bez tytułu.
- Obrazy CSO były wyświetlane bez ID, tytułu i okładki.
- „Wyślij na PS4 lub PS5” wstawiało grę do pola dla payloadów.
- Pliki BIOS były kopiowane w złe miejsce, więc ePSXe pytał o nie przy każdym uruchomieniu.
- Konwerter POPS zapisywał dla niektórych płyt błędne czasy i pozostawiał przypadkowe dane w dodawanej ciszy.

### PS3

- W systemie Linux odszyfrowywanie obrazów nigdy nie działało.
- Rozpakowywanie firmware'u zatrzymywało się w środku nowszych plików firmware'u.
- Dołączony `fwpkg` obcinał koniec pakietów CoreOS podczas ich szyfrowania.
- Narzędziu do wypakowywania zasobów brakowało plików definicji, więc nie mogło działać.
- Listy folderów dla ps3netsrv pokazywały na konsoli tylko pierwszy folder.

### PS4

- Pakiety homebrew i pakiety innych konsol przerywały działanie biblioteki.
- „Stop PPPwn” uruchamiało drugi proces PPPwn. W systemach Linux i macOS PPPwn w ogóle nie mógł działać.
- W systemach Linux i macOS narzędzie do wypakowywania pakietów nie mogło się uruchomić.
- Tworzenie pakietów PS Classics: narzędzie nie działało w systemie Windows, brało złe pliki karty pamięci i konfiguracji, gubiło ustawienia, pakowało zniekształcone grafiki i losowo zgłaszało powodzenie lub niepowodzenie.

### PS5

- Zmiana nazwy gry lub jej typu usuwała z `param.json` wszystkie wartości, których program nie znał.
- Pakiety w formacie FIH były pomijane, a okno postępu pozostawało otwarte.
- Jedna uszkodzona kopia gry nie pozwalała bibliotece wczytać pozostałych.
- Blokowanie aktualizacji aplikacji, Menedżer powiadomień i Instalator przeglądarki usuwały bazę danych na konsoli, zanim dotarła nowa. Po utracie połączenia konsola mogła zostać bez niej.
- „Check before install” (sprawdzenie przed instalacją) w instalatorze przeglądarki i zgrywanie przez FTP nie mogły się połączyć.
- Narzędzia do tworzenia skrótów i pakietów zgłaszały „PKG created!” (utworzono PKG) po niepowodzeniu.
- Folder w projekcie pakietu otrzymywał nazwę swojego folderu nadrzędnego.

### PSX DVR

- W wersji 16 strony PSX nie miały żadnej funkcji. Wróciły wszystkie funkcje z wersji 15, teraz także w systemie Linux.
- Wersja 15 brała pierwszy dysk, który wyglądał na właściwy. Teraz to ty wybierasz dysk, a program ponownie sprawdza go przed każdą zmianą.
- Po błędzie zewnętrznego programu instalacja trwała dalej. Teraz zatrzymuje się i pokazuje komunikat.

### PSP i PS Vita

- Liczby w plikach PARAM.SFO, na przykład region, były odczytywane błędnie.
- `pspdecrypt`, którego potrzebują pakiety PSP dla PS4, nie uruchamiał się w aktualnych dystrybucjach Linuksa.
- `pkg2zip` dla systemu Linux uruchamiał się tylko w dystrybucjach od 2023 roku.
- Na Macach z procesorem Apple `pkg2zip` i `rcomage` potrzebowały Rosetty.

## Usunięte w wersji 17.0

- Przeglądarka NoPayStation z automatycznymi licencjami i wyszukiwanie kluczy zRIF w internecie. Wypakowywanie pakietów PS Vita przyjmuje klucz zRIF, który wpiszesz.
- Łatanie DNAS w grach PS2.
- Strona obrazów kopii zapasowych PS Vita (`.psvimg`), na której był tylko napis „Not ready yet” (jeszcze niegotowe).
- Pliki do pobrania, które nigdzie już nie istnieją.
- Dołączone ffplay, npcap i Chromium. Program sam odtwarza dźwięki, a Npcap pochodzi ze swojej oficjalnej strony.
