<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Tłumaczenia

PS Multi Tools jest dostępny w 18 językach: angielskim, arabskim, chińskim (uproszczonym i tradycyjnym), francuskim, hiszpańskim (Hiszpania i Ameryka Łacińska), japońskim, koreańskim, niderlandzkim, niemieckim, perskim, polskim, portugalskim (Brazylia i Portugalia), rosyjskim, tureckim i włoskim.

Uruchamia się w języku twojego systemu albo po angielsku, jeśli system używa innego języka. Język wybierzesz w [Ustawieniach](Settings.md). Poradniki i strona internetowa [psmulti.tools](https://psmulti.tools) są dostępne w tych samych językach.

## Poprawianie tłumaczenia

Teksty są w folderze `Translations`, po jednym pliku na język, na przykład `de.po` dla niemieckiego. Możesz je zmieniać na GitHubie lub w programie do takich plików, na przykład [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Wiersz | Znaczenie |
| --- | --- |
| `#.` | Objaśnienie tekstu lub jego wartości |
| `#:` | Miejsce w kodzie źródłowym. Dla tekstu używanego w kilku programach jest to miejsce w wersji na komputer |
| `msgctxt` | Określa, o które znaczenie słowa chodzi |
| `msgid` | Angielski tekst. Nie zmieniaj go |
| `msgstr` | Tłumaczenie |

- `{0}`, `{1}` i tak dalej zastępują nazwy i liczby. Każdy z tych symboli musi być w tłumaczeniu, w dowolnej kolejności.
- `\n` to podział wiersza. Pozostaw go na swoim miejscu.
- Teksty z liczbą mają kilka form: `msgstr[0]`, `msgstr[1]` i tak dalej. Początek pliku określa, która forma należy do której liczby.
- Nazwy programów, plików i formatów pozostają bez zmian.
- Pliki dla Ameryki Łacińskiej (`es-419.po`) i Portugalii (`pt-PT.po`) zawierają tylko teksty, które różnią się od tekstów dla Hiszpanii i Brazylii.

Pusty `msgstr` oznacza, że pojawi się angielski tekst. Wyślij swoje zmiany jako pull request lub opisz błąd w [zgłoszeniu](https://github.com/SvenGDK/PS-Multi-Tools/issues).

Teksty strony internetowej są w `www/src/texts`.

### Poradniki

Teksty poradników są w folderze `Translations/Guides`, na przykład `Translations/Guides/de.po` dla niemieckiego. Przetłumaczone poradniki w `Docs/de`, `Docs/es` i tak dalej powstają z tych plików, więc niczego tam nie zmieniaj.

- Łącza takie jak `[Settings](Settings.md)` zachowują swój adres. Zmieniają się tylko słowa w nawiasach kwadratowych.
- `**Send packages**` to przycisk lub strona programu. Użyj słów, które program pokazuje w twoim języku.
- Wszystko między odwróconymi apostrofami pozostaje bez zmian, na przykład `param.json`.

## Dla deweloperów

Kod źródłowy zawiera angielskie teksty. `T("Open folder")` tłumaczy tekst, `T($"{name} is saved.")` tekst z wartościami, a `T(count, $"{count} file", $"{count} files")` tekst z liczbą. Widoki używają `{lang:T 'Open folder'}`. Przy słowach, które mają kilka znaczeń, pomaga objaśnienie: `T("Free", "space on a drive")`.

Aplikacje na Androida i iOS używają tych samych plików. W ich kodzie źródłowym teksty wyglądają tak: `t("Open folder")`, `t("{0} is saved.", name)` i `t(count, "{0} file", "{0} files", count)`. Tłumacze pracują tylko raz nad tekstem wspólnym dla wszystkich programów, więc używaj tych samych słów. Teksty, które pokazuje sam iOS, na przykład gdy prosi o uprawnienie, są w `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Po zmianach uruchom:

```
dotnet run --project Build/Translations
```

To polecenie dodaje nowe teksty do wszystkich plików, usuwa stare i zachowuje tłumaczenia. Zapisuje też przetłumaczone poradniki oraz teksty dla menu aplikacji systemu Linux i dla macOS. Z `-- check` tylko informuje, czego brakuje. Skrypt wydania wykonuje to sprawdzenie i zatrzymuje się, gdy brakuje tłumaczenia.

### Dodawanie języka

1. Dodaj go do listy w `PSMultiTools.Core/Languages/Language.cs`, razem z jego regułą dla liczb. Aplikacje mają tę samą listę w `Language.kt` i `Language.swift`. Android potrzebuje go też w `res/xml/languages.xml`, a iOS w `Info.plist`.
2. Uruchom powyższe polecenie. Tworzy ono nowe pliki w `Translations` i `Translations/Guides`.
3. Przetłumacz je.
4. Języki z innym pismem mogą potrzebować czcionki w `PSMultiTools/Languages/AppLanguage.cs`.
5. Uruchom `dotnet run --project Build/Website` i dodaj teksty strony internetowej, zobacz `www/README.md`.
6. Dodaj język do listy w `README.md`.
