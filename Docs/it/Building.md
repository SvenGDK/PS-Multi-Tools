<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Compilazione

## Requisiti

- [.NET 10 SDK](https://dotnet.microsoft.com/download) o versioni successive
- PowerShell 7.4 o versioni successive per lo script di release
- Visual Studio con il carico di lavoro “Sviluppo di applicazioni desktop con C++”, solo per `PSMT-Update.exe`
- Android SDK, solo per l'app Android. Lo installa [Android Studio](https://developer.android.com/studio). La compilazione scarica la piattaforma e gli strumenti di build necessari. Inoltre trova o scarica la versione giusta di Java
- Un Mac con Xcode 26 o versioni successive, solo per l'app per iPhone e iPad

## Progetti

| Cartella | Contenuto |
| --- | --- |
| `PSMultiTools` | Il programma: finestra, temi, pagine |
| `PSMultiTools.Core` | Formati di file, connessioni alle console, scansione delle raccolte, download, impostazioni. Non usa l'interfaccia utente |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, che aggiorna su Windows le versioni precedenti alla 17 |
| `PSMultiTools.Android` | L'app per Android, vedi [App Android](#app-android) |
| `PSMultiTools.iOS` | L'app per iPhone e iPad, vedi [App iOS](#app-ios) |
| `Libraries/Managed` | LibOrbisPkg e LibProsperoPkg, compilate dai loro sorgenti pubblici |
| `Tools`, `Libraries`, `Drivers` | Programmi esterni con le loro librerie e i loro driver, una cartella per ogni sistema. `Tools/Common` vale per tutti i sistemi |
| `Translations` | I testi del programma e delle guide in tutte le lingue, vedi [Traduzioni](Translations.md) |
| `www` | Il sito web [psmulti.tools](https://psmulti.tools), vedi `www/README.md` |
| `Build` | Script di release e file per macOS e Linux |
| `Build/MacSignature` | Firma la release per macOS. Non richiede un Mac |
| `Build/Translations` | Scrive i testi del programma, delle app e delle guide nei file per i traduttori, li controlla e crea le guide tradotte |
| `Build/Website` | Scrive nel sito web i nomi e le descrizioni degli strumenti |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Creano gli archivi con gli emulatori per la release |
| `Build/macOS/Tools` | Script e modifiche di `fwpkg`, `pkg2zip` e `rcomage` per macOS |
| `Installers` | Script che installano i pacchetti necessari su Linux e FreeBSD |
| `.github/workflows` | Pubblicano il sito web e propongono una nuova release ai programmi installati, vedi [Pubblicare una versione](#pubblicare-una-versione) |

Ogni console ha la propria cartella in `PSMultiTools/Features`. Lì una classe modulo registra la raccolta, gli strumenti e le loro pagine.
Tutti i colori provengono da `PSMultiTools/Theme/Palettes.axaml`.

## Compilare e avviare

```
dotnet build
dotnet run --project PSMultiTools
```

La compilazione copia i programmi esterni del tuo sistema nella cartella di output. `-p:CopyTools=false` salta questo passaggio.

## App Android

L'app usa Kotlin e Jetpack Compose. Apri la cartella `PSMultiTools.Android` in Android Studio oppure compila l'app dalla riga di comando e avviala su un dispositivo collegato:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Cartella | Contenuto |
| --- | --- |
| `core` | Formati di file, connessioni alle console, download e impostazioni degli strumenti. Non usa Android, quindi i suoi test vengono eseguiti sul computer |
| `app` | Le pagine, l'archiviazione, le notifiche e tutto il resto che richiede Android |
| `buildSrc` | Prende testi, icone, colori, immagini, licenze e il catalogo dei download dai file del programma per computer |

L'app e il programma per computer condividono questi file. Basta aggiungere una sola volta una nuova traduzione, una nuova icona o un nuovo download. Anche il numero di versione dell'app proviene da `Directory.Build.props`.

| Comando | Effetto |
| --- | --- |
| `./gradlew :core:test` | Esegue i test dei formati di file e delle connessioni |
| `./gradlew :app:connectedDebugAndroidTest` | Esegue su un dispositivo collegato i test di archiviazione, database, immagini e pagine. Al termine Gradle rimuove dal dispositivo la versione di debug |
| `./gradlew :app:lintRelease` | Controlla se l'app contiene errori |
| `./gradlew :app:assembleRelease -PtestSigning` | Compila la versione release con una chiave di prova per i tuoi dispositivi |

La versione di debug si chiama `com.psmultitools.debug`, quindi può trovarsi su un dispositivo insieme alla versione release `com.psmultitools`.

### Chiave di firma

Android installa un aggiornamento solo se ha la stessa firma della versione installata. Crea una sola chiave per tutte le versioni e conservane una copia in un luogo sicuro. Senza questa chiave non puoi più aggiornare l'app.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Metti il file in `PSMultiTools.Android` e crea `keystore.properties` nella stessa cartella. git ignora entrambi i file:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## App iOS

L'app per iPhone e iPad usa Swift e SwiftUI e nessun pacchetto di altri sviluppatori. Apri `PSMultiTools.iOS/PSMultiTools.xcodeproj` in Xcode, scegli un simulatore accanto allo schema `PSMultiTools` e premi **Run**.

Sul tuo dispositivo l'app ha bisogno della tua firma. Basta un account Apple gratuito:

1. Accedi con il tuo account Apple nelle impostazioni di Xcode.
2. Seleziona il progetto, poi il target `PSMultiTools` e **Signing & Capabilities**. Scegli il tuo team e inserisci un bundle identifier a tua scelta, per esempio `com.example.psmultitools`.
3. Collega il dispositivo, sceglilo accanto allo schema e premi **Run**.
4. Autorizza il tuo account sul dispositivo e attiva la modalità Sviluppo, vedi [Primo avvio](Installation.md#primo-avvio).

| Cartella | Contenuto |
| --- | --- |
| `Core` | Formati di file, connessioni alle console, raccolta e download. Non usa l'interfaccia utente, quindi i suoi test in `CoreTests` vengono eseguiti sul Mac |
| `App` | Le pagine, le impostazioni, l'archiviazione, il lavoro in background e tutto il resto che richiede iOS |
| `UITests` | Test che usano l'app come farebbe una persona |
| `Scripts` | `prepare.sh` prende testi, icone, colori, immagini, licenze e dati dai file del programma per computer. Xcode lo esegue prima di ogni compilazione |

L'app condivide questi file con il programma per computer e con l'app Android. Anche il suo numero di versione proviene da `Directory.Build.props`.

| Comando | Effetto |
| --- | --- |
| `swift test` in `PSMultiTools.iOS` | Esegue sul Mac i test dei formati di file e delle connessioni. Solo questo comando richiede `Package.swift` |
| **Product > Test** in Xcode | Esegue i test dell'interfaccia utente sul simulatore o sul dispositivo scelto. Lo schema è `PSMultiTools` |
| `./Build/iOS.sh` | Esegue i test di `Core` e crea il file di release `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

Il file di release non è firmato. Gli utenti lo firmano con il proprio account Apple quando [lo installano](Installation.md#iphone-e-ipad).

| Opzione di `Build/iOS.sh` | Effetto |
| --- | --- |
| `--lists <folder>` | Aggiunge all'app `ps1ids.txt`, `ps2ids.txt` e `dkeydb.html` presi da questa cartella |
| `--output <folder>` | Scrive il file di release in un'altra cartella |
| `--no-tests` | Non esegue i test |

## Release

```
./Build/Publish.ps1
```

Lo script crea nella cartella `artifacts`:

- una cartella per ogni sistema con il programma pronto all'avvio
- `packages` con i pacchetti di aggiornamento, le app `AndroidUpdate.apk` e `iOSUpdate.ipa`, i loro valori SHA-256 in `LatestBuild.json` e `PSMT-Update.exe`

Prima controlla le traduzioni e si ferma se ne manca una. Per l'app Android richiede la [chiave di firma](#chiave-di-firma). Solo un Mac può compilare l'app iOS: esegui lì `./Build/iOS.sh` e indica il file ottenuto con `-IosPackage`.

La release per macOS riceve una firma senza certificato. La firma copre tutti i file, quindi macOS chiede conferma all'utente invece di segnalare che il programma è danneggiato. Per questo motivo `Contents/MacOS` può contenere solo programmi. Tutto il resto si trova in `Contents/Resources` e grazie ai link resta raggiungibile nel posto abituale. Con un certificato per sviluppatori di Apple puoi firmare di nuovo `PSMultiTools.app` e farlo controllare da Apple. In questo caso la domanda non compare affatto.

| Opzione | Effetto |
| --- | --- |
| `-Targets win-x64` | Compila solo i sistemi indicati. `android` e `ios` sono le app |
| `-IosPackage <file>` | Il file `.ipa` creato da `Build/iOS.sh` su un Mac. Se esegui lo script su un Mac, è lo script stesso a compilare l'app |
| `-DataFolder <folder>` | Aggiunge file che non fanno parte del repository e crea release complete in `artifacts/release`, per macOS come `PSMultiTools.app`. Le app sono `PS-Multi-Tools-<version>-android.apk` e `PS-Multi-Tools-<version>-ios.ipa` nella stessa cartella |
| `-PackageAddress <address>` | La cartella su internet da cui i programmi installati scaricano i pacchetti. Senza questa opzione i pacchetti provengono dal repository. Vedi [Pubblicare una versione](#pubblicare-una-versione) |
| `-UpdateRepository` | Copia i pacchetti nella cartella principale del repository, per le versioni che non si trovano in una release di GitHub |
| `-Notes "..."` | Un breve testo sulla versione |

Il numero di versione si trova in `Directory.Build.props`.

### Pubblicare una versione

I pacchetti della versione 17.1.0 e delle successive si trovano nella release di GitHub e non nel repository, perché nella sua cronologia resterebbero più di 400 MB per ogni versione.

1. Imposta il numero di versione in `Directory.Build.props` ed esegui `dotnet run --project Build/Website`.
2. Esegui `./Build/iOS.sh --lists <folder>` su un Mac.
3. Esegui lo script di release con l'indirizzo della nuova release:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Crea su GitHub una release come **bozza**, con il tag `v17.1.0`. Carica i file da `artifacts/release` e `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` e `PSMT-Update.exe` servono solo alle versioni precedenti alla 17 e non ne fanno parte.
5. Pubblica la release quando ci sono tutti i file.

Con la pubblicazione l'aggiornamento diventa disponibile. I programmi installati leggono `LatestBuild.json` nel branch `main`. Il workflow **Update** prende questo file dalla release pubblicata, controlla che ci siano tutti i pacchetti con la dimensione giusta e lo scrive in `main`. Da quel momento ogni versione 17 propone quella nuova. Una bozza o una pre-release non cambia nulla. Si avvia anche il workflow **Website**, così la pagina dei download mostra i nuovi file.

Le versioni precedenti alla 17 scaricano `PSMT-Update.exe` o `PSMTUpdate.sh` dal repository. Entrambi installano la versione indicata in `LatestBuild.json`. Una copia meno recente di questi due file usa invece i pacchetti nel repository. Questi restano alla versione 17.0.0, che poi trova la più recente.

### File per le release complete

Alcune funzioni richiedono file che non fanno parte del repository, perché appartengono ad altri sviluppatori o sono molto grandi. Mettili in una cartella dei dati e avvia lo script con `-DataFolder`. La sottocartella `Common` vale per tutti i sistemi, mentre `Windows`, `Linux` e `macOS` valgono per un solo sistema. All'interno, i file si trovano nella stessa posizione che hanno in `Tools`:

| File o cartella | Funzione |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titoli dei giochi PS1 e PS2 |
| `libcrypt.txt` | Pacchetti PS Classics per giochi PS1 europei |
| `dkeydb.html` | Chiavi dei dischi per le immagini PS3, nomi del database Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Convertitore KELF, progetti per la PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Progetti per la PSX |
| `PS2/FMCB` | Installazione di FreeMcBoot su una memory card |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | Pacchetti PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Info console e azioni rapide |
| `NPXS40169`, `NPXS20102` | Installa browser web |

Se manca un file, ne risente solo la funzione che lo usa. La pagina indica il file e la cartella.

Le app prendono `ps1ids.txt`, `ps2ids.txt` e `dkeydb.html` dalla sottocartella `Common`. Per l'app iOS indica questa sottocartella con l'opzione `--lists` di `Build/iOS.sh`. In un'app senza questi file, gli utenti aggiungono i propri nelle impostazioni.

### Emulatori

Gli emulatori non fanno parte del programma. Questi script scaricano le versioni più recenti dalle pagine dei rispettivi progetti, le controllano e creano un archivio per ogni sistema in `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

Il primo crea gli archivi per Windows e Linux, il secondo quelli per macOS e richiede un Mac. Carica gli archivi insieme alla release. Il sito web li propone se i loro nomi contengono `Emulators` e terminano come i file del programma, per esempio `Emulators-win-x64.zip`.

## Indirizzo del server di download

Alcuni file meno recenti non hanno una pagina ufficiale. Il programma li scarica dal server dell'autore. L'indirizzo del server non fa parte del codice sorgente. La build release del programma e delle app lo legge da `PSMultiTools.Core/Data/mirror.txt`, un file di una sola riga che git ignora. Il programma e le app funzionano anche senza questo file, e puoi inserire un indirizzo nelle impostazioni.
