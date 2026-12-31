<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Bibliotheek

Voeg een map met disc-images (`.iso`, `.cso`, `.zso`), uitgepakte discs, homebrew (`EBOOT.PBP`) of pakketten toe. De bibliotheek toont pictogram, achtergrond, muziek, versie en de vereiste firmware.

De grote knop speelt de game met een emulator. De eerste keer kies je het programma, meestal PPSSPP. Later kun je dat wijzigen op de pagina **Emulators**.

## Tools

### CSO-converter

Comprimeert disc-images en pakt ze weer uit.

| Optie | Betekenis |
| --- | --- |
| CSO | Werkt met elke custom firmware en emulator |
| ZSO | Laadt sneller, heeft nieuwere custom firmware of PPSSPP nodig |
| Compressieniveau | 1 is snel, 9 geeft het kleinste bestand |
| Blokgrootte | 2 KB werkt overal. Grotere blokken geven kleinere bestanden, maar niet elk programma kan ze lezen |

Uitpakken kan met CSO, ZSO en DAX.

### PBP in- en uitpakken

- **PBP uitpakken** slaat de delen van een `EBOOT.PBP` op: PARAM.SFO, pictogram, achtergrond, geluid en programmagegevens.
- **PBP maken** maakt een PBP-bestand van losse bestanden. Alleen PARAM.SFO is nodig, lege velden worden weggelaten.

### PBP- en ISO-converter

Verpakt een disc-image in een ondertekende `EBOOT.PBP` en haalt het image weer uit zo'n bestand. De conversie gebruikt het programma IsoPbpConverter en werkt alleen op Windows.
