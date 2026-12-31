<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Veel functies hebben een service op de console nodig, bijvoorbeeld een FTP-server of een ELF-loader. In [Console verbinden](Connect-a-console.md) lees je welke payload welke service biedt.

## Bibliotheek

Voeg een map met back-ups toe. De bibliotheek vindt uitgepakte games en apps, pakketten (fake ondertekend, debug, retail, metadata en gesplitst) en PS4-titels. De filters scheiden games, apps, updates, add-ons en homebrew.

**Laden van console** leest de titels op de PS5 via FTP: van de interne schijf, de M.2-SSD en USB-stations.

| Back-up | Acties |
| --- | --- |
| Map op deze computer | Uploaden naar de console, `param.json` bewerken, titel, versies, pictogram, achtergrond en muziek wijzigen, type wijzigen, pakket maken, programma's ondertekenen, backporten |
| Pakket | Naar de console verzenden, uitpakken, details tonen, delen samenvoegen, naar updates zoeken |
| Titel op de console | Starten, naar deze computer kopiëren, naar een ander station verplaatsen, bewerken, grootte berekenen, verwijderen |

Een onderbroken upload of kopie gaat verder waar die is gestopt. Voordat er iets op de console wordt verwijderd, moet je dat bevestigen. De vraag noemt de naam van de map. Verplaatsen tussen stations van de console gaat via deze computer, omdat FTP niet tussen stations kan kopiëren.

**Op de console starten** heeft de payload `websrv` en het programma `dump_runner.elf` nodig. PS Multi Tools vraagt om het bestand als het op de console ontbreekt.

## Editors

### param.json-editor en manifest.json-editor

1. Open een bestand van deze computer, van de console of uit een pakket, of begin een nieuw bestand.
2. **Waarden** toont elke bekende waarde met de betekenis, gesorteerd in groepen. **Toevoegen** zet een ontbrekende waarde in het bestand, het kruisje verwijdert er een.
3. **Tekst** toont het bestand zoals het is geschreven.
4. **Opslaan** controleert het bestand en schrijft het terug. Waarden die de editor niet kent, blijven ongewijzigd.

Bestanden die bij een pakket horen, kun je alleen lezen.

## Bestanden verzenden

### Payloads verzenden

Verzendt payloads (ELF, BIN, JAR, JS, LUA) naar een PS4 of PS5. De bestanden in een lijst worden na elkaar verzonden, met een pauze ertussen als je die instelt. De lijst wordt bewaard voor de volgende keer. GoldHEN op de PS4 schakelt de BinLoader na elke payload uit. De pagina wacht dan totdat je die weer hebt ingeschakeld.

Het tabblad **PS2-game** verzendt een disc-image naar de Network Game Loader van mast1c0re. De console laadt eerst de loader, daarna het image en, als je dat hebt, een configuratiebestand.

### PKG's verzenden

Installeert pakketten via het netwerk op een PS4 of PS5. De console downloadt ze van een kleine webserver in PS Multi Tools, of rechtstreeks van een webadres.

1. Kies de console en controleer het adres.
2. Start op de console een van de installatieprogramma's uit de tabel.
3. Voeg de pakketten toe: met **Bestanden toevoegen**, door bestanden en mappen naar de pagina te slepen, of met **Adres toevoegen** voor een bestand op internet.
4. Kies **Verzenden**.

| Installatieprogramma | Console | Wat je op de console doet |
| --- | --- | --- |
| Remote Package Installer | PS4 | Open de app en houd die geopend. Het is het enige installatieprogramma dat de voortgang meldt en kan pauzeren |
| GoldHEN (BinLoader Server) | PS4 | Schakel “BinLoader Server” in via de instellingen van GoldHEN. PS Multi Tools verzendt er een klein installatieprogramma naartoe |
| etaHEN | PS5 | Schakel de Direct Package Installer (V1 of V2) in via de etaHEN-toolbox, onder **Services** |
| pkg-sender-ontvanger | PS5 | Niets, als er een ELF-loader actief is. PS Multi Tools start de ontvanger daar nadat je dat hebt bevestigd. Die blijft actief tot je de PS5 opnieuw opstart |
| ezRemote | PS5 | Start het pakketinstallatieprogramma van ezRemote |

**Installatieprogramma controleren** kijkt welke installatieprogramma's op de console antwoorden, en verzendt niets.

- PS Multi Tools zet de pakketten van een game in de juiste volgorde: eerst de game, dan de update, dan de add-ons.
- Voeg alle delen van een gesplitst pakket (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`) in één keer toe. De console krijgt ze als één bestand. Je hoeft ze dus niet eerst samen te voegen.
- Een pakket dat mislukt, houdt de andere niet tegen. Met de knop **Opnieuw proberen** verzend je het nog een keer.
- Blijf in het netwerk totdat bij een pakket **Verzonden** staat. In de meldingen van de console zie je wanneer de installatie klaar is.
- Als de firewall de console blokkeert, voegt het menu **Firewall** na je bevestiging een regel toe. Met hetzelfde menu verwijder je die ook weer.
- Onder **Opties** staan het adres van deze computer, de poort van de webserver en een schakelaar voor consoles zonder internettoegang. Daarmee downloadt PS Multi Tools pakketten van webadressen zelf en geeft het ze door aan de console.

### Homebrewbeheer

Installeert homebrew voor de payload `websrv`, bewerkt de bijbehorende `homebrew.js` en start de homebrew.

## Tools voor de console

| Tool | Functie |
| --- | --- |
| Console-info en snelle acties | Leest model, versies, temperaturen en discgegevens, schakelt kstuff in en uit, wist de foutgeschiedenis |
| Poortcontrole | Toont welke services antwoorden |
| Kernellog | Toont het log live, met filters en gekleurde woorden |
| FTP-dump | Kopieert de actieve game met metadata, een disc, een willekeurige map, ontsleutelde programma's of systeembibliotheken |
| FTP-browser | Zie [Tools voor alle consoles](Tools-for-all-consoles.md#ftp-browser) |
| Meldingenbeheer | Voegt snelkoppelingen toe aan de meldingen, bijvoorbeeld naar de debuginstellingen |
| etaHEN-instellingen | Wijzigt de instellingen van etaHEN |
| App-updates blokkeren | Voorkomt dat de console om de update van een app vraagt |
| YouTube-toolbox | Databestand, USB-update en installatie voor Y2JB |
| Webbrowser installeren | Zet de verborgen webbrowser op het beginscherm |
| Snelkoppeling op beginscherm | Maakt een pakket dat een webpagina of een app opent |

### Functies die databases wijzigen

**Meldingenbeheer**, **App-updates blokkeren** en **Webbrowser installeren** wijzigen databases van het PS5-systeem. Deze bestanden zijn in gebruik terwijl de console aanstaat. Door een beschadigde database kan de console geïnstalleerde pakketten en opgeslagen games verwijderen.

PS Multi Tools beperkt het risico: het slaat eerst het origineel op deze computer op, controleert het nieuwe bestand, leest het na het uploaden terug en herstelt het origineel als er verschillen zijn. Houd je toch aan deze regels:

1. Maak vóór de eerste wijziging een reservekopie van je opgeslagen games.
2. Sluit alle games en wacht tot lopende installaties klaar zijn.
3. Open de instellingen van de PS5 en blijf daar totdat de functie klaar is.
4. Start de console opnieuw op als de pagina daarom vraagt.

Met **Reservekopie terugzetten** zet je elk opgeslagen origineel terug. De reservekopieën staan in de map `Backups`, naast de instellingen van het programma. Die map open je via **Instellingen > Map met instellingen openen**.

## Game-updates

**Game-updates** zoekt de officiële updates van een game op titel-ID op prosperopatches.com. Alle genummerde delen en het bestand `SC` horen bij één update. De delen worden verzameld in de lijst **Downloads**. Als ze er allemaal zijn, maakt **Samenvoegen** er één pakket van.

## Pakketten

### PS5-pakket maken

Verpakt een uitgepakte app of een GP5-project in een fake ondertekend pakket (`fPKG`). De console heeft een homebrew-enabler met `kstuff` nodig om het te installeren en te starten.

1. Kies de map van de app. Die moet `eboot.bin` en `sce_sys/param.json` bevatten.
2. Kies waar je het pakket wilt opslaan.
3. Klik op **Pakket maken**.

Alle programma's worden bij het verpakken ondertekend. De bestanden in de map blijven ongewijzigd. Versleutelde programma's kunnen niet starten. Dumps bevatten er vaak leesbare kopieën van in de map `decrypted`. Het pakket krijgt dan die kopieën. Het logboek noemt ze.

| Optie | Betekenis |
| --- | --- |
| Toegangscode | Versleutelt de netwerkbestanden en de licentie in het pakket. Gebruikelijk zijn 32 nullen |
| Pakket maken met | **PS Multi Tools** heeft geen ander programma nodig. **Publicatietools** gebruikt je eigen `prospero-pub-cmd.exe`. De pakketten daarvan zijn versleuteld en alleen voor consoles van ontwikkelaars. `kstuff` weigert ze |
| Bestanden comprimeren | Een kleiner pakket, op dezelfde manier als met de publicatietools. Het maken duurt langer |

PS Multi Tools zet alle bestanden in één chunk. Voor projecten met meerdere chunks zijn de publicatietools nodig.

Nog voordat je het pakket maakt, noemt de pagina programma's die niet kunnen starten.

### PS5-pakket controleren

Toont of `kstuff` een pakket accepteert, of de app erin kan starten en of het bestand beschadigd is. Het antwoord staat bovenaan, met de afzonderlijke resultaten eronder. Het logboek bevat alle details.

| Antwoord | Wat te doen |
| --- | --- |
| kstuff accepteert dit pakket | Installeer het |
| kstuff accepteert dit pakket, maar de app erin kan niet starten | De regels eronder noemen de programma's. Maak het pakket opnieuw met leesbare programma's |
| kstuff weigert dit pakket | Maak het opnieuw met PS Multi Tools. Pakketten van de publicatietools werken alleen op consoles voor ontwikkelaars |
| Het pakket komt uit de Store | Alleen een console met een licentie ervoor kan het gebruiken |
| Het pakket is beschadigd | Download of kopieer het opnieuw |
| Dit is een deel van een gesplitst pakket | Voeg eerst de delen samen |

**Op beschadiging controleren** leest het volledige bestand en vergelijkt het met de checksums ervan. De gamebestanden van Store-pakketten zijn versleuteld, dus alleen een console kan die controleren.

**Verwachte content-ID** is voor updates. Die hebben de content-ID van de geïnstalleerde game nodig.

### PS5-app controleren

Toont wat het starten van de app of game in een map verhindert, voordat je een pakket maakt of de map naar de console kopieert. De bestanden worden alleen gelezen.

| Regel | Betekenis |
| --- | --- |
| Versleuteld | Deze programma's komen van een disc of uit de Store. Er zijn leesbare kopieën van nodig, zie [Programma's en bibliotheken](#programmas-en-bibliotheken). Als die in de map `decrypted` van een dump staan, krijgt een pakket ze |
| Niet ondertekend | In een pakket worden deze programma's ondertekend. Gebruik [Programma's fake ondertekenen](#programmas-fake-ondertekenen) om ze vanuit de map te starten |
| eboot.bin | Het programma van de app ontbreekt, of het bestand is iets anders |
| param.json, param.sfo | De console heeft `param.json` nodig. Apps met een `param.sfo` start de console niet |

De controle kent je console niet. Vergelijk de systeemsoftware van de console met de firmware die de pagina voor de app toont. Een console met oudere systeemsoftware heeft een [backport](#backport) nodig.

### Back-up van PS5-disc

De game op een PS5-disc is een pakket in meerdere delen. De map `app/PPSA00000` bevat `app_0.pkg` en `app_sc.pkg`, de lijst `app.json` en de checksums `app.crc`. Deze pagina voegt de delen samen tot één pakket en vergelijkt daarbij alles met de checksums.

1. Kies het station met de disc of een kopie van de disc. **FTP-dump** kan een disc van de console kopiëren.
2. Kies waar je het pakket wilt opslaan.
3. Klik op **Samenvoegen**.

**Alleen controleren** schrijft geen pakket en noemt elk beschadigd bestand. Kopieer zo'n bestand opnieuw van de disc.

Veel blu-raystations van computers kunnen geen PS5-discs lezen. De games op een disc zijn versleuteld, net als die uit de Store: afbeeldingen en gegevens kun je uitpakken, maar alleen een console met een licentie kan het pakket gebruiken.

### PS5-pakket uitpakken

Pakt fake ondertekende pakketten uit. Die hebben hun toegangscode alleen nodig voor netwerkbestanden en licenties. Bij pakketten van de publicatietools is de code nodig voor alle bestanden. Van Store-pakketten kun je alleen afbeeldingen en gegevens opslaan, omdat de gamebestanden zijn versleuteld met een sleutel die alleen een console heeft.

### PS5-pakketviewer

Toont titel, afbeeldingen, `param.json`, tabellen en bestanden van een pakket en slaat losse onderdelen op.

### Pakketprojecteditor

Maakt en wijzigt GP5-projecten. Voeg bestanden en mappen toe of neem een volledige appmap over, stel de toegangscode en de chunk van elk bestand in en maak daarna het pakket. Een add-on kan een sleutel hebben waar de game om vraagt. Voor alle andere add-ons zijn nullen goed.

### Snelkoppeling op beginscherm

Maakt een kleine app voor het beginscherm. Die opent een webpagina, een homebrew-app van `websrv`, een systeempagina zoals de debuginstellingen, of een willekeurig adres. Kies titel, pictogram, achtergrond en muziek. De afbeelding links toont het resultaat. Elke snelkoppeling op de console heeft een eigen content-ID nodig.

### Gesplitste pakketten samenvoegen

Games en updates uit de Store bestaan uit delen: `name_0.pkg`, `name_1.pkg` en `name_sc.pkg`. Sommige updates hebben maar twee bestanden, `name.pkg` en `name_sc.pkg`. Kies de map met alle delen en klik op **Samenvoegen**.

## Programma's en bibliotheken

Deze functies werken met ontsleutelde programma's. De payloads voor het ontsleutelen staan op het tabblad **Downloads**.

### SELF-decrypter

Verzendt een decrypter-payload naar de console en toont de berichten ervan. De payload slaat de ontsleutelde bestanden op de console of op een USB-station op.

### Backport

Verlaagt de SDK-versie in ontsleutelde programma's, zodat een game op oudere firmware start. Kies de map van de game en de firmware van je console. De optie **Systeembibliotheken patchen en fake ondertekend opslaan in fakelib** neemt ook de bibliotheken mee die zulke games nodig hebben, wijzigt ze met de patches in `Tools/PS5/patches` en zet ze in de map `fakelib`.

### Programma's fake ondertekenen

Ondertekent alle ontsleutelde programma's van een map voor consoles met een homebrew-enabler. Dit is bedoeld voor games die vanuit een map starten. Voor pakketten is het niet nodig, omdat de programma's daarin altijd zijn ondertekend. De originelen blijven staan met de extensie `.esbak`. **Originelen terugzetten** haalt ze terug.

### Bibliotheken patchen

Maakt BPS-patches en past ze toe. De pagina toont de checksums van de bibliotheek, en de console en de versie waarvoor de patch is gemaakt.

### Payloads bouwen

Bouwt de SELF-decrypter en de payload **App-titels** met je eigen instellingen. De build draait op GitHub in je eigen repository. Die moet de broncode en de workflow van deze payloads bevatten. De pagina heeft een toegangstoken nodig met rechten voor Contents en Actions van deze repository. Het token wordt alleen naar GitHub verzonden en vergeten zodra het programma sluit.

## Geluiden, afbeeldingen en resources

### Gamemedia

Toont de afbeeldingen en lettertypen van een uitgepakte game, speelt de video's en geluiden af en slaat alles op in gangbare indelingen.

### AT9-converter

Speelt AT9-geluiden af en slaat ze op als WAV. Om AT9-bestanden te maken, bijvoorbeeld voor de muziek van een snelkoppeling, heb je je eigen `at9tool.exe` nodig.

### Resourcebestanden (RCO)

Opent de resourcebestanden van systeemapps van PS Vita, PS4 en PS5, ook rechtstreeks van een PS5. Afbeeldingen, geluiden en teksten kun je bekijken en opslaan.
