<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Installazione

PS Multi Tools funziona su Windows, Linux, macOS e FreeBSD e, come app, su Android, iPhone e iPad. Il runtime .NET fa parte del programma, quindi non devi installarlo.

| Sistema | Requisiti |
| --- | --- |
| Windows | Windows 10 o 11, a 64 bit |
| Linux | PC a 64 bit (x86-64) con un ambiente desktop, distribuzione del 2019 o successiva (glibc 2.28) |
| macOS | macOS 14 o versioni successive, Apple Silicon o Intel |
| FreeBSD | FreeBSD 14 o versioni successive con il livello di compatibilità Linux |
| Android | Telefono, pieghevole o tablet con Android 8 o versioni successive |
| iPhone e iPad | iOS 17, iPadOS 17 o versioni successive, un account Apple e un computer per la prima installazione |

## Windows

1. Scarica la versione più recente per Windows dalla [pagina delle release](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Estrai l'archivio in una cartella in cui puoi scrivere, per esempio `C:\PS Multi Tools`. Non usare `C:\Program Files`, perché gli aggiornamenti richiedono l'accesso in scrittura.
3. Avvia `PSMultiTools.exe`.

Alcuni strumenti richiedono un driver. La pagina dello strumento ti avvisa se manca:

| Driver | Necessario per |
| --- | --- |
| Adattatore per memory card (lo installa la pagina **Memory card**) | Memory card PS2 vere |
| [Npcap](https://npcap.com/#download) | PPPwn |
| Driver NBD (lo installa la pagina **Progetti** della PSX) | Disco rigido della PSX tramite la rete |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Visualizzazione di una partizione della PSX come unità |

Alcuni programmi esterni richiedono un runtime C++ di Microsoft. Il primo è già presente sulla maggior parte dei computer:

| Runtime | Necessario per |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Disco rigido della PSX tramite la rete |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Decriptazione dei contenuti della PS Vita |

## Linux

1. Scarica la versione più recente per Linux ed estraila, per esempio in `~/PS Multi Tools`.
2. Esegui una sola volta lo script di installazione per la tua distribuzione. Lo script installa i pacchetti di cui il programma ha bisogno e aggiunge una voce al menu dei programmi:

| Distribuzione | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Avvia `./PSMultiTools` o usa la voce nel menu dei programmi.

Gli script accettano due opzioni. `--minimal` installa solo ciò che serve per avviare il programma. `--dry-run` mostra i comandi e non modifica nulla.
Se sul tuo sistema manca `sudo`, diventa root con `su` ed esegui lo script. Il programma continua ad appartenere all'utente proprietario della sua cartella.

Se preferisci installare i pacchetti manualmente, questi sono i gruppi:

| Scopo | Debian e Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Avvio del programma | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Audio e video | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Pagine web all'interno del programma | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Masterizzazione di dischi | xorriso | xorriso | libisoburn |
| Adattatore per memory card della PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Decriptazione dei contenuti della PS Vita | libcurl4 | libcurl | curl |
| Unità della PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Immagini disco come unità | udisks2 | udisks2 | udisks2 |
| Emulatori dall'archivio della release | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Caratteri giapponesi, coreani e cinesi | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Programmi Windows | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Tutto è facoltativo tranne la prima riga. Se manca un pacchetto, l'unica funzione non disponibile è quella indicata.

Il programma si avvia sulle distribuzioni dal 2019 in poi. Due programmi esterni ne richiedono una più recente:

| Funzione | Distribuzioni minime richieste |
| --- | --- |
| Installazione di giochi sull'unità della PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Firma dei programmi PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

Se usi programmi Windows come `at9tool` tramite Wine, esegui una sola volta `./Installers/WineVCRuntimes.sh` senza sudo. Lo script installa i runtime C++ richiesti da questi programmi.

## macOS

1. Scarica la versione per il tuo Mac: `osx-arm64` per Apple Silicon, `osx-x64` per Intel.
2. Estraila e sposta `PSMultiTools.app` nella cartella `Applications`. Gli aggiornamenti e i tuoi file funzionano solo lì.
3. Avvia il programma. Non ha un certificato Apple a pagamento, quindi macOS segnala di non poterlo verificare. Premi **Fine**.
4. Apri **Impostazioni di Sistema > Privacy e sicurezza**, scorri verso il basso e premi **Apri comunque**. È necessario solo una volta.
5. macOS chiede se il programma può trovare i dispositivi nella rete locale. Consentilo, altrimenti nessuna console è raggiungibile.

Al posto dei passaggi 3 e 4 puoi rimuovere il contrassegno di download nel terminale:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Alcune funzioni usano pacchetti di [Homebrew](https://brew.sh):

| Pacchetto Homebrew | Necessario per |
| --- | --- |
| `brew install libusb libusb-compat` | Adattatore per memory card della PS3 |
| `brew install openssl@3` | Decriptazione dei programmi della PSP |
| `brew install --cask macfuse` | Visualizzazione di una partizione della PSX come cartella |
| `brew install --cask wine-stable` | Programmi Windows come `at9tool` |

Tutti i programmi inclusi funzionano su processori Apple e Intel. Sui processori Apple, Wine e alcuni emulatori richiedono Rosetta, che puoi installare con `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools per FreeBSD è il programma per Linux. Viene eseguito nel livello di compatibilità Linux.

1. Scarica la versione per Linux ed estraila.
2. Diventa root con `su` oppure usa `sudo` o `doas`, poi esegui `./Installers/FreeBSD_Installer.sh`. Lo script attiva il livello di compatibilità Linux e installa i pacchetti necessari. I pacchetti che hai già non vengono modificati.
3. Avvia `./PSMultiTools` con il tuo utente normale o usa la voce nel menu dei programmi.

Per i caratteri giapponesi, coreani o cinesi installa `noto-jp`, `noto-kr`, `noto-sc` o `noto-tc`.

Se `pkg` fa una domanda su una versione più recente di FreeBSD, rispondi `n` e aggiorna prima il sistema con `freebsd-update`. I pacchetti di quella versione potrebbero non avviarsi sulla tua.

Queste funzioni non sono disponibili su FreeBSD, perché il suo livello Linux non ha accesso all'hardware o manca una libreria. Le pagine lo segnalano:

- Unità della PSX
- Adattatore per memory card della PS3. I file immagine di memory card funzionano
- PPPwn
- Firma dei programmi PS5
- Pagine web e video all'interno del programma. Le pagine web si aprono nel tuo browser

## Android

1. Apri la [pagina delle release](https://github.com/SvenGDK/PS-Multi-Tools/releases) sul tuo dispositivo e scarica il file il cui nome termina con `android.apk`.
2. Apri il file. Android chiede se il tuo browser può installare app. Consentilo.
3. Avvia **PS Multi Tools**.

PS Multi Tools può anche [installare l'app](Tools-for-all-consoles.md#app-per-telefono-e-tablet) dal computer con un cavo. Senza cavo mostra un codice QR che puoi scansionare al posto del passaggio 1.

L'app chiede un'autorizzazione quando uno strumento ne ha bisogno per la prima volta:

| Autorizzazione | Necessario per |
| --- | --- |
| Dispositivi nelle vicinanze, da Android 17 in poi | Tutto ciò che si collega a una console nella tua rete |
| Notifiche, da Android 13 in poi | Avanzamento di trasferimenti e download mentre usi un'altra app |
| File, solo con Android da 8 a 10 | Salvataggio di file nella cartella `Download/PS Multi Tools` |
| Accesso a un'unità USB, per ogni unità | Lo strumento Scrittura su unità USB |

[Android](Android.md) descrive l'app ed elenca i suoi strumenti.

## iPhone e iPad

L'app non è disponibile su App Store e il suo file non è firmato. iOS avvia solo app firmate, quindi sei tu a firmare l'app: un programma sul tuo computer lo fa con il tuo account Apple e installa l'app. Questa procedura si chiama sideloading. Basta un account Apple gratuito.

### Installare con PS Multi Tools

PS Multi Tools per Windows, macOS e Linux firma e installa l'app da solo. Ti serve un cavo USB.

1. Su Windows installa l'app gratuita [Dispositivi Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) dal Microsoft Store e aprila una volta. Su Linux installa il pacchetto `usbmuxd`. Su un Mac non serve nulla.
2. Avvia PS Multi Tools e premi **Installa l'app** nella pagina iniziale.
3. Collega il dispositivo con il cavo e sbloccalo. Comparirà nell'elenco.
4. Premi **Installa**. Quando il dispositivo chiede se vuoi autorizzare il computer, tocca **Autorizza** e inserisci il codice del dispositivo.
5. Inserisci il tuo account Apple e la sua password. Poi inserisci il codice che Apple invia ai tuoi altri dispositivi o tramite SMS.
6. Continua con il [primo avvio](#primo-avvio). Dopo l'installazione anche la pagina mostra questi passaggi.

Il programma scarica la versione più recente da GitHub e ne controlla il valore SHA-256. Ottiene da Apple un certificato, un ID app e un profilo, con questi firma l'app e poi la copia sul dispositivo. La volta successiva devi solo premere **Reinstalla**.

La tua password viene controllata solo da Apple e il programma non la salva mai. Se non vuoi usare il tuo account per questo, creane un secondo. Può essere diverso da quello del dispositivo. [App per telefono e tablet](Tools-for-all-consoles.md#app-per-telefono-e-tablet) mostra chi riceve quali dati.

### Installare con un altro programma

Anche questi programmi installano l'app. AltStore e SideStore possono rinnovarla senza il cavo:

| Programma | Computer | Come l'app resta valida |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Devi reinstallare l'app ogni 7 giorni. Sideloadly può farlo per te se il dispositivo è collegato o si trova nella stessa rete Wi-Fi |
| [AltStore Classic](https://altstore.io) | Windows, macOS | AltStore rinnova l'app sul dispositivo. Il tuo computer deve essere acceso e nella stessa rete Wi-Fi |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | SideStore rinnova l'app sul dispositivo. Il computer ti serve solo per la prima installazione |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Per sviluppatori. Compila l'app dal codice sorgente, vedi [Compilazione](Building.md#app-ios) |

Questi programmi appartengono ad altri sviluppatori, quindi scaricali solo dalle pagine indicate nei link. Anche questi programmi chiedono il tuo account Apple e la sua password.

### Installare con Sideloadly

1. Su Windows installa iTunes e iCloud dalla pagina web di Apple. Le versioni del Microsoft Store non funzionano. La pagina di download di Sideloadly contiene i link a quelle giuste.
2. Installa [Sideloadly](https://sideloadly.io) e avvialo.
3. Apri la [pagina delle release](https://github.com/SvenGDK/PS-Multi-Tools/releases) sul computer e scarica il file il cui nome termina con `ios.ipa`.
4. Collega il dispositivo con il cavo, sbloccalo e tocca **Autorizza**.
5. Trascina il file nella finestra di Sideloadly, inserisci il tuo account Apple e premi **Start**. Inserisci il codice che ti invia Apple.
6. Continua con il [primo avvio](#primo-avvio).

### Installare con AltStore

1. Installa AltServer sul computer e AltStore sul dispositivo. AltStore mostra tutti i passaggi per [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) e [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Usa AltStore Classic. AltStore PAL installa solo app controllate da Apple.
2. Apri la [pagina delle release](https://github.com/SvenGDK/PS-Multi-Tools/releases) sul dispositivo e scarica il file il cui nome termina con `ios.ipa`.
3. Apri AltStore, vai in **My Apps**, premi **+** e scegli il file. AltServer deve essere in esecuzione sul computer.
4. Continua con il [primo avvio](#primo-avvio).

AltStore richiede iOS 17.4 o versioni successive.

### Installare con SideStore

1. Installa SideStore con il programma iloader sul computer. SideStore mostra [tutti i passaggi](https://docs.sidestore.io/docs/installation/prerequisites) per Windows, macOS e Linux.
2. Apri la [pagina delle release](https://github.com/SvenGDK/PS-Multi-Tools/releases) sul dispositivo e scarica il file il cui nome termina con `ios.ipa`.
3. Attiva la VPN impostata durante la configurazione di SideStore. Conduce solo al tuo dispositivo e non usa alcun server.
4. Apri SideStore, vai in **My Apps**, premi **+** e scegli il file.
5. Continua con il [primo avvio](#primo-avvio).

SideStore è ancora una versione beta. Su Linux [iloader](https://iloader.app) può anche installare direttamente il file. In questo caso devi ripetere la procedura ogni 7 giorni.

### Primo avvio

1. Sul dispositivo apri **Impostazioni > Generali > VPN e gestione dispositivo**, tocca il tuo account Apple e poi **Autorizza**. Da iOS 18 in poi il dispositivo si riavvia durante questo passaggio: conferma con **Consenti e riavvia**.
2. Apri **Impostazioni > Privacy e sicurezza > Modalità Sviluppo**, attivala e riavvia il dispositivo. Dopo il riavvio conferma la richiesta e inserisci il tuo codice. iOS ti avvisa che in questo modo la sicurezza del dispositivo si riduce. Senza la modalità Sviluppo non avvia alcuna app installata tramite sideloading.
3. Avvia **PS Multi Tools**. Quando ti colleghi per la prima volta a una console, iOS chiede se l'app può trovare i dispositivi nella tua rete locale. Consentilo, altrimenti nessuna console è raggiungibile.

I passaggi 1 e 2 sono necessari solo una volta. AltStore e SideStore li richiedono durante la loro installazione.

| Autorizzazione | Necessario per |
| --- | --- |
| Rete locale | Tutto ciò che si collega a una console |
| Notifiche | Messaggi sulle tue operazioni mentre usi un'altra app |
| Foto, solo per aggiungere elementi | Salvataggio di screenshot e video di una console nella tua libreria foto |

### Rinnovare o aggiornare l'app

- Dopo 7 giorni iOS non avvia più l'app e segnala che non è più disponibile. Installa di nuovo il file con lo stesso programma e lo stesso account Apple.
- AltStore e SideStore rinnovano l'app in background. Se il rinnovo non riesce, aprili e premi **Refresh All**.
- L'app ti avvisa quando c'è una nuova versione. Premi **Scarica** nella pagina **Informazioni** e installa il nuovo file nello stesso modo del primo.

Non eliminare l'app prima di rinnovarla o aggiornarla. Così le tue impostazioni e i tuoi file restano.

### Limiti di un account Apple gratuito

[Apple stabilisce questi limiti](https://developer.apple.com/help/account/basics/about-your-developer-account) per l'insieme di tutte le app installate tramite sideloading:

| Limite | Significato |
| --- | --- |
| 7 giorni | L'app si avvia per 7 giorni. Poi devi rinnovarla |
| 3 app su un dispositivo | Contano anche AltStore e SideStore |
| 10 ID app in 7 giorni | Ogni app installata tramite sideloading ne richiede almeno uno. PS Multi Tools ne richiede uno |
| 3 dispositivi in 7 giorni | Puoi installare app su un massimo di tre dispositivi |

Con un'iscrizione a pagamento all'[Apple Developer Program](https://developer.apple.com/programs/) l'app funziona per un massimo di un anno.

[iPhone e iPad](iOS.md) descrive l'app ed elenca i suoi strumenti.

## Emulatori

La release contiene anche un archivio con gli emulatori per il tuo sistema, per esempio `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Ti serve solo per giocare ai backup sul computer.

| Sistema | Emulatori | Che cosa fare |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Estrai l'archivio nella cartella di PS Multi Tools. In questo modo la cartella `Emulators` si trova accanto a `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Estrai l'archivio nella cartella di PS Multi Tools. In questo modo la cartella `Emulators` si trova accanto a `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Sposta gli emulatori nella cartella `Applications` |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Sposta gli emulatori nella cartella `Applications` |

Per i giochi PS1 su Linux e macOS installa manualmente [DuckStation](https://www.duckstation.org). La sua licenza non consente ad altri di distribuirlo. La pagina **Emulatori** mostra quali emulatori sono stati trovati. Usa anche gli emulatori che hai installato tu. Su FreeBSD installali con `pkg`.

## Aggiornamento

All'avvio il programma cerca una nuova versione. Puoi disattivare questa funzione nelle impostazioni.

1. Apri **Informazioni** e premi **Cerca aggiornamenti**.
2. Premi **Installa e riavvia**. Il programma scarica il pacchetto, ne controlla il valore SHA-256, sostituisce i propri file e si riavvia. Le tue impostazioni e i tuoi file in `Tools` restano.

Se non è possibile sostituire un file, la vecchia versione resta intatta e dopo il riavvio ti indica il motivo.

Le versioni precedenti alla 17 si aggiornano con la propria funzione di aggiornamento. Questa scarica la versione 17 e al primo avvio rimuove circa 300 file della vecchia versione.

Anche l'app per Android ti avvisa quando c'è una nuova versione. Premi **Scarica** nella pagina **Informazioni** e apri il file scaricato. Le tue impostazioni restano.

Anche l'app per iPhone e iPad ti avvisa quando c'è una nuova versione. [Installala sopra quella vecchia](#rinnovare-o-aggiornare-lapp).

## Dove il programma salva i suoi file

| | Windows | Linux e FreeBSD | macOS |
| --- | --- | --- | --- |
| Impostazioni e log | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Copertine e file temporanei | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Le impostazioni della versione 16 (`psmt-config.ini`) vengono importate al primo avvio.

Dopo un'installazione su un iPhone o iPad, la cartella delle impostazioni contiene anche il file `apple.dat`. Questo file contiene la tua sessione di accesso e la chiave per la firma, ma non la tua password. Può leggerlo solo il tuo utente. **Esci dall'account** nella pagina **App per telefono e tablet** rimuove la sessione.

Su Android le impostazioni, le copertine e i file temporanei si trovano all'interno dell'app. I file creati dagli strumenti sono in `Download/PS Multi Tools`. Puoi scegliere un'altra cartella nelle impostazioni.

Anche su iPhone e iPad le impostazioni, le copertine e i file temporanei si trovano all'interno dell'app. I file creati dagli strumenti si trovano nell'app File, alla posizione **Su iPhone > PS Multi Tools** o **Su iPad > PS Multi Tools**. Puoi scegliere un'altra cartella nelle impostazioni.

## Rimuovere il programma

Elimina la cartella del programma e le due cartelle della tabella qui sopra. Su Linux elimina anche `~/.local/share/applications/ps-multi-tools.desktop`.
Se apri i file `.pkg` con PS Multi Tools, prima disattiva questa opzione nelle impostazioni.

Su Android disinstalla l'app come qualsiasi altra. I file in `Download/PS Multi Tools` restano.

Su iPhone e iPad elimina l'app come qualsiasi altra. iOS elimina anche la sua cartella nell'app File, quindi prima sposta altrove i file che vuoi conservare.
