<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Biblioteka

Dodaj folder z folderami aplikacji (na przykład `PCSB00360`) lub pakietami. Okładki pochodzą z repozytorium okładek, a tło i muzyka z kopii gry.

Duży przycisk uruchamia grę w emulatorze Vita3K. Program zmienisz na stronie **Emulatory**.

## Narzędzia

### Wypakowywanie pakietów PS Vita

Rozpakowuje pakiet za pomocą programu pkg2zip. Aby gra PS Vita działała, potrzebny jest jej klucz zRIF. Wpisujesz go samodzielnie, PS Multi Tools nie wyszukuje kluczy. Pakiety z grami PSP, grami PS1 i motywami nie potrzebują klucza.

### Odszyfrowywanie danych PFS

Odszyfrowuje chronione pliki folderu gry za pomocą programu psvpfsparser. Folder musi zawierać `sce_pfs`. Wpisz klucz zRIF gry, także w przypadku zrzutów NoNpDrm. Bez niego działają tylko foldery z własnym plikiem klucza (`sealedkey`).

psvpfsparser prosi usługę `cma.henkaku.xyz` o klucz, który zależy od plików. Usługa należy do innych osób i może być niedostępna. Program działa w systemach Windows i Linux.

### Pliki zasobów (RCO)

Pokazuje i zapisuje grafiki, dźwięki i teksty z plików RCO, zobacz [PS5](PS5.md#pliki-zasobów-rco).
