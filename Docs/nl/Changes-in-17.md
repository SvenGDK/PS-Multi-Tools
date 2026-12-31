<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Wijzigingen in versie 17

## Versie 17.1

### Nieuw

- Een [app voor iPhone en iPad](iOS.md) brengt de meeste tools, alle downloads en alle handleidingen naar iOS 17 en nieuwer. De app is ook geschikt voor de iPhone Duo. De app staat niet in de App Store: je [installeert hem met je eigen Apple Account](Installation.md#iphone-en-ipad).
- Een [app voor Android](Android.md) brengt ze naar telefoons, vouwbare toestellen en tablets met Android 8 en nieuwer.
- PS Multi Tools [installeert deze apps](Tools-for-all-consoles.md#app-voor-telefoon-en-tablet) op je apparaat. Het programma ondertekent de app voor iPhone en iPad met je Apple Account, dus je hebt geen ander programma nodig. Voor Android-apparaten is een kabel of een QR-code genoeg.
- [PKG's verzenden](PS5.md#pkgs-verzenden) installeert ook pakketten op een PS4. De tool werkt met de Remote Package Installer, GoldHEN, etaHEN, ezRemote en de ontvanger van pkg-sender. Hij verzendt meerdere pakketten achter elkaar en voegt gesplitste pakketten onderweg samen.
- [Consoles zoeken](Tools-for-all-consoles.md#consoles-zoeken) zoekt in je netwerk naar een PS3, PS4 of PS5 en vult het adres in.
- [Screenshots en video's](Tools-for-all-consoles.md#screenshots-en-videos) kopieert je opnamen van een PS4 of PS5 en zet HDR-screenshots om naar JPG.
- PS Multi Tools toont JPEG XR-afbeeldingen (`.jxr`).
- Alle handleidingen zijn beschikbaar in 18 talen, in deze repository en op [psmulti.tools](https://psmulti.tools).
- De installatiescripts voor Linux en FreeBSD tonen hun meldingen in de taal van je systeem.

### Opgeloste problemen

PS5 en PS4:

- De PS5-bibliotheek opent nu **Meer acties** voor gamemappen. Eerder crashte het programma daarbij. [moisesbueno](https://github.com/moisesbueno) heeft dit probleem gevonden en een oplossing ingestuurd.
- **PS5-pakket maken** verpakt alle bestanden van een map. Bestanden naast een programma met een leesbare kopie in de map `decrypted` ontbraken eerder in het pakket.
- **PS5-pakket uitpakken** leest nog een andere vorm van gecomprimeerde bestanden, die in pakketten van andere tools kan voorkomen.
- **PS5-pakket controleren** toont het rapport ook als de content-ID van het pakket beschadigd is.
- **Gesplitste pakketten samenvoegen** vindt alle andere pakketten in een map, ook als er een beschadigd is, en herkent elk onvolledig laatste deel.
- **Game-updates** en **Gesplitste pakketten samenvoegen** voegen ook updates samen die maar uit twee bestanden bestaan, bijvoorbeeld die van YouTube.
- De PS5-bibliotheek en **Back-ups hernoemen** houden de twee bestanden van zo'n update bij elkaar.
- **Game-updates** vraagt opnieuw om bevestiging als een server een ander certificaat toont dan het certificaat dat je hebt geaccepteerd.
- **Homebrewbeheer** leest paden zoals `${window.workingDir}/media` in `homebrew.js` en slaat ze op. De tool toont ook de omgevingsvariabelen van scripts die ze `ENV` noemen. ROM's en mediabestanden mogen buiten de homebrewmap staan, bijvoorbeeld in `/mnt/usb0/roms`. Opmerkingen in de argumenten maken het script bij het opslaan niet meer onbruikbaar.
- **param.json-editor** en **manifest.json-editor** geven aan wat je moet doen als een bestand een tekst bevat waar een lijst hoort te staan. Ze vragen om bevestiging voordat een nieuw bestand de plaats van een ander bestand inneemt.
- **Kernellog** filtert alleen op de tekst die je ziet. De verborgen prioriteitsnummers tellen niet meer mee.
- **Payloads bouwen** wacht als GitHub een korte storing heeft. Eerder meldde de tool een fout, terwijl de build gewoon doorging.
- **PUP-bestanden uitpakken** meldt elk deel met een onjuiste checksum.
- **Resourcebestanden (RCO)** noemt beschadigde items en slaat ze over. Eerder werden hun gecomprimeerde bytes zonder melding opgeslagen.

Andere consoles:

- **PS3-ISO-tools** melden welk deel van een gesplitst bestand ontbreekt als je een image maakt of de delen samenvoegt. Eerder was het nieuwe image onvolledig, zonder melding.
- **PS3-ISO-tools** ontsleutelen images zonder het programma ps3dec. Op Windows beschadigde dat programma losse sectoren buiten de versleutelde gebieden. De pagina toont nu de voortgang en ontdekt een onjuiste sleutel voordat het image wordt geschreven.
- **PS3-ISO-tools** verwijderen oude delen of het oude volledige bestand als ze een bestand met dezelfde naam uitpakken. Eerder raakten oude en nieuwe delen door elkaar. Een nieuw image bevat niet langer twee bestanden met dezelfde naam.
- **TAR-archieven repareren** schrijft dezelfde eigenaar als in de archieven van Sony zelf. Eerder klopte de gebruikers-ID niet.
- **webMAN MOD** toont nooit meer de temperaturen van een andere console onder een nieuw adres.
- **BIN/CUE-converter** meldt het als de opties bij geen enkele track van een disc passen, en gaat door met de volgende disc.
- **BIN/CUE-converter** en **POPS-converter** zien een CUE-bestand en de BIN-bestanden ernaast als één disc als je ze samen toevoegt. Eerder werd elk bestand een aparte taak.
- **CSO-converter** kiest de juiste richting als je een bestand naar de pagina sleept.
- **Geheugenkaarten** telt de ruimte van beschadigde kaarten goed en geeft die correct vrij als twee items naar dezelfde map verwijzen. Namen met een spatie aan het begin of einde leiden naar het juiste bestand.
- **FTP-browser** behoudt spaties aan het einde van een naam. Als je `/data/a ` verwijdert, blijft `/data/a` nu ongemoeid. Bij het hernoemen van een bestand wordt nooit een ander bestand overschreven.
- Beschadigde DAX-images, UDF-discs, PAK-archieven en CUE-bestanden leiden tot een duidelijke melding.

Alle pagina's:

- Als je een bestand twee keer naar een lijst sleept, verdwijnen de andere bestanden niet meer uit de lijst.
- Er verschijnt een duidelijke melding als er al een map bestaat met de naam van een nieuw bestand.
- Velden voor bestanden en mappen accepteren paden die op een spatie eindigen. Dat is van belang op Linux en macOS.
- De bibliotheken tonen covers zodra je die in de instellingen inschakelt.
- De knop **Testen** naast het adres van een console toont alleen het antwoord voor het adres dat je ziet.

## Nieuw in versie 17.0

- Eén venster met een zijbalk in plaats van veel losse vensters. Elke console heeft de bibliotheek, tools, downloads, verbinding en handleidingen op één pagina.
- 18 talen, ook talen die van rechts naar links worden geschreven. Het programma start in de taal van het systeem.
- Vier thema's: Middernacht, Grafiet, Diepblauw en Licht.
- Zoeken in alle tools, downloads en consoles met Ctrl+K, op macOS met Cmd+K.
- Je kunt bestanden en mappen naar elke plek in het venster slepen. Het programma herkent ze aan hun inhoud.
- Elke taak toont de voortgang, een logboek en een knop om te annuleren. De pagina Activiteit toont alle taken en downloads.
- Downloads volgen de nieuwste release op GitHub, gaan na een onderbreking verder en worden met SHA-256 gecontroleerd.
- De nieuwste systeemsoftware voor PS3, PS4, PS5 en PS Vita, rechtstreeks van Sony.
- Bibliotheken onthouden hun mappen, slaan covers voor webMAN MOD naast de back-ups op en slaan de lijst op als tabel.
- Koppelingen naar bestanden en mappen werken in alle bibliotheken en tools, bijvoorbeeld naar games op een ander station.
- `.pkg`-bestanden kun je met een dubbelklik openen.
- Een apart archief met emulators voor Windows, Linux en macOS.
- PS5-pakketten worden zonder de publicatietools gemaakt. Ze worden met alle programma's erin fake ondertekend voor consoles met `kstuff`.
- PS5-pakketten en appmappen kun je controleren voordat ze naar de console gaan. De controle noemt programma's die niet kunnen starten en vindt beschadigde bestanden.
- De delen van een PS5-disc worden samengevoegd tot één pakket en gecontroleerd met de checksums van de disc.
- De website [psmulti.tools](https://psmulti.tools) toont alle tools en de documentatie.
- Het programma werkt zichzelf op alle systemen bij. Als er iets misgaat, blijft de oude versie volledig intact.

## Technische wijzigingen in versie 17.0

- .NET 10 met C# 14 en Avalonia 12.
- De .NET-runtime maakt deel uit van het programma. Op Windows en macOS hoef je vóór de eerste start niets te installeren.
- De meeste externe programma's zijn vervangen door eigen code, zie [Externe programma's](External-programs.md) voor de overige. Zo werken de functies ook op elk systeem hetzelfde.
- De ingebouwde Chromium-browser is verdwenen. Pagina's gebruiken de webweergave van het systeem.
- De instellingen staan in de map van de gebruiker en niet meer naast het programma. De oude instellingen worden overgenomen.

## Opgeloste problemen in versie 17.0

| Issue | Oplossing |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Covers en netwerkmappen op de PS3 | Bibliotheken slaan covers als afbeeldingen naast de back-ups op. De PS3-bibliotheek leest via de console de harde schijf, USB-stations en de netwerkmappen van ps3netsrv. Een nieuwe pagina hernoemt back-ups |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) PS Classics-builder crasht | De builder is herschreven en heeft geen `crc`-programma nodig |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) macOS-versie start niet | De macOS-versie gebruikte onderdelen voor Linux. Nu is het een volledige Mac-app voor Apple Silicon en Intel, met een handtekening, een eigen menu en de sneltoetsen van macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) PS5-pakketten in FIH-indeling | Ondersteund in de bibliotheek, de viewer en de pakketinfo |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Onduidelijke velden bij het ontsleutelen van een PS3-image | Elke bewerking heeft een eigen pagina met duidelijk benoemde velden |

### Het hele programma

- De controle op updates meldde altijd “Update found”, en zonder verbinding “up to date”.
- Bestanden, mappen en het instellingenbestand werden alleen gevonden als het programma vanuit de eigen map werd gestart.
- Door één onleesbare map of één beschadigd bestand crashte het programma bij het laden van een bibliotheek. Zulke items staan nu met de reden als overgeslagen in de lijst.
- Bij het kopiëren van een back-up meldde het programma altijd “success”, ook na een fout. Op Linux en macOS kwam de kopie op de verkeerde plek terecht.
- Het laden van bibliotheken, het zoeken naar pakketten en FTP-overdrachten blokkeerden het venster seconden- of minutenlang.
- Muziek speelde door nadat een venster was gesloten, en als de speler ontbrak, crashte het programma.
- Downloads liepen onzichtbaar door als hun venster was gesloten, of vervingen een bestand zonder dat te vragen.
- Gewijzigde instellingen gingen verloren als het instellingenbestand nog niet bestond.
- Op Linux en macOS hadden programma's na een update geen uitvoerrechten.
- Op FreeBSD had het programma geen geluid en noemden de pagina's pakketten die FreeBSD niet heeft. Geluid, USB-stations, branden, de netwerkserver voor de PS3 en Windows-programma's werken daar nu.

### PS1, PS2 en geheugenkaarten

- De uitgebreide zoekfunctie voor titel-ID's vond er nooit een. Discs met andere mapnamen of met Japanse, Koreaanse en Aziatische ID's bleven zonder titel.
- CSO-images stonden zonder ID, titel en cover in de lijst.
- “Naar PS4 of PS5 verzenden” zette de game in het veld voor payloads.
- BIOS-bestanden werden naar de verkeerde plek gekopieerd, waardoor ePSXe er bij elke start opnieuw om vroeg.
- De POPS-converter schreef bij sommige discs verkeerde tijden en liet willekeurige data achter in de stilte die hij toevoegt.

### PS3

- Images ontsleutelen werkte nooit op Linux.
- Het uitpakken van nieuwere firmwarebestanden stopte halverwege.
- De meegeleverde `fwpkg` kapte bij het versleutelen het einde van CoreOS-pakketten af.
- De tool voor het dumpen van resources miste zijn definitiebestanden en kon niet werken.
- Maplijsten voor ps3netsrv toonden op de console alleen de eerste map.

### PS4

- Homebrewpakketten en pakketten van andere consoles lieten de bibliotheek crashen.
- “Stop PPPwn” startte een tweede PPPwn. Op Linux en macOS werkte PPPwn helemaal niet.
- Op Linux en macOS startte de tool voor het uitpakken van pakketten niet.
- PS Classics-builder: werkte niet op Windows, gebruikte de verkeerde bestanden voor geheugenkaart en configuratie, verloor instellingen, verpakte vervormde afbeeldingen en meldde willekeurig succes of mislukking.

### PS5

- Als je een game hernoemde of het type ervan wijzigde, verdwenen alle waarden die het programma niet kende uit `param.json`.
- Pakketten in FIH-indeling werden overgeslagen, en het voortgangsvenster bleef open.
- Door één beschadigde back-up laadde de bibliotheek de rest niet meer.
- “App-updates blokkeren”, “Meldingenbeheer” en “Webbrowser installeren” verwijderden de database op de console voordat de nieuwe er was. Door een verbroken verbinding kon de console zonder database achterblijven.
- “Check before install” in de tool voor de webbrowser en de FTP-dump konden geen verbinding maken.
- De tools voor snelkoppelingen en pakketten meldden ook na een fout “PKG created!”.
- Een map in een pakketproject kreeg de naam van de bovenliggende map.

### PSX DVR

- De PSX-pagina's hadden in versie 16 geen functie. Alle functies van versie 15 zijn terug, nu ook voor Linux.
- Versie 15 nam de eerste schijf die leek te kloppen. Nu kies je zelf de schijf, en die wordt vóór elke wijziging opnieuw gecontroleerd.
- Het installeren ging door na een fout van een extern programma. Nu stopt het met de foutmelding.

### PSP en PS Vita

- Getallen in PARAM.SFO-bestanden werden verkeerd gelezen, bijvoorbeeld de regio.
- `pspdecrypt`, dat nodig is voor PSP-pakketten voor de PS4, startte niet op actuele Linux-distributies.
- `pkg2zip` voor Linux startte alleen op distributies vanaf 2023.
- Op Macs met een Apple-processor hadden `pkg2zip` en `rcomage` Rosetta nodig.

## Verwijderd in versie 17.0

- De NoPayStation-browser met automatische licenties, en het online zoeken naar zRIF-sleutels. Voor het uitpakken van PS Vita-pakketten voer je zelf een zRIF-sleutel in.
- De DNAS-patcher voor PS2-games.
- De pagina voor back-upimages van de PS Vita (`.psvimg`), die alleen “Not ready yet” toonde.
- Downloads die nergens meer bestaan.
- De meegeleverde ffplay, npcap en Chromium. Het programma speelt geluiden zelf af, en Npcap komt van de officiële pagina.
