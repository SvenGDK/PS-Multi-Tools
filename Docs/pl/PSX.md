<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

PSX (DESR) to PS2 z wbudowaną nagrywarką z dyskiem twardym. PS Multi Tools instaluje gry i homebrew na tym dysku oraz zmienia pliki menu konsoli.

Twoja PSX musi umieć uruchamiać niepodpisane programy, na przykład za pomocą karty pamięci z FreeMcBoot.

## Podłączanie dysku twardego

Są dwa sposoby:

| Sposób | Czego potrzebujesz |
| --- | --- |
| Przez sieć | Serwer NBD na PSX. Zawiera go Open PS2 Loader. Windows potrzebuje też sterownika NBD, który instaluje strona **Projekty**. Linux potrzebuje `nbd-client`. macOS nie ma do tego sterownika |
| Bezpośrednio | Dysk twardy PSX podłączony do komputera przez adapter SATA lub IDE |

1. Otwórz **PSX DVR > Projekty**.
2. Do połączenia przez sieć wpisz adres IP konsoli PSX i naciśnij **Połącz**. W przypadku dysku twardego naciśnij **Znajdź dyski**.
3. System prosi o uprawnienia administratora, ponieważ bez nich programy nie mogą otwierać dysków. Otrzymuje je tylko mała część PS Multi Tools.
4. Wybierz dysk. Pytanie podaje jego model i rozmiar.

PS Multi Tools przyjmuje tylko dyski sformatowane przez PS2 lub PSX. Nigdy nie proponuje dysków z partycjami komputera ani dysku działającego systemu. Przed każdą zmianą program ponownie sprawdza, czy to nadal ten sam dysk. Nie ma funkcji, która formatuje dysk.

Przed pierwszą zmianą utwórz kopię dysku twardego. Bez niej nie da się przywrócić zapisanych na nim nagrań i gier.

## Projekty

Projekt to folder z grą lub programem oraz z tekstami i grafikami do menu PSX.

1. Naciśnij **Nowy projekt** i wybierz **Gra PS2**, **Gra PS1** lub **Homebrew**.
2. Wybierz obraz płyty lub program. Gry PS2 to pliki ISO lub CUE, a gry PS1 muszą być plikami VCD. Tworzy je [Konwerter POPS](PS1.md#konwerter-pops).
3. **Wczytaj dane** pobiera tytuł, teksty i grafiki z psxdatacenter.com. Wszystko możesz zmienić.
4. Zapisz projekt i naciśnij **Przygotuj**. Program startowy zostanie spakowany do KELF, a pliki do menu zostaną utworzone.
5. Otwórz **Instalacja projektu**, podłącz dysk i naciśnij **Zainstaluj**.

Na tej samej stronie możesz aktualizować i usuwać zainstalowane projekty. Projekt zainstalowany tylko częściowo jest oznaczony.

### Pliki, które musisz dodać

Te pliki należą do innych deweloperów i nie są częścią kodu źródłowego. Strona podaje nazwę brakującego pliku i jego folder.

| Plik | Zastosowanie |
| --- | --- |
| `KRYPTO.KHN` | Pakowanie programów dla PSX do KELF |
| `EXECUTE.KELF` lub `OPL-Launcher.elf` | Uruchamianie gier PS2. Strona proponuje pobranie pliku |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Uruchamianie gier PS1 |

## Partycje dysku

Pokazuje wszystkie partycje, zainstalowane gry i pliki na partycjach.

- Kopiuj pliki w obu kierunkach, twórz foldery, zmieniaj nazwy i usuwaj.
- Twórz i usuwaj partycje oraz zmieniaj ich nazwy. Partycje systemowe są chronione.
- **Edytuj grę** ustawia tytuł, tryby zgodności i tryb transferu gry PS2.
- **Otwórz jako dysk** pokazuje partycję w menedżerze plików. Windows potrzebuje do tego sterownika [Dokan](https://github.com/dokan-dev/dokany/releases). Inne zmiany na dysku czekają, aż partycja zostanie zamknięta.
- Karta **Pliki dla POPS i OPL** sprawdza, czy POPS i Open PS2 Loader mają wszystko, czego potrzebują.

## Pliki menu konsoli

Te strony pracują z kopią menu. Najpierw skopiuj z dysku folder `xosd` lub `_system` na stronie **Partycje dysku**, zachowaj jedną nienaruszoną kopię, a na końcu skopiuj zmienione pliki z powrotem.

| Strona | Co robi |
| --- | --- |
| Pliki menu | Pokazuje grafiki, filmy, dźwięki, czcionki i teksty oraz pozwala je zastąpić. **Przywróć** przywraca oryginał |
| Teksty menu | Edytuje pliki XML i DIC i tłumaczy je za pomocą serwera LibreTranslate. Wpisz adres serwera, z którego możesz korzystać |
| Kolory grafik | Zamienia jeden kolor lub przesuwa wszystkie kolory grafiki |
