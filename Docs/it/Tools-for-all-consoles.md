<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Strumenti per tutte le console

## App per telefono e tablet

Installa PS Multi Tools sul tuo [iPhone o iPad](iOS.md) o sul tuo [dispositivo Android](Android.md). Lo strumento si apre dalla pagina iniziale con **Installa l'app** e si trova anche con la ricerca.

![Installazione dell'app su un telefono](../images/install-app.png)

| Dispositivo | Che cosa serve |
| --- | --- |
| iPhone e iPad | Un cavo e un account Apple, ne basta uno gratuito. [Installazione](Installation.md#installare-con-ps-multi-tools) mostra tutti i passaggi |
| Android con un cavo | Il debug USB: apri **Impostazioni > Informazioni sullo smartphone** e tocca sette volte il numero build. I dispositivi Samsung lo mostrano in **Informazioni sul software**. Poi attiva **Debug USB** nelle opzioni sviluppatore, collega il dispositivo e consenti sul suo schermo il debug da questo computer |
| Android senza cavo | La fotocamera: scansiona il codice QR nella pagina. Il browser del dispositivo scarica l'app da GitHub |

Per i dispositivi Android collegati con un cavo, PS Multi Tools usa il programma `adb` di Google. Se non è presente sul tuo computer, la pagina lo scarica da Google con il tuo consenso.

La pagina installa sempre la versione più recente. **Scegli un file** installa un file `.ipa` o `.apk` dal tuo computer. Le tue impostazioni restano quando installi una nuova versione sopra quella vecchia.

Un iPhone o iPad avvia solo app firmate. PS Multi Tools firma l'app con un certificato che Apple crea per il tuo account. Questi server partecipano alla firma:

| Server | Dati ricevuti |
| --- | --- |
| Apple | Il tuo account, una prova che conosci la password, l'identificatore e il nome del tuo dispositivo. Apple crea un certificato e un ID app nel tuo account |
| Un server gestito da volontari, per esempio ani.iloader.app o ani.sidestore.io | Un numero casuale per questo computer. Il server calcola i codici che un Mac invierebbe durante l'accesso. Non riceve né il tuo account né la tua password |

La sessione di accesso resta sul tuo computer, quindi l'installazione successiva non richiede la password. **Esci dall'account** la rimuove. Se vuoi, vengono eliminati dal tuo account anche il certificato e l'ID app. L'app sui tuoi dispositivi allora non si avvia più.

## Informazioni pacchetto

Apre pacchetti PS3, PS4, PS5, PSP e PS Vita, `EBOOT.PBP`, `PARAM.SFO` e cartelle con giochi.

| Scheda | Contenuto |
| --- | --- |
| Dettagli | Titolo, ID, versioni, firmware richiesto, tipo, regione, dimensione, lingue. Ogni valore si può copiare |
| File | Tutti i file del pacchetto con la loro dimensione. Si possono salvare singoli file o tutti i file |
| PARAM.SFO o param.json | Tutti i parametri. Si possono salvare o aprire nell'editor |
| Immagini | Icona e sfondi, salvati come PNG |
| Trofei | I trofei con le loro immagini, se il pacchetto li contiene |
| Modifiche | Il testo sulle modifiche di un aggiornamento (PS4) |
| Checksum | CRC-32, MD5, SHA-1 e SHA-256 e un campo per confrontarli con un valore conosciuto |

**Apri con** passa il file agli altri strumenti per questa console.

Alcuni contenuti restano inaccessibili: i file dei pacchetti PS Vita richiedono la licenza del gioco e i nomi dei trofei PS4 sono criptati.

## Editor PARAM.SFO

Crea e modifica file PARAM.SFO di PS3, PS4, PSP e PS Vita.

1. Apri un file o scegli un tipo in **Nuovo**.
2. **Modulo** mostra i parametri conosciuti con il loro significato. Una X rimuove un parametro dal file. Se inserisci un valore, il parametro viene aggiunto.
3. **Tutti i parametri** elenca in una tabella tutto il contenuto del file, con il tipo e la dimensione dei campi.
4. **Salva** sostituisce il file, **Salva con nome** ne crea uno nuovo.

Un numero accanto a un campo mostra quanti dei suoi byte sono usati. L'editor avvisa se ci sono valori che la console non accetterebbe. I parametri che l'editor non conosce restano invariati nel file.

## Browser FTP

Mostra affiancati i file di questo computer e quelli della console.

1. Scegli PS3, PS4 o PS5, controlla l'indirizzo e premi **Connetti**.
2. Seleziona file o cartelle e premi **Carica** o **Scarica**. Puoi anche trascinare file dal desktop.
3. I pulsanti sopra gli elenchi creano cartelle, rinominano ed eliminano. Prima di eliminare, lo strumento chiede conferma indicando i nomi dei file.

Se una cartella esiste già, puoi scegliere se unire, sostituire o annullare.

Il menu a destra contiene altri comandi. Su PS4 e PS5 serve **Rendi scrivibili le cartelle di sistema** prima di poter modificare i file nelle cartelle di sistema. Modifiche sbagliate in queste cartelle possono rendere inutilizzabile la console, quindi conserva una copia di ogni file che sostituisci.

## Cerca console

Cerca nella tua rete una PS3, PS4 o PS5 e ne salva l'indirizzo per tutti gli strumenti. Ogni campo per un indirizzo offre la stessa ricerca tramite il pulsante con l'antenna parabolica.

- PS4 e PS5 rispondono con il loro nome e il loro software di sistema, anche in modalità di riposo.
- La ricerca riconosce una PS3 dall'interfaccia web o dal server FTP di webMAN MOD.
- Un dispositivo che ha soltanto porte aperte compare come sconosciuto. In questo caso scegli tu di quale console si tratta.

## Screenshot e video

Copia su questo computer gli screenshot e i video di una PS4 o PS5. La console ha bisogno di un server FTP, per esempio GoldHEN, etaHEN o ftpsrv. I file sulla console restano invariati.

1. Scegli la console e premi **Leggi l'elenco**.
2. Scegli un gioco o i file che vuoi.
3. Premi **Copia**.

Ogni gioco riceve la propria cartella in `Captures`. Lo strumento salta i file già presenti, quindi puoi ripetere la copia dopo ogni sessione.

La PS5 salva gli screenshot HDR come JPEG XR (`.jxr`). PS Multi Tools li mostra e li salva come JPG. Disattiva **Salva gli screenshot HDR come JPG** per conservare i file originali.

## Rinomina backup

Assegna ai backup nomi che seguono un unico modello, per esempio `Title [BLES01234]`.

1. Scegli una cartella. Vengono trovati cartelle, pacchetti e immagini disco, su richiesta anche in tutte le sottocartelle.
2. Scegli un modello o scrivine uno tuo. I pulsanti inseriscono i campi:

| Campo | Contenuto |
| --- | --- |
| `{Title}` | Titolo del gioco |
| `{Id}` | ID titolo |
| `{Region}` | Europa, USA, Giappone, Asia, Corea o Cina |
| `{Version}` | Versione del gioco |
| `{Type}` | Gioco, Aggiornamento o Contenuto aggiuntivo |
| `{Console}` | PS3, PS4 e così via |
| `{ContentId}` | ID contenuto di un pacchetto |
| `{Firmware}` | Firmware minimo |
| `{Redump}` | Nome del disco nel database Redump, per le immagini PS3 |
| `{Name}` | Il nome attuale |

3. L'elenco mostra tutti i nuovi nomi prima di qualsiasi modifica. I nomi già esistenti vengono contrassegnati ed esclusi.
4. Premi **Rinomina**.

Con **Rinomina anche copertine e chiavi** ricevono il nuovo nome anche i file con lo stesso nome. I file CUE vengono modificati in modo che trovino ancora i loro file BIN. **Annulla ultima operazione** ridà a tutti gli elementi i vecchi nomi, anche dopo un riavvio del programma.

## Masterizzatore

Masterizza immagini ISO su CD, DVD e dischi Blu-ray.

1. Inserisci un disco vuoto o riscrivibile e scegli l'unità.
2. Scegli l'immagine. La pagina mostra se c'è abbastanza spazio sul disco.
3. Premi **Masterizza disco**.

| Opzione | Significato |
| --- | --- |
| Controlla il disco al termine | Rilegge il disco e lo confronta con l'immagine. Richiede circa lo stesso tempo della masterizzazione |
| Finalizza il disco | In seguito non si può aggiungere nulla. I dischi finalizzati sono leggibili da un maggior numero di lettori e console |
| Velocità | Una velocità più bassa aiuta quando i dischi vengono letti male |

I dischi riscrivibili con contenuto vengono cancellati dopo una richiesta di conferma. **Cancella disco** esegue solo questa operazione.

Windows e macOS masterizzano con le proprie funzioni. Linux e FreeBSD richiedono il pacchetto `xorriso`.

## Pacchetti PS Classics

Crea un pacchetto per la PS4 o la PS5 da un tuo gioco PS1, PS2 o PSP. Il pacchetto contiene un emulatore, che non fa parte del codice sorgente. La pagina indica la cartella in cui metterlo: `Tools/PS4/emus`.

1. Scegli la console del gioco e aggiungi i dischi nel loro ordine.
2. Il titolo e l'ID titolo provengono dal disco. Se necessario, modificali. Due pacchetti con lo stesso ID titolo si sostituiscono a vicenda sulla console.
3. Scegli icona e sfondo oppure mantieni le immagini dell'emulatore.
4. Modifica le impostazioni dell'emulatore solo se il gioco lo richiede. Per molti giochi PS2 la pagina propone le impostazioni di un database.
5. Scegli una cartella di destinazione e premi **Crea pacchetto**.

La console deve accettare i pacchetti fake, per esempio con GoldHEN sulla PS4.

| Opzione | A che cosa serve |
| --- | --- |
| Comprimi il pacchetto | Un pacchetto più piccolo. Disattiva l'opzione se il gioco non si avvia |
| Valore LibCrypt (PS1) | Giochi PS1 europei con questa protezione anticopia. I valori conosciuti vengono inseriti automaticamente |
| Memory card (PS2) | I tuoi salvataggi sulle memory card del gioco |
| Patch widescreen (PS2) | Immagini in 16:9 per i giochi che hanno una patch nel database |
| Decripta EBOOT.BIN (PSP) | La maggior parte dei giochi PSP. L'emulatore avvia solo programmi non criptati |

## Emulatori

Mostra gli emulatori per ogni console e il programma usato per ciascuna. PS Multi Tools trova da solo gli emulatori installati e quelli dell'[archivio con gli emulatori](Installation.md#emulatori). Con **Scegli programma** ne imposti un altro.

Alcuni emulatori richiedono file della tua console prima di avviare i giochi. **Aggiungi file BIOS** copia un BIOS PS1 o PS2 nella cartella giusta. Il firmware di PS3 e PS Vita viene installato la prima volta che avvii un gioco.
