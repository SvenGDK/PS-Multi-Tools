<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Installatie

PS Multi Tools werkt op Windows, Linux, macOS en FreeBSD, en als app op Android, iPhone en iPad. De .NET-runtime maakt deel uit van het programma, dus die hoef je niet te installeren.

| Systeem | Vereiste |
| --- | --- |
| Windows | Windows 10 of 11, 64-bits |
| Linux | 64-bits pc (x86-64) met een desktopomgeving, distributie uit 2019 of later (glibc 2.28) |
| macOS | macOS 14 of nieuwer, Apple Silicon of Intel |
| FreeBSD | FreeBSD 14 of nieuwer met de Linux-compatibiliteitslaag |
| Android | Telefoon, vouwbaar toestel of tablet met Android 8 of nieuwer |
| iPhone en iPad | iOS 17, iPadOS 17 of nieuwer, een Apple Account en een computer voor de eerste installatie |

## Windows

1. Download de nieuwste release voor Windows van de [releasepagina](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Pak het archief uit in een map waarin je mag schrijven, bijvoorbeeld `C:\PS Multi Tools`. Gebruik niet `C:\Program Files`, want voor updates is schrijftoegang nodig.
3. Start `PSMultiTools.exe`.

Sommige tools hebben een stuurprogramma nodig. De pagina van de tool meldt het als dat ontbreekt:

| Stuurprogramma | Nodig voor |
| --- | --- |
| Geheugenkaartadapter (te installeren op de pagina **Geheugenkaarten**) | Echte PS2-geheugenkaarten |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD-stuurprogramma (te installeren op de pagina **Projecten** van de PSX) | Harde schijf van de PSX via het netwerk |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Een partitie van de PSX als station tonen |

Een paar externe programma's hebben een C++-runtime van Microsoft nodig. De meeste computers hebben de eerste al:

| Runtime | Nodig voor |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Harde schijf van de PSX via het netwerk |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | PS Vita-inhoud ontsleutelen |

## Linux

1. Download de nieuwste release voor Linux en pak die uit, bijvoorbeeld in `~/PS Multi Tools`.
2. Voer het installatiescript voor je distributie één keer uit. Het installeert de pakketten die het programma nodig heeft en voegt een item toe aan het programmamenu:

| Distributie | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Start `./PSMultiTools` of gebruik het item in het programmamenu.

De scripts kennen twee opties. `--minimal` installeert alleen wat het programma nodig heeft om te starten. `--dry-run` toont de opdrachten en wijzigt niets.
Heeft je systeem geen `sudo`, word dan root met `su` en voer het script uit. Het programma blijft van de gebruiker van wie de map is.

Wil je de pakketten liever zelf installeren, dan zijn dit de groepen:

| Doel | Debian en Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Starten van het programma | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Geluid en video | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Webpagina's in het programma | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Discs branden | xorriso | xorriso | libisoburn |
| Geheugenkaartadapter van de PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| PS Vita-inhoud ontsleutelen | libcurl4 | libcurl | curl |
| Schijf van de PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Disc-images als stations | udisks2 | udisks2 | udisks2 |
| Emulators uit het archief van de release | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Japanse, Koreaanse en Chinese tekens | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows-programma's | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Alles behalve de eerste rij is optioneel. Zonder een pakket ontbreekt alleen de genoemde functie.

Het programma zelf start op distributies vanaf 2019. Twee externe programma's hebben een nieuwere distributie nodig:

| Functie | Oudste distributies |
| --- | --- |
| Games installeren op de schijf van de PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| PS5-programma's ondertekenen | Debian 13, Ubuntu 24.04, Fedora 39 |

Gebruik je Windows-programma's zoals `at9tool` via Wine, voer dan `./Installers/WineVCRuntimes.sh` één keer uit zonder sudo. Het script installeert de C++-runtimes die deze programma's nodig hebben.

## macOS

1. Download de release voor je Mac: `osx-arm64` voor Apple Silicon, `osx-x64` voor Intel.
2. Pak de release uit en verplaats `PSMultiTools.app` naar de map `Applications`. Updates en eigen bestanden werken alleen daar.
3. Start het programma. Het heeft geen betaald certificaat van Apple. Daarom meldt macOS dat het niet kon worden gecontroleerd. Klik op **Gereed**.
4. Open **Systeeminstellingen > Privacy en beveiliging**, scrol omlaag en klik op **Open toch**. Dit is maar één keer nodig.
5. macOS vraagt of het programma apparaten in je lokale netwerk mag zoeken. Sta dit toe, anders kan er geen console worden bereikt.

In plaats van stap 3 en 4 kun je de downloadmarkering verwijderen in de Terminal:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Sommige functies gebruiken pakketten van [Homebrew](https://brew.sh):

| Homebrew-pakket | Nodig voor |
| --- | --- |
| `brew install libusb libusb-compat` | Geheugenkaartadapter van de PS3 |
| `brew install openssl@3` | PSP-programma's ontsleutelen |
| `brew install --cask macfuse` | Een partitie van de PSX als map tonen |
| `brew install --cask wine-stable` | Windows-programma's zoals `at9tool` |

Alle meegeleverde programma's werken op Apple- en Intel-processors. Op Apple-processors hebben Wine en sommige emulators Rosetta nodig. Dat installeer je met `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools voor FreeBSD is het Linux-programma. Het draait in de Linux-compatibiliteitslaag.

1. Download de release voor Linux en pak die uit.
2. Word root met `su`, of gebruik `sudo` of `doas`, en voer `./Installers/FreeBSD_Installer.sh` uit. Het script schakelt de Linux-compatibiliteitslaag in en installeert de benodigde pakketten. Pakketten die je al hebt, blijven ongewijzigd.
3. Start `./PSMultiTools` als je gewone gebruiker of gebruik het item in het programmamenu.

Installeer voor Japanse, Koreaanse of Chinese tekens `noto-jp`, `noto-kr`, `noto-sc` of `noto-tc`.

Vraagt `pkg` iets over een nieuwere versie van FreeBSD, antwoord dan `n` en werk het systeem eerst bij met `freebsd-update`. De pakketten voor die nieuwere versie starten mogelijk niet op jouw versie.

Deze functies werken niet op FreeBSD, omdat de Linux-laag geen toegang tot de hardware heeft of een bibliotheek mist. De pagina's melden dat:

- Schijf van de PSX
- Geheugenkaartadapter van de PS3. Imagebestanden van geheugenkaarten werken wel
- PPPwn
- PS5-programma's ondertekenen
- Webpagina's en video's in het programma. Webpagina's worden in je browser geopend

## Android

1. Open de [releasepagina](https://github.com/SvenGDK/PS-Multi-Tools/releases) op je apparaat en download het bestand waarvan de naam eindigt op `android.apk`.
2. Open het bestand. Android vraagt of je browser apps mag installeren. Sta dit toe.
3. Start **PS Multi Tools**.

Ook PS Multi Tools op je computer kan via een kabel [de app installeren](Tools-for-all-consoles.md#app-voor-telefoon-en-tablet). Zonder kabel toont het een QR-code die je in plaats van stap 1 kunt scannen.

De app vraagt om toestemming als een tool die voor het eerst nodig heeft:

| Toestemming | Nodig voor |
| --- | --- |
| Apparaten in de buurt, vanaf Android 17 | Alles wat verbinding maakt met een console in je netwerk |
| Meldingen, vanaf Android 13 | Voortgang van overdrachten en downloads terwijl je een andere app gebruikt |
| Bestanden, alleen Android 8 tot en met 10 | Bestanden opslaan in de map `Download/PS Multi Tools` |
| Toegang tot een USB-station, per station | USB-station beschrijven |

[Android](Android.md) beschrijft de app en geeft een overzicht van de tools.

## iPhone en iPad

De app staat niet in de App Store, en het bestand is niet ondertekend. iOS start alleen ondertekende apps. Daarom onderteken je de app zelf: een programma op je computer doet dat met je Apple Account en installeert de app. Dat heet sideloaden. Een gratis Apple Account is genoeg.

### Installeren met PS Multi Tools

PS Multi Tools voor Windows, macOS en Linux ondertekent en installeert de app zelf. Je hebt een USB-kabel nodig.

1. Installeer op Windows de gratis app [Apple apparaten (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) uit de Microsoft Store en open de app één keer. Installeer op Linux het pakket `usbmuxd`. Op een Mac is niets nodig.
2. Start PS Multi Tools en klik op de startpagina op **App installeren**.
3. Sluit het apparaat met de kabel aan en ontgrendel het. Het verschijnt in de lijst.
4. Klik op **Installeren**. Als het apparaat vraagt of het de computer kan vertrouwen, tik dan op **Vertrouw** en voer de toegangscode in.
5. Voer je Apple Account en het wachtwoord in. Voer daarna de code in die Apple naar je andere apparaten of per sms stuurt.
6. Ga verder met de [eerste start](#eerste-start). De pagina toont deze stappen ook na de installatie.

Het programma downloadt de nieuwste versie van GitHub en controleert de SHA-256-waarde. Het haalt een certificaat, een app-ID en een profiel op bij Apple, ondertekent daarmee de app en kopieert die naar het apparaat. De volgende keer klik je alleen nog op **Opnieuw installeren**.

Je wachtwoord wordt alleen door Apple gecontroleerd, en het programma slaat het nooit op. Wil je hiervoor niet je eigen account gebruiken, maak dan een tweede account aan. Het hoeft niet het account te zijn waarmee het apparaat is ingelogd. [App voor telefoon en tablet](Tools-for-all-consoles.md#app-voor-telefoon-en-tablet) laat zien wie welke gegevens krijgt.

### Installeren met een ander programma

Ook met deze programma's kun je de app installeren. AltStore en SideStore kunnen hem zonder kabel vernieuwen:

| Programma | Computer | Zo blijft de app geldig |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Je installeert de app elke 7 dagen opnieuw. Sideloadly kan dat voor je doen als het apparaat is aangesloten of in hetzelfde wifinetwerk zit |
| [AltStore Classic](https://altstore.io) | Windows, macOS | AltStore op het apparaat vernieuwt de app. Je computer moet aanstaan en in hetzelfde wifinetwerk zitten |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | SideStore op het apparaat vernieuwt de app. De computer heb je alleen voor de eerste installatie nodig |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Voor ontwikkelaars. Xcode bouwt de app vanuit de broncode, zie [Bouwen](Building.md#ios-app) |

Deze programma's zijn van andere ontwikkelaars. Download ze daarom alleen van de gelinkte pagina's. Ook deze programma's vragen om je Apple Account en het wachtwoord.

### Installeren met Sideloadly

1. Installeer op Windows iTunes en iCloud van de webpagina van Apple. De versies uit de Microsoft Store werken niet. Op de downloadpagina van Sideloadly staan links naar de juiste versies.
2. Installeer [Sideloadly](https://sideloadly.io) en start het programma.
3. Open de [releasepagina](https://github.com/SvenGDK/PS-Multi-Tools/releases) op de computer en download het bestand waarvan de naam eindigt op `ios.ipa`.
4. Sluit het apparaat met de kabel aan, ontgrendel het en tik op **Vertrouw**.
5. Sleep het bestand naar het venster van Sideloadly, voer je Apple Account in en klik op **Start**. Voer de code in die Apple je stuurt.
6. Ga verder met de [eerste start](#eerste-start).

### Installeren met AltStore

1. Installeer AltServer op de computer en AltStore op het apparaat. AltStore beschrijft elke stap voor [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) en [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Gebruik AltStore Classic. AltStore PAL installeert alleen apps die Apple heeft gecontroleerd.
2. Open de [releasepagina](https://github.com/SvenGDK/PS-Multi-Tools/releases) op het apparaat en download het bestand waarvan de naam eindigt op `ios.ipa`.
3. Open AltStore, ga naar **My Apps**, tik op **+** en kies het bestand. AltServer moet actief zijn op de computer.
4. Ga verder met de [eerste start](#eerste-start).

AltStore heeft iOS 17.4 of nieuwer nodig.

### Installeren met SideStore

1. Installeer SideStore met het programma iloader op de computer. SideStore beschrijft [elke stap](https://docs.sidestore.io/docs/installation/prerequisites) voor Windows, macOS en Linux.
2. Open de [releasepagina](https://github.com/SvenGDK/PS-Multi-Tools/releases) op het apparaat en download het bestand waarvan de naam eindigt op `ios.ipa`.
3. Schakel de VPN in die bij het instellen van SideStore hoort. Die leidt alleen terug naar je eigen apparaat en gebruikt geen server.
4. Open SideStore, ga naar **My Apps**, tik op **+** en kies het bestand.
5. Ga verder met de [eerste start](#eerste-start).

SideStore is nog een bètaversie. Op Linux kan [iloader](https://iloader.app) het bestand ook rechtstreeks installeren. Dat herhaal je dan elke 7 dagen.

### Eerste start

1. Open op het apparaat **Instellingen > Algemeen > VPN- en apparaatbeheer**, tik op je Apple Account en daarna op **Vertrouw**. Vanaf iOS 18 start het apparaat hiervoor opnieuw op: bevestig met **Sta toe en herstart**.
2. Open **Instellingen > Privacy en beveiliging > Ontwikkelaarsmodus**, schakel de modus in en start het apparaat opnieuw op. Bevestig na het opstarten de vraag en voer je toegangscode in. iOS meldt dat dit de beveiliging van het apparaat vermindert. Zonder de ontwikkelaarsmodus start iOS geen enkele gesideloade app.
3. Start **PS Multi Tools**. Als je voor het eerst verbinding maakt met een console, vraagt iOS of de app apparaten in je lokale netwerk mag zoeken. Sta dit toe, anders kan er geen console worden bereikt.

Stap 1 en 2 zijn maar één keer nodig. AltStore en SideStore vragen er tijdens hun eigen installatie om.

| Toestemming | Nodig voor |
| --- | --- |
| Lokaal netwerk | Alles wat verbinding maakt met een console |
| Meldingen | Berichten over je taken terwijl je een andere app gebruikt |
| Foto's, alleen toevoegen | Screenshots en video's van een console opslaan in je fotobibliotheek |

### App vernieuwen of bijwerken

- Na 7 dagen start iOS de app niet meer en meldt iOS dat de app niet langer beschikbaar is. Installeer het bestand dan opnieuw met hetzelfde programma en hetzelfde Apple Account.
- AltStore en SideStore vernieuwen de app op de achtergrond. Is dat niet gelukt, open ze dan en tik op **Refresh All**.
- De app meldt het als er een nieuwe versie is. Tik op de pagina **Over** op **Downloaden** en installeer het nieuwe bestand op dezelfde manier als het eerste.

Verwijder de app niet voordat je hem vernieuwt of bijwerkt. Dan blijven je instellingen en bestanden behouden.

### Limieten van een gratis Apple Account

[Apple stelt deze limieten](https://developer.apple.com/help/account/basics/about-your-developer-account) voor alle gesideloade apps samen:

| Limiet | Betekenis |
| --- | --- |
| 7 dagen | De app start 7 dagen lang. Daarna vernieuw je hem |
| 3 apps op een apparaat | AltStore en SideStore tellen ook mee |
| 10 app-ID's in 7 dagen | Elke gesideloade app heeft er minstens één nodig. PS Multi Tools heeft er één nodig |
| 3 apparaten in 7 dagen | Je kunt apps op maximaal drie apparaten installeren |

Met een betaald lidmaatschap van het [Apple Developer Program](https://developer.apple.com/programs/) werkt de app maximaal een jaar.

[iPhone en iPad](iOS.md) beschrijft de app en geeft een overzicht van de tools.

## Emulators

De release bevat ook een archief met emulators voor je systeem, bijvoorbeeld `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Je hebt het alleen nodig om back-ups op je computer te spelen.

| Systeem | Emulators | Wat te doen |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Pak het archief uit in de map van PS Multi Tools. De map `Emulators` staat dan naast `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Pak het archief uit in de map van PS Multi Tools. De map `Emulators` staat dan naast `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Verplaats de emulators naar de map `Applications` |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Verplaats de emulators naar de map `Applications` |

Voor PS1-games op Linux en macOS installeer je [DuckStation](https://www.duckstation.org) zelf. De licentie staat niet toe dat anderen het programma verspreiden. De pagina **Emulators** toont welke emulators zijn gevonden. Ook emulators die je zelf hebt geïnstalleerd, worden gebruikt. Op FreeBSD installeer je ze met `pkg`.

## Bijwerken

Het programma zoekt bij het opstarten naar een nieuwe versie. Dat kun je in de instellingen uitschakelen.

1. Open **Over** en klik op **Naar updates zoeken**.
2. Klik op **Installeren en opnieuw starten**. Het programma downloadt het pakket, controleert de SHA-256-waarde, vervangt de programmabestanden en start opnieuw. Je instellingen en je eigen bestanden in `Tools` blijven behouden.

Als een bestand niet kan worden vervangen, blijft de oude versie volledig intact. Na het opnieuw starten zie je de reden.

Versies vóór 17 hebben een eigen functie voor updates. Die downloadt versie 17 en verwijdert bij de eerste start ongeveer 300 bestanden van de oude versie.

Ook de app voor Android meldt het als er een nieuwe versie is. Tik op de pagina **Over** op **Downloaden** en open het gedownloade bestand. Je instellingen blijven behouden.

Ook de app voor iPhone en iPad meldt nieuwe versies. Je [installeert de nieuwe versie over de oude heen](#app-vernieuwen-of-bijwerken).

## Waar het programma zijn bestanden bewaart

| | Windows | Linux en FreeBSD | macOS |
| --- | --- | --- | --- |
| Instellingen en logboeken | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Covers en tijdelijke bestanden | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Instellingen van versie 16 (`psmt-config.ini`) worden bij de eerste start overgenomen.

Na een installatie op een iPhone of iPad staat in de map met de instellingen ook het bestand `apple.dat`. Het bevat je inlogsessie en de sleutel voor de handtekening, maar niet je wachtwoord. Alleen je eigen gebruiker kan het lezen. **Uitloggen** op de pagina **App voor telefoon en tablet** verwijdert de inlogsessie.

Op Android staan instellingen, covers en tijdelijke bestanden in de app zelf. Bestanden die de tools maken, staan in `Download/PS Multi Tools`. In de instellingen kun je een andere map kiezen.

Ook op iPhone en iPad staan instellingen, covers en tijdelijke bestanden in de app zelf. Bestanden die de tools maken, staan in de Bestanden-app onder **Op mijn iPhone > PS Multi Tools** of **Op mijn iPad > PS Multi Tools**. In de instellingen kun je een andere map kiezen.

## Programma verwijderen

Verwijder de map van het programma en de twee mappen uit de tabel hierboven. Verwijder op Linux ook `~/.local/share/applications/ps-multi-tools.desktop`.
Als je `.pkg`-bestanden met PS Multi Tools laat openen, schakel je dat eerst uit in de instellingen.

Verwijder de app op Android zoals elke andere app. De bestanden in `Download/PS Multi Tools` blijven staan.

Verwijder de app op iPhone en iPad zoals elke andere app. iOS verwijdert ook de map van de app in de Bestanden-app. Verplaats bestanden die je wilt bewaren daarom eerst naar een andere plek.
