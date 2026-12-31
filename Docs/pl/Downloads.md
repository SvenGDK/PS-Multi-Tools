<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Pobieranie

Karta **Pobieranie** na stronie konsoli zawiera homebrew, payloady, exploity, firmware i programy na komputer.

| Kolumna | Znaczenie |
| --- | --- |
| Nazwa | Nazwa, autor i krótka informacja |
| Kategoria | Dostępna też jako przyciski filtra |
| Wersja i źródło | GitHub, Sony, RetroArch lub Serwer lustrzany |
| Rozmiar | Rozmiar znanej wersji |
| Strzałka | Otwiera stronę projektu |

**Pobierz** od razu rozpoczyna pobieranie. Postęp zobaczysz na stronie **Aktywność**. Gdy pobieranie archiwum się zakończy, komunikat proponuje jego rozpakowanie.

## Która wersja jest pobierana

- **GitHub**: program szuka najnowszego wydania, które zawiera ten plik. Jeśli nie może połączyć się z GitHubem, pobiera wersję z listy.
- **Sony**: „Najnowsze oprogramowanie systemu” odczytuje tę samą listę aktualizacji, której używa konsola, i pobiera plik od Sony.
- **Serwer lustrzany**: starszy firmware i pliki bez oficjalnej strony pochodzą z serwera autora.

Przerwane pobieranie jest kontynuowane, jeśli serwer to obsługuje. Pliki z GitHuba są sprawdzane za pomocą wartości SHA-256.

## Firmware

Pliki firmware'u mają na każdym serwerze tę samą nazwę. Program zapisuje je z numerem wersji, na przykład `PS4UPDATE 9.00 recovery.PUP`. Zmień nazwę pliku, zanim skopiujesz go na dysk USB:

| Konsola | Folder na dysku | Nazwa pliku |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Instalacja nowszego firmware'u może uniemożliwić uruchamianie homebrew. Przed aktualizacją sprawdź, który firmware obsługuje twój exploit.

## Własny serwer

Jeśli prowadzisz własny serwer lustrzany z tymi samymi folderami, wpisz jego adres w ustawieniach w sekcji **Pobieranie**.
