<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Risoluzione dei problemi

## Il programma non si avvia

| Sistema | Che cosa fare |
| --- | --- |
| Windows | Prima estrai l'intero archivio. Non avviare il programma dall'interno dell'archivio. |
| Linux | Esegui lo script di installazione per la tua distribuzione, vedi [Installazione](Installation.md). Avvia il programma in un terminale per vedere il messaggio. `Couldn't find a valid ICU package` significa che manca il pacchetto `libicu`. |
| macOS | “PSMultiTools.app non è stata aperta”: premi **Fine**, poi **Apri comunque** in **Impostazioni di Sistema > Privacy e sicurezza**. “PSMultiTools.app è danneggiato” compare se sono stati aggiunti file al programma prima del suo primo avvio. Rimuovi il contrassegno di download con `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Controlla con `kldstat` che il modulo `linux64.ko` sia caricato. `service linux start` lo carica. |
| Android | L'app richiede Android 8 o versioni successive. “App non installata poiché il pacchetto è in conflitto con un pacchetto esistente” significa che sul dispositivo c'è una versione con un'altra firma, per esempio una tua build. Prima disinstalla quella versione. |
| iPhone e iPad | “Sviluppatore non autorizzato” o “Azienda di sviluppo non autorizzata”: autorizza il tuo account Apple in **Impostazioni > Generali > VPN e gestione dispositivo**. “È richiesta la modalità Sviluppo”: attivala in **Impostazioni > Privacy e sicurezza**. “Impossibile verificare l'app”: collega il dispositivo a internet e riprova. “PS Multi Tools” non è più disponibile: i 7 giorni della tua firma sono scaduti, [rinnova l'app](Installation.md#rinnovare-o-aggiornare-lapp). |

## L'app non si installa su un iPhone o iPad

| Problema | Che cosa fare |
| --- | --- |
| Il computer non trova il dispositivo | Sblocca il dispositivo e tocca **Autorizza**. Prova un altro cavo. Su Windows, PS Multi Tools richiede l'app “Dispositivi Apple” dal Microsoft Store. Aprila una volta. Sideloadly invece richiede iTunes e iCloud dalla pagina web di Apple. |
| “This device has reached the maximum number of installed apps using a free developer profile” | Un account Apple gratuito consente tre app installate tramite sideloading su un dispositivo. Elimina una delle altre. |
| “Your maximum App ID limit has been reached” | Un account Apple gratuito può firmare dieci app diverse in 7 giorni. Attendi qualche giorno o usa un altro account Apple. |
| “Could not find AltServer” | Avvia AltServer sul computer. Il dispositivo deve essere nella stessa rete Wi-Fi o collegato con un cavo. |
| L'accesso con il tuo account Apple non riesce | Controlla la password su [account.apple.com](https://account.apple.com). Poi aggiorna PS Multi Tools o l'altro programma. Di tanto in tanto Apple modifica la procedura di accesso. |
| “Apple ha bloccato questo account” | Sbloccalo su [iforgot.apple.com](https://iforgot.apple.com) oppure usa un altro account. Apple blocca gli account per esempio dopo l'inserimento di password errate o dopo un lungo periodo senza accessi. |
| “Al momento non è disponibile nessuno dei server che identificano questo computer presso Apple” | Questi server sono gestiti da volontari. Riprova più tardi o usa un altro programma. |
| Il tuo account ha troppi certificati | PS Multi Tools mostra i certificati del tuo account. Scegli un vecchio certificato che può essere sostituito. Le app installate con questo certificato non funzioneranno più finché non verranno reinstallate. |

[Installazione](Installation.md#iphone-e-ipad) descrive tutti i passaggi.

## L'app non si installa su un dispositivo Android collegato con un cavo

| Problema | Che cosa fare |
| --- | --- |
| Il computer non trova il dispositivo | Attiva **Debug USB** nelle opzioni sviluppatore e usa un cavo che trasferisce anche i dati. Alcuni produttori offrono un driver per Windows sul loro sito. |
| “Consenti il debug USB sul dispositivo” | Sblocca il dispositivo e conferma la richiesta. Se non compare, scollega il cavo e collegalo di nuovo. |
| “Il tuo utente non ha i permessi per questo dispositivo” su Linux | Installa il pacchetto con le regole udev, per esempio `android-sdk-platform-tools-common` su Debian e Ubuntu o `android-udev` su Arch. Poi collega di nuovo il dispositivo. |
| “Il dispositivo non ha consentito l'installazione” | Conferma la richiesta sul dispositivo. Sui dispositivi Xiaomi attiva **Installa via USB** nelle opzioni sviluppatore. |

## Uno strumento segnala che manca un programma o un file

Il messaggio indica il file e la sua cartella. Copia lì il file oppure scarica la versione completa, che contiene più file di un aggiornamento.
Alcuni programmi appartengono a Sony e non fanno parte di PS Multi Tools. Vedi [Programmi esterni](External-programs.md).

Un antivirus può eliminare alcuni dei programmi perché modificano file eseguibili o unità. Ripristina il file e aggiungi un'eccezione per la cartella di PS Multi Tools.

## Nessun audio o video su Linux e FreeBSD

Su Linux installa VLC, vedi [Installazione](Installation.md). PS Multi Tools usa le sue librerie. Senza queste, i suoni vengono riprodotti con `mpv`, `ffplay` o `cvlc`, se uno di questi programmi è installato.
Su FreeBSD installa `ffmpeg` o `mpv`. Lì i video non si possono riprodurre all'interno del programma.

## macOS segnala che un programma richiede Rosetta

Wine e alcuni emulatori sono creati per processori Intel. Inserisci una sola volta `softwareupdate --install-rosetta` nel terminale.

## macOS avvia il programma da una cartella temporanea

Succede finché non sposti `PSMultiTools.app` con il Finder. Chiudi il programma, spostalo nella cartella `Applications` e avvialo da lì. Altrimenti gli aggiornamenti e i file in `Tools` non funzionano.

## Le pagine all'interno del programma restano vuote

Queste pagine richiedono il componente web del sistema: WebView2 su Windows (incluso in Windows 11, per Windows 10 da [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)), WebKitGTK su Linux. Se manca, e sempre su FreeBSD, la pagina mostra un pulsante che apre il tuo browser.

## Un download non riesce

- “Il file non è più disponibile sul server”: il progetto ha rimosso il file. Apri la pagina del progetto con il pulsante a forma di freccia.
- “Questa build non contiene un indirizzo per il server di download”: inserisci un indirizzo in **Impostazioni > Download** oppure usa la release ufficiale.
- “Il checksum del file scaricato è errato”: i dati si sono danneggiati durante il trasferimento. Avvia di nuovo il download.

## Segnala un problema

1. Apri **Informazioni > File di log**. Il file più recente ha la data di oggi. Nell'app per Android puoi salvarlo o condividerlo, in quella per iPhone e iPad puoi condividerlo.
2. Apri **Informazioni > Segnala un problema** e descrivi i passaggi, il tuo sistema e la versione.
3. Aggiungi il file di log. Contiene i percorsi dei tuoi file, quindi rimuovi ciò che non vuoi condividere.
