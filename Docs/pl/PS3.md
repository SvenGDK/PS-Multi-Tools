<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Biblioteka

Dodaj folder z kopiami gier. Biblioteka znajduje:

- obrazy płyt (`.iso`), także podzielone (`.iso.0`, `.iso.1`)
- foldery gier z `PS3_GAME`
- pakiety (`.pkg`)
- kopie gier PS1, PS2 i PSP w folderach `PSXISO`, `PS2ISO` i `PSPISO`

Szczegóły pokazują ID, wersję, wymagany firmware i to, czy obraz jest zaszyfrowany.

### Kopie gier na konsoli

**Wczytaj z konsoli** odczytuje kopie gier z PS3: z dysku twardego, z dysków USB i ze wszystkich folderów sieciowych, których używa webMAN MOD. PS3 musi być włączona, a webMAN MOD uruchomiony. Najpierw wpisz jej adres na stronie **Konsola**.

Gdy są kopie gier z obu miejsc, pojawiają się filtry **Ten komputer** i **Na konsoli**.

### Akcje

| Kopia gry | Akcje |
| --- | --- |
| Obraz lub folder na tym komputerze | Graj w RPCS3, utwórz lub wypakuj ISO, załataj, podziel, odszyfruj, skopiuj na PS3 |
| Pakiet | Wypakuj, pokaż szczegóły, skopiuj na PS3 |
| Kopia gry na konsoli | Zamontuj i graj, zamontuj, uruchom, zainstaluj, skopiuj na ten komputer |

Obraz ISO jest montowany dla RPCS3 jako napęd, ponieważ RPCS3 odczytuje foldery gier. RPCS3 potrzebuje firmware'u PS3, który wybierasz raz.

## Narzędzia

### Narzędzia ISO dla PS3

| Zadanie | Co robi | Co wybierasz |
| --- | --- | --- |
| Utwórz | Tworzy obraz z folderu gry | Folder, który zawiera `PS3_GAME` |
| Wypakuj | Zapisuje wszystkie pliki z obrazu w folderze | Plik ISO |
| Załataj | Obniża wersję firmware'u, której wymaga gra | Plik ISO i najniższy firmware |
| Podziel | Dzieli obraz na części dla dysków FAT32 | Plik ISO |
| Scal | Łączy części z powrotem w całość | Część, której nazwa kończy się na `.iso.0` lub `.66600` |
| Odszyfruj | Odszyfrowuje obraz płyty | Zaszyfrowany plik ISO i klucz jego płyty |

#### Odszyfrowywanie obrazu

1. Wybierz **Odszyfruj** i zaszyfrowany plik ISO.
2. PS Multi Tools szuka klucza płyty w plikach `.dkey` i `.key` obok obrazu oraz na liście `Tools/dkeydb.html`, jeśli taka istnieje. Znaleziony klucz zostaje wpisany automatycznie.
3. Jeśli klucz nie zostanie znaleziony, wpisz 32 znaki samodzielnie lub wybierz plik klucza.
4. Naciśnij **Odszyfruj**. Oryginalny plik pozostaje, a nowy obraz otrzymuje inną nazwę.

Program wypróbowuje klucz, zanim zapisze obraz. Jeśli pliki gry pozostają nieczytelne, zgłasza błędny klucz i niczego nie zapisuje.

### Wypakowywanie pakietów PS3 i PSP

Wypakowuje wszystkie pliki z pakietu, także z pakietów homebrew. Pliki gier ze sklepu pozostają zaszyfrowane za pomocą swojej licencji (EDAT, SDAT).

### Udostępnianie dla PS3

Włącza `ps3netsrv`, dzięki czemu PS3 uruchamia przez sieć kopie gier z tego komputera.

1. Wybierz folder. PS3 szuka kopii gier w jego podfolderach `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` i `PSPISO`. **Utwórz podfoldery** dodaje brakujące.
2. Naciśnij **Rozpocznij udostępnianie**. Windows pyta raz, czy program może korzystać z sieci. Zezwól na to w sieciach prywatnych.
3. Otwórz na PS3 konfigurację webMAN MOD, włącz serwer sieciowy (od net0 do net4) oraz wpisz adres i port, które pokazuje strona.
4. Uruchom w webMAN MOD wyszukiwanie gier. Kopie gier pojawią się w XMB.

Jeśli kopie gier są na kilku dyskach, użyj strony **Listy folderów dla ps3netsrv** i udostępnij listy zamiast jednego folderu. Na Macu z procesorem Intel można udostępnić tylko jeden folder, ponieważ istnieje dla niego tylko starszy `ps3netsrv`.

### webMAN MOD

Wysyła polecenia do PS3: uruchamianie, wysuwanie i odmontowywanie płyt, nagrywanie wideo, wyszukiwanie gier, otwieranie strony internetowej, instalowanie pakietów i motywów, pokazywanie temperatur, ponowne uruchamianie i wyłączanie. Karta **Interfejs WWW** pokazuje w programie strony webMAN MOD.

**Pobierz pakiet** sprawia, że PS3 sama pobiera pakiet z podanego adresu. webMAN MOD ucina adresy na znaku `&`, więc takie adresy nie działają.

### Narzędzia CoreOS

Pracuje z CoreOS z firmware'u PS3: odszyfrowuje, rozpakowuje, pakuje i szyfruje. Zmienione pliki firmware'u mogą sprawić, że konsola przestanie działać. Po zaszyfrowaniu PS Multi Tools ponownie odszyfrowuje nowy pakiet i porównuje wynik z obrazem. Uszkodzony pakiet zostaje usunięty, a program o tym informuje.

### Więcej narzędzi

- **Rozpakowywanie firmware'u PS3** rozpakowuje `PS3UPDAT.PUP` razem ze wszystkimi archiwami w środku.
- **Pliki zasobów PS3 i PSP** rozkładają pliki RCO na XML, grafiki i dźwięki oraz tworzą je na nowo.
- **Naprawa archiwów TAR** poprawia dane właściciela w archiwach TAR dla aktualizatora PS3.
- **Czytnik SELF** pokazuje nagłówek podpisanych programów.
- **Edytor PARAM.SFO**, **Informacje o pakiecie** i **Przeglądarka FTP**: zobacz [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md).
