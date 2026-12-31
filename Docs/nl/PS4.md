<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Bibliotheek

Voeg een map met pakketten (`.pkg`) of uitgepakte apps toe. De filters scheiden games, updates en add-ons.

- De grote knop pakt het pakket uit, of speelt een uitgepakte game met een emulator.
- **Store-gegevens** toont de pagina in de PlayStation Store.
- **Meer acties** bevat de pakketinfo, de PARAM.SFO-editor, kopiëren, hernoemen en de andere functies voor het item.
- De titelmuziek van de geselecteerde game wordt afgespeeld, als die er is.

## Tools

### PS4-pakketten uitpakken

Pakt de bestanden van fake pakketten uit. Voor een retailpakket heb je de toegangscode van 32 tekens nodig waarmee het is gemaakt. Zonder doelmap komen de bestanden in een map naast het pakket.

| Mapindeling | Resultaat |
| --- | --- |
| Eén map | De bestanden zoals de PS4 ze gebruikt, met `sce_sys` erin. Emulators en de bibliotheek kunnen deze map lezen |
| Image0 en Sc0 | Programmabestanden en systeembestanden in aparte mappen, zoals de tool van Sony ze schrijft |

### PS Classics-pakketten

Maakt een pakket van een eigen PS1-, PS2- of PSP-game. Zie [Tools voor alle consoles](Tools-for-all-consoles.md#ps-classics-pakketten).

### PPPwn

Start de netwerkexploit PPPwn voor firmware 7.50 tot en met 11.00.

1. Verbind de PS4 via een netwerkkabel met deze computer, rechtstreeks of via een switch.
2. Kies de ethernetadapter en de firmware van de PS4.
3. Klik op **PPPwn starten**.
4. Open op de PS4 Instellingen > Netwerk > Internetverbinding instellen > Een LAN-kabel gebruiken > Aangepast > PPPoE. Voer een willekeurige gebruikersnaam en een willekeurig wachtwoord in en test de verbinding.

Op Windows is het stuurprogramma [Npcap](https://npcap.com/#download) nodig. Als het ontbreekt, opent de pagina de download. Start PS Multi Tools op Linux en macOS voor deze functie met administratorrechten. Op FreeBSD werkt de functie niet.

Schakel **Herhalen totdat het lukt** in als de eerste pogingen mislukken. Bij de eerste start moet GoldHEN op een USB-station staan. Met de knoppen onder aan de pagina kopieer of download je GoldHEN.

### USB-station beschrijven

Schrijft een image zoals `exfathax.img` naar een USB-station en vergelijkt het resultaat met het image.

- Alleen verwisselbare USB-stations worden getoond. Harde schijven, SSD's en de schijf van het actieve systeem staan nooit in de lijst.
- Alles op het station wordt gewist. De vraag noemt het station en de grootte ervan.
- Als het schrijven begint, wordt om administratorrechten gevraagd.

### PUP-bestanden uitpakken

Splitst een ontsleuteld updatebestand (`.PUP.dec` of `.PUP`) van de PS4 of PS5 in de afzonderlijke delen. Het bestand moet eerst op een console worden ontsleuteld.

### Store-gegevens

Toont titel, beschrijving, prijs en afbeelding van een product op basis van de content-ID. Kies de Store van de regio waar het product bij hoort.

## Console

Het tabblad **Console** bevat [PKG's verzenden](PS5.md#pkgs-verzenden), [Payloads verzenden](PS5.md#payloads-verzenden), de [FTP-browser](Tools-for-all-consoles.md#ftp-browser) en [Screenshots en video's](Tools-for-all-consoles.md#screenshots-en-videos). GoldHEN levert de services voor al deze tools, zie [Console verbinden](Connect-a-console.md).
