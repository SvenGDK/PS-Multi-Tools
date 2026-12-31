<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Bibliotheek

Voeg een map met disc-images toe: BIN met CUE, ISO en VCD-bestanden voor POPS. Een game met meerdere BIN-bestanden is één item.

- Titel en regio komen van de titel-ID op de disc. De cover en de gamegegevens komen van psxdatacenter.com en worden bewaard voor later.
- De grote knop speelt de game met een emulator. De eerste keer kies je het programma, bijvoorbeeld DuckStation. Later kun je dat wijzigen op de pagina **Emulators**.
- Met **Meer acties** converteer je de game, open je de webpagina ervan, kopieer je de bestanden en maak je een project voor de PSX DVR.
- Als een disc geen titel-ID op de gebruikelijke plek heeft, leest **Hele bestand doorzoeken op de ID** het volledige image.

## Tools

### BIN/CUE-converter

| Taak | Resultaat |
| --- | --- |
| Tracks naar ISO en WAV | Elke track als apart bestand, data als ISO en geluid als WAV |
| Samenvoegen tot één BIN | Eén BIN-bestand met alle tracks en een nieuw CUE-bestand |
| Splitsen in tracks | Eén BIN-bestand per track en een nieuw CUE-bestand |
| TOC maken | Het TOC-bestand dat PS1-pakketten voor de PS4 nodig hebben voor games met muziektracks |

Kies de CUE-bestanden. De BIN-bestanden worden daarmee automatisch gevonden. Een BIN-bestand zonder CUE-bestand telt als één datatrack. Als je geen map kiest, komen nieuwe bestanden naast de bron te staan.

### POPS-converter

Maakt VCD-bestanden, de indeling van de PS1-emulator POPS op de PS2 en de PSX, en zet ze weer om naar BIN en CUE.

| Optie | Bedoeld voor |
| --- | --- |
| Begin van de tracks | Games die muziek te vroeg of te laat afspelen |
| Videomodus wijzigen in NTSC en beeld verschuiven (vmode) | PAL-games met een verschoven of zwart beeld |
| Cheats inschakelen (trainer) | Het verborgen testmenu in drie bekende releases |

POPS op een harde schijf heeft de bestandsnaam `IMAGE0.VCD` nodig. POPStarter accepteert elke naam.

### Meer tools

- **Geheugenkaarten** slaat een PS1-kaart in de geheugenkaartadapter van de PS3 op als image, zie [PS2](PS2.md#geheugenkaarten).
- Met **PS Classics-pakketten** maak je een pakket voor de PS4 of PS5, zie [Tools voor alle consoles](Tools-for-all-consoles.md#ps-classics-pakketten).
- **Discs branden** schrijft een image naar een CD-R, zie [Tools voor alle consoles](Tools-for-all-consoles.md#discs-branden).
