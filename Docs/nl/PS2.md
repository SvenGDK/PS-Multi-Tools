<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Bibliotheek

Voeg een map met disc-images toe: ISO, CSO, ZSO of BIN met CUE. Titels komen van de titel-ID op de disc, covers en gamegegevens van psxdatacenter.com.

- De grote knop speelt de game met PCSX2.
- **Naar PS4 of PS5 verzenden** opent “Payloads verzenden” met de game. De console start de game met mast1c0re en de bijbehorende Network Game Loader, zie [PS5](PS5.md#payloads-verzenden).
- **PSX-project maken** maakt de game klaar voor de harde schijf van de PSX DVR.
- Met **Meer acties** comprimeer, converteer en kopieer je de game.

## Tools

### ESR-patcher

ESR start gebrande games op een PS2 zonder modchip. Door de patch leest de console de disc als een dvd-video.

1. Kies de ISO van een dvd-game. Cd-games werken niet met ESR.
2. Klik op **Patch toevoegen**. Schakel **Origineel behouden en een kopie wijzigen** in als het bestand zelf ongewijzigd moet blijven.
3. Brand het image op een DVD-R en start die met ESR op de PS2.

**Patch verwijderen** herstelt het image precies zoals het was.

### KELF-wrapper

Plaatst een PS2-programma (`.elf`) in de container die de harde schijf van de PS2 en het menu van de PSX starten. Kies de console waarvoor het bestand is bedoeld. De PSX en de PS2 zoeken naar de naam `EXECUTE.KELF`.

### PAK-archieven en STAR-pakketten

Beide pagina's werken op dezelfde manier. **Archief openen** toont de bestanden en pakt er één, meerdere of alle uit. **Archief maken** maakt een nieuw archief:

- Een PAK-archief heeft een manifest nodig, een tekstbestand met één regel per bestand. Met **Manifest opslaan** maak je dat voor een bestaand archief.
- Een STAR-pakket heeft `metadata.xml` en `install.txt` in de gekozen map nodig.

### Cheatconverter

Converteert PNACH-cheats van PCSX2 naar de RAW-codes van Open PS2 Loader, en terug. Plak de tekst of open een bestand. Het resultaat verschijnt meteen.

**Naam uit game halen** leest de ID en de checksum uit een disc-image. PCSX2 en Open PS2 Loader vinden een cheatbestand aan de hand van deze naam.

### Geheugenkaarten

Leest en beschrijft PS2-geheugenkaarten. Er zijn twee soorten mogelijk:

| Kaart | Zo werkt het |
| --- | --- |
| Imagebestanden van PCSX2 (`.ps2`), PS3 (`.vm2`) en Open PS2 Loader (`.bin`) | Open ze, of maak een lege kaart met **Nieuw image** |
| Echte kaarten | Hiervoor heb je de geheugenkaartadapter van de PS3 (CECHZM1) en een originele PS2-kaart van 8 MB nodig |

Bij een geopende kaart kun je bestanden en mappen toevoegen en uitpakken, mappen maken, items verwijderen en de kaart formatteren. Met **Kaart > Kaart opslaan als image** maak je een reservekopie van een echte kaart. Doe dat voordat je een kaart wijzigt.

**FreeMcBoot 1.94 installeren** kopieert FreeMcBoot naar de kaart. Dat duurt 4 tot 5 minuten. Koppel de adapter in die tijd niet los.

Op Windows heeft de adapter een stuurprogramma nodig. De pagina biedt het aan als het ontbreekt. Op Linux is een regel nodig die het gebruik van de adapter toestaat. De pagina toont de tekst die je daarvoor kopieert.

Een PS1-kaart in de adapter kun je opslaan als image. PS1-kaarten beschrijven is niet mogelijk.

### Meer tools

- **BIN/CUE-converter** en **POPS-converter**: zie [PS1](PS1.md#tools).
- **CSO-converter**: zie [PSP](PSP.md#cso-converter). Open PS2 Loader leest ZSO-bestanden, maar geen CSO-bestanden.
- **Discs branden**: zie [Tools voor alle consoles](Tools-for-all-consoles.md#discs-branden).
