<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Wiele funkcji potrzebuje usługi na konsoli, na przykład serwera FTP lub loadera ELF. Strona [Łączenie z konsolą](Connect-a-console.md) wyjaśnia, który payload zapewnia którą usługę.

## Biblioteka

Dodaj folder z kopiami gier. Biblioteka znajduje wypakowane gry i aplikacje, pakiety (z fałszywym podpisem, debug, oficjalne, podzielone i pakiety metadanych) oraz tytuły PS4. Filtry rozdzielają gry, aplikacje, aktualizacje, dodatki i homebrew.

**Wczytaj z konsoli** odczytuje przez FTP tytuły na PS5: z dysku wewnętrznego, dysku M.2 i dysków USB.

| Kopia gry | Akcje |
| --- | --- |
| Folder na tym komputerze | Wyślij na konsolę, edytuj `param.json`, zmień tytuł, wersje, ikonę, tło i muzykę, zmień typ, zbuduj pakiet, podpisz programy, wykonaj backport |
| Pakiet | Wyślij na konsolę, wypakuj, pokaż szczegóły, scal części, sprawdź aktualizacje |
| Tytuł na konsoli | Uruchom, skopiuj na ten komputer, przenieś na inny dysk, edytuj, oblicz rozmiar, usuń |

Przerwane wysyłanie lub kopiowanie jest kontynuowane od miejsca, w którym się zatrzymało. Przed usunięciem na konsoli program pyta o zgodę i podaje nazwę folderu. Przenoszenie między dyskami konsoli odbywa się przez ten komputer, ponieważ FTP nie potrafi kopiować między dyskami.

**Uruchom na konsoli** wymaga payloadu `websrv` i programu `dump_runner.elf`. PS Multi Tools prosi o ten plik, gdy brakuje go na konsoli.

## Edytory

### Edytor param.json i edytor manifest.json

1. Otwórz plik z tego komputera, z konsoli lub z pakietu albo zacznij nowy.
2. **Wartości** pokazują każdą znaną wartość z jej znaczeniem, w podziale na grupy. **Dodaj** wstawia brakującą wartość do pliku, a krzyżyk usuwa wartość.
3. **Tekst** pokazuje plik tak, jak jest zapisany.
4. **Zapisz** sprawdza plik i zapisuje go z powrotem. Wartości, których edytor nie zna, pozostają bez zmian.

Pliki należące do pakietu można tylko odczytywać.

## Wysyłanie plików

### Wysyłanie payloadów

Wysyła payloady (ELF, BIN, JAR, JS, LUA) na PS4 lub PS5. Pliki z listy są wysyłane jeden po drugim, z przerwą między nimi, jeśli ją ustawisz. Lista zostaje zachowana na następny raz. GoldHEN na PS4 wyłącza swój BinLoader po każdym payloadzie. Strona czeka wtedy, aż włączysz go ponownie.

Karta **Gra PS2** wysyła obraz płyty do sieciowego loadera gier mast1c0re. Konsola wczytuje najpierw loader, potem obraz, a na końcu plik konfiguracyjny, jeśli go masz.

### Wysyłanie PKG

Instaluje pakiety na PS4 lub PS5 przez sieć. Konsola pobiera je z małego serwera WWW w PS Multi Tools lub bezpośrednio z adresu internetowego.

1. Wybierz konsolę i sprawdź jej adres.
2. Uruchom na konsoli jeden z instalatorów z tabeli.
3. Dodaj pakiety: naciśnij **Dodaj pliki**, upuść pliki i foldery na stronę lub użyj **Dodaj adres** dla pliku w internecie.
4. Naciśnij **Wyślij**.

| Instalator | Konsola | Co robisz na konsoli |
| --- | --- | --- |
| Remote Package Installer | PS4 | Otwórz aplikację i pozostaw ją otwartą. To jedyny instalator, który podaje postęp i który można wstrzymać |
| GoldHEN (BinLoader Server) | PS4 | Włącz „BinLoader Server” w ustawieniach GoldHEN. PS Multi Tools wysyła do niego mały instalator |
| etaHEN | PS5 | Włącz Direct Package Installer (V1 lub V2) w etaHEN Toolbox w sekcji **Services** |
| Odbiornik pkg-sender | PS5 | Nic, jeśli działa loader ELF. PS Multi Tools po potwierdzeniu uruchamia tam odbiornik. Działa on do ponownego uruchomienia PS5 |
| ezRemote | PS5 | Uruchom jego instalator pakietów |

**Sprawdź instalator** pyta konsolę, które z nich odpowiadają, i niczego nie wysyła.

- PS Multi Tools ustawia pakiety jednej gry we właściwej kolejności: najpierw gra, potem aktualizacja, a na końcu dodatki.
- Dodaj jednocześnie wszystkie części podzielonego pakietu (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`). Konsola otrzymuje je jako jeden plik i nie musisz ich wcześniej scalać.
- Pakiet, który się nie powiedzie, nie zatrzymuje pozostałych. Przycisk **Spróbuj ponownie** wysyła go jeszcze raz.
- Pozostań w sieci, dopóki przy pakiecie nie pojawi się **Wysłano**. Koniec instalacji pokazują powiadomienia konsoli.
- Gdy zapora blokuje konsolę, w menu **Zapora** możesz po potwierdzeniu dodać regułę, a później ją usunąć.
- **Opcje** zawierają adres tego komputera, port serwera WWW i przełącznik dla konsol bez dostępu do internetu: gdy jest włączony, PS Multi Tools sam pobiera pakiety z adresów internetowych i przekazuje je dalej.

### Menedżer homebrew

Instaluje programy homebrew dla payloadu `websrv`, edytuje ich `homebrew.js` i uruchamia je.

## Narzędzia dla konsoli

| Narzędzie | Co robi |
| --- | --- |
| Informacje o konsoli i szybkie akcje | Odczytuje model, wersje, temperatury i dane płyty, włącza i wyłącza kstuff, czyści historię błędów |
| Sprawdzanie portów | Pokazuje, które usługi odpowiadają |
| Dziennik jądra | Pokazuje dziennik na żywo, z filtrami i kolorowymi słowami |
| Zgrywanie przez FTP | Kopiuje uruchomioną grę z metadanymi, płytę, dowolny folder, odszyfrowane programy lub biblioteki systemowe |
| Przeglądarka FTP | Zobacz [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md#przeglądarka-ftp) |
| Menedżer powiadomień | Dodaje na liście powiadomień skróty, na przykład do ustawień debugowania |
| Ustawienia etaHEN | Zmienia ustawienia etaHEN |
| Blokowanie aktualizacji aplikacji | Sprawia, że konsola nie pyta już o aktualizację aplikacji |
| Narzędzia YouTube | Plik danych, aktualizacja przez USB i instalacja dla Y2JB |
| Instalator przeglądarki | Umieszcza ukrytą przeglądarkę na ekranie głównym |
| Skrót na ekranie głównym | Tworzy pakiet, który otwiera stronę internetową lub aplikację |

### Funkcje, które zmieniają bazy danych

**Menedżer powiadomień**, **Blokowanie aktualizacji aplikacji** i **Instalator przeglądarki** zmieniają bazy danych systemu PS5. Te pliki są w użyciu, gdy konsola działa. Przy uszkodzonej bazie danych konsola może usunąć zainstalowane pakiety i zapisy gier.

PS Multi Tools zmniejsza to ryzyko: najpierw zapisuje oryginał na tym komputerze, sprawdza nowy plik, po wysłaniu odczytuje go z powrotem i przywraca oryginał, jeśli pliki się różnią. Mimo to przestrzegaj tych zasad:

1. Przed pierwszą zmianą utwórz kopię zapasową zapisów gier.
2. Zamknij wszystkie gry i poczekaj na zakończenie trwających instalacji.
3. Otwórz na PS5 Ustawienia i pozostań w nich, dopóki funkcja się nie zakończy.
4. Uruchom konsolę ponownie, gdy strona o to poprosi.

**Przywróć kopię zapasową** przywraca każdy zapisany oryginał. Kopie zapasowe są w folderze `Backups`, obok ustawień programu. Otworzysz go przyciskiem **Ustawienia > Otwórz folder ustawień**.

## Aktualizacje gier

**Aktualizacje gier** znajdują oficjalne aktualizacje gry po jej ID tytułu na prosperopatches.com. Wszystkie numerowane części i plik `SC` należą do jednej aktualizacji. Części trafiają na listę **Pobieranie**. Gdy są już wszystkie, **Scal** łączy je w jeden pakiet.

## Pakiety

### Budowanie pakietu PS5

Pakuje wypakowaną aplikację lub projekt GP5 w pakiet z fałszywym podpisem (`fPKG`). Aby go zainstalować i uruchomić, konsola potrzebuje homebrew enablera z `kstuff`.

1. Wybierz folder aplikacji. Musi zawierać `eboot.bin` i `sce_sys/param.json`.
2. Wybierz, gdzie zapisać pakiet.
3. Naciśnij **Zbuduj pakiet**.

Wszystkie programy otrzymują podpis podczas pakowania. Pliki w folderze pozostają bez zmian. Zaszyfrowane programy nie mogą się uruchomić. Zrzuty często mają ich czytelne kopie w folderze `decrypted` i wtedy do pakietu trafiają te kopie. Dziennik je wymienia.

| Opcja | Znaczenie |
| --- | --- |
| Kod dostępu | Szyfruje pliki sieciowe i licencję w pakiecie. Zwykle są to 32 zera |
| Narzędzie do budowania | **PS Multi Tools** nie potrzebuje innego programu. **Narzędzia do publikowania** używają twojego własnego `prospero-pub-cmd.exe`. Jego pakiety są zaszyfrowane i działają tylko na konsolach dla deweloperów, `kstuff` je odrzuca |
| Kompresuj pliki | Zmniejsza pakiet w ten sam sposób co narzędzia do publikowania. Budowanie trwa dłużej |

PS Multi Tools umieszcza wszystkie pliki w jednym chunku. Projekty z kilkoma chunkami wymagają narzędzi do publikowania.

Zanim rozpoczniesz budowanie, strona wymienia programy, które nie mogą się uruchomić.

### Sprawdzanie pakietu PS5

Informuje, czy `kstuff` przyjmie pakiet, czy zawarta w nim aplikacja może się uruchomić i czy plik nie jest uszkodzony. Odpowiedź jest na górze, a pod nią są poszczególne wyniki. Wszystkie szczegóły zawiera dziennik.

| Odpowiedź | Co zrobić |
| --- | --- |
| kstuff przyjmuje ten pakiet | Zainstaluj go |
| kstuff przyjmuje ten pakiet, ale zawarta w nim aplikacja nie może się uruchomić | Wiersze poniżej wymieniają te programy. Zbuduj pakiet ponownie z czytelnymi programami |
| kstuff odrzuca ten pakiet | Zbuduj go ponownie w PS Multi Tools. Pakiety z narzędzi do publikowania działają tylko na konsolach dla deweloperów |
| Pakiet pochodzi ze sklepu | Może go używać tylko konsola z licencją na niego |
| Pakiet jest uszkodzony | Pobierz go lub skopiuj ponownie |
| To jest część podzielonego pakietu | Najpierw scal części |

**Szukaj uszkodzeń** odczytuje cały plik i porównuje go z jego sumami kontrolnymi. Pliki gier w pakietach ze sklepu są zaszyfrowane, więc może je sprawdzić tylko konsola.

**Oczekiwane ID zawartości** jest przeznaczone dla aktualizacji. Wymagają one ID zawartości zainstalowanej gry.

### Sprawdzanie aplikacji PS5

Informuje, co uniemożliwia uruchomienie aplikacji lub gry z folderu, zanim zbudujesz pakiet lub skopiujesz folder na konsolę. Pliki są tylko odczytywane.

| Wiersz | Znaczenie |
| --- | --- |
| Zaszyfrowane | Te programy pochodzą z płyty lub ze sklepu. Potrzebne są ich czytelne kopie, zobacz [Programy i biblioteki](#programy-i-biblioteki). Jeśli zrzut ma je w folderze `decrypted`, trafią do pakietu |
| Bez podpisu | W pakiecie te programy otrzymują podpis. Do uruchamiania z folderu użyj narzędzia [Fałszywy podpis programów](#fałszywy-podpis-programów) |
| eboot.bin | Brakuje programu aplikacji albo plik zawiera coś innego |
| param.json, param.sfo | Konsola potrzebuje `param.json`. Nie uruchamia aplikacji z `param.sfo` |

Narzędzie nie zna twojej konsoli. Porównaj jej oprogramowanie systemu z wersją firmware'u, którą strona podaje dla aplikacji. Konsola ze starszą wersją wymaga [backportu](#backport).

### Kopia płyty PS5

Gra na płycie PS5 to pakiet w kilku częściach. Folder `app/PPSA00000` zawiera `app_0.pkg` i `app_sc.pkg`, listę `app.json` i sumy kontrolne `app.crc`. Ta strona scala części w jeden pakiet i porównuje przy tym wszystko z sumami kontrolnymi.

1. Wybierz napęd z płytą lub kopię płyty. **Zgrywanie przez FTP** potrafi skopiować płytę z konsoli.
2. Wybierz, gdzie zapisać pakiet.
3. Naciśnij **Scal**.

**Tylko sprawdź** nie zapisuje pakietu i wymienia każdy uszkodzony plik. Taki plik skopiuj z płyty ponownie.

Wiele napędów Blu-ray w komputerach nie potrafi odczytywać płyt PS5. Gry na płycie są zaszyfrowane tak samo jak gry ze sklepu: można wypakować grafiki i szczegóły, ale pakietu może używać tylko konsola z licencją.

### Wypakowywanie pakietu PS5

Rozpakowuje pakiety z fałszywym podpisem. Potrzebują one kodu dostępu tylko do plików sieciowych i licencji. Pakiety z narzędzi do publikowania potrzebują go do wszystkich plików. Z pakietów ze sklepu można zapisać tylko grafiki i szczegóły, ponieważ pliki gry są zaszyfrowane kluczem, który ma tylko konsola.

### Przeglądarka pakietów PS5

Pokazuje tytuł, grafiki, `param.json`, tabele i pliki pakietu oraz zapisuje pojedyncze części.

### Edytor projektów pakietów

Tworzy i zmienia projekty GP5. Dodaj pliki i foldery lub cały folder aplikacji, ustaw kod dostępu i chunk każdego pliku, a potem zbuduj pakiet. Dodatek może mieć klucz, którego wymaga jego gra. Dla wszystkich innych dodatków właściwe są zera.

### Skrót na ekranie głównym

Tworzy małą aplikację na ekran główny. Otwiera ona stronę internetową, aplikację homebrew z `websrv`, stronę systemową, na przykład ustawienia debugowania, lub dowolny adres. Wybierz tytuł, ikonę, tło i muzykę. Grafika po lewej pokazuje wynik. Każdy skrót na konsoli potrzebuje własnego ID zawartości.

### Scalanie podzielonych pakietów

Gry i aktualizacje ze sklepu są podzielone na części: `name_0.pkg`, `name_1.pkg` i `name_sc.pkg`. Niektóre aktualizacje mają tylko dwa pliki, `name.pkg` i `name_sc.pkg`. Wybierz folder ze wszystkimi częściami i naciśnij **Scal**.

## Programy i biblioteki

Te funkcje pracują z odszyfrowanymi programami. Payloady do odszyfrowywania są na karcie **Pobieranie**.

### Odszyfrowywanie SELF

Wysyła na konsolę payload odszyfrowujący i pokazuje jego komunikaty. Payload zapisuje odszyfrowane pliki na konsoli lub na dysku USB.

### Backport

Obniża wersję SDK w odszyfrowanych programach, aby gra uruchamiała się na starszej wersji firmware'u. Wybierz folder gry i firmware swojej konsoli. Opcja **Załataj biblioteki systemowe i zapisz je z fałszywym podpisem w fakelib** bierze też biblioteki, których potrzebują takie gry, zmienia je za pomocą łatek z `Tools/PS5/patches` i umieszcza w folderze `fakelib`.

### Fałszywy podpis programów

Podpisuje wszystkie odszyfrowane programy w folderze, aby na konsolach z homebrew enablerem można było uruchamiać gry z folderu. Pakiety tego nie potrzebują, ponieważ ich programy zawsze są podpisane. Oryginały pozostają z końcówką `.esbak`. **Przywróć oryginały** przywraca je na miejsce.

### Łatanie bibliotek

Nakłada i tworzy łatki BPS. Strona pokazuje sumy kontrolne biblioteki oraz konsolę i wersję, dla których powstała łatka.

### Budowanie payloadów

Buduje „Odszyfrowywanie SELF” i payload **Tytuły aplikacji** z twoimi własnymi ustawieniami. Kompilacja odbywa się na GitHubie w twoim własnym repozytorium, które musi zawierać kod źródłowy i workflow tych payloadów. Strona potrzebuje tokenu dostępu z uprawnieniami do zawartości (Contents) i akcji (Actions) tego repozytorium. Token jest wysyłany tylko do GitHuba i nie jest pamiętany po zamknięciu programu.

## Dźwięki, grafiki i zasoby

### Zasoby gry

Pokazuje i odtwarza filmy, dźwięki, grafiki i czcionki wypakowanej gry oraz zapisuje je w popularnych formatach.

### Konwerter AT9

Odtwarza dźwięki AT9 i zapisuje je jako WAV. Do tworzenia plików AT9, na przykład muzyki skrótu, potrzebny jest twój własny `at9tool.exe`.

### Pliki zasobów (RCO)

Otwiera pliki zasobów aplikacji systemowych PS Vita, PS4 i PS5, także bezpośrednio z PS5. Grafiki, dźwięki i teksty można przeglądać i zapisywać.
