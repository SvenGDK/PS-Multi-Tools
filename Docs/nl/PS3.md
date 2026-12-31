<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Bibliotheek

Voeg een map met back-ups toe. De bibliotheek vindt:

- disc-images (`.iso`), ook gesplitste (`.iso.0`, `.iso.1`)
- gamemappen met `PS3_GAME`
- pakketten (`.pkg`)
- PS1-, PS2- en PSP-back-ups in de mappen `PSXISO`, `PS2ISO` en `PSPISO`

De details tonen de ID, de versie, de vereiste firmware en of een image versleuteld is.

### Back-ups op de console

**Laden van console** leest de back-ups van de PS3: van de harde schijf, van USB-stations en uit alle netwerkmappen die webMAN MOD gebruikt. De PS3 moet aanstaan en webMAN MOD moet actief zijn. Voer eerst het adres in op de pagina **Console**.

Als er back-ups van beide plekken zijn, verschijnen de filters **Deze computer** en **Op de console**.

### Acties

| Back-up | Acties |
| --- | --- |
| Image of map op deze computer | Spelen met RPCS3, ISO maken of uitpakken, patchen, splitsen, ontsleutelen, naar de PS3 kopiëren |
| Pakket | Uitpakken, details tonen, naar de PS3 kopiëren |
| Back-up op de console | Mounten en spelen, mounten, starten, installeren, naar deze computer kopiëren |

Een ISO-image wordt voor RPCS3 als station gemount, omdat RPCS3 gamemappen leest. RPCS3 heeft de PS3-firmware nodig. Die kies je één keer.

## Tools

### PS3-ISO-tools

| Taak | Functie | Wat je kiest |
| --- | --- | --- |
| Maken | Maakt een image van een gamemap | De map die `PS3_GAME` bevat |
| Uitpakken | Schrijft alle bestanden van een image naar een map | Het ISO-bestand |
| Patchen | Verlaagt de firmware waar de game om vraagt | Het ISO-bestand en de laagste firmware |
| Splitsen | Splitst een image in delen voor FAT32-stations | Het ISO-bestand |
| Samenvoegen | Voegt de delen weer samen | Het deel dat eindigt op `.iso.0` of `.66600` |
| Ontsleutelen | Ontsleutelt een disc-image | Het versleutelde ISO-bestand en de bijbehorende discsleutel |

#### Image ontsleutelen

1. Kies **Ontsleutelen** en het versleutelde ISO-bestand.
2. PS Multi Tools zoekt de discsleutel in `.dkey`- en `.key`-bestanden naast het image en in de lijst `Tools/dkeydb.html`, als die bestaat. Een gevonden sleutel wordt ingevuld.
3. Als er geen sleutel wordt gevonden, voer je de 32 tekens zelf in of kies je het sleutelbestand.
4. Klik op **Ontsleutelen**. Het originele bestand blijft staan, het nieuwe image krijgt een andere naam.

Het programma probeert de sleutel uit voordat het image wordt geschreven. Blijven de gamebestanden onleesbaar, dan meldt het programma dat de sleutel onjuist is en schrijft het niets.

### PS3- en PSP-pakketten uitpakken

Pakt alle bestanden van een pakket uit, ook van homebrewpakketten. Bestanden van games uit de Store blijven versleuteld met hun licentie (EDAT, SDAT).

### Delen met de PS3

Start `ps3netsrv`, zodat de PS3 via het netwerk back-ups vanaf deze computer speelt.

1. Kies een map. De PS3 zoekt back-ups in de submappen `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` en `PSPISO`. **Submappen maken** voegt de ontbrekende mappen toe.
2. Klik op **Delen starten**. Windows vraagt één keer of het programma het netwerk mag gebruiken. Sta dit toe voor privénetwerken.
3. Open op de PS3 de instellingen van webMAN MOD, schakel een netwerkserver in (net0 tot en met net4) en voer het adres en de poort in die op de pagina staan.
4. Laat webMAN MOD naar games zoeken. De back-ups verschijnen in het XMB-menu.

Staan de back-ups op meerdere stations, gebruik dan **Maplijsten voor ps3netsrv** en deel de lijsten in plaats van één map. Op een Mac met een Intel-processor kan maar één map worden gedeeld, omdat er alleen een oudere `ps3netsrv` voor is.

### webMAN MOD

Stuurt opdrachten naar de PS3: discs starten, uitwerpen en ontkoppelen, video opnemen, games zoeken, een webpagina openen, pakketten en thema's installeren, temperaturen tonen, opnieuw opstarten en uitschakelen. Het tabblad **Webinterface** toont de pagina's van webMAN MOD in het programma.

Met **Pakket downloaden** downloadt de PS3 zelf een pakket van een adres. webMAN MOD kapt adressen af bij het teken `&`. Zulke adressen werken niet.

### CoreOS-tools

Werkt met het CoreOS van PS3-firmware: ontsleutelen, uitpakken, inpakken en versleutelen. Gewijzigde firmwarebestanden kunnen een console onbruikbaar maken. Na het versleutelen ontsleutelt PS Multi Tools het nieuwe pakket opnieuw en vergelijkt het. Een beschadigd pakket wordt verwijderd en je krijgt een melding.

### Meer tools

- **PS3-firmware uitpakken** pakt `PS3UPDAT.PUP` uit, met alle archieven erin.
- **PS3- en PSP-resourcebestanden** haalt RCO-bestanden uit elkaar in XML, afbeeldingen en geluiden, en bouwt ze weer op.
- **TAR-archieven repareren** corrigeert de eigenaargegevens in TAR-archieven voor de updater van de PS3.
- **SELF-lezer** toont de header van ondertekende programma's.
- **PARAM.SFO-editor**, **Pakketinfo** en **FTP-browser**: zie [Tools voor alle consoles](Tools-for-all-consoles.md).
