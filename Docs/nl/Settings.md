<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Instellingen

Wijzigingen gelden meteen en worden direct opgeslagen.

## Weergave en systeem

| Instelling | Effect |
| --- | --- |
| Taal | 18 talen. “Taal van het systeem” volgt je computer. De wijziging geldt meteen, actieve taken gaan door |
| Thema | Middernacht, Grafiet, Diepblauw of Licht |
| Licht thema gebruiken als het systeem op licht is ingesteld | Volgt de lichte en donkere modus van het systeem |
| .pkg-bestanden openen met PS Multi Tools | Een dubbelklik op een pakket toont de inhoud. Alleen op Windows en Linux, voor de huidige gebruiker |

## Adressen van consoles

Alle tools die verbinding maken met een console, gebruiken deze adressen. Het IP-adres vind je in de netwerkinstellingen van de console.

| Veld | Standaard |
| --- | --- |
| FTP-poort | 21 voor de PS3, 2121 voor PS4 en PS5 |
| Payloadpoort | 9090 voor de PS4, 9021 voor de PS5 |
| FTP-gebruiker en -wachtwoord | `anonymous` |

In [Console verbinden](Connect-a-console.md) lees je welke services de console nodig heeft.

## Downloads

| Instelling | Effect |
| --- | --- |
| Downloadmap | Waar bestanden worden opgeslagen. Met “Standaard herstellen” wordt dat weer de map Downloads van het systeem |
| Downloadserver | Eigen adres van de server voor oudere firmware en bestanden zonder officiële pagina. Laat dit leeg om de server van de build te gebruiken |
| Bij het opstarten zoeken naar nieuwe versies van PS Multi Tools | Toont een melding als er een nieuwe versie beschikbaar is. Zonder je bevestiging wordt er niets geïnstalleerd |

## Bibliotheken

| Instelling | Effect |
| --- | --- |
| Muziek van de geselecteerde game afspelen | Start de titelmuziek als je een item selecteert |
| Ontbrekende covers van internet downloaden | Covers komen uit de [repository met covers](https://github.com/SvenGDK/PSMT-Covers) en worden bewaard in de cache |
| Volume | Voor titelmuziek en geluidsbestanden |
| Pictogrammen laden, achtergrondafbeeldingen laden | Schakel ze uit als een PS5-bibliotheek op een traag station staat of een trage verbinding heeft. Beide opties zijn er apart voor back-ups op deze computer en op de console |
| Controleren welke bestanden een back-up bevat | Markeert PS5-back-ups met ontbrekende bestanden |
| Aantal mappen dat tegelijk wordt gelezen | Een hoger aantal is sneller op een SSD en langzamer op een harde schijf |
| usb2 tot en met usb7, ext0 en ext1 doorzoeken | Plaatsen op de console waar de bibliotheek naar back-ups zoekt |

## Opslagruimte

“Tijdelijke bestanden verwijderen” verwijdert covers en andere gegevens die het programma opnieuw kan laden. “Map met instellingen openen” opent de map met `settings.json` en de logboeken.
