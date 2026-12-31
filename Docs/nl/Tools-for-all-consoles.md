<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Tools voor alle consoles

## App voor telefoon en tablet

Installeert PS Multi Tools op je [iPhone of iPad](iOS.md) of je [Android-apparaat](Android.md). Je opent de tool op de startpagina met **App installeren** of via de zoekfunctie.

![De app op een telefoon installeren](../images/install-app.png)

| Apparaat | Wat je nodig hebt |
| --- | --- |
| iPhone en iPad | Een kabel en een Apple Account, een gratis account is genoeg. [Installatie](Installation.md#installeren-met-ps-multi-tools) beschrijft elke stap |
| Android met kabel | USB-foutopsporing: open **Instellingen > Over de telefoon** en tik zeven keer op het build-nummer. Apparaten van Samsung tonen het onder **Software-informatie**. Schakel daarna in de ontwikkelaarsopties **USB-foutopsporing** in, sluit het apparaat aan en geef deze computer op het apparaat toegang |
| Android zonder kabel | De camera: scan de QR-code op de pagina. De browser van het apparaat downloadt de app van GitHub |

Voor Android-apparaten met een kabel gebruikt PS Multi Tools het programma `adb` van Google. Staat het niet op je computer, dan downloadt de pagina het van Google nadat je akkoord bent gegaan.

De pagina installeert altijd de nieuwste versie. Met **Bestand kiezen** installeer je een `.ipa`- of `.apk`-bestand van je computer. Je instellingen blijven behouden als je een nieuwe versie over de oude heen installeert.

Een iPhone of iPad start alleen ondertekende apps. PS Multi Tools ondertekent de app met een certificaat dat Apple voor jouw account maakt. Deze servers zijn daarbij betrokken:

| Server | Ontvangt |
| --- | --- |
| Apple | Je account, een bewijs dat je het wachtwoord kent, en de identificatiecode en de naam van je apparaat. Apple maakt in je account één certificaat en één app-ID aan |
| Een server die door vrijwilligers wordt beheerd, bijvoorbeeld ani.iloader.app of ani.sidestore.io | Een willekeurig getal voor deze computer. De server berekent de codes die een Mac bij het inloggen zou meesturen. De server krijgt je account en je wachtwoord niet |

De inlogsessie blijft op je computer bewaard, dus voor de volgende installatie heb je geen wachtwoord nodig. **Uitloggen** verwijdert de sessie. Als je dat wilt, worden daarbij ook het certificaat en de app-ID uit je account verwijderd. De app op je apparaten start dan niet meer.

## Pakketinfo

Opent pakketten van PS3, PS4, PS5, PSP en PS Vita, `EBOOT.PBP`, `PARAM.SFO` en mappen met games.

| Tabblad | Inhoud |
| --- | --- |
| Details | Titel, ID's, versies, vereiste firmware, type, regio, grootte, talen. Elke waarde kun je kopiëren |
| Bestanden | Alle bestanden van het pakket met hun grootte. Je kunt losse bestanden of alle bestanden opslaan |
| PARAM.SFO of param.json | Alle parameters. Je kunt ze opslaan of in de editor openen |
| Afbeeldingen | Pictogram en achtergronden, op te slaan als PNG |
| Trofeeën | Trofeeën met hun afbeeldingen, als het pakket die bevat |
| Wijzigingen | Tekst over de wijzigingen van een update (PS4) |
| Checksums | CRC-32, MD5, SHA-1 en SHA-256, en een veld om ze met een bekende waarde te vergelijken |

**Openen met** geeft het bestand door aan de andere tools voor deze console.

Sommige inhoud blijft gesloten: voor bestanden uit PS Vita-pakketten is de licentie van de game nodig, en namen van PS4-trofeeën zijn versleuteld.

## PARAM.SFO-editor

Maakt en bewerkt PARAM.SFO-bestanden van PS3, PS4, PSP en PS Vita.

1. Open een bestand of kies een type onder **Nieuw**.
2. **Formulier** toont de bekende parameters met hun betekenis. Met een kruisje verwijder je een parameter uit het bestand. Als je een waarde typt, wordt de parameter toegevoegd.
3. **Alle parameters** toont alles in het bestand als tabel, met type en veldgrootte.
4. **Opslaan** vervangt het bestand, **Opslaan als** maakt een nieuw bestand.

Een getal achter een veld geeft aan hoeveel bytes ervan in gebruik zijn. De editor waarschuwt voor waarden die de console niet accepteert. Parameters die de editor niet kent, blijven ongewijzigd in het bestand staan.

## FTP-browser

Toont de bestanden van deze computer en van de console naast elkaar.

1. Kies PS3, PS4 of PS5, controleer het adres en klik op **Verbinden**.
2. Selecteer bestanden of mappen en klik op **Uploaden** of **Downloaden**. Je kunt bestanden ook vanaf het bureaublad slepen.
3. Met de knoppen boven de lijsten maak je mappen, hernoem je en verwijder je. Verwijderen moet je eerst bevestigen. De vraag noemt de namen van de bestanden.

Als een map al bestaat, kies je tussen samenvoegen, vervangen en annuleren.

Het menu rechts bevat meer opdrachten. Op de PS4 en PS5 is **Systeemmappen beschrijfbaar maken** nodig voordat je bestanden in systeemmappen kunt wijzigen. Verkeerde wijzigingen in die mappen kunnen de console onbruikbaar maken. Bewaar daarom een kopie van elk bestand dat je vervangt.

## Consoles zoeken

Zoekt in je netwerk naar een PS3, PS4 of PS5 en slaat het adres op voor alle tools. Elk adresveld heeft dezelfde zoekfunctie achter de knop met de schotelantenne.

- PS4 en PS5 antwoorden met hun naam en systeemsoftware, ook in de rustmodus.
- Een PS3 wordt herkend aan de webinterface of de FTP-server van webMAN MOD.
- Een apparaat dat alleen open poorten heeft, verschijnt als onbekend. Je kiest dan zelf welke console het is.

## Screenshots en video's

Kopieert de screenshots en video's van een PS4 of PS5 naar deze computer. De console heeft een FTP-server nodig, bijvoorbeeld GoldHEN, etaHEN of ftpsrv. De bestanden op de console blijven ongewijzigd.

1. Kies de console en klik op **Lijst lezen**.
2. Kies een game, of de bestanden die je wilt hebben.
3. Klik op **Kopiëren**.

Elke game krijgt een eigen map in `Captures`. De tool slaat bestanden over die daar al staan. Je kunt het kopiëren dus na elke sessie herhalen.

De PS5 slaat HDR-screenshots op als JPEG XR (`.jxr`). PS Multi Tools toont ze en slaat ze op als JPG. Schakel **HDR-screenshots als JPG opslaan** uit om de originele bestanden te behouden.

## Back-ups hernoemen

Geeft back-ups namen volgens één patroon, bijvoorbeeld `Title [BLES01234]`.

1. Kies een map. De tool vindt mappen, pakketten en disc-images, als je wilt ook in alle submappen.
2. Kies een patroon of schrijf er zelf een. Met de knoppen voeg je de velden in:

| Veld | Inhoud |
| --- | --- |
| `{Title}` | Titel van de game |
| `{Id}` | Titel-ID |
| `{Region}` | Regio in het Engels: Europe, USA, Japan, Asia, Korea of China |
| `{Version}` | Versie van de game |
| `{Type}` | Game, Update of Add-on |
| `{Console}` | PS3, PS4 enzovoort |
| `{ContentId}` | Content-ID van een pakket |
| `{Firmware}` | Laagste firmware |
| `{Redump}` | Naam van de disc in de Redump-database, voor PS3-images |
| `{Name}` | De huidige naam |

3. De lijst toont elke nieuwe naam voordat er iets verandert. Namen die al bestaan, worden gemarkeerd en overgeslagen.
4. Klik op **Hernoemen**.

Met **Ook covers en sleutels hernoemen** krijgen ook de bestanden met dezelfde naam de nieuwe naam. CUE-bestanden worden aangepast, zodat ze hun BIN-bestanden blijven vinden. **Laatste actie ongedaan maken** geeft alle items hun oude naam terug, ook nadat je het programma opnieuw hebt gestart.

## Discs branden

Brandt ISO-images op cd's, dvd's en blu-raydiscs.

1. Plaats een lege of herschrijfbare disc en kies het station.
2. Kies het image. De pagina toont of het op de disc past.
3. Klik op **Disc branden**.

| Optie | Betekenis |
| --- | --- |
| Disc na het branden controleren | Leest de disc opnieuw en vergelijkt die met het image. Dit duurt ongeveer even lang als het branden |
| Disc afsluiten | Er kan later niets meer worden toegevoegd. Afgesloten discs werken in meer afspeelapparaten en consoles |
| Snelheid | Een lagere snelheid helpt als discs slecht worden gelezen |

Herschrijfbare discs met inhoud worden na je bevestiging gewist. Met **Disc wissen** wis je alleen de disc.

Windows en macOS branden met hun eigen functies. Op Linux en FreeBSD is het pakket `xorriso` nodig.

## PS Classics-pakketten

Maakt een pakket voor de PS4 of PS5 van een eigen PS1-, PS2- of PSP-game. Het pakket bevat een emulator, die geen deel uitmaakt van de broncode. De pagina noemt de map waar die in hoort: `Tools/PS4/emus`.

1. Kies de console van de game en voeg de discs in de juiste volgorde toe.
2. Titel en titel-ID komen van de disc. Wijzig ze als dat nodig is. Twee pakketten met dezelfde titel-ID vervangen elkaar op de console.
3. Kies pictogram en achtergrond, of behoud de afbeeldingen van de emulator.
4. Wijzig de instellingen van de emulator alleen als de game dat nodig heeft. Voor veel PS2-games biedt de pagina instellingen uit een database aan.
5. Kies een uitvoermap en klik op **Pakket maken**.

De console moet fake pakketten accepteren, bijvoorbeeld met GoldHEN op de PS4.

| Optie | Bedoeld voor |
| --- | --- |
| Pakket comprimeren | Een kleiner pakket. Schakel dit uit als de game niet start |
| LibCrypt-waarde (PS1) | Europese PS1-games met deze kopieerbeveiliging. Bekende waarden worden automatisch ingevuld |
| Geheugenkaart (PS2) | Je eigen opgeslagen games op de geheugenkaarten van de game |
| Breedbeeldpatch (PS2) | Beeld in 16:9 voor games met een patch in de database |
| EBOOT.BIN ontsleutelen (PSP) | De meeste PSP-games. De emulator start alleen programma's die niet versleuteld zijn |

## Emulators

Toont de emulators voor elke console en het programma dat ervoor wordt gebruikt. PS Multi Tools vindt geïnstalleerde emulators automatisch, net als die uit het [archief met emulators](Installation.md#emulators). Met **Programma kiezen** stel je een ander programma in.

Sommige emulators hebben bestanden van je eigen console nodig voordat ze games starten. **BIOS-bestand toevoegen** kopieert een PS1- of PS2-BIOS naar de juiste map. De firmware van de PS3 en PS Vita wordt geïnstalleerd als je voor het eerst een game start.
