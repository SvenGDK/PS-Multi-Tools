<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# iPhone en iPad

PS Multi Tools werkt op iPhone, iPhone Duo en iPad met iOS 17, iPadOS 17 of nieuwer. De app biedt de meeste tools van het desktopprogramma, alle downloads en handleidingen en dezelfde 18 talen. De app staat niet in de App Store. PS Multi Tools op je computer installeert de app met je eigen Apple Account, en [Installatie](Installation.md#iphone-en-ipad) beschrijft elke stap.

![Startpagina, tools en downloads op een iPhone](../images/ios-phone.png)

## Eerste stappen

- **Start** bevat de meestgebruikte acties, de knop voor bestanden, je bibliotheek en de consoles.
- **Tools** toont alles gesorteerd op doel, **Downloads** bevat homebrew, payloads en firmware, en **Activiteit** toont actieve en voltooide taken.
- De pagina van een console bevat het adres, de tools, de downloads en de handleidingen.
- Met de zoekfunctie vind je tools, downloads en consoles, bijvoorbeeld “webman”, “iso” of “kstuff”.
- Houd het pictogram van de app op het beginscherm ingedrukt om **Pakketten verzenden**, **Payloads verzenden**, **Consolebestanden** of **Games delen** meteen te openen.

De hoofdpagina's staan onder aan het scherm, op de iPhone Duo aan de zijkant. Vanaf iPadOS 18 toont een iPad ze bovenaan of in een navigatiekolom. Brede schermen, zoals een iPad of het binnenscherm van de iPhone Duo, gebruiken twee kolommen: links je invoer, rechts de voortgang en de resultaten. Alles wat je hebt getypt, blijft staan als je het apparaat vouwt of draait of een andere pagina opent.

![Startpagina en downloads op het binnenscherm van de iPhone Duo](../images/ios-duo.png)

## Lokaal netwerk toestaan

Als je voor het eerst verbinding maakt met een console, vraagt iOS of de app apparaten in je lokale netwerk mag zoeken. Sta dit toe. Zonder deze toestemming kan de app geen enkele console bereiken.

Je kunt je antwoord later wijzigen in de instellingen van iOS: **Instellingen > Privacy en beveiliging > Lokaal netwerk > PS Multi Tools**.

## Pakketten verzenden

Met [PKG's verzenden](PS5.md#pkgs-verzenden) installeer je games, updates en add-ons op een PS4 of PS5. Het apparaat en de console moeten in hetzelfde netwerk zitten.

1. Start een installatieprogramma op de console, bijvoorbeeld de Remote Package Installer op de PS4 of etaHEN op de PS5. In de [tabel](PS5.md#pkgs-verzenden) staan ze allemaal.
2. Open **Pakketten verzenden** en voer het adres van de console één keer in. De knop met de schotelantenne zoekt het voor je op.
3. Tik op **Bestanden toevoegen** en kies pakketten van het apparaat, een USB-station of de cloud. Je kunt pakketten ook vanuit de Bestanden-app met PS Multi Tools delen.
4. Kies **Verzenden**.

De console downloadt de pakketten van het apparaat. Blijf in het netwerk en houd de app geopend totdat de pagina **Verzonden** toont, want op de achtergrond kan iOS de overdracht pauzeren.

## Bestand openen

| Vanuit | Hoe |
| --- | --- |
| PS Multi Tools | **Bestand openen** of **Map openen** op de startpagina |
| De Bestanden-app of een andere app | **Delen** of **Open in**, daarna **PS Multi Tools** |
| Een tweede venster op het scherm | Sleep de bestanden naar het venster van PS Multi Tools |

De app kijkt naar de inhoud van het bestand en opent de passende tool. Als er meerdere tools passen, kies je er een.

iOS geeft de app alleen de bestanden die je kiest, niet de bestanden ernaast. Kies de hele map als een tool meerdere bestanden nodig heeft of hun namen wijzigt. Een CUE-bestand heeft bijvoorbeeld de bijbehorende BIN-bestanden nodig: kies ze allemaal samen, of open de map waarin ze staan.

## Waar bestanden terechtkomen

- Nieuwe bestanden komen in de Bestanden-app: **Op mijn iPhone > PS Multi Tools**, op een iPad **Op mijn iPad > PS Multi Tools**. Onder **Instellingen > Bestanden** kies je een andere map, bijvoorbeeld op een USB-station, in een gedeelde netwerkmap of in iCloud Drive.
- Bij elk resultaat staan knoppen om de map te openen, het bestand te delen en het met een andere tool te openen.
- De app ziet alleen bestanden en mappen die je kiest. De app onthoudt de mappen van de bibliotheek en van de netwerkserver totdat je ze verwijdert.
- Voordat een tool een bestand vervangt, moet je dat bevestigen.
- iOS verwijdert de map **PS Multi Tools** samen met de app. Verplaats bestanden die je wilt bewaren voordat je de app verwijdert. Bij een nieuwe versie is dat niet nodig: [installeer die over de oude heen](Installation.md#app-vernieuwen-of-bijwerken).

## Bibliotheek

De bibliotheek toont de games, pakketten en disc-images van alle consoles op één plek, met covers, ID's, versies en groottes. Tik op **Map toevoegen** en kies een map op het apparaat, een USB-station of een gedeelde netwerkmap. De app leest ook de submappen.

- Met de knoppen bovenaan filter je op console en groep, met het veld op titel of ID.
- Tik op een cover voor de details en de tools die erbij passen, bijvoorbeeld “PKG's verzenden”.
- Met **Openen met** in de details geef je een PS1-, PS2- of PSP-game door aan een andere app, bijvoorbeeld een emulator.
- PS1- en PS2-games krijgen hun titels uit de bestanden `ps1ids.txt` en `ps2ids.txt`. Als er onder **Instellingen > Titellijsten** geen aantal games bij staat, voeg je daar je eigen bestanden toe. Het volledige desktopprogramma heeft ze in de map `Tools`.

## Taken

Overdrachten, downloads en conversies gaan door als je de pagina verlaat. Wat er gebeurt als je een andere app opent, hangt af van de iOS-versie:

| Versie | Wat er gebeurt |
| --- | --- |
| iOS 26 en nieuwer | De taak gaat door. iOS toont de voortgang en je kunt de taak daar stoppen |
| iOS 17 en 18 | iOS pauzeert de app na ongeveer een halve minuut. De taak gaat verder als je de app weer opent |

De app houdt het scherm aan zolang er een taak actief is, omdat iOS de app pauzeert kort nadat het scherm uitgaat. iOS kan een taak ook pauzeren om energie te besparen. Je krijgt daar een melding van, en de taak gaat verder als je de app opent. Heeft een console of server de verbinding intussen verbroken, tik dan op **Opnieuw proberen**: downloads gaan verder waar ze zijn gestopt.

De app schrijft elke fout in een logbestand. Met **Instellingen > Over PS Multi Tools > Logbestanden** deel je het om een [probleem te melden](Troubleshooting.md#probleem-melden).

## Tools

De links leiden naar de beschrijving van elke tool. De stappen zijn dezelfde als op een computer. Voor WebM-video's, bijvoorbeeld opnamen van de PS5, is iOS 17.4 of nieuwer nodig.

### Verbinding met console

| Tool | Consoles | Functie |
| --- | --- | --- |
| [Consoles zoeken](Tools-for-all-consoles.md#consoles-zoeken) | PS3, PS4, PS5 | Doorzoekt het netwerk en slaat de adressen op voor alle tools |
| [PKG's verzenden](PS5.md#pkgs-verzenden) | PS4, PS5 | Installeert pakketten via het netwerk |
| [Payloads verzenden](PS5.md#payloads-verzenden) | PS4, PS5 | Verzendt payloads, en PS2-games naar de mast1c0re-loader |
| [FTP-browser](Tools-for-all-consoles.md#ftp-browser) | PS3, PS4, PS5 | Kopieert, hernoemt en verwijdert bestanden op de console |
| [Screenshots en video's](Tools-for-all-consoles.md#screenshots-en-videos) | PS4, PS5 | Kopieert ze naar het apparaat of je fotobibliotheek en slaat HDR-afbeeldingen op als JPG |
| [Delen met de PS3](PS3.md#delen-met-de-ps3) | PS3 | Laat de PS3 back-ups vanaf het apparaat spelen zolang de app geopend is |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Start games en werpt ze uit, installeert pakketten en opent de webinterface |
| [Console-info en snelle acties](PS5.md#tools-voor-de-console) | PS5 | Leest versies en temperaturen, schakelt kstuff uit en in |
| [Poortcontrole](PS5.md#tools-voor-de-console) | PS5 | Toont welke services antwoorden |
| [Kernellog](PS5.md#tools-voor-de-console) | PS5 | Toont het log live, met filters |
| [FTP-dump](PS5.md#tools-voor-de-console) | PS5 | Kopieert de actieve game, een disc, een willekeurige map of systeembibliotheken |
| [Homebrewbeheer](PS5.md#homebrewbeheer) | PS5 | Installeert en bewerkt de homebrew van de websrv-payload |
| [Meldingenbeheer](PS5.md#functies-die-databases-wijzigen) | PS5 | Voegt snelkoppelingen toe aan de meldingen |
| [etaHEN-instellingen](PS5.md#tools-voor-de-console) | PS5 | Wijzigt de instellingen van etaHEN |
| [App-updates blokkeren](PS5.md#functies-die-databases-wijzigen) | PS5 | Voorkomt dat de PS5 om de update van een app vraagt |
| [YouTube-toolbox](PS5.md#tools-voor-de-console) | PS5 | Databestand, USB-update, installatie en payloads voor Y2JB |
| [Webbrowser installeren](PS5.md#functies-die-databases-wijzigen) | PS5 | Zet de webbrowser op het beginscherm |
| [SELF-decrypter](PS5.md#self-decrypter) | PS5 | Verzendt een decrypter-payload en toont de berichten ervan |
| [Payloads bouwen](PS5.md#payloads-bouwen) | PS5 | Bouwt twee payloads met jouw instellingen op GitHub |

### Pakketten

| Tool | Consoles | Functie |
| --- | --- | --- |
| [Pakketinfo](Tools-for-all-consoles.md#pakketinfo) | Alle | Toont titel, versies, afbeeldingen, bestanden en trofeeën |
| [Gesplitste pakketten samenvoegen](PS5.md#gesplitste-pakketten-samenvoegen) | PS4, PS5 | Voegt de delen van een game of update samen |
| [PS5-pakket maken](PS5.md#ps5-pakket-maken) | PS5 | Verpakt de map van een app in een fake ondertekend pakket |
| [Snelkoppeling op beginscherm](PS5.md#snelkoppeling-op-beginscherm) | PS5 | Maakt een pakket dat een webpagina of een app opent |
| [PS5-pakketviewer](PS5.md#ps5-pakketviewer) | PS5 | Toont de inhoud van een pakket en slaat onderdelen ervan op |
| [PS5-pakket uitpakken](PS5.md#ps5-pakket-uitpakken) | PS5 | Pakt fake ondertekende pakketten uit, en andere pakketten met hun toegangscode |
| [PS5-pakket controleren](PS5.md#ps5-pakket-controleren) | PS5 | Toont of kstuff een pakket accepteert |
| [PS5-app controleren](PS5.md#ps5-app-controleren) | PS5 | Toont wat het starten van een app verhindert |
| [Back-up van PS5-disc](PS5.md#back-up-van-ps5-disc) | PS5 | Voegt de delen van een disc samen tot één pakket |
| [Game-updates](PS5.md#game-updates) | PS5 | Zoekt en downloadt officiële updates en voegt ze samen |
| [PS4-pakketten uitpakken](PS4.md#ps4-pakketten-uitpakken) | PS4 | Pakt fake pakketten uit, en andere pakketten met hun toegangscode |
| [Store-gegevens](PS4.md#store-gegevens) | PS4 | Toont de Store-pagina van een pakket |
| [PS3- en PSP-pakketten uitpakken](PS3.md#ps3--en-psp-pakketten-uitpakken) | PS3, PSP | Pakt alle bestanden uit |
| [PS Vita-pakketten uitpakken](PS-Vita.md#ps-vita-pakketten-uitpakken) | PS Vita | Pakt games, updates, add-ons en thema's uit |
| [PBP in- en uitpakken](PSP.md#pbp-in--en-uitpakken) | PSP | Pakt een PBP-bestand uit en maakt een nieuw PBP-bestand |
| [PAK-archieven en STAR-pakketten](PS2.md#pak-archieven-en-star-pakketten) | PS2, PSX | Toont ze, pakt ze uit en maakt nieuwe |

### Disc-images en editors

| Tool | Consoles | Functie |
| --- | --- | --- |
| [BIN/CUE-converter](PS1.md#bincue-converter) | PS1, PS2 | Converteert naar ISO en WAV, voegt tracks samen en splitst ze |
| [POPS-converter](PS1.md#pops-converter) | PS1, PS2 | Converteert PS1-images naar VCD-bestanden, en terug |
| [CSO-converter](PSP.md#cso-converter) | PSP | Comprimeert images naar CSO of ZSO en pakt ze weer uit |
| [ESR-patcher](PS2.md#esr-patcher) | PS2 | Maakt dvd-images klaar voor ESR |
| [PS3-ISO-tools](PS3.md#ps3-iso-tools) | PS3 | Maakt, patcht, splitst en ontsleutelt images, pakt ze uit en voegt ze samen |
| [PARAM.SFO-editor](Tools-for-all-consoles.md#paramsfo-editor) | PS3, PS4, PSP, PS Vita | Maakt en bewerkt PARAM.SFO-bestanden |
| [param.json-editor en manifest.json-editor](PS5.md#paramjson-editor-en-manifestjson-editor) | PS5 | Maakt en bewerkt beide bestanden |
| [Cheatconverter](PS2.md#cheatconverter) | PS2 | Converteert PNACH-cheats naar RAW-codes, en terug |

### Bestanden en systeembestanden

| Tool | Consoles | Functie |
| --- | --- | --- |
| [Back-ups hernoemen](Tools-for-all-consoles.md#back-ups-hernoemen) | Alle | Hernoemt mappen, pakketten en images volgens een patroon |
| [Gamemedia](PS5.md#gamemedia) | PS5 | Toont de afbeeldingen en lettertypen van een game en speelt de video's en geluiden af |
| [AT9-geluiden](PS5.md#at9-converter) | PS4, PS5 | Speelt AT9-bestanden af en slaat ze op als WAV |
| [Resourcebestanden (RCO)](PS5.md#resourcebestanden-rco) | PS4, PS5, PS Vita | Toont afbeeldingen, geluiden en teksten en slaat ze op |
| [Geheugenkaarten](PS2.md#geheugenkaarten) | PS2 | Opent, maakt en wijzigt images van geheugenkaarten |
| [Backport](PS5.md#backport) | PS5 | Verlaagt de SDK-versie, zodat een game op oudere firmware start |
| [Programma's fake ondertekenen](PS5.md#programmas-fake-ondertekenen) | PS5 | Ondertekent ontsleutelde programma's voor homebrew-enablers |
| [Bibliotheken patchen](PS5.md#bibliotheken-patchen) | PS5 | Maakt BPS-patches en past ze toe |
| [PUP-bestanden uitpakken](PS4.md#pup-bestanden-uitpakken) | PS4, PS5 | Splitst een ontsleutelde update in de afzonderlijke delen |
| [PS3-firmware uitpakken, TAR-archieven repareren en SELF-lezer](PS3.md#meer-tools) | PS3 | Pakt updates uit, corrigeert TAR-archieven, toont de header van programma's |

## Wat alleen het desktopprogramma kan

| Functie | Reden |
| --- | --- |
| USB-station beschrijven | De tool schrijft naar het station zelf. iOS laat apps alleen met de bestanden op een USB-station werken. De [Android-app](Android.md) heeft deze tool wel |
| Discs branden | iOS heeft geen functies voor discstations |
| Harde schijf en menu van de PSX | Daarvoor is directe toegang tot de harde schijf nodig. iOS geeft apps die toegang niet |
| PPPwn | De tool verzendt ethernetframes. iOS laat apps dat niet doen |
| Emulators | PS Multi Tools start emulators voor computers. In de bibliotheek van de app geef je een PS1-, PS2- of PSP-game met **Openen met** door aan een emulator-app |
| Pakketprojecteditor | Een GP5-project beschrijft mappen op een computer |
| PS Classics-pakketten | Daarvoor zijn emulatorbestanden nodig die alleen in de volledige desktoprelease zitten |
| KELF-wrapper, CoreOS-tools, resourcebestanden van de PS3, PFS-inhoud van de PS Vita, PBP- en ISO-converter | Deze tools starten andere programma's. iOS laat apps dat niet doen |
| AT9-geluiden maken | De encoder is een programma voor Windows. De app speelt AT9-bestanden af en converteert ze naar WAV |
| Geheugenkaartadapter van de PS3 | iOS staat de app niet toe om met USB-apparaten te communiceren. De app werkt met images van geheugenkaarten |
| RAR-archieven uitpakken | De licentie van de RAR-code past niet bij de licentie van de app |
| Muziek, achtergronden en export van de lijst in de bibliotheek, back-ups op de console | De bibliotheek van de app toont de bestanden op je apparaat en blijft eenvoudig voor kleine schermen |
