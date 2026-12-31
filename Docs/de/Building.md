<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Kompilieren

## Voraussetzungen

- [.NET 10 SDK](https://dotnet.microsoft.com/download) oder neuer
- PowerShell 7.4 oder neuer für das Release-Skript
- Visual Studio mit der Workload „Desktopentwicklung mit C++“, nur für `PSMT-Update.exe`
- Das Android SDK, nur für die Android-App. [Android Studio](https://developer.android.com/studio) installiert es. Der Build lädt die Plattform und die Build-Tools, die er braucht. Er findet oder lädt auch die richtige Java-Version
- Ein Mac mit Xcode 26 oder neuer, nur für die App für iPhone und iPad

## Projekte

| Ordner | Inhalt |
| --- | --- |
| `PSMultiTools` | Das Programm: Fenster, Designs, Seiten |
| `PSMultiTools.Core` | Dateiformate, Verbindungen zu Konsolen, Scanner der Bibliotheken, Downloads, Einstellungen. Verwendet die Benutzeroberfläche nicht |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, das Versionen vor 17 unter Windows aktualisiert |
| `PSMultiTools.Android` | Die App für Android, siehe [Android-App](#android-app) |
| `PSMultiTools.iOS` | Die App für iPhone und iPad, siehe [iOS-App](#ios-app) |
| `Libraries/Managed` | LibOrbisPkg und LibProsperoPkg, aus ihrem öffentlichen Quellcode erstellt |
| `Tools`, `Libraries`, `Drivers` | Externe Programme mit ihren Bibliotheken und Treibern, ein Ordner pro System. `Tools/Common` gilt für alle Systeme |
| `Translations` | Die Texte des Programms und der Anleitungen in allen Sprachen, siehe [Übersetzungen](Translations.md) |
| `www` | Die Website [psmulti.tools](https://psmulti.tools), siehe `www/README.md` |
| `Build` | Release-Skripte und Dateien für macOS und Linux |
| `Build/MacSignature` | Signiert das Release für macOS. Dafür ist kein Mac nötig |
| `Build/Translations` | Schreibt die Texte des Programms, der Apps und der Anleitungen in die Dateien für die Übersetzer, prüft sie und erstellt die übersetzten Anleitungen |
| `Build/Website` | Schreibt Namen und Beschreibungen der Tools in die Website |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Packen Emulatoren für das Release |
| `Build/macOS/Tools` | Skript und Änderungen für `fwpkg`, `pkg2zip` und `rcomage` unter macOS |
| `Installers` | Skripte, die unter Linux und FreeBSD die nötigen Pakete installieren |
| `.github/workflows` | Veröffentlichen die Website und bieten installierten Programmen ein neues Release an, siehe [Version veröffentlichen](#version-veröffentlichen) |

Jede Konsole hat einen eigenen Ordner in `PSMultiTools/Features`. Eine Modulklasse darin registriert die Bibliothek, die Tools und ihre Seiten.
Alle Farben kommen aus `PSMultiTools/Theme/Palettes.axaml`.

## Kompilieren und starten

```
dotnet build
dotnet run --project PSMultiTools
```

Der Build kopiert die externen Programme deines Systems in den Ausgabeordner. `-p:CopyTools=false` überspringt das.

## Android-App

Die App verwendet Kotlin und Jetpack Compose. Öffne den Ordner `PSMultiTools.Android` in Android Studio oder kompiliere die App auf der Kommandozeile und starte sie auf einem verbundenen Gerät:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Ordner | Inhalt |
| --- | --- |
| `core` | Dateiformate, Verbindungen zu Konsolen, Downloads und Einstellungen der Tools. Verwendet Android nicht, deshalb laufen die Tests auf dem Computer |
| `app` | Die Seiten, der Speicher, die Benachrichtigungen und alles andere, was Android braucht |
| `buildSrc` | Übernimmt Texte, Icons, Farben, Bilder, Lizenzen und den Download-Katalog aus den Dateien des Desktop-Programms |

Die App und das Desktop-Programm verwenden diese Dateien gemeinsam. Eine neue Übersetzung, ein neues Icon oder einen neuen Download fügst du nur einmal hinzu. Auch die Versionsnummer der App kommt aus `Directory.Build.props`.

| Befehl | Wirkung |
| --- | --- |
| `./gradlew :core:test` | Führt die Tests der Dateiformate und Verbindungen aus |
| `./gradlew :app:connectedDebugAndroidTest` | Führt die Tests für Speicher, Datenbanken, Bilder und Seiten auf einem verbundenen Gerät aus. Gradle entfernt die Debug-Version danach wieder vom Gerät |
| `./gradlew :app:lintRelease` | Prüft die App auf Fehler |
| `./gradlew :app:assembleRelease -PtestSigning` | Erstellt die Release-Version mit einem Testschlüssel für deine eigenen Geräte |

Die Debug-Version hat den Namen `com.psmultitools.debug`. Deshalb lässt sie sich neben der Release-Version `com.psmultitools` auf demselben Gerät installieren.

### Signaturschlüssel

Android installiert ein Update nur, wenn es dieselbe Signatur wie die installierte Version hat. Erstelle einen Schlüssel für alle Versionen und bewahre eine Kopie davon an einem sicheren Ort auf. Ohne diesen Schlüssel kannst du die App nicht mehr aktualisieren.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Lege die Datei in `PSMultiTools.Android` ab und erstelle daneben `keystore.properties`. git ignoriert beide Dateien:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS-App

Die App für iPhone und iPad verwendet Swift und SwiftUI und keine Pakete anderer Entwickler. Öffne `PSMultiTools.iOS/PSMultiTools.xcodeproj` in Xcode, wähle neben dem Schema `PSMultiTools` einen Simulator und klicke auf **Run**.

Auf deinem eigenen Gerät braucht die App deine Signatur. Ein kostenloser Apple Account genügt:

1. Melde dich in den Einstellungen von Xcode mit deinem Apple Account an.
2. Wähle das Projekt aus, dann das Target `PSMultiTools` und **Signing & Capabilities**. Wähle dein Team und gib einen eigenen Bundle Identifier ein, zum Beispiel `com.example.psmultitools`.
3. Verbinde das Gerät, wähle es neben dem Schema aus und klicke auf **Run**.
4. Vertraue auf dem Gerät deinem Account und schalte den Entwicklermodus ein, siehe [Erster Start](Installation.md#erster-start).

| Ordner | Inhalt |
| --- | --- |
| `Core` | Dateiformate, Verbindungen zu Konsolen, Bibliothek und Downloads. Verwendet die Benutzeroberfläche nicht, deshalb laufen die Tests in `CoreTests` auf dem Mac |
| `App` | Die Seiten, die Einstellungen, der Speicher, die Arbeit im Hintergrund und alles andere, was iOS braucht |
| `UITests` | Tests, die wie ein Mensch mit der App umgehen |
| `Scripts` | `prepare.sh` übernimmt Texte, Icons, Farben, Bilder, Lizenzen und Daten aus den Dateien des Desktop-Programms. Xcode führt das Skript vor jedem Build aus |

Die App verwendet diese Dateien gemeinsam mit dem Desktop-Programm und der Android-App. Auch ihre Versionsnummer kommt aus `Directory.Build.props`.

| Befehl | Wirkung |
| --- | --- |
| `swift test` in `PSMultiTools.iOS` | Führt die Tests der Dateiformate und Verbindungen auf dem Mac aus. Nur dieser Befehl braucht `Package.swift` |
| **Product > Test** in Xcode | Führt die UI-Tests auf dem gewählten Simulator oder Gerät aus. Das Schema heißt `PSMultiTools` |
| `./Build/iOS.sh` | Führt die Tests von `Core` aus und erstellt die Release-Datei `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

Die Release-Datei hat keine Signatur. Benutzer signieren sie [bei der Installation](Installation.md#iphone-und-ipad) mit ihrem eigenen Apple Account.

| Option von `Build/iOS.sh` | Wirkung |
| --- | --- |
| `--lists <folder>` | Fügt der App `ps1ids.txt`, `ps2ids.txt` und `dkeydb.html` aus diesem Ordner hinzu |
| `--output <folder>` | Schreibt die Release-Datei in einen anderen Ordner |
| `--no-tests` | Führt die Tests nicht aus |

## Release

```
./Build/Publish.ps1
```

Das Skript erstellt im Ordner `artifacts`:

- einen Ordner pro System mit dem startbereiten Programm
- `packages` mit den Update-Paketen, den Apps `AndroidUpdate.apk` und `iOSUpdate.ipa`, ihren SHA-256-Werten in `LatestBuild.json` sowie `PSMT-Update.exe`

Es prüft zuerst die Übersetzungen und bricht ab, wenn eine fehlt. Für die Android-App braucht es den [Signaturschlüssel](#signaturschlüssel). Die iOS-App lässt sich nur auf einem Mac erstellen: Führe dort `./Build/iOS.sh` aus und gib die Datei mit `-IosPackage` an.

Das Release für macOS erhält eine Signatur ohne Zertifikat. Sie umfasst alle Dateien. Deshalb fragt macOS beim Benutzer nach, statt das Programm als beschädigt zu melden. In `Contents/MacOS` dürfen dafür nur Programme liegen. Alles andere liegt in `Contents/Resources` und ist über Links am gewohnten Ort erreichbar. Mit einem Entwicklerzertifikat von Apple kannst du `PSMultiTools.app` neu signieren und von Apple prüfen lassen. Dann erscheint die Frage gar nicht mehr.

| Option | Wirkung |
| --- | --- |
| `-Targets win-x64` | Erstellt nur die genannten Systeme. `android` und `ios` sind die Apps |
| `-IosPackage <file>` | Die `.ipa`-Datei, die `Build/iOS.sh` auf einem Mac erstellt hat. Wenn du das Skript auf einem Mac ausführst, erstellt es die App selbst |
| `-DataFolder <folder>` | Fügt Dateien hinzu, die nicht zum Repository gehören, und erstellt vollständige Releases in `artifacts/release`, für macOS als `PSMultiTools.app`. Die Apps liegen als `PS-Multi-Tools-<version>-android.apk` und `PS-Multi-Tools-<version>-ios.ipa` im selben Ordner |
| `-PackageAddress <address>` | Der Ordner im Internet, aus dem installierte Programme die Pakete laden. Ohne diese Option kommen sie aus dem Repository. Siehe [Version veröffentlichen](#version-veröffentlichen) |
| `-UpdateRepository` | Kopiert die Pakete in den Stammordner des Repositorys, für Versionen, die nicht in einem GitHub-Release liegen |
| `-Notes "..."` | Ein kurzer Text zur Version |

Die Versionsnummer steht in `Directory.Build.props`.

### Version veröffentlichen

Die Pakete ab Version 17.1.0 liegen im GitHub-Release und nicht im Repository, weil sonst mehr als 400 MB pro Version in seinem Verlauf bleiben würden.

1. Setze die Versionsnummer in `Directory.Build.props` und führe `dotnet run --project Build/Website` aus.
2. Führe auf einem Mac `./Build/iOS.sh --lists <folder>` aus.
3. Führe das Release-Skript mit der Adresse des neuen Releases aus:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Erstelle auf GitHub ein Release als **Entwurf** mit dem Tag `v17.1.0`. Lade die Dateien aus `artifacts/release` und `artifacts/packages` hoch. `FreeBSDUpdate.zip`, `LatestBuild.txt` und `PSMT-Update.exe` sind nur für Versionen vor 17 und gehören nicht dazu.
5. Veröffentliche das Release, wenn alle Dateien da sind.

Mit der Veröffentlichung geht das Update live. Installierte Programme sehen in `LatestBuild.json` auf dem Branch `main` nach. Der Workflow **Update** nimmt diese Datei aus dem veröffentlichten Release, prüft, ob alle Pakete mit der richtigen Größe da sind, und schreibt sie nach `main`. Ab dann bietet jede Version 17 die neue an. Ein Entwurf oder ein Pre-Release ändert nichts. Der Workflow **Website** startet ebenfalls, damit die Download-Seite die neuen Dateien zeigt.

Versionen vor 17 laden `PSMT-Update.exe` oder `PSMTUpdate.sh` aus dem Repository. Beide installieren die Version, die in `LatestBuild.json` steht. Eine ältere Kopie dieser beiden Dateien nimmt stattdessen die Pakete im Repository. Diese bleiben bei Version 17.0.0, die dann die neueste findet.

### Dateien für vollständige Releases

Manche Funktionen brauchen Dateien, die nicht zum Repository gehören, weil sie von anderen Entwicklern stammen oder sehr groß sind. Lege sie in einem Datenordner ab und starte das Skript mit `-DataFolder`. Der Unterordner `Common` gilt für alle Systeme, `Windows`, `Linux` und `macOS` gelten für jeweils eines. Darin liegen die Dateien am selben Ort wie in `Tools`:

| Datei oder Ordner | Funktion |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titel von PS1- und PS2-Spielen |
| `libcrypt.txt` | PS-Classics-Pakete für europäische PS1-Spiele |
| `dkeydb.html` | Disc-Schlüssel von PS3-Images, Namen aus der Redump-Datenbank |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF-Wrapper, Projekte für die PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projekte für die PSX |
| `PS2/FMCB` | Installieren von FreeMcBoot auf einer Memory Card |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS-Classics-Pakete |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Konsoleninfos und Schnellaktionen |
| `NPXS40169`, `NPXS20102` | Webbrowser installieren |

Wenn eine Datei fehlt, betrifft das nur ihre Funktion. Die Seite nennt die Datei und den Ordner.

Die Apps übernehmen `ps1ids.txt`, `ps2ids.txt` und `dkeydb.html` aus dem Unterordner `Common`. Für die iOS-App gibst du diesen Unterordner mit der Option `--lists` von `Build/iOS.sh` an. In einer App ohne diese Dateien fügen Benutzer ihre eigenen in den Einstellungen hinzu.

### Emulatoren

Die Emulatoren sind nicht Teil des Programms. Diese Skripte laden die neuesten von den Seiten ihrer Projekte, prüfen sie und erstellen in `artifacts/release` ein Archiv pro System:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

Das erste erstellt die Archive für Windows und Linux. Das zweite erstellt die Archive für macOS und braucht einen Mac. Lade die Archive zusammen mit dem Release hoch. Die Website bietet sie an, wenn ihr Name `Emulators` enthält und wie die Dateien des Programms endet, zum Beispiel `Emulators-win-x64.zip`.

## Adresse des Download-Servers

Manche älteren Dateien haben keine offizielle Seite. Das Programm lädt sie vom Server des Autors. Seine Adresse steht nicht im Quellcode. Der Release-Build des Programms und der Apps liest sie aus `PSMultiTools.Core/Data/mirror.txt`. Diese Datei hat nur eine Zeile, und git ignoriert sie. Das Programm und die Apps funktionieren auch ohne sie, und du kannst in den Einstellungen eine Adresse eingeben.
