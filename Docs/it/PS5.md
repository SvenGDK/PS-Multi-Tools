<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Molte funzioni richiedono un servizio sulla console, per esempio un server FTP o un ELF loader. [Collegare una console](Connect-a-console.md) spiega quale payload fornisce ogni servizio.

## Raccolta

Aggiungi una cartella con backup. La raccolta trova giochi e applicazioni estratti, pacchetti (con firma fake, di debug, retail, di metadati e divisi) e titoli PS4. I filtri separano giochi, applicazioni, aggiornamenti, contenuti aggiuntivi e homebrew.

**Carica dalla console** legge tramite FTP i titoli sulla PS5: dall'unità interna, dall'unità M.2 e dalle unità USB.

| Backup | Azioni |
| --- | --- |
| Cartella su questo computer | Caricare sulla console, modificare `param.json`, cambiare titolo, versioni, icona, sfondo e musica, cambiare il tipo, creare un pacchetto, firmare i programmi, eseguire il backport |
| Pacchetto | Inviare alla console, estrarre, mostrare i dettagli, unire le parti, cercare aggiornamenti |
| Titolo sulla console | Avviare, copiare su questo computer, spostare su un'altra unità, modificare, calcolare la dimensione, eliminare |

Se un caricamento o una copia si interrompe, riprende dal punto in cui si era fermato. Prima di eliminare qualcosa sulla console, il programma chiede conferma indicando il nome della cartella. Lo spostamento tra le unità della console passa da questo computer, perché FTP non può copiare da un'unità all'altra.

**Avvia sulla console** richiede il payload `websrv` e il programma `dump_runner.elf`. PS Multi Tools chiede il file se manca sulla console.

## Editor

### Editor param.json ed editor manifest.json

1. Apri un file da questo computer, dalla console o da un pacchetto oppure creane uno nuovo.
2. **Valori** mostra tutti i valori conosciuti con il loro significato, ordinati in gruppi. **Aggiungi** inserisce nel file un valore mancante, la X ne rimuove uno.
3. **Testo** mostra il file così come è scritto.
4. **Salva** controlla il file e lo riscrive. I valori che l'editor non conosce restano invariati.

I file che appartengono a un pacchetto si possono solo leggere.

## Invio di file

### Invio payload

Invia payload (ELF, BIN, JAR, JS, LUA) a una PS4 o PS5. I file di un elenco vengono inviati uno dopo l'altro, con una pausa in mezzo se ne imposti una. L'elenco viene conservato per la prossima volta. Sulla PS4 GoldHEN disattiva il suo BinLoader dopo ogni payload. In questo caso la pagina attende che tu lo riattivi.

La scheda **Gioco PS2** invia un'immagine disco al Network Game Loader di mast1c0re. La console carica prima il loader, poi l'immagine e, se ne hai uno, un file di configurazione.

### Invio PKG

Installa pacchetti su una PS4 o PS5 tramite la rete. La console li scarica da un piccolo server web in PS Multi Tools o direttamente da un indirizzo web.

1. Scegli la console e controlla il suo indirizzo.
2. Avvia sulla console uno dei programmi di installazione della tabella.
3. Aggiungi i pacchetti: con **Aggiungi file**, trascinando file e cartelle sulla pagina oppure con **Aggiungi indirizzo** per un file su internet.
4. Premi **Invia**.

| Programma di installazione | Console | Che cosa fare sulla console |
| --- | --- | --- |
| Remote Package Installer | PS4 | Apri l'app e tienila aperta. È l'unico programma di installazione che comunica l'avanzamento e che può essere messo in pausa |
| GoldHEN (BinLoader Server) | PS4 | Attiva “BinLoader Server” nelle impostazioni di GoldHEN. PS Multi Tools gli invia un piccolo programma di installazione |
| etaHEN | PS5 | Attiva il Direct Package Installer (V1 o V2) nella toolbox di etaHEN, in **Services** |
| Ricevitore pkg-sender | PS5 | Nulla, se è in esecuzione un ELF loader. PS Multi Tools avvia il ricevitore sulla console dopo aver chiesto conferma. Resta attivo finché non riavvii la PS5 |
| ezRemote | PS5 | Avvia il suo programma di installazione dei pacchetti |

**Controlla il programma di installazione** chiede alla console quali di questi programmi rispondono e non invia nulla.

- PS Multi Tools mette in ordine i pacchetti di un gioco: prima il gioco, poi l'aggiornamento, infine i contenuti aggiuntivi.
- Aggiungi in una volta sola tutte le parti di un pacchetto diviso (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`). La console le riceve come un unico file, quindi non devi unirle prima.
- Se un pacchetto dà errore, gli altri proseguono. Il pulsante **Riprova** lo invia di nuovo.
- Non lasciare la rete finché un pacchetto non mostra **Inviato**. Le notifiche della console indicano la fine dell'installazione.
- Se il firewall blocca la console, il menu **Firewall** aggiunge una regola dopo aver chiesto conferma e può anche rimuoverla.
- **Opzioni** contiene l'indirizzo di questo computer, la porta del server web e un interruttore per le console senza accesso a internet: se lo attivi, PS Multi Tools scarica da solo i pacchetti dagli indirizzi web e li inoltra alla console.

### Gestione homebrew

Installa homebrew per il payload `websrv`, ne modifica il file `homebrew.js` e li avvia.

## Strumenti per la console

| Strumento | Che cosa fa |
| --- | --- |
| Info console e azioni rapide | Legge modello, versioni, temperature e dati del disco, attiva e disattiva kstuff, cancella la cronologia errori |
| Controllo porte | Mostra quali servizi rispondono |
| Log del kernel | Mostra il log in tempo reale, con filtri e parole colorate |
| Dump via FTP | Copia il gioco in esecuzione con i suoi metadati, un disco, qualsiasi cartella, programmi decriptati o librerie di sistema |
| Browser FTP | Vedi [Strumenti per tutte le console](Tools-for-all-consoles.md#browser-ftp) |
| Gestione notifiche | Aggiunge collegamenti alle notifiche, per esempio alle impostazioni di debug |
| Impostazioni di etaHEN | Modifica le impostazioni di etaHEN |
| Blocca aggiornamenti app | Impedisce alla console di chiedere l'aggiornamento di un'app |
| Strumenti per YouTube | File di dati, aggiornamento da USB e installazione per Y2JB |
| Installa browser web | Aggiunge il browser web nascosto alla schermata principale |
| Collegamento nella schermata principale | Crea un pacchetto che apre una pagina web o un'app |

### Funzioni che modificano i database

**Gestione notifiche**, **Blocca aggiornamenti app** e **Installa browser web** modificano i database del sistema PS5. Questi file sono in uso mentre la console è accesa. Se un database è danneggiato, la console può eliminare i pacchetti installati e i salvataggi.

PS Multi Tools riduce il rischio: prima salva l'originale su questo computer, controlla il nuovo file, lo rilegge dopo il caricamento e ripristina l'originale se i due file sono diversi. Segui comunque queste regole:

1. Fai una copia di sicurezza dei tuoi salvataggi prima della prima modifica.
2. Chiudi tutti i giochi e attendi la fine delle installazioni in corso.
3. Apri le impostazioni della PS5 e restaci fino al termine della funzione.
4. Riavvia la console quando la pagina lo chiede.

Con **Ripristina una copia di sicurezza** puoi recuperare ogni originale salvato. Le copie di sicurezza si trovano nella cartella `Backups`, accanto alle impostazioni del programma. Per aprirla usa **Impostazioni > Apri cartella impostazioni**.

## Aggiornamenti giochi

**Aggiornamenti giochi** trova su prosperopatches.com gli aggiornamenti ufficiali di un gioco in base al suo ID titolo. Tutte le parti numerate e il file `SC` formano un unico aggiornamento. Le parti vengono raccolte nell'elenco **Download**. Quando ci sono tutte, **Unisci** crea un solo pacchetto.

## Pacchetti

### Crea pacchetto PS5

Crea un pacchetto con firma fake (`fPKG`) da un'app estratta o da un progetto GP5. Per installarlo e avviarlo, la console ha bisogno di un homebrew enabler con `kstuff`.

1. Scegli la cartella dell'app. Deve contenere `eboot.bin` e `sce_sys/param.json`.
2. Scegli dove salvare il pacchetto.
3. Premi **Crea pacchetto**.

Tutti i programmi vengono firmati quando vengono inseriti nel pacchetto. I file nella cartella restano invariati. I programmi criptati non possono avviarsi. Spesso i dump ne contengono copie leggibili nella cartella `decrypted`: in questo caso il pacchetto riceve queste copie. Il log le indica.

| Opzione | Significato |
| --- | --- |
| Passcode | Cripta i file di rete e la licenza nel pacchetto. Di solito si usano 32 zeri |
| Crea con | **PS Multi Tools** non richiede altri programmi. **Strumenti di pubblicazione** usa il tuo `prospero-pub-cmd.exe`. I suoi pacchetti sono criptati e destinati solo alle console per sviluppatori: `kstuff` li rifiuta |
| Comprimi i file | Un pacchetto più piccolo, come con gli strumenti di pubblicazione. La creazione richiede più tempo |

PS Multi Tools inserisce tutti i file in un solo chunk. I progetti con più chunk richiedono gli strumenti di pubblicazione.

Già prima della creazione, la pagina indica i programmi che non possono avviarsi.

### Controlla pacchetto PS5

Indica se `kstuff` accetta un pacchetto, se l'app al suo interno può avviarsi e se il file è danneggiato. La risposta è in alto, con i singoli risultati sotto. Il log contiene tutti i dettagli.

| Risposta | Che cosa fare |
| --- | --- |
| kstuff accetta questo pacchetto | Installalo |
| kstuff accetta questo pacchetto, ma l'app al suo interno non può avviarsi | Le righe sottostanti indicano i programmi. Crea di nuovo il pacchetto con programmi leggibili |
| kstuff rifiuta questo pacchetto | Crealo di nuovo con PS Multi Tools. I pacchetti creati con gli strumenti di pubblicazione funzionano solo su console per sviluppatori |
| Il pacchetto proviene dallo Store | Può usarlo solo una console che ne possiede la licenza |
| Il pacchetto è danneggiato | Scaricalo o copialo di nuovo |
| Questa è una parte di un pacchetto diviso | Prima unisci le parti |

**Controlla se è danneggiato** legge l'intero file e lo confronta con i suoi checksum. I file di gioco dei pacchetti dello Store sono criptati, quindi solo una console può controllarli.

**ID contenuto previsto** serve per gli aggiornamenti. Questi richiedono l'ID contenuto del gioco installato.

### Controlla app PS5

Indica che cosa impedisce l'avvio dell'app o del gioco in una cartella, prima che tu crei un pacchetto o copi la cartella sulla console. I file vengono solo letti.

| Riga | Significato |
| --- | --- |
| Criptato | Questi programmi provengono da un disco o dallo Store. Servono copie leggibili, vedi [Programmi e librerie](#programmi-e-librerie). Se un dump le contiene nella cartella `decrypted`, il pacchetto riceve queste copie |
| Non firmato | In un pacchetto questi programmi vengono firmati. Per l'avvio dalla cartella usa [Applica firma fake](#applica-firma-fake) |
| eboot.bin | Manca il programma dell'app oppure il file è qualcos'altro |
| param.json, param.sfo | La console richiede `param.json`. Non avvia le app con un `param.sfo` |

Il controllo non può conoscere la tua console. Confronta il software di sistema della console con il firmware che la pagina indica per l'app. Una console con un firmware meno recente richiede un [backport](#backport).

### Backup disco PS5

Il gioco su un disco PS5 è un pacchetto in più parti. La cartella `app/PPSA00000` contiene `app_0.pkg` e `app_sc.pkg`, l'elenco `app.json` e i checksum `app.crc`. Questa pagina unisce le parti in un solo pacchetto e nel frattempo confronta tutto con i checksum.

1. Scegli l'unità con il disco oppure una copia del disco. **Dump via FTP** può copiare un disco dalla console.
2. Scegli dove salvare il pacchetto.
3. Premi **Unisci**.

**Controlla soltanto** non scrive alcun pacchetto e indica ogni file danneggiato. Copia di nuovo dal disco i file indicati.

Molte unità Blu-ray per computer non possono leggere i dischi PS5. I giochi su disco sono criptati come quelli dello Store: si possono estrarre immagini e dettagli, ma solo una console con la licenza può usare il pacchetto.

### Estrai pacchetto PS5

Estrae i pacchetti con firma fake. Il passcode serve solo per i loro file di rete e le loro licenze. I pacchetti creati con gli strumenti di pubblicazione lo richiedono per tutti i file. Dai pacchetti dello Store si possono salvare solo immagini e dettagli, perché i file di gioco sono criptati con una chiave che solo una console possiede.

### Visualizzatore pacchetti PS5

Mostra titolo, immagini, `param.json`, tabelle e file di un pacchetto e ne salva singole parti.

### Editor progetti pacchetto

Crea e modifica progetti GP5. Aggiungi file e cartelle o importa l'intera cartella di un'app, imposta il passcode e il chunk di ogni file, poi crea il pacchetto. Un contenuto aggiuntivo può avere una chiave richiesta dal suo gioco. Per tutti gli altri contenuti aggiuntivi vanno bene gli zeri.

### Collegamento nella schermata principale

Crea una piccola app per la schermata principale. Apre una pagina web, un'app homebrew di `websrv`, una pagina di sistema come le impostazioni di debug o qualsiasi indirizzo. Scegli titolo, icona, sfondo e musica. L'immagine a sinistra mostra il risultato. Ogni collegamento sulla console deve avere un proprio ID contenuto.

### Unisci pacchetti divisi

I giochi e gli aggiornamenti dello Store sono divisi in parti: `name_0.pkg`, `name_1.pkg` e `name_sc.pkg`. Alcuni aggiornamenti hanno solo due file, `name.pkg` e `name_sc.pkg`. Scegli la cartella con tutte le parti e premi **Unisci**.

## Programmi e librerie

Queste funzioni lavorano con programmi decriptati. I payload per la decriptazione sono nella scheda **Download**.

### Decriptazione SELF

Invia alla console un payload di decriptazione e ne mostra i messaggi. Il payload salva i file decriptati sulla console o su un'unità USB.

### Backport

Abbassa la versione SDK nei programmi decriptati, così un gioco si avvia su un firmware meno recente. Scegli la cartella del gioco e il firmware della tua console. L'opzione **Applica le patch alle librerie di sistema e salvale con firma fake in fakelib** prende anche le librerie richieste da questi giochi, le modifica con le patch in `Tools/PS5/patches` e le mette nella cartella `fakelib`.

### Applica firma fake

Firma tutti i programmi decriptati di una cartella per le console con un homebrew enabler. Serve per i giochi che si avviano da una cartella. I pacchetti non ne hanno bisogno, perché i loro programmi sono sempre firmati. Gli originali restano con l'estensione `.esbak`. **Ripristina gli originali** li rimette al loro posto.

### Patch librerie

Applica e crea patch BPS. La pagina mostra i checksum della libreria e indica per quale console e quale versione è stata creata la patch.

### Compilazione payload

Compila il payload Decriptazione SELF e il payload **Titoli delle app** con le tue impostazioni. La compilazione avviene su GitHub in un tuo repository, che deve contenere il codice sorgente e il workflow di questi payload. La pagina richiede un token di accesso con i permessi per i contenuti (Contents) e le azioni (Actions) di questo repository. Il token viene inviato solo a GitHub e dimenticato alla chiusura del programma.

## Suoni, immagini e risorse

### Contenuti del gioco

Mostra e riproduce i video, i suoni, le immagini e i font di un gioco estratto e li salva in formati comuni.

### Convertitore AT9

Riproduce suoni AT9 e li salva come WAV. Per creare file AT9, per esempio per la musica di un collegamento, ti serve una tua copia di `at9tool.exe`.

### File di risorse (RCO)

Apre i file di risorse delle app di sistema di PS Vita, PS4 e PS5, anche direttamente da una PS5. Puoi visualizzare e salvare immagini, suoni e testi.
