<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Downloads

Op het tabblad **Downloads** van een console staan homebrew, payloads, exploits, firmware en computerprogramma's.

| Kolom | Betekenis |
| --- | --- |
| Naam | Naam, maker en een korte toelichting |
| Categorie | Ook beschikbaar als filterknoppen |
| Versie en bron | GitHub, Sony, RetroArch of Mirror |
| Grootte | Grootte van de bekende versie |
| Pijl | Opent de pagina van het project |

**Downloaden** begint meteen. De voortgang staat op de pagina **Activiteit**. Als een archief klaar is, kun je het via de melding uitpakken.

## Welke versie wordt gedownload

- **GitHub**: het programma vraagt de nieuwste release op die het bestand bevat. Als GitHub niet bereikbaar is, wordt de versie in de lijst gedownload.
- **Sony**: “Nieuwste systeemsoftware” leest de updatelijst die de console zelf ook gebruikt, en downloadt het bestand van Sony.
- **Mirror**: oudere firmware en bestanden zonder officiële pagina komen van de server van de maker.

Downloads gaan na een onderbreking verder als de server dat ondersteunt. Bestanden van GitHub worden gecontroleerd met hun SHA-256-waarde.

## Firmware

Firmwarebestanden hebben op elke server dezelfde naam. Het programma slaat ze op met hun versie, bijvoorbeeld `PS4UPDATE 9.00 recovery.PUP`. Hernoem het bestand voordat je het naar een USB-station kopieert:

| Console | Map op het station | Bestandsnaam |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Als je nieuwere firmware installeert, kun je mogelijk geen homebrew meer starten. Controleer vóór het bijwerken welke firmware je exploit ondersteunt.

## Eigen server

Heb je een eigen mirror met dezelfde mappen, voer het adres ervan dan in de instellingen in, onder **Downloads**.
