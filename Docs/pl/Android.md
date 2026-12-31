<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Android

PS Multi Tools działa na telefonach, składanych smartfonach i tabletach z Androidem 8 lub nowszym. Oferuje większość narzędzi wersji na komputer, wszystkie pliki do pobrania i poradniki oraz te same 18 języków. Strona [Instalacja](Installation.md#android) opisuje konfigurację i uprawnienia.

![Strona główna, narzędzia i pobieranie na zewnętrznym ekranie składanego smartfona](../images/android-phone.png)

## Pierwsze kroki

- **Strona główna** zawiera najczęstsze akcje, przycisk do otwierania plików, twoją bibliotekę i konsole.
- **Narzędzia** pokazują wszystko według przeznaczenia, **Pobieranie** zawiera homebrew, payloady i firmware, a **Aktywność** pokazuje trwające i zakończone zadania.
- Strona konsoli zawiera jej adres, narzędzia, pliki do pobrania i poradniki.
- Wyszukiwarka znajduje narzędzia, pliki do pobrania i konsole, na przykład „webman”, „iso” lub „kstuff”.
- Przytrzymaj ikonę aplikacji na ekranie głównym, aby od razu otworzyć **Wysyłanie pakietów**, **Wysyłanie payloadów**, **Pliki na konsoli** lub **Udostępnianie gier**.

Na telefonach główne strony są na dole. Na szerokich ekranach są z boku, a zawartość zajmuje dwie kolumny: po lewej twoje dane, po prawej postęp i wyniki. Wszystko, co wpiszesz, pozostaje na miejscu, gdy złożysz lub obrócisz urządzenie albo otworzysz inną stronę.

![Strona główna i pobieranie na wewnętrznym ekranie składanego smartfona](../images/android-foldable.png)

## Wysyłanie pakietów

Narzędzie [Wysyłanie PKG](PS5.md#wysyłanie-pkg) instaluje gry, aktualizacje i dodatki na PS4 lub PS5. Urządzenie i konsola muszą być w tej samej sieci.

1. Uruchom na konsoli instalator, na przykład Remote Package Installer na PS4 lub etaHEN na PS5. Wszystkie znajdziesz w [tabeli](PS5.md#wysyłanie-pkg).
2. Otwórz **Wysyłanie pakietów** i wpisz adres konsoli. Wystarczy to zrobić raz. Przycisk z anteną sam wyszuka adres.
3. Naciśnij **Dodaj pliki** i wybierz pakiety z urządzenia, dysku USB lub chmury. Pakiety możesz też udostępnić w menedżerze plików i wybrać tam PS Multi Tools.
4. Naciśnij **Wyślij**.

Przesyłanie trwa dalej, gdy używasz innej aplikacji lub wyłączysz ekran. Postęp pokazuje powiadomienie. Konsola pobiera pakiety z urządzenia, więc pozostań w sieci, dopóki strona nie pokaże **Wysłano**.

## Otwieranie pliku

| Skąd | Jak |
| --- | --- |
| PS Multi Tools | **Otwórz plik** lub **Otwórz folder** na stronie głównej |
| Menedżer plików lub przeglądarka | **Udostępnij** lub **Otwórz za pomocą**, a potem **PS Multi Tools** |
| Drugie okno na ekranie | Przeciągnij pliki do okna PS Multi Tools |

Aplikacja sprawdza zawartość pliku i otwiera pasujące narzędzie. Gdy pasuje kilka narzędzi, wybierasz jedno z nich.

## Gdzie trafiają pliki

- Nowe pliki trafiają do `Download/PS Multi Tools`. Inny folder, na przykład na karcie pamięci, wybierzesz na stronie **Ustawienia > Pliki**.
- Przy każdym wyniku są przyciski, które otwierają folder, udostępniają plik i otwierają go w innym narzędziu.
- Aplikacja widzi tylko pliki i foldery, które wybierzesz w oknie systemu Android. Foldery biblioteki i serwera sieciowego pamięta, dopóki ich nie usuniesz.
- Zanim narzędzie zastąpi plik, pyta o zgodę.
- Od Androida 11 aplikacja nie może zmieniać plików, które inna aplikacja zapisała w folderze `Download`. PS Multi Tools używa wtedy wolnej nazwy, na przykład `game (2).pkg`. Dotyczy to też plików z wcześniejszej instalacji PS Multi Tools.

## Biblioteka

Biblioteka pokazuje w jednym miejscu gry, pakiety i obrazy płyt ze wszystkich konsol, z okładkami, ID, wersjami i rozmiarami. Naciśnij **Dodaj folder** i wybierz folder na urządzeniu, karcie pamięci lub dysku USB. Aplikacja odczytuje też jego podfoldery.

- Przyciski na górze filtrują według konsoli i grupy, a pole filtruje według tytułu lub ID.
- Dotknij okładki, aby zobaczyć szczegóły i pasujące narzędzia, na przykład „Wysyłanie PKG”.
- **Otwórz za pomocą** w szczegółach przekazuje grę PS1, PS2 lub PSP innej aplikacji, na przykład emulatorowi.
- Tytuły gier PS1 i PS2 pochodzą z plików `ps1ids.txt` i `ps2ids.txt`. Jeśli strona **Ustawienia > Listy tytułów** nie pokazuje przy nich liczby gier, dodaj tam własne pliki. Pełna wersja na komputer ma je w folderze `Tools`.

## Zadania

Przesyłanie, pobieranie i konwersja trwają dalej, gdy opuścisz stronę lub aplikację. Powiadomienie pokazuje postęp i ma przycisk anulowania. Android kończy pobieranie i konwersję, które trwają w tle dłużej niż sześć godzin. Otwórz wtedy aplikację i naciśnij **Spróbuj ponownie**: pobieranie będzie kontynuowane od miejsca, w którym zostało przerwane.

Niektórzy producenci zatrzymują aplikacje w tle, aby oszczędzać energię. Jeśli długie przesyłanie przerywa się przy wyłączonym ekranie, otwórz ustawienia systemowe aplikacji PS Multi Tools i zezwól na korzystanie z baterii bez ograniczeń.

Aplikacja zapisuje każdy błąd w pliku dziennika. Na stronie **Ustawienia > O programie PS Multi Tools > Pliki dziennika** możesz go zapisać lub udostępnić, aby dołączyć go do [zgłoszenia](Troubleshooting.md#zgłaszanie-problemu).

## Narzędzia

Łącza prowadzą do opisu każdego narzędzia. Kroki są takie same jak na komputerze.

### Połączenie z konsolą

| Narzędzie | Konsole | Funkcja |
| --- | --- | --- |
| [Znajdź konsole](Tools-for-all-consoles.md#znajdź-konsole) | PS3, PS4, PS5 | Przeszukuje sieć i zapisuje adresy dla wszystkich narzędzi |
| [Wysyłanie PKG](PS5.md#wysyłanie-pkg) | PS4, PS5 | Instaluje pakiety przez sieć |
| [Wysyłanie payloadów](PS5.md#wysyłanie-payloadów) | PS4, PS5 | Wysyła payloady, a także gry PS2 do loadera mast1c0re |
| [Przeglądarka FTP](Tools-for-all-consoles.md#przeglądarka-ftp) | PS3, PS4, PS5 | Kopiuje i usuwa pliki na konsoli oraz zmienia ich nazwy |
| [Zrzuty ekranu i filmy](Tools-for-all-consoles.md#zrzuty-ekranu-i-filmy) | PS4, PS5 | Kopiuje je na urządzenie i zapisuje zrzuty ekranu HDR jako JPG |
| [Udostępnianie dla PS3](PS3.md#udostępnianie-dla-ps3) | PS3 | Pozwala PS3 uruchamiać kopie gier z urządzenia |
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

### Pliki, dyski i pliki systemowe

| Narzędzie | Konsole | Funkcja |
| --- | --- | --- |
| [Zmiana nazw kopii gier](Tools-for-all-consoles.md#zmiana-nazw-kopii-gier) | Wszystkie | Zmienia nazwy folderów, pakietów i obrazów według wzorca |
| [Zasoby gry](PS5.md#zasoby-gry) | PS5 | Pokazuje i odtwarza filmy, dźwięki, grafiki i czcionki gry |
| [Dźwięki AT9](PS5.md#konwerter-at9) | PS4, PS5 | Odtwarza pliki AT9 i zapisuje je jako WAV |
| [Pliki zasobów (RCO)](PS5.md#pliki-zasobów-rco) | PS4, PS5, PS Vita | Pokazuje i zapisuje grafiki, dźwięki i teksty |
| [Karty pamięci](PS2.md#karty-pamięci) | PS2 | Otwiera, tworzy i zmienia obrazy kart pamięci |
| [Zapis obrazu na dysk USB](PS4.md#zapis-obrazu-na-dysk-usb) | PS4, PS5 | Zapisuje obraz na dysku USB i porównuje wynik z obrazem |
| [Backport](PS5.md#backport) | PS5 | Obniża wersję SDK, aby gra uruchamiała się na starszej wersji firmware'u |
| [Fałszywy podpis programów](PS5.md#fałszywy-podpis-programów) | PS5 | Podpisuje odszyfrowane programy dla homebrew enablerów |
| [Łatanie bibliotek](PS5.md#łatanie-bibliotek) | PS5 | Nakłada i tworzy łatki BPS |
| [Rozpakowywanie PUP](PS4.md#rozpakowywanie-pup) | PS4, PS5 | Rozkłada odszyfrowaną aktualizację na części |
| [Rozpakowywanie firmware'u PS3, naprawa archiwów TAR i czytnik SELF](PS3.md#więcej-narzędzi) | PS3 | Rozpakowuje aktualizacje, poprawia archiwa TAR, pokazuje nagłówek programów |

## Co potrafi tylko wersja na komputer

| Funkcja | Powód |
| --- | --- |
| Nagrywanie płyt | Android nie ma funkcji do obsługi napędów płyt |
| Dysk twardy i menu PSX | Programy do obsługi tego dysku nie istnieją dla Androida |
| PPPwn | Wysyła ramki Ethernet. Android nie pozwala na to aplikacjom |
| Emulatory | PS Multi Tools uruchamia emulatory dla komputerów. W bibliotece aplikacji **Otwórz za pomocą** przekazuje grę PS1, PS2 lub PSP aplikacji z emulatorem |
| Edytor projektów pakietów | Projekt GP5 opisuje foldery na komputerze |
| Pakiety PS Classics | Potrzebują plików emulatora, które ma tylko pełne wydanie na komputer |
| Pakowanie do KELF, narzędzia CoreOS, pliki zasobów PS3, dane PFS z PS Vita, konwerter PBP i ISO | Te narzędzia uruchamiają programy, które nie istnieją dla Androida |
| Tworzenie dźwięków AT9 | Koder to program dla Windows. Aplikacja odtwarza pliki AT9 i konwertuje je na WAV |
| Adapter kart pamięci do PS3 | Programy do jego obsługi nie istnieją dla Androida. Aplikacja obsługuje obrazy kart pamięci |
| Rozpakowywanie archiwów RAR | Licencja kodu RAR nie jest zgodna z licencją aplikacji |
| Muzyka, tła i eksport listy w bibliotece, kopie gier na konsoli | Biblioteka aplikacji pokazuje pliki na twoim urządzeniu i pozostaje prosta z myślą o małych ekranach |
