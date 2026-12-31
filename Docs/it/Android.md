<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Android

PS Multi Tools funziona su telefoni, pieghevoli e tablet con Android 8 o versioni successive. Offre la maggior parte degli strumenti del programma per computer, tutti i download, tutte le guide e le stesse 18 lingue. [Installazione](Installation.md#android) spiega la configurazione e le autorizzazioni.

![Pagina iniziale, strumenti e download sullo schermo esterno di un pieghevole](../images/android-phone.png)

## Primi passi

- **Home** contiene le azioni più comuni, il pulsante per i file, la tua raccolta e le console.
- **Strumenti** elenca tutto in base allo scopo, **Download** contiene homebrew, payload e firmware, **Attività** mostra le operazioni in corso e terminate.
- La pagina di una console contiene il suo indirizzo, gli strumenti, i download e le guide.
- La ricerca trova strumenti, download e console, per esempio “webman”, “iso” o “kstuff”.
- Tieni premuta l'icona dell'app nella schermata Home per aprire subito **Invio dei pacchetti**, **Invio dei payload**, **File della console** o **Condivisione dei giochi**.

Sui telefoni le pagine principali si trovano in basso. Sugli schermi larghi si trovano di lato e il contenuto è diviso in due colonne: a sinistra i dati che inserisci, a destra l'avanzamento e i risultati. Tutto ciò che hai inserito resta quando pieghi il dispositivo, lo ruoti o apri un'altra pagina.

![Pagina iniziale e download sullo schermo interno di un pieghevole](../images/android-foldable.png)

## Invio dei pacchetti

[Invio PKG](PS5.md#invio-pkg) installa giochi, aggiornamenti e contenuti aggiuntivi su una PS4 o PS5. Il dispositivo e la console devono usare la stessa rete.

1. Avvia un programma di installazione sulla console, per esempio il Remote Package Installer sulla PS4 o etaHEN sulla PS5. La [tabella](PS5.md#invio-pkg) li elenca tutti.
2. Apri **Invio dei pacchetti** e inserisci una sola volta l'indirizzo della console. Il pulsante con l'antenna parabolica lo trova per te.
3. Premi **Aggiungi file** e scegli i pacchetti dal dispositivo, da un'unità USB o dal cloud. Puoi anche condividere i pacchetti da un gestore file con PS Multi Tools.
4. Premi **Invia**.

Il trasferimento continua anche quando usi un'altra app o spegni lo schermo. Una notifica mostra l'avanzamento. La console scarica i pacchetti dal dispositivo, quindi non lasciare la rete finché la pagina non mostra **Inviato**.

## Aprire un file

| Da | Come |
| --- | --- |
| PS Multi Tools | **Apri file** o **Apri cartella** nella pagina iniziale |
| Un gestore file o un browser | **Condividi** o **Apri con**, poi **PS Multi Tools** |
| Una seconda finestra sullo schermo | Trascina i file nella finestra di PS Multi Tools |

L'app controlla il contenuto del file e apre lo strumento adatto. Se gli strumenti adatti sono più di uno, scegli tu quale usare.

## Dove vengono salvati i file

- I nuovi file vengono salvati in `Download/PS Multi Tools`. In **Impostazioni > File** puoi cambiare la cartella, per esempio per usare una scheda di memoria.
- Ogni risultato ha pulsanti per aprire la cartella, condividere il file e aprirlo con un altro strumento.
- L'app vede solo i file e le cartelle che scegli nella finestra di selezione di Android. Ricorda le cartelle della raccolta e del server di rete finché non le rimuovi.
- Prima di sostituire un file, ogni strumento chiede conferma.
- Da Android 11 in poi, un'app non può modificare i file che un'altra app ha salvato in `Download`. In questo caso PS Multi Tools usa un nome libero, per esempio `game (2).pkg`. Lo stesso vale per i file di un'installazione precedente di PS Multi Tools.

## Raccolta

La raccolta mostra in un unico posto i giochi, i pacchetti e le immagini disco di tutte le console, con copertine, ID, versioni e dimensioni. Premi **Aggiungi cartella** e scegli una cartella sul dispositivo, su una scheda di memoria o su un'unità USB. L'app legge anche le sottocartelle.

- I pulsanti in alto filtrano per console e gruppo, il campo filtra per titolo o ID.
- Tocca una copertina per vedere i dettagli e gli strumenti adatti, per esempio Invio PKG.
- **Apri con** nei dettagli passa un gioco PS1, PS2 o PSP a un'altra app, per esempio a un emulatore.
- I giochi PS1 e PS2 prendono i titoli dai file `ps1ids.txt` e `ps2ids.txt`. Se **Impostazioni > Elenchi dei titoli** non mostra un numero di giochi per questi file, aggiungi lì i tuoi. La versione completa per computer li contiene nella cartella `Tools`.

## Operazioni

Trasferimenti, download e conversioni continuano quando lasci la pagina o l'app. La notifica mostra l'avanzamento e ha un pulsante per annullare. Android interrompe i download e le conversioni che restano in background per più di sei ore. In questo caso apri l'app e premi **Riprova**: i download riprendono dal punto in cui si erano fermati.

Alcuni produttori chiudono le app in background per risparmiare energia. Se un trasferimento lungo si interrompe a schermo spento, apri le impostazioni di sistema di PS Multi Tools e consenti l'uso della batteria senza limitazioni.

L'app scrive ogni errore in un file di log. In **Impostazioni > Informazioni su PS Multi Tools > File di log** puoi salvarlo o condividerlo per una [segnalazione](Troubleshooting.md#segnala-un-problema).

## Strumenti

I link portano alla descrizione di ogni strumento. I passaggi sono gli stessi che su un computer.

### Connessione alla console

| Strumento | Console | Funzione |
| --- | --- | --- |
| [Cerca console](Tools-for-all-consoles.md#cerca-console) | PS3, PS4, PS5 | Cerca nella rete e salva gli indirizzi per tutti gli strumenti |
| [Invio PKG](PS5.md#invio-pkg) | PS4, PS5 | Installa pacchetti tramite la rete |
| [Invio payload](PS5.md#invio-payload) | PS4, PS5 | Invia payload alla console e giochi PS2 al loader di mast1c0re |
| [Browser FTP](Tools-for-all-consoles.md#browser-ftp) | PS3, PS4, PS5 | Copia, rinomina ed elimina file sulla console |
| [Screenshot e video](Tools-for-all-consoles.md#screenshot-e-video) | PS4, PS5 | Li copia sul dispositivo e salva le immagini HDR come JPG |
| [Condividi con la PS3](PS3.md#condividi-con-la-ps3) | PS3 | Permette di giocare sulla PS3 ai backup del dispositivo |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Avvia ed espelle giochi, installa pacchetti, apre l'interfaccia web |
| [Info console e azioni rapide](PS5.md#strumenti-per-la-console) | PS5 | Legge versioni e temperature, disattiva e attiva kstuff |
| [Controllo porte](PS5.md#strumenti-per-la-console) | PS5 | Mostra quali servizi rispondono |
| [Log del kernel](PS5.md#strumenti-per-la-console) | PS5 | Mostra il log in tempo reale, con filtri |
| [Dump via FTP](PS5.md#strumenti-per-la-console) | PS5 | Copia il gioco in esecuzione, un disco, qualsiasi cartella o le librerie di sistema |
| [Gestione homebrew](PS5.md#gestione-homebrew) | PS5 | Installa e modifica gli homebrew del payload websrv |
| [Gestione notifiche](PS5.md#funzioni-che-modificano-i-database) | PS5 | Aggiunge collegamenti alle notifiche |
| [Impostazioni di etaHEN](PS5.md#strumenti-per-la-console) | PS5 | Modifica le impostazioni di etaHEN |
| [Blocca aggiornamenti app](PS5.md#funzioni-che-modificano-i-database) | PS5 | Impedisce alla PS5 di chiedere l'aggiornamento di un'app |
| [Strumenti per YouTube](PS5.md#strumenti-per-la-console) | PS5 | File di dati, aggiornamento da USB, installazione e payload per Y2JB |
| [Installa browser web](PS5.md#funzioni-che-modificano-i-database) | PS5 | Aggiunge il browser web alla schermata principale |
| [Decriptazione SELF](PS5.md#decriptazione-self) | PS5 | Invia un payload di decriptazione e ne mostra i messaggi |
| [Compilazione payload](PS5.md#compilazione-payload) | PS5 | Compila su GitHub due payload con le tue impostazioni |

### Pacchetti

| Strumento | Console | Funzione |
| --- | --- | --- |
| [Informazioni pacchetto](Tools-for-all-consoles.md#informazioni-pacchetto) | Tutte | Mostra titolo, versioni, immagini, file e trofei |
| [Unisci pacchetti divisi](PS5.md#unisci-pacchetti-divisi) | PS4, PS5 | Unisce le parti di un gioco o di un aggiornamento |
| [Crea pacchetto PS5](PS5.md#crea-pacchetto-ps5) | PS5 | Crea un pacchetto con firma fake dalla cartella di un'app |
| [Collegamento nella schermata principale](PS5.md#collegamento-nella-schermata-principale) | PS5 | Crea un pacchetto che apre una pagina web o un'app |
| [Visualizzatore pacchetti PS5](PS5.md#visualizzatore-pacchetti-ps5) | PS5 | Mostra il contenuto di un pacchetto e ne salva singole parti |
| [Estrai pacchetto PS5](PS5.md#estrai-pacchetto-ps5) | PS5 | Estrae i pacchetti con firma fake, gli altri con il loro passcode |
| [Controlla pacchetto PS5](PS5.md#controlla-pacchetto-ps5) | PS5 | Mostra se kstuff accetta un pacchetto |
| [Controlla app PS5](PS5.md#controlla-app-ps5) | PS5 | Mostra che cosa impedisce l'avvio di un'app |
| [Backup disco PS5](PS5.md#backup-disco-ps5) | PS5 | Unisce le parti di un disco in un solo pacchetto |
| [Aggiornamenti giochi](PS5.md#aggiornamenti-giochi) | PS5 | Trova, scarica e unisce gli aggiornamenti ufficiali |
| [Estrattore pacchetti PS4](PS4.md#estrattore-pacchetti-ps4) | PS4 | Estrae i pacchetti fake, gli altri con il loro passcode |
| [Dettagli dello Store](PS4.md#dettagli-dello-store) | PS4 | Mostra la pagina di un pacchetto nello Store |
| [Estrattore pacchetti PS3 e PSP](PS3.md#estrattore-pacchetti-ps3-e-psp) | PS3, PSP | Estrae tutti i file |
| [Estrattore pacchetti PS Vita](PS-Vita.md#estrattore-pacchetti-ps-vita) | PS Vita | Estrae giochi, aggiornamenti, contenuti aggiuntivi e temi |
| [Estrai e crea PBP](PSP.md#estrai-e-crea-pbp) | PSP | Scompone un file PBP e ne crea uno nuovo |
| [Archivi PAK e pacchetti STAR](PS2.md#archivi-pak-e-pacchetti-star) | PS2, PSX | Li mostra, li estrae e li crea |

### Immagini disco ed editor

| Strumento | Console | Funzione |
| --- | --- | --- |
| [Convertitore BIN/CUE](PS1.md#convertitore-bincue) | PS1, PS2 | Converte in ISO e WAV, unisce e divide tracce |
| [Convertitore POPS](PS1.md#convertitore-pops) | PS1, PS2 | Converte immagini PS1 in file VCD e viceversa |
| [Convertitore CSO](PSP.md#convertitore-cso) | PSP | Comprime immagini in CSO o ZSO e le decomprime |
| [Patch ESR](PS2.md#patch-esr) | PS2 | Prepara immagini DVD per ESR |
| [Strumenti ISO PS3](PS3.md#strumenti-iso-ps3) | PS3 | Crea, estrae, divide, unisce e decripta immagini e applica patch |
| [Editor PARAM.SFO](Tools-for-all-consoles.md#editor-paramsfo) | PS3, PS4, PSP, PS Vita | Crea e modifica file PARAM.SFO |
| [Editor param.json ed editor manifest.json](PS5.md#editor-paramjson-ed-editor-manifestjson) | PS5 | Crea e modifica entrambi i file |
| [Convertitore di trucchi](PS2.md#convertitore-di-trucchi) | PS2 | Converte trucchi PNACH in codici RAW e viceversa |

### File, unità e file di sistema

| Strumento | Console | Funzione |
| --- | --- | --- |
| [Rinomina backup](Tools-for-all-consoles.md#rinomina-backup) | Tutte | Rinomina cartelle, pacchetti e immagini in base a un modello |
| [Contenuti del gioco](PS5.md#contenuti-del-gioco) | PS5 | Mostra e riproduce i video, i suoni, le immagini e i font di un gioco |
| [Suoni AT9](PS5.md#convertitore-at9) | PS4, PS5 | Riproduce file AT9 e li salva come WAV |
| [File di risorse (RCO)](PS5.md#file-di-risorse-rco) | PS4, PS5, PS Vita | Mostra e salva immagini, suoni e testi |
| [Memory card](PS2.md#memory-card) | PS2 | Apre, crea e modifica immagini di memory card |
| [Scrittura su unità USB](PS4.md#scrittura-su-unità-usb) | PS4, PS5 | Scrive un'immagine su un'unità USB e confronta il risultato |
| [Backport](PS5.md#backport) | PS5 | Abbassa la versione SDK, così un gioco si avvia su firmware meno recenti |
| [Applica firma fake](PS5.md#applica-firma-fake) | PS5 | Firma i programmi decriptati per gli homebrew enabler |
| [Patch librerie](PS5.md#patch-librerie) | PS5 | Applica e crea patch BPS |
| [Estrattore PUP](PS4.md#estrattore-pup) | PS4, PS5 | Divide un aggiornamento decriptato nelle sue parti |
| [Estrattore firmware PS3, Correzione TAR e Lettore SELF](PS3.md#altri-strumenti) | PS3 | Estrae aggiornamenti, corregge archivi TAR, mostra l'intestazione dei programmi |

## Che cosa può fare solo il programma per computer

| Funzione | Motivo |
| --- | --- |
| Masterizzatore | Android non ha funzioni per le unità ottiche |
| Disco rigido e menu della PSX | I programmi per questo disco rigido non esistono per Android |
| PPPwn | Invia frame Ethernet. Android non lo consente alle app |
| Emulatori | PS Multi Tools avvia emulatori per computer. Nella raccolta dell'app, **Apri con** passa un gioco PS1, PS2 o PSP a un'app di emulazione |
| Editor progetti pacchetto | Un progetto GP5 descrive cartelle di un computer |
| Pacchetti PS Classics | Richiedono file dell'emulatore presenti solo nella versione completa per computer |
| Convertitore KELF, Strumenti CoreOS, file di risorse della PS3, contenuti PFS della PS Vita, Convertitore PBP e ISO | Questi strumenti avviano programmi che non esistono per Android |
| Creazione di suoni AT9 | L'encoder è un programma per Windows. L'app riproduce i file AT9 e li converte in WAV |
| Adattatore per memory card della PS3 | I suoi programmi non esistono per Android. L'app lavora con le immagini di memory card |
| Estrazione di archivi RAR | La licenza del codice RAR non è compatibile con quella dell'app |
| Musica, sfondi ed esportazione dell'elenco nella raccolta, backup sulla console | La raccolta dell'app mostra i file sul tuo dispositivo e resta semplice per gli schermi piccoli |
