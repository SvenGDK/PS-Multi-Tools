<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Raccolta

Aggiungi una cartella con backup. La raccolta trova:

- immagini disco (`.iso`), anche divise (`.iso.0`, `.iso.1`)
- cartelle di gioco con `PS3_GAME`
- pacchetti (`.pkg`)
- backup PS1, PS2 e PSP nelle cartelle `PSXISO`, `PS2ISO` e `PSPISO`

I dettagli mostrano l'ID, la versione, il firmware richiesto e se un'immagine è criptata.

### Backup sulla console

**Carica dalla console** legge i backup della PS3: dal disco rigido, dalle unità USB e da tutte le cartelle di rete usate da webMAN MOD. La PS3 deve essere accesa, con webMAN MOD in esecuzione. Prima inserisci il suo indirizzo nella pagina **Console**.

Se ci sono backup in entrambe le posizioni, compaiono i filtri **Questo computer** e **Sulla console**.

### Azioni

| Backup | Azioni |
| --- | --- |
| Immagine o cartella su questo computer | Avviare con RPCS3, creare o estrarre un'ISO, applicare patch, dividere, decriptare, copiare sulla PS3 |
| Pacchetto | Estrarre, mostrare i dettagli, copiare sulla PS3 |
| Backup sulla console | Montare e giocare, montare, avviare, installare, copiare su questo computer |

Per RPCS3 un'immagine ISO viene montata come unità, perché RPCS3 legge cartelle di gioco. RPCS3 richiede il firmware PS3, che scegli una sola volta.

## Strumenti

### Strumenti ISO PS3

| Operazione | Che cosa fa | Che cosa scegli |
| --- | --- | --- |
| Crea | Crea un'immagine da una cartella di gioco | La cartella che contiene `PS3_GAME` |
| Estrai | Scrive tutti i file di un'immagine in una cartella | Il file ISO |
| Applica patch | Abbassa il firmware richiesto dal gioco | Il file ISO e il firmware minimo |
| Dividi | Divide un'immagine in parti per unità FAT32 | Il file ISO |
| Unisci | Riunisce le parti | La parte che termina con `.iso.0` o `.66600` |
| Decripta | Decripta un'immagine disco | Il file ISO criptato e la chiave del disco |

#### Decriptare un'immagine

1. Scegli **Decripta** e il file ISO criptato.
2. PS Multi Tools cerca la chiave del disco nei file `.dkey` e `.key` accanto all'immagine e nell'elenco `Tools/dkeydb.html`, se presente. Se trova una chiave, la inserisce.
3. Se non viene trovata alcuna chiave, inserisci manualmente i 32 caratteri o scegli il file della chiave.
4. Premi **Decripta**. Il file originale resta e la nuova immagine riceve un altro nome.

Il programma prova la chiave prima di scrivere l'immagine. Se i file del gioco restano illeggibili, segnala che la chiave è errata e non scrive nulla.

### Estrattore pacchetti PS3 e PSP

Estrae tutti i file di un pacchetto, anche dei pacchetti homebrew. I file dei giochi dello Store restano criptati con la loro licenza (EDAT, SDAT).

### Condividi con la PS3

Avvia `ps3netsrv`, così puoi giocare sulla PS3 ai backup di questo computer tramite la rete.

1. Scegli una cartella. La PS3 cerca i backup nelle sue sottocartelle `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` e `PSPISO`. **Crea le sottocartelle** aggiunge quelle mancanti.
2. Premi **Avvia condivisione**. Windows chiede una sola volta se il programma può usare la rete. Consentilo per le reti private.
3. Apri la configurazione di webMAN MOD sulla PS3, attiva un server di rete (da net0 a net4) e inserisci l'indirizzo e la porta indicati nella pagina di PS Multi Tools.
4. Fai cercare i giochi a webMAN MOD. I backup compaiono nell'XMB.

Se i backup si trovano su più unità, usa **Elenchi di cartelle per ps3netsrv** e condividi gli elenchi invece di una sola cartella. Su un Mac con processore Intel si può condividere una sola cartella, perché per questi Mac esiste solo una versione meno recente di `ps3netsrv`.

### webMAN MOD

Invia comandi alla PS3: avviare, espellere e smontare dischi, registrare video, cercare giochi, aprire una pagina web, installare pacchetti e temi, mostrare le temperature, riavviare e spegnere. La scheda **Interfaccia web** mostra le pagine di webMAN MOD all'interno del programma.

Con **Scarica un pacchetto** la PS3 scarica da sola un pacchetto da un indirizzo. webMAN MOD taglia gli indirizzi al carattere `&`, quindi gli indirizzi di questo tipo non funzionano.

### Strumenti CoreOS

Lavora con il CoreOS di un firmware PS3: lo decripta, lo estrae, lo ricrea e lo cripta. I file del firmware modificati possono rendere inutilizzabile una console. Dopo la criptazione PS Multi Tools decripta di nuovo il pacchetto creato e confronta il risultato. Un pacchetto danneggiato viene eliminato con un messaggio.

### Altri strumenti

- **Estrattore firmware PS3** estrae `PS3UPDAT.PUP` con tutti gli archivi al suo interno.
- **File di risorse PS3 e PSP** scompone i file RCO in XML, immagini e suoni e li ricrea.
- **Correzione TAR** corregge i dati del proprietario negli archivi TAR per il programma di aggiornamento della PS3.
- **Lettore SELF** mostra l'intestazione dei programmi firmati.
- **Editor PARAM.SFO**, **Informazioni pacchetto** e **Browser FTP**: vedi [Strumenti per tutte le console](Tools-for-all-consoles.md).
