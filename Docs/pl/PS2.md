<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Biblioteka

Dodaj folder z obrazami płyt: ISO, CSO, ZSO lub BIN z CUE. Program ustala tytuły na podstawie ID tytułu na płycie, a okładki i dane gier pobiera z psxdatacenter.com.

- Duży przycisk uruchamia grę w PCSX2.
- **Wyślij na PS4 lub PS5** otwiera wysyłanie payloadów z tą grą. Konsola uruchamia ją za pomocą mast1c0re i jego sieciowego loadera gier, zobacz [PS5](PS5.md#wysyłanie-payloadów).
- **Utwórz projekt PSX** przygotowuje grę na dysk twardy PSX DVR.
- **Więcej akcji** kompresuje, konwertuje i kopiuje grę.

## Narzędzia

### Łatka ESR

ESR uruchamia nagrane gry na PS2 bez modchipa. Łatka sprawia, że konsola traktuje płytę jak DVD-Video.

1. Wybierz ISO gry na DVD. Gry na CD nie działają z ESR.
2. Naciśnij **Dodaj łatkę**. Włącz **Zachowaj oryginał i zmień kopię**, jeśli sam plik ma pozostać bez zmian.
3. Nagraj obraz na płytę DVD-R i uruchom ją za pomocą ESR na PS2.

**Usuń łatkę** przywraca obraz dokładnie do pierwotnego stanu.

### Pakowanie do KELF

Umieszcza program PS2 (`.elf`) w kontenerze, który można uruchomić z dysku twardego PS2 i z menu PSX. Wybierz konsolę, dla której jest plik. PSX i PS2 szukają nazwy `EXECUTE.KELF`.

### Archiwa PAK i pakiety STAR

Obie strony działają tak samo. **Otwórz archiwum** pokazuje pliki i wypakowuje jeden, kilka lub wszystkie. **Utwórz archiwum** tworzy nowe:

- Archiwum PAK potrzebuje manifestu, czyli pliku tekstowego z osobnym wierszem dla każdego pliku. **Zapisz manifest** tworzy go dla istniejącego archiwum.
- Pakiet STAR potrzebuje `metadata.xml` i `install.txt` w wybranym folderze.

### Konwerter cheatów

Konwertuje cheaty PNACH z PCSX2 na kody RAW dla Open PS2 Loader i z powrotem. Wklej tekst lub otwórz plik, a wynik pojawi się od razu.

**Odczytaj nazwę z gry** odczytuje z obrazu płyty ID i sumę kontrolną. Po tej nazwie PCSX2 i Open PS2 Loader znajdują plik z cheatami.

### Karty pamięci

Odczytuje i zapisuje karty pamięci PS2. Możliwe są dwa rodzaje:

| Karta | Jak to działa |
| --- | --- |
| Pliki obrazów z PCSX2 (`.ps2`), PS3 (`.vm2`) i Open PS2 Loader (`.bin`) | Otwórz je lub utwórz pustą kartę przyciskiem **Nowy obraz** |
| Prawdziwe karty | Wymagają adaptera kart pamięci do PS3 (CECHZM1) i oryginalnej karty PS2 o pojemności 8 MB |

Gdy karta jest otwarta, możesz dodawać pliki i foldery, wypakowywać je, tworzyć foldery, usuwać i formatować. **Karta > Zapisz kartę jako obraz** tworzy kopię zapasową prawdziwej karty. Zrób to, zanim zmienisz zawartość karty.

**Zainstaluj FreeMcBoot 1.94** kopiuje na kartę FreeMcBoot. Trwa to od 4 do 5 minut. W tym czasie nie odłączaj adaptera.

W systemie Windows adapter potrzebuje sterownika. Gdy go brakuje, strona proponuje jego instalację. Linux potrzebuje reguły, która pozwala korzystać z adaptera, a strona pokazuje wiersz do skopiowania.

Kartę PS1 w adapterze można zapisać jako obraz. Zapisywanie danych na kartach PS1 nie jest możliwe.

### Więcej narzędzi

- **Konwerter BIN/CUE** i **Konwerter POPS**: zobacz [PS1](PS1.md#narzędzia).
- **Konwerter CSO**: zobacz [PSP](PSP.md#konwerter-cso). Open PS2 Loader odczytuje pliki ZSO, ale nie CSO.
- **Nagrywanie płyt**: zobacz [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md#nagrywanie-płyt).
