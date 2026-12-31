<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# iPhone i iPad

PS Multi Tools działa na iPhonie, iPhonie Duo i iPadzie z iOS 17, iPadOS 17 lub nowszym. Zawiera większość narzędzi programu na komputer, wszystkie pliki do pobrania i poradniki oraz te same 18 języków. Aplikacji nie ma w App Store. PS Multi Tools na komputerze instaluje ją za pomocą twojego konta Apple, a strona [Instalacja](Installation.md#iphone-i-ipad) pokazuje każdy krok.

![Strona główna, narzędzia i pobieranie na iPhonie](../images/ios-phone.png)

## Pierwsze kroki

- **Strona główna** zawiera najczęstsze akcje, przycisk do otwierania plików, twoją bibliotekę i konsole.
- **Narzędzia** pokazują wszystko według przeznaczenia, **Pobieranie** zawiera homebrew, payloady i firmware, a **Aktywność** pokazuje trwające i zakończone zadania.
- Strona konsoli zawiera jej adres, narzędzia, pliki do pobrania i poradniki.
- Wyszukiwarka znajduje narzędzia, pliki do pobrania i konsole, na przykład „webman”, „iso” lub „kstuff”.
- Przytrzymaj ikonę aplikacji na ekranie głównym, aby od razu otworzyć **Wysyłanie pakietów**, **Wysyłanie payloadów**, **Pliki na konsoli** lub **Udostępnianie gier**.

Główne strony są na dole ekranu, a na iPhonie Duo z boku. Od iPadOS 18 iPad pokazuje je na górze lub na pasku bocznym. Na szerokich ekranach, takich jak ekran iPada lub wewnętrzny ekran iPhone'a Duo, zawartość zajmuje dwie kolumny: po lewej twoje dane, po prawej postęp i wyniki. Wszystko, co wpiszesz, pozostaje na miejscu, gdy złożysz lub obrócisz urządzenie albo otworzysz inną stronę.

![Strona główna i pobieranie na wewnętrznym ekranie iPhone'a Duo](../images/ios-duo.png)

## Dostęp do sieci lokalnej

Gdy pierwszy raz łączysz się z konsolą, iOS pyta, czy aplikacja może znajdować urządzenia w twojej sieci lokalnej. Zezwól na to. Bez tego uprawnienia aplikacja nie połączy się z żadną konsolą.

Odpowiedź możesz później zmienić w ustawieniach iOS: **Ustawienia > Prywatność i ochrona > Sieć lokalna > PS Multi Tools**.

## Wysyłanie pakietów

Narzędzie [Wysyłanie PKG](PS5.md#wysyłanie-pkg) instaluje gry, aktualizacje i dodatki na PS4 lub PS5. Urządzenie i konsola muszą być w tej samej sieci.

1. Uruchom na konsoli instalator, na przykład Remote Package Installer na PS4 lub etaHEN na PS5. Wszystkie znajdziesz w [tabeli](PS5.md#wysyłanie-pkg).
2. Otwórz **Wysyłanie pakietów** i wpisz adres konsoli. Wystarczy to zrobić raz. Przycisk z anteną sam wyszuka adres.
3. Naciśnij **Dodaj pliki** i wybierz pakiety z urządzenia, dysku USB lub chmury. Pakiety możesz też udostępnić w aplikacji Pliki i wybrać tam PS Multi Tools.
4. Naciśnij **Wyślij**.

Konsola pobiera pakiety z urządzenia. Pozostań w sieci i nie zamykaj aplikacji, dopóki strona nie pokaże **Wysłano**, ponieważ w tle iOS może wstrzymać przesyłanie.

## Otwieranie pliku

| Skąd | Jak |
| --- | --- |
| PS Multi Tools | **Otwórz plik** lub **Otwórz folder** na stronie głównej |
| Aplikacja Pliki lub inna aplikacja | **Udostępnij** lub **Otwórz w**, a potem **PS Multi Tools** |
| Drugie okno na ekranie | Przeciągnij pliki do okna PS Multi Tools |

Aplikacja sprawdza zawartość pliku i otwiera pasujące narzędzie. Gdy pasuje kilka narzędzi, wybierasz jedno z nich.

iOS przekazuje aplikacji tylko te pliki, które wybierzesz, a nie te, które leżą obok nich. Wybierz cały folder, gdy narzędzie potrzebuje kilku plików lub zmienia ich nazwy. Na przykład plik CUE potrzebuje swoich plików BIN: wybierz je wszystkie razem lub otwórz ich folder.

## Gdzie trafiają pliki

- Nowe pliki trafiają do aplikacji Pliki: **Na moim iPhonie > PS Multi Tools**, a na iPadzie **Na moim iPadzie > PS Multi Tools**. Inny folder, na przykład na dysku USB, w folderze sieciowym lub na iCloud Drive, wybierzesz na stronie **Ustawienia > Pliki**.
- Przy każdym wyniku są przyciski, które otwierają folder, udostępniają plik i otwierają go w innym narzędziu.
- Aplikacja widzi tylko pliki i foldery, które wybierzesz. Foldery biblioteki i serwera sieciowego pamięta, dopóki ich nie usuniesz.
- Zanim narzędzie zastąpi plik, pyta o zgodę.
- iOS usuwa folder **PS Multi Tools** razem z aplikacją. Zanim usuniesz aplikację, przenieś pliki, które chcesz zachować. Nowa wersja tego nie wymaga: [zainstaluj ją bez usuwania starej](Installation.md#odnawianie-i-aktualizowanie-aplikacji).

## Biblioteka

Biblioteka pokazuje w jednym miejscu gry, pakiety i obrazy płyt ze wszystkich konsol, z okładkami, ID, wersjami i rozmiarami. Naciśnij **Dodaj folder** i wybierz folder na urządzeniu, na dysku USB lub folder sieciowy. Aplikacja odczytuje też jego podfoldery.

- Przyciski na górze filtrują według konsoli i grupy, a pole filtruje według tytułu lub ID.
- Dotknij okładki, aby zobaczyć szczegóły i pasujące narzędzia, na przykład „Wysyłanie PKG”.
- **Otwórz za pomocą** w szczegółach przekazuje grę PS1, PS2 lub PSP innej aplikacji, na przykład emulatorowi.
- Tytuły gier PS1 i PS2 pochodzą z plików `ps1ids.txt` i `ps2ids.txt`. Jeśli strona **Ustawienia > Listy tytułów** nie pokazuje przy nich liczby gier, dodaj tam własne pliki. Pełna wersja na komputer ma je w folderze `Tools`.

## Zadania

Przesyłanie, pobieranie i konwersja trwają dalej, gdy opuścisz stronę. Gdy otworzysz inną aplikację, dalszy przebieg zależy od wersji iOS:

| Wersja | Co się dzieje |
| --- | --- |
| iOS 26 i nowsze | Zadanie trwa dalej. iOS pokazuje jego postęp i pozwala je zatrzymać |
| iOS 17 i 18 | iOS wstrzymuje aplikację po około pół minuty. Zadanie trwa dalej, gdy ponownie otworzysz aplikację |

Gdy trwa zadanie, aplikacja nie pozwala ekranowi zgasnąć, ponieważ wkrótce po wyłączeniu ekranu iOS wstrzymuje aplikację. iOS może też wstrzymać zadanie, aby oszczędzać energię. Informuje cię o tym komunikat, a zadanie trwa dalej, gdy otworzysz aplikację. Jeśli do tego czasu konsola lub serwer zamknie połączenie, naciśnij **Spróbuj ponownie**: pobieranie będzie kontynuowane od miejsca, w którym zostało przerwane.

Aplikacja zapisuje każdy błąd w pliku dziennika. Na stronie **Ustawienia > O programie PS Multi Tools > Pliki dziennika** możesz go udostępnić, aby dołączyć go do [zgłoszenia](Troubleshooting.md#zgłaszanie-problemu).

## Narzędzia

Łącza prowadzą do opisu każdego narzędzia. Kroki są takie same jak na komputerze. Filmy WebM, na przykład te, które nagrywa PS5, wymagają iOS 17.4 lub nowszego.

### Połączenie z konsolą

| Narzędzie | Konsole | Funkcja |
| --- | --- | --- |
| [Znajdź konsole](Tools-for-all-consoles.md#znajdź-konsole) | PS3, PS4, PS5 | Przeszukuje sieć i zapisuje adresy dla wszystkich narzędzi |
| [Wysyłanie PKG](PS5.md#wysyłanie-pkg) | PS4, PS5 | Instaluje pakiety przez sieć |
| [Wysyłanie payloadów](PS5.md#wysyłanie-payloadów) | PS4, PS5 | Wysyła payloady, a także gry PS2 do loadera mast1c0re |
| [Przeglądarka FTP](Tools-for-all-consoles.md#przeglądarka-ftp) | PS3, PS4, PS5 | Kopiuje i usuwa pliki na konsoli oraz zmienia ich nazwy |
| [Zrzuty ekranu i filmy](Tools-for-all-consoles.md#zrzuty-ekranu-i-filmy) | PS4, PS5 | Kopiuje je na urządzenie lub do biblioteki zdjęć i zapisuje zrzuty ekranu HDR jako JPG |
| [Udostępnianie dla PS3](PS3.md#udostępnianie-dla-ps3) | PS3 | Pozwala PS3 uruchamiać kopie gier z urządzenia, gdy aplikacja jest otwarta |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Uruchamia i wysuwa gry, instaluje pakiety, otwiera interfejs WWW |
| [Informacje o konsoli i szybkie akcje](PS5.md#narzędzia-dla-konsoli) | PS5 | Odczytuje wersje i temperatury, wyłącza i włącza kstuff |
| [Sprawdzanie portów](PS5.md#narzędzia-dla-konsoli) | PS5 | Pokazuje, które usługi odpowiadają |
| [Dziennik jądra](PS5.md#narzędzia-dla-konsoli) | PS5 | Pokazuje dziennik na żywo, z filtrami |
| [Zgrywanie przez FTP](PS5.md#narzędzia-dla-konsoli) | PS5 | Kopiuje uruchomioną grę, płytę, dowolny folder lub biblioteki systemowe |
| [Menedżer homebrew](PS5.md#menedżer-homebrew) | PS5 | Instaluje i edytuje programy homebrew dla payloadu websrv |
| [Menedżer powiadomień](PS5.md#funkcje-które-zmieniają-bazy-danych) | PS5 | Dodaje skróty na liście powiadomień |
| [Ustawienia etaHEN](PS5.md#narzędzia-dla-konsoli) | PS5 | Zmienia ustawienia etaHEN |
| [Blokowanie aktualizacji aplikacji](PS5.md#funkcje-które-zmieniają-bazy-danych) | PS5 | Sprawia, że PS5 nie pyta już o aktualizację aplikacji |
| [Narzędzia YouTube](PS5.md#narzędzia-dla-konsoli) | PS5 | Plik danych, aktualizacja przez USB, instalacja i payloady dla Y2JB |
| [Instalator przeglądarki](PS5.md#funkcje-które-zmieniają-bazy-danych) | PS5 | Umieszcza przeglądarkę na ekranie głównym |
| [Odszyfrowywanie SELF](PS5.md#odszyfrowywanie-self) | PS5 | Wysyła payload odszyfrowujący i pokazuje jego komunikaty |
| [Budowanie payloadów](PS5.md#budowanie-payloadów) | PS5 | Buduje na GitHubie dwa payloady z twoimi ustawieniami |

### Pakiety

| Narzędzie | Konsole | Funkcja |
| --- | --- | --- |
| [Informacje o pakiecie](Tools-for-all-consoles.md#informacje-o-pakiecie) | Wszystkie | Pokazuje tytuł, wersje, grafiki, pliki i trofea |
| [Scalanie podzielonych pakietów](PS5.md#scalanie-podzielonych-pakietów) | PS4, PS5 | Scala części gry lub aktualizacji |
| [Budowanie pakietu PS5](PS5.md#budowanie-pakietu-ps5) | PS5 | Pakuje folder aplikacji w pakiet z fałszywym podpisem |
| [Skrót na ekranie głównym](PS5.md#skrót-na-ekranie-głównym) | PS5 | Tworzy pakiet, który otwiera stronę internetową lub aplikację |
| [Przeglądarka pakietów PS5](PS5.md#przeglądarka-pakietów-ps5) | PS5 | Pokazuje zawartość pakietu i zapisuje jego części |
| [Wypakowywanie pakietu PS5](PS5.md#wypakowywanie-pakietu-ps5) | PS5 | Wypakowuje pakiety z fałszywym podpisem, a inne za pomocą ich kodu dostępu |
| [Sprawdzanie pakietu PS5](PS5.md#sprawdzanie-pakietu-ps5) | PS5 | Pokazuje, czy kstuff przyjmie pakiet |
| [Sprawdzanie aplikacji PS5](PS5.md#sprawdzanie-aplikacji-ps5) | PS5 | Pokazuje, co uniemożliwia uruchomienie aplikacji |
| [Kopia płyty PS5](PS5.md#kopia-płyty-ps5) | PS5 | Scala części płyty w jeden pakiet |
| [Aktualizacje gier](PS5.md#aktualizacje-gier) | PS5 | Znajduje, pobiera i scala oficjalne aktualizacje |
| [Wypakowywanie pakietów PS4](PS4.md#wypakowywanie-pakietów-ps4) | PS4 | Wypakowuje fałszywe pakiety, a inne za pomocą ich kodu dostępu |
| [Dane ze sklepu](PS4.md#dane-ze-sklepu) | PS4 | Pokazuje stronę pakietu w sklepie |
| [Wypakowywanie pakietów PS3 i PSP](PS3.md#wypakowywanie-pakietów-ps3-i-psp) | PS3, PSP | Wypakowuje wszystkie pliki |
| [Wypakowywanie pakietów PS Vita](PS-Vita.md#wypakowywanie-pakietów-ps-vita) | PS Vita | Wypakowuje gry, aktualizacje, dodatki i motywy |
| [Pakowanie PBP](PSP.md#pakowanie-pbp) | PSP | Rozkłada plik PBP na części i tworzy nowy |
| [Archiwa PAK i pakiety STAR](PS2.md#archiwa-pak-i-pakiety-star) | PS2, PSX | Pokazuje je, wypakowuje i tworzy |

### Obrazy płyt i edytory

| Narzędzie | Konsole | Funkcja |
| --- | --- | --- |
| [Konwerter BIN/CUE](PS1.md#konwerter-bincue) | PS1, PS2 | Konwertuje na ISO i WAV, scala i dzieli ścieżki |
| [Konwerter POPS](PS1.md#konwerter-pops) | PS1, PS2 | Konwertuje obrazy PS1 na pliki VCD i z powrotem |
| [Konwerter CSO](PSP.md#konwerter-cso) | PSP | Kompresuje obrazy do CSO lub ZSO i rozpakowuje je z powrotem |
| [Łatka ESR](PS2.md#łatka-esr) | PS2 | Przygotowuje obrazy DVD dla ESR |
| [Narzędzia ISO dla PS3](PS3.md#narzędzia-iso-dla-ps3) | PS3 | Tworzy, wypakowuje, łata, dzieli, scala i odszyfrowuje obrazy |
| [Edytor PARAM.SFO](Tools-for-all-consoles.md#edytor-paramsfo) | PS3, PS4, PSP, PS Vita | Tworzy i edytuje pliki PARAM.SFO |
| [Edytor param.json i edytor manifest.json](PS5.md#edytor-paramjson-i-edytor-manifestjson) | PS5 | Tworzy i edytuje oba pliki |
| [Konwerter cheatów](PS2.md#konwerter-cheatów) | PS2 | Konwertuje cheaty PNACH na kody RAW i z powrotem |

### Pliki i pliki systemowe

| Narzędzie | Konsole | Funkcja |
| --- | --- | --- |
| [Zmiana nazw kopii gier](Tools-for-all-consoles.md#zmiana-nazw-kopii-gier) | Wszystkie | Zmienia nazwy folderów, pakietów i obrazów według wzorca |
| [Zasoby gry](PS5.md#zasoby-gry) | PS5 | Pokazuje i odtwarza filmy, dźwięki, grafiki i czcionki gry |
| [Dźwięki AT9](PS5.md#konwerter-at9) | PS4, PS5 | Odtwarza pliki AT9 i zapisuje je jako WAV |
| [Pliki zasobów (RCO)](PS5.md#pliki-zasobów-rco) | PS4, PS5, PS Vita | Pokazuje i zapisuje grafiki, dźwięki i teksty |
| [Karty pamięci](PS2.md#karty-pamięci) | PS2 | Otwiera, tworzy i zmienia obrazy kart pamięci |
| [Backport](PS5.md#backport) | PS5 | Obniża wersję SDK, aby gra uruchamiała się na starszej wersji firmware'u |
| [Fałszywy podpis programów](PS5.md#fałszywy-podpis-programów) | PS5 | Podpisuje odszyfrowane programy dla homebrew enablerów |
| [Łatanie bibliotek](PS5.md#łatanie-bibliotek) | PS5 | Nakłada i tworzy łatki BPS |
| [Rozpakowywanie PUP](PS4.md#rozpakowywanie-pup) | PS4, PS5 | Rozkłada odszyfrowaną aktualizację na części |
| [Rozpakowywanie firmware'u PS3, naprawa archiwów TAR i czytnik SELF](PS3.md#więcej-narzędzi) | PS3 | Rozpakowuje aktualizacje, poprawia archiwa TAR, pokazuje nagłówek programów |

## Co potrafi tylko wersja na komputer

| Funkcja | Powód |
| --- | --- |
| Zapis obrazu na dysk USB | Zapisuje bezpośrednio na dysku. iOS pozwala aplikacjom tylko na pracę z plikami na dysku USB. To narzędzie ma [aplikacja na Androida](Android.md) |
| Nagrywanie płyt | iOS nie ma funkcji do obsługi napędów płyt |
| Dysk twardy i menu PSX | Potrzebują bezpośredniego dostępu do dysku twardego. iOS nie daje go aplikacjom |
| PPPwn | Wysyła ramki Ethernet. iOS nie pozwala na to aplikacjom |
| Emulatory | PS Multi Tools uruchamia emulatory dla komputerów. W bibliotece aplikacji **Otwórz za pomocą** przekazuje grę PS1, PS2 lub PSP aplikacji z emulatorem |
| Edytor projektów pakietów | Projekt GP5 opisuje foldery na komputerze |
| Pakiety PS Classics | Potrzebują plików emulatora, które ma tylko pełne wydanie na komputer |
| Pakowanie do KELF, narzędzia CoreOS, pliki zasobów PS3, dane PFS z PS Vita, konwerter PBP i ISO | Te narzędzia uruchamiają inne programy. iOS nie pozwala na to aplikacjom |
| Tworzenie dźwięków AT9 | Koder to program dla Windows. Aplikacja odtwarza pliki AT9 i konwertuje je na WAV |
| Adapter kart pamięci do PS3 | iOS nie pozwala aplikacji komunikować się z urządzeniami USB. Aplikacja obsługuje obrazy kart pamięci |
| Rozpakowywanie archiwów RAR | Licencja kodu RAR nie jest zgodna z licencją aplikacji |
| Muzyka, tła i eksport listy w bibliotece, kopie gier na konsoli | Biblioteka aplikacji pokazuje pliki na twoim urządzeniu i pozostaje prosta z myślą o małych ekranach |
