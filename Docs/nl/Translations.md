<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Vertalingen

PS Multi Tools spreekt 18 talen: Arabisch, Chinees (vereenvoudigd en traditioneel), Duits, Engels, Frans, Italiaans, Japans, Koreaans, Nederlands, Perzisch, Pools, Portugees (Brazilië en Portugal), Russisch, Spaans (Spanje en Latijns-Amerika) en Turks.

Het programma start in de taal van je systeem, of in het Engels als het systeem een andere taal gebruikt. Een taal kies je in de [Instellingen](Settings.md). De handleidingen en de website [psmulti.tools](https://psmulti.tools) zijn er in dezelfde talen.

## Vertaling verbeteren

De teksten staan in de map `Translations`, één bestand per taal, bijvoorbeeld `de.po` voor Duits. Je kunt ze wijzigen op GitHub of met een programma voor zulke bestanden, bijvoorbeeld [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Regel | Betekenis |
| --- | --- |
| `#.` | Uitleg bij de tekst of bij de waarden erin |
| `#:` | Plaats in de broncode. Bij een tekst van meerdere programma's is dat de plaats in het desktopprogramma |
| `msgctxt` | Geeft aan welke betekenis van een woord is bedoeld |
| `msgid` | De Engelse tekst. Wijzig die niet |
| `msgstr` | De vertaling |

- `{0}`, `{1}` enzovoort staan voor namen en getallen. Ze moeten allemaal in de vertaling staan, in willekeurige volgorde.
- `\n` is een regeleinde. Laat het op zijn plaats staan.
- Teksten met een getal hebben meerdere vormen, `msgstr[0]`, `msgstr[1]` enzovoort. Aan het begin van het bestand staat welke vorm bij welk getal hoort.
- Namen van programma's, bestanden en indelingen blijven ongewijzigd.
- De bestanden voor Latijns-Amerika (`es-419.po`) en Portugal (`pt-PT.po`) bevatten alleen de teksten die afwijken van Spanje en Brazilië.

Bij een lege `msgstr` wordt de Engelse tekst getoond. Stuur je wijzigingen als pull request, of beschrijf de fout in een [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

De teksten van de website staan in `www/src/texts`.

### Handleidingen

De teksten van de handleidingen staan in de map `Translations/Guides`, bijvoorbeeld `Translations/Guides/de.po` voor Duits. De vertaalde handleidingen in `Docs/de`, `Docs/es` enzovoort worden van deze bestanden gemaakt. Wijzig daar dus niets.

- Links zoals `[Settings](Settings.md)` houden hun adres. Alleen de woorden tussen de vierkante haken veranderen.
- `**Send packages**` is een knop of pagina van het programma. Gebruik de woorden die het programma in jouw taal toont.
- Alles tussen backticks blijft ongewijzigd, bijvoorbeeld `param.json`.

## Voor ontwikkelaars

De broncode bevat de Engelse teksten. `T("Open folder")` vertaalt een tekst, `T($"{name} is saved.")` een tekst met waarden en `T(count, $"{count} file", $"{count} files")` een tekst met een getal. Views gebruiken `{lang:T 'Open folder'}`. Een toelichting helpt bij woorden met meerdere betekenissen: `T("Free", "space on a drive")`.

De apps voor Android en iOS gebruiken dezelfde bestanden. In hun broncode zien de teksten er zo uit: `t("Open folder")`, `t("{0} is saved.", name)` en `t(count, "{0} file", "{0} files", count)`. Vertalers vertalen een tekst voor alle programma's maar één keer, dus gebruik dezelfde woorden. De teksten die iOS zelf toont, bijvoorbeeld als het om toestemming vraagt, staan in `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Voer na wijzigingen uit:

```
dotnet run --project Build/Translations
```

Deze opdracht schrijft nieuwe teksten naar alle bestanden, verwijdert oude teksten en behoudt de vertalingen. De opdracht schrijft ook de vertaalde handleidingen en de teksten voor het programmamenu van Linux en voor macOS. Met `-- check` wordt alleen gemeld wat er ontbreekt. Het releasescript voert deze controle uit en stopt als er een vertaling ontbreekt.

### Taal toevoegen

1. Voeg de taal toe aan de lijst in `PSMultiTools.Core/Languages/Language.cs`, met de regel voor getallen. De apps hebben dezelfde lijst in `Language.kt` en `Language.swift`. Voor Android moet de taal ook in `res/xml/languages.xml` staan, voor iOS in `Info.plist`.
2. Voer de opdracht hierboven uit. Die maakt de nieuwe bestanden in `Translations` en `Translations/Guides`.
3. Vertaal ze.
4. Talen met een ander schrift hebben mogelijk een lettertype in `PSMultiTools/Languages/AppLanguage.cs` nodig.
5. Voer `dotnet run --project Build/Website` uit en voeg de teksten van de website toe, zie `www/README.md`.
6. Voeg de taal toe aan de lijst in `README.md`.
