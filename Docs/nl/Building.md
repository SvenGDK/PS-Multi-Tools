<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Bouwen

## Vereisten

- [.NET 10 SDK](https://dotnet.microsoft.com/download) of nieuwer
- PowerShell 7.4 of nieuwer voor het releasescript
- Visual Studio met de workload “Desktop development with C++”, alleen voor `PSMT-Update.exe`
- De Android SDK, alleen voor de Android-app. [Android Studio](https://developer.android.com/studio) installeert die. De build downloadt het platform en de buildtools die nodig zijn. De build zoekt ook de juiste versie van Java of downloadt die
- Een Mac met Xcode 26 of nieuwer, alleen voor de app voor iPhone en iPad

## Projecten

| Map | Inhoud |
| --- | --- |
| `PSMultiTools` | Het programma: venster, thema's, pagina's |
| `PSMultiTools.Core` | Bestandsindelingen, verbindingen met consoles, scanners voor de bibliotheken, downloads, instellingen. Dit deel gebruikt de gebruikersinterface niet |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, dat op Windows versies vóór 17 bijwerkt |
| `PSMultiTools.Android` | De app voor Android, zie [Android-app](#android-app) |
| `PSMultiTools.iOS` | De app voor iPhone en iPad, zie [iOS-app](#ios-app) |
| `Libraries/Managed` | LibOrbisPkg en LibProsperoPkg, gebouwd vanuit hun openbare broncode |
| `Tools`, `Libraries`, `Drivers` | Externe programma's met hun bibliotheken en stuurprogramma's, één map per systeem. `Tools/Common` is voor alle systemen |
| `Translations` | De teksten van het programma en van de handleidingen in alle talen, zie [Vertalingen](Translations.md) |
| `www` | De website [psmulti.tools](https://psmulti.tools), zie `www/README.md` |
| `Build` | Releasescripts en bestanden voor macOS en Linux |
| `Build/MacSignature` | Ondertekent de release voor macOS. Daarvoor is geen Mac nodig |
| `Build/Translations` | Schrijft de teksten van het programma, de apps en de handleidingen naar de bestanden voor de vertalers, controleert ze en maakt de vertaalde handleidingen |
| `Build/Website` | Zet de namen en beschrijvingen van de tools op de website |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Verpakken de emulators voor de release |
| `Build/macOS/Tools` | Script en wijzigingen om `fwpkg`, `pkg2zip` en `rcomage` voor macOS te bouwen |
| `Installers` | Scripts die de benodigde pakketten op Linux en FreeBSD installeren |
| `.github/workflows` | Publiceren de website en bieden geïnstalleerde programma's een nieuwe release aan, zie [Versie publiceren](#versie-publiceren) |

Elke console heeft een eigen map in `PSMultiTools/Features`. Een moduleklasse daarin registreert de bibliotheek, de tools en hun pagina's.
Alle kleuren komen uit `PSMultiTools/Theme/Palettes.axaml`.

## Bouwen en starten

```
dotnet build
dotnet run --project PSMultiTools
```

De build kopieert de externe programma's voor je systeem naar de uitvoermap. Met `-p:CopyTools=false` sla je dit over.

## Android-app

De app gebruikt Kotlin en Jetpack Compose. Open de map `PSMultiTools.Android` in Android Studio, of bouw de app op de opdrachtregel en start hem op een aangesloten apparaat:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Map | Inhoud |
| --- | --- |
| `core` | Bestandsindelingen, verbindingen met consoles, downloads en instellingen van de tools. Dit deel gebruikt Android niet, dus de tests draaien op de computer |
| `app` | De pagina's, opslag, meldingen en al het andere waarvoor Android nodig is |
| `buildSrc` | Haalt teksten, pictogrammen, kleuren, afbeeldingen, licenties en de downloadcatalogus uit de bestanden van het desktopprogramma |

De app en het desktopprogramma delen deze bestanden. Een nieuwe vertaling, een nieuw pictogram of een nieuwe download voeg je maar één keer toe. Ook het versienummer van de app komt uit `Directory.Build.props`.

| Opdracht | Effect |
| --- | --- |
| `./gradlew :core:test` | Voert de tests van de bestandsindelingen en verbindingen uit |
| `./gradlew :app:connectedDebugAndroidTest` | Voert de tests van opslag, databases, afbeeldingen en pagina's uit op een aangesloten apparaat. Gradle verwijdert de debugversie daarna van het apparaat |
| `./gradlew :app:lintRelease` | Controleert de app op fouten |
| `./gradlew :app:assembleRelease -PtestSigning` | Bouwt de releaseversie met een testsleutel voor je eigen apparaten |

De debugversie heet `com.psmultitools.debug`. Daardoor kan die op een apparaat naast de releaseversie `com.psmultitools` staan.

### Ondertekeningssleutel

Android installeert een update alleen als die dezelfde handtekening heeft als de geïnstalleerde versie. Maak één sleutel voor alle versies en bewaar een kopie ervan op een veilige plek. Zonder deze sleutel kun je de app niet meer bijwerken.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Zet het bestand in `PSMultiTools.Android` en maak daarnaast `keystore.properties` aan. git negeert beide bestanden:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS-app

De app voor iPhone en iPad gebruikt Swift en SwiftUI en geen pakketten van andere ontwikkelaars. Open `PSMultiTools.iOS/PSMultiTools.xcodeproj` in Xcode, kies een simulator naast het scheme `PSMultiTools` en klik op **Run**.

Op je eigen apparaat heeft de app jouw handtekening nodig. Een gratis Apple Account is genoeg:

1. Log via de instellingen van Xcode in met je Apple Account.
2. Selecteer het project, daarna het target `PSMultiTools` en **Signing & Capabilities**. Kies je team en voer een eigen bundle identifier in, bijvoorbeeld `com.example.psmultitools`.
3. Sluit het apparaat aan, kies het naast het scheme en klik op **Run**.
4. Vertrouw je account op het apparaat en schakel de ontwikkelaarsmodus in, zie [Eerste start](Installation.md#eerste-start).

| Map | Inhoud |
| --- | --- |
| `Core` | Bestandsindelingen, verbindingen met consoles, bibliotheek en downloads. Dit deel gebruikt de gebruikersinterface niet, dus de tests in `CoreTests` draaien op de Mac |
| `App` | De pagina's, instellingen, opslag, achtergrondtaken en al het andere waarvoor iOS nodig is |
| `UITests` | Tests die de app bedienen zoals een mens |
| `Scripts` | `prepare.sh` haalt teksten, pictogrammen, kleuren, afbeeldingen, licenties en gegevens uit de bestanden van het desktopprogramma. Xcode voert het script vóór elke build uit |

De app deelt deze bestanden met het desktopprogramma en de Android-app. Ook het versienummer komt uit `Directory.Build.props`.

| Opdracht | Effect |
| --- | --- |
| `swift test` in `PSMultiTools.iOS` | Voert de tests van de bestandsindelingen en verbindingen uit op de Mac. Alleen deze opdracht heeft `Package.swift` nodig |
| **Product > Test** in Xcode | Voert de UI-tests uit op de gekozen simulator of het gekozen apparaat. Het scheme is `PSMultiTools` |
| `./Build/iOS.sh` | Voert de tests van `Core` uit en maakt het releasebestand `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

Het releasebestand is niet ondertekend. Gebruikers ondertekenen het met hun eigen Apple Account als ze het [installeren](Installation.md#iphone-en-ipad).

| Optie van `Build/iOS.sh` | Effect |
| --- | --- |
| `--lists <folder>` | Voegt `ps1ids.txt`, `ps2ids.txt` en `dkeydb.html` uit deze map toe aan de app |
| `--output <folder>` | Schrijft het releasebestand naar een andere map |
| `--no-tests` | Voert de tests niet uit |

## Release

```
./Build/Publish.ps1
```

Het script maakt in de map `artifacts`:

- één map per systeem met het programma, klaar om te starten
- `packages` met de updatepakketten, de apps `AndroidUpdate.apk` en `iOSUpdate.ipa`, hun SHA-256-waarden in `LatestBuild.json`, en `PSMT-Update.exe`

Het script controleert eerst de vertalingen en stopt als er een ontbreekt. Voor de Android-app heeft het de [ondertekeningssleutel](#ondertekeningssleutel) nodig. De iOS-app kan alleen op een Mac worden gebouwd: voer daar `./Build/iOS.sh` uit en geef het bestand op met `-IosPackage`.

De release voor macOS krijgt een handtekening zonder certificaat. Die geldt voor alle bestanden, zodat macOS de gebruiker om toestemming vraagt in plaats van het programma beschadigd te noemen. Daarvoor mogen in `Contents/MacOS` alleen programma's staan. Al het andere staat in `Contents/Resources`, en koppelingen houden het op de gebruikelijke plek beschikbaar. Met een ontwikkelaarscertificaat van Apple kun je `PSMultiTools.app` opnieuw ondertekenen en door Apple laten controleren. Dan verschijnt de vraag helemaal niet.

| Optie | Effect |
| --- | --- |
| `-Targets win-x64` | Bouwt alleen de genoemde systemen. `android` en `ios` zijn de apps |
| `-IosPackage <file>` | Het `.ipa`-bestand dat `Build/iOS.sh` op een Mac heeft gemaakt. Als je het script op een Mac uitvoert, bouwt het de app zelf |
| `-DataFolder <folder>` | Voegt bestanden toe die niet in de repository staan en maakt volledige releases in `artifacts/release`, voor macOS als `PSMultiTools.app`. De apps staan als `PS-Multi-Tools-<version>-android.apk` en `PS-Multi-Tools-<version>-ios.ipa` in dezelfde map |
| `-PackageAddress <address>` | De map op internet waaruit geïnstalleerde programma's de pakketten downloaden. Zonder deze optie komen ze uit de repository. Zie [Versie publiceren](#versie-publiceren) |
| `-UpdateRepository` | Kopieert de pakketten naar de hoofdmap van de repository, voor versies die niet in een GitHub-release staan |
| `-Notes "..."` | Een korte tekst over de versie |

Het versienummer staat in `Directory.Build.props`.

### Versie publiceren

De pakketten van versie 17.1.0 en later staan in de GitHub-release en niet in de repository. Anders zou er per versie meer dan 400 MB in de geschiedenis van de repository achterblijven.

1. Pas het versienummer in `Directory.Build.props` aan en voer `dotnet run --project Build/Website` uit.
2. Voer `./Build/iOS.sh --lists <folder>` uit op een Mac.
3. Voer het releasescript uit met het adres van de nieuwe release:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Maak op GitHub een release als **draft**, met de tag `v17.1.0`. Upload de bestanden uit `artifacts/release` en `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` en `PSMT-Update.exe` zijn alleen voor versies vóór 17 en horen er niet bij.
5. Publiceer de release als alle bestanden er staan.

Door het publiceren komt de update beschikbaar. Geïnstalleerde programma's kijken in `LatestBuild.json` op de branch `main`. De workflow **Update** haalt dit bestand uit de gepubliceerde release, controleert of alle pakketten aanwezig zijn en de juiste grootte hebben, en schrijft het bestand naar `main`. Vanaf dat moment biedt elke versie 17 de nieuwe versie aan. Een draft of pre-release verandert niets. Ook de workflow **Website** start, zodat de downloadpagina de nieuwe bestanden toont.

Versies vóór 17 downloaden `PSMT-Update.exe` of `PSMTUpdate.sh` uit de repository. Beide installeren de versie die in `LatestBuild.json` staat. Een oudere kopie van deze twee bestanden gebruikt in plaats daarvan de pakketten in de repository. Die blijven op versie 17.0.0, die daarna de nieuwste vindt.

### Bestanden voor volledige releases

Sommige functies hebben bestanden nodig die niet in de repository staan, omdat ze van andere ontwikkelaars zijn of erg groot zijn. Zet ze in een datamap en start het script met `-DataFolder`. De submap `Common` is voor alle systemen. `Windows`, `Linux` en `macOS` zijn elk voor één systeem. Daarin staan de bestanden op dezelfde plek als in `Tools`:

| Bestand of map | Functie |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titels van PS1- en PS2-games |
| `libcrypt.txt` | PS Classics-pakketten voor Europese PS1-games |
| `dkeydb.html` | Discsleutels van PS3-images, namen uit de Redump-database |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF-wrapper, projecten voor de PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projecten voor de PSX |
| `PS2/FMCB` | FreeMcBoot installeren op een geheugenkaart |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classics-pakketten |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Console-info en snelle acties |
| `NPXS40169`, `NPXS20102` | Webbrowser installeren |

Als er een bestand ontbreekt, werkt alleen de functie die het nodig heeft niet. De pagina noemt het bestand en de map.

De apps halen `ps1ids.txt`, `ps2ids.txt` en `dkeydb.html` uit de submap `Common`. Geef deze submap voor de iOS-app op met de optie `--lists` van `Build/iOS.sh`. In een app zonder deze bestanden voegen gebruikers hun eigen bestanden toe in de instellingen.

### Emulators

De emulators maken geen deel uit van het programma. Deze scripts downloaden de nieuwste versies van de projectpagina's, controleren ze en maken per systeem één archief in `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

Het eerste script maakt de archieven voor Windows en Linux. Het tweede maakt de archieven voor macOS en heeft een Mac nodig. Upload de archieven samen met de release. De website biedt ze aan als hun naam `Emulators` bevat en net zo eindigt als de bestanden van het programma, bijvoorbeeld `Emulators-win-x64.zip`.

## Adres van de downloadserver

Sommige oudere bestanden hebben geen officiële pagina. Het programma downloadt ze van de server van de maker. Het adres daarvan staat niet in de broncode. De releasebuild van het programma en van de apps leest het uit `PSMultiTools.Core/Data/mirror.txt`, een bestand van één regel dat git negeert. Ook zonder dit bestand werkt alles. Je kunt dan in de instellingen een adres invoeren.
