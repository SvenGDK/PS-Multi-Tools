<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Pierwsze kroki

## Okno

- **Pasek boczny**: Strona główna, Aktywność, po jednej pozycji dla każdej konsoli, Ustawienia i O programie.
- **Strona konsoli**: każda konsola ma te same karty.
  - **Biblioteka** pokazuje twoje kopie gier. PSX ma zamiast niej **Projekty**.
  - **Narzędzia** pokazują wszystkie narzędzia dla tej konsoli, uporządkowane według przeznaczenia.
  - **Pobieranie** zawiera homebrew, payloady, firmware i inne pliki.
  - **Konsola** zawiera adres konsoli i narzędzia, które się z nią łączą.
  - **Poradniki** zawierają łącza do exploitów, hostów WWW i serwerów DNS.
- **Wstecz**: przycisk w lewym górnym rogu narzędzia lub Alt+strzałka w lewo. Narzędzie zachowuje swoje wartości, dopóki nie zamkniesz programu.

Ta strona opisuje program na komputer. Aplikacje mają własne strony: [Android](Android.md), [iPhone i iPad](iOS.md).

## Otwieranie pliku

Upuść plik lub folder w dowolnym miejscu okna albo wybierz go na stronie głównej. Program rozpoznaje go po zawartości i otwiera pasujące narzędzie. Gdy pasuje kilka narzędzi, wybierasz jedno z nich.

| Plik | Otwiera |
| --- | --- |
| PKG | Informacje o pakiecie, wypakowywanie, scalanie |
| ISO, BIN/CUE, CSO | Narzędzia do obrazów płyt |
| PARAM.SFO | Edytor PARAM.SFO |
| param.json, manifest.json | Edytory PS5 |
| PBP | Narzędzia PBP |
| RCO | Wypakowywanie RCO |
| ELF, BIN, JAR, JS | Wysyłanie payloadów |
| PUP | Rozpakowywanie firmware'u |
| BPS | Łatanie BPS |
| Folder gry | Narzędzia dla tej konsoli |

Możesz też upuścić plik na ikonę programu lub uruchomić program ze ścieżką jako argumentem.

## Wyszukiwanie

Ctrl+K, a w macOS Cmd+K, otwiera wyszukiwanie. Znajduje ono narzędzia, pliki do pobrania i konsole po nazwie, na przykład „webman”, „iso” lub „kstuff”. Klawisze strzałek wybierają, Enter otwiera, Esc zamyka.

## Biblioteki

1. Otwórz konsolę i naciśnij **Dodaj folder**. Program przeszukuje wszystkie podfoldery i zapamiętuje folder na następne uruchomienie.
2. Zaznacz pozycję, aby zobaczyć jej szczegóły. Duży przycisk to najczęstsza akcja, a pozostałe są w menu **Więcej akcji** i w menu kontekstowym.
3. Przyciski filtra pokazują gry, aktualizacje i inne grupy. Pole w prawym górnym rogu filtruje według tytułu lub ID.
4. Przycisk obok „Dodaj folder” pokazuje foldery biblioteki. Możesz je tam ponownie odczytać lub usunąć, a także zapisać wszystkie okładki jako grafiki lub listę jako tabelę.

Nic w twoich folderach się nie zmienia, dopóki nie wybierzesz akcji, która to zapowiada. Usunięcie folderu z biblioteki nie usuwa plików.

webMAN MOD na PS3 pokazuje okładki, które leżą obok kopii gry i mają tę samą nazwę, na przykład `Game.iso` i `Game.jpg`. Tworzy je „Zapisz okładki”.

## Zadania

Każde narzędzie pokazuje na swojej stronie postęp, dziennik i przycisk anulowania. **Aktywność** zawiera wszystkie zadania i pobierane pliki z bieżącej sesji. Możesz opuścić stronę, gdy jej zadanie jeszcze trwa. O jego zakończeniu informuje komunikat.

Plik otrzymuje ostateczną nazwę dopiero wtedy, gdy jest kompletny. Anulowane zadania nie pozostawiają niekompletnych plików.

## Klawiatura

| Windows, Linux, FreeBSD | macOS | Akcja |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Wyszukiwanie |
| Alt+strzałka w lewo | Cmd+[ | Wstecz |
| Ctrl+Enter | Cmd+Enter | Uruchomienie narzędzia |
| Ctrl+S | Cmd+S | Zapisanie, w edytorach |
| Delete | Cmd+Backspace | Usunięcie zaznaczonych plików na konsoli lub karcie pamięci |
| | Cmd+, | Ustawienia |
| Esc | Esc | Zamknięcie okna dialogowego lub wyszukiwania |
