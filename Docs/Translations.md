# Translations

PS Multi Tools speaks 18 languages: Arabic, Chinese (simplified and traditional), Dutch, English, French, German, Italian, Japanese, Korean, Persian, Polish, Portuguese (Brazil and Portugal), Russian, Spanish (Spain and Latin America) and Turkish.

It starts in the language of your system, or in English when the system has another one. You choose a language in the [Settings](Settings.md). The guides and the website [psmulti.tools](https://psmulti.tools) have the same languages.

## Correct a translation

The texts are in the folder `Translations`, one file per language, for example `de.po` for German. You can change them on GitHub or with a program for such files, for example [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Line | Meaning |
| --- | --- |
| `#.` | Explanation of the text or of its values |
| `#:` | Place in the source code. For a text of several programs it is the place in the desktop program |
| `msgctxt` | Tells which meaning of a word is meant |
| `msgid` | The English text. Do not change it |
| `msgstr` | The translation |

- `{0}`, `{1}` and so on stand for names and numbers. Every one of them has to be in the translation, in any order.
- `\n` is a line break. Keep it at its place.
- Texts with a number have several forms, `msgstr[0]`, `msgstr[1]` and so on. The start of the file says which form belongs to which number.
- Names of programs, files and formats stay as they are.
- The files for Latin America (`es-419.po`) and Portugal (`pt-PT.po`) only have the texts that differ from Spain and Brazil.

An empty `msgstr` shows the English text. Send your changes as a pull request, or describe the mistake in an [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

The texts of the website are in `www/src/texts`.

### Guides

The texts of the guides are in the folder `Translations/Guides`, for example `Translations/Guides/de.po` for German. The translated guides in `Docs/de`, `Docs/es` and so on are created from these files, so change nothing there.

- Links such as `[Settings](Settings.md)` keep their address. Only the words in the square brackets change.
- `**Send packages**` is a button or page of the program. Use the word that the program shows in your language.
- Everything between backticks stays as it is, for example `param.json`.

## For developers

The source code has the English texts. `T("Open folder")` translates a text, `T($"{name} is saved.")` a text with values and `T(count, $"{count} file", $"{count} files")` one with a number. Views use `{lang:T 'Open folder'}`. An explanation helps with words that have several meanings: `T("Free", "space on a drive")`.

The apps for Android and iOS use the same files. In their source code the texts look like this: `t("Open folder")`, `t("{0} is saved.", name)` and `t(count, "{0} file", "{0} files", count)`. Translators work on a text of all programs only once, so use the same words. The texts that iOS itself shows, for example when it asks for a permission, are in `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

After changes run:

```
dotnet run --project Build/Translations
```

It writes new texts into all files, removes old ones and keeps the translations. It also writes the translated guides and the texts for the program menu of Linux and for macOS. With `-- check` it only reports what is missing. The release script runs this check and stops when a translation is missing.

### Add a language

1. Add it to the list in `PSMultiTools.Core/Languages/Language.cs`, with its rule for numbers. The apps have the same list in `Language.kt` and `Language.swift`. Android also needs it in `res/xml/languages.xml` and iOS in `Info.plist`.
2. Run the command above. It creates the new files in `Translations` and `Translations/Guides`.
3. Translate them.
4. Languages with other letters may need a font in `PSMultiTools/Languages/AppLanguage.cs`.
5. Run `dotnet run --project Build/Website` and add the texts of the website, see `www/README.md`.
6. Add the language to the list in `README.md`.
