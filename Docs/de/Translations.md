<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Übersetzungen

PS Multi Tools spricht 18 Sprachen: Arabisch, Chinesisch (vereinfacht und traditionell), Deutsch, Englisch, Französisch, Italienisch, Japanisch, Koreanisch, Niederländisch, Persisch, Polnisch, Portugiesisch (Brasilien und Portugal), Russisch, Spanisch (Spanien und Lateinamerika) und Türkisch.

Es startet in der Sprache deines Systems oder auf Englisch, wenn das System eine andere hat. Die Sprache wählst du in den [Einstellungen](Settings.md). Die Anleitungen und die Website [psmulti.tools](https://psmulti.tools) gibt es in denselben Sprachen.

## Übersetzung korrigieren

Die Texte liegen im Ordner `Translations`, eine Datei pro Sprache, zum Beispiel `de.po` für Deutsch. Du kannst sie auf GitHub oder mit einem Programm für solche Dateien ändern, zum Beispiel mit [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Zeile | Bedeutung |
| --- | --- |
| `#.` | Erklärung zum Text oder zu seinen Werten |
| `#:` | Stelle im Quellcode. Bei einem Text aus mehreren Programmen ist es die Stelle im Desktop-Programm |
| `msgctxt` | Sagt, welche Bedeutung eines Worts gemeint ist |
| `msgid` | Der englische Text. Ändere ihn nicht |
| `msgstr` | Die Übersetzung |

- `{0}`, `{1}` und so weiter stehen für Namen und Zahlen. Jeder dieser Platzhalter muss in der Übersetzung vorkommen, in beliebiger Reihenfolge.
- `\n` ist ein Zeilenumbruch. Lass ihn an seiner Stelle.
- Texte mit einer Zahl haben mehrere Formen, `msgstr[0]`, `msgstr[1]` und so weiter. Am Anfang der Datei steht, welche Form zu welcher Zahl gehört.
- Namen von Programmen, Dateien und Formaten bleiben, wie sie sind.
- Die Dateien für Lateinamerika (`es-419.po`) und Portugal (`pt-PT.po`) enthalten nur die Texte, die sich von Spanien und Brasilien unterscheiden.

Bei einem leeren `msgstr` erscheint der englische Text. Schicke deine Änderungen als Pull Request oder beschreibe den Fehler in einem [Issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

Die Texte der Website liegen in `www/src/texts`.

### Anleitungen

Die Texte der Anleitungen liegen im Ordner `Translations/Guides`, zum Beispiel `Translations/Guides/de.po` für Deutsch. Die übersetzten Anleitungen in `Docs/de`, `Docs/es` und so weiter werden aus diesen Dateien erstellt. Ändere dort also nichts.

- Links wie `[Settings](Settings.md)` behalten ihre Adresse. Nur die Wörter in den eckigen Klammern ändern sich.
- `**Send packages**` ist ein Button oder eine Seite des Programms. Verwende das Wort, das im Programm in deiner Sprache steht.
- Alles zwischen Backticks bleibt, wie es ist, zum Beispiel `param.json`.

## Für Entwickler

Im Quellcode stehen die englischen Texte. `T("Open folder")` übersetzt einen Text, `T($"{name} is saved.")` einen Text mit Werten und `T(count, $"{count} file", $"{count} files")` einen mit einer Zahl. Views verwenden `{lang:T 'Open folder'}`. Bei Wörtern mit mehreren Bedeutungen hilft eine Erklärung: `T("Free", "space on a drive")`.

Die Apps für Android und iOS verwenden dieselben Dateien. In ihrem Quellcode sehen die Texte so aus: `t("Open folder")`, `t("{0} is saved.", name)` und `t(count, "{0} file", "{0} files", count)`. Übersetzer bearbeiten einen Text für alle Programme nur einmal. Verwende deshalb dieselben Wörter. Die Texte, die iOS selbst zeigt, zum Beispiel bei der Frage nach einer Berechtigung, stehen in `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Führe nach Änderungen diesen Befehl aus:

```
dotnet run --project Build/Translations
```

Er schreibt neue Texte in alle Dateien, entfernt alte und behält die Übersetzungen. Er schreibt auch die übersetzten Anleitungen und die Texte für das Anwendungsmenü von Linux und für macOS. Mit `-- check` meldet er nur, was fehlt. Das Release-Skript führt diese Prüfung aus und bricht ab, wenn eine Übersetzung fehlt.

### Sprache hinzufügen

1. Trage sie mit ihrer Regel für Zahlen in die Liste in `PSMultiTools.Core/Languages/Language.cs` ein. Die Apps haben dieselbe Liste in `Language.kt` und `Language.swift`. Android braucht sie auch in `res/xml/languages.xml` und iOS in `Info.plist`.
2. Führe den Befehl von oben aus. Er erstellt die neuen Dateien in `Translations` und `Translations/Guides`.
3. Übersetze sie.
4. Sprachen mit anderen Schriftzeichen brauchen möglicherweise eine Schriftart in `PSMultiTools/Languages/AppLanguage.cs`.
5. Führe `dotnet run --project Build/Website` aus und füge die Texte der Website hinzu, siehe `www/README.md`.
6. Trage die Sprache in die Liste in `README.md` ein.
