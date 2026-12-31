<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Biblioteka

Dodaj folder z obrazami płyt: BIN z CUE, ISO i pliki VCD dla POPS. Gra z kilkoma plikami BIN to jedna pozycja.

- Program ustala tytuł i region na podstawie ID tytułu na płycie. Okładka i dane gry pochodzą z psxdatacenter.com i są zachowywane na później.
- Duży przycisk uruchamia grę w emulatorze. Za pierwszym razem wybierasz program, na przykład DuckStation. Później zmienisz go na stronie **Emulatory**.
- **Więcej akcji** konwertuje grę, pokazuje jej stronę internetową, kopiuje pliki i tworzy projekt dla PSX DVR.
- Gdy płyta nie ma ID tytułu w zwykłym miejscu, **Szukaj ID w całym pliku** odczytuje cały obraz.

## Narzędzia

### Konwerter BIN/CUE

| Zadanie | Wynik |
| --- | --- |
| Ścieżki na ISO i WAV | Każda ścieżka jako osobny plik, dane jako ISO, a dźwięk jako WAV |
| Scal w jeden BIN | Jeden plik BIN ze wszystkimi ścieżkami i nowy plik CUE |
| Podziel na ścieżki | Osobny plik BIN dla każdej ścieżki i nowy plik CUE |
| Utwórz TOC | Plik TOC, którego pakiety PS1 dla PS4 potrzebują w przypadku gier ze ścieżkami muzycznymi |

Wybierz pliki CUE, a pliki BIN zostaną dzięki nim znalezione. Plik BIN bez pliku CUE liczy się jako jedna ścieżka danych. Jeśli nie wybierzesz folderu, nowe pliki zostaną zapisane obok źródła.

### Konwerter POPS

Tworzy pliki VCD, czyli format POPS, emulatora PS1 na PS2 i PSX, i zamienia je z powrotem na BIN i CUE.

| Opcja | Zastosowanie |
| --- | --- |
| Początek ścieżek | Gry, które odtwarzają muzykę za wcześnie lub za późno |
| Zmień tryb wideo na NTSC i przesuń obraz (vmode) | Gry PAL z przesuniętym lub czarnym obrazem |
| Włącz cheaty (trainer) | Ukryte menu testowe w trzech znanych wydaniach |

POPS na dysku twardym wymaga nazwy pliku `IMAGE0.VCD`. POPStarter przyjmuje każdą nazwę.

### Więcej narzędzi

- **Karty pamięci** zapisują kartę PS1 w adapterze kart pamięci do PS3 jako obraz, zobacz [PS2](PS2.md#karty-pamięci).
- **Pakiety PS Classics** tworzą pakiet dla PS4 lub PS5, zobacz [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md#pakiety-ps-classics).
- **Nagrywanie płyt** zapisuje obraz na płycie CD-R, zobacz [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md#nagrywanie-płyt).
