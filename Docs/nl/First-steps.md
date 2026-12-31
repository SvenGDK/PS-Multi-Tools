<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Eerste stappen

## Het venster

- **Zijbalk**: Start, Activiteit, één item per console, Instellingen en Over.
- **Consolepagina**: elke console heeft dezelfde tabbladen.
  - **Bibliotheek** toont je back-ups. De PSX heeft in plaats daarvan **Projecten**.
  - **Tools** toont alle tools voor deze console, gesorteerd op doel.
  - **Downloads** toont homebrew, payloads, firmware en meer.
  - **Console** bevat het adres van de console en de tools die er verbinding mee maken.
  - **Handleidingen** bevat links naar exploits, webhosts en DNS-servers.
- **Terug**: de knop linksboven in een tool, of Alt+Pijl-links. Een tool onthoudt de ingevoerde waarden totdat je het programma sluit.

Deze pagina beschrijft het programma voor computers. De apps hebben hun eigen pagina's: [Android](Android.md), [iPhone en iPad](iOS.md).

## Bestand openen

Sleep een bestand of map naar een willekeurige plek in het venster, of kies het op de startpagina. Het programma herkent het aan de inhoud en opent de passende tool. Als er meerdere tools passen, kies je er een.

| Bestand | Opent |
| --- | --- |
| PKG | Pakketinfo, uitpakken, samenvoegen |
| ISO, BIN/CUE, CSO | Tools voor disc-images |
| PARAM.SFO | PARAM.SFO-editor |
| param.json, manifest.json | PS5-editors |
| PBP | PBP-tools |
| RCO | RCO-bestanden uitpakken |
| ELF, BIN, JAR, JS | Payloads verzenden |
| PUP | Firmware uitpakken |
| BPS | BPS-patcher |
| Map van een game | De tools voor deze console |

Je kunt een bestand ook naar het pictogram van het programma slepen, of het programma starten met een pad als argument.

## Zoeken

Met Ctrl+K, op macOS met Cmd+K, open je de zoekfunctie. Die vindt tools, downloads en consoles op naam, bijvoorbeeld “webman”, “iso” of “kstuff”. Kies met de pijltoetsen, open met Enter en sluit met Esc.

## Bibliotheken

1. Open een console en klik op **Map toevoegen**. Het programma doorzoekt alle submappen en onthoudt de map voor de volgende keer.
2. Selecteer een item om de details te zien. De grote knop is de meestgebruikte actie. De andere acties staan onder **Meer acties** en in het contextmenu.
3. De filterknoppen tonen games, updates en andere groepen. Met het veld rechtsboven filter je op titel of ID.
4. De knop naast “Map toevoegen” toont de mappen van de bibliotheek. Daar kun je ze opnieuw lezen of verwijderen, alle covers als afbeeldingen opslaan of de lijst als tabel opslaan.

In je mappen verandert niets totdat je een actie kiest die dat aangeeft. Als je een map uit de bibliotheek verwijdert, worden er geen bestanden verwijderd.

webMAN MOD op de PS3 toont covers die naast een back-up staan en dezelfde naam hebben, bijvoorbeeld `Game.iso` en `Game.jpg`. Met “Covers opslaan” maak je ze.

## Taken

Elke tool toont op de pagina de voortgang, een logboek en een knop om te annuleren. **Activiteit** toont alle taken en downloads van de sessie. Je kunt een pagina verlaten terwijl de taak nog actief is. Een melding laat zien wanneer de taak klaar is.

Een bestand krijgt pas zijn definitieve naam als het volledig is. Geannuleerde taken laten geen onvolledige bestanden achter.

## Sneltoetsen

| Windows, Linux, FreeBSD | macOS | Actie |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Zoeken |
| Alt+Pijl-links | Cmd+[ | Terug |
| Ctrl+Enter | Cmd+Enter | Tool starten |
| Ctrl+S | Cmd+S | Opslaan, in de editors |
| Delete | Cmd+Backspace | Geselecteerde bestanden op de console of geheugenkaart verwijderen |
| | Cmd+, | Instellingen |
| Esc | Esc | Dialoogvenster of zoekfunctie sluiten |
