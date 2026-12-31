<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Modifiche nella versione 17

## Versione 17.1

### Novità

- Un'[app per iPhone e iPad](iOS.md) porta la maggior parte degli strumenti, tutti i download e tutte le guide su iOS 17 e versioni successive. È adatta anche all'iPhone Duo. L'app non è disponibile su App Store: la [installi con il tuo account Apple](Installation.md#iphone-e-ipad).
- Un'[app per Android](Android.md) li porta su telefoni, pieghevoli e tablet con Android 8 e versioni successive.
- PS Multi Tools [installa queste app](Tools-for-all-consoles.md#app-per-telefono-e-tablet) sul tuo dispositivo. Il programma firma l'app per iPhone e iPad con il tuo account Apple, quindi non ti serve nessun altro programma. Per i dispositivi Android basta un cavo o un codice QR.
- [Invio PKG](PS5.md#invio-pkg) installa pacchetti anche su una PS4. Funziona con il Remote Package Installer, GoldHEN, etaHEN, ezRemote e il ricevitore di pkg-sender. Invia più pacchetti di seguito e unisce i pacchetti divisi durante l'invio.
- [Cerca console](Tools-for-all-consoles.md#cerca-console) cerca nella tua rete una PS3, PS4 o PS5 e ne inserisce l'indirizzo.
- [Screenshot e video](Tools-for-all-consoles.md#screenshot-e-video) copia le tue acquisizioni da una PS4 o PS5 e converte gli screenshot HDR in JPG.
- PS Multi Tools mostra le immagini JPEG XR (`.jxr`).
- Tutte le guide sono disponibili in 18 lingue, in questo repository e su [psmulti.tools](https://psmulti.tools).
- Gli script di installazione per Linux e FreeBSD mostrano i messaggi nella lingua del tuo sistema.

### Problemi risolti

PS5 e PS4:

- La raccolta PS5 apre **Altre azioni** per le cartelle di gioco. Prima, in questo caso, il programma si chiudeva. [moisesbueno](https://github.com/moisesbueno) ha trovato questo problema e ha inviato una correzione.
- **Crea pacchetto PS5** inserisce nel pacchetto tutti i file di una cartella. Prima mancavano i file accanto a un programma con una copia leggibile nella cartella `decrypted`.
- **Estrai pacchetto PS5** legge un altro formato di file compressi, che può trovarsi nei pacchetti creati con altri strumenti.
- **Controlla pacchetto PS5** mostra il suo rapporto anche quando l'ID contenuto del pacchetto è danneggiato.
- **Unisci pacchetti divisi** trova tutti gli altri pacchetti di una cartella anche se uno di essi è danneggiato e riconosce sempre un'ultima parte incompleta.
- **Aggiornamenti giochi** e **Unisci pacchetti divisi** uniscono anche gli aggiornamenti composti da due soli file, per esempio quello di YouTube.
- La raccolta PS5 e **Rinomina backup** tengono insieme i due file di un aggiornamento di questo tipo.
- **Aggiornamenti giochi** chiede di nuovo conferma quando un server mostra un certificato diverso da quello che hai accettato.
- **Gestione homebrew** legge e salva percorsi come `${window.workingDir}/media` in `homebrew.js`. Mostra anche le variabili d'ambiente degli script che le chiamano `ENV`. Le ROM e i file multimediali possono trovarsi fuori dalla cartella dell'homebrew, per esempio in `/mnt/usb0/roms`. I commenti negli argomenti non danneggiano più lo script quando lo salvi.
- **Editor param.json** ed **Editor manifest.json** indicano che cosa fare quando un file contiene un testo al posto di un elenco. Chiedono conferma prima che un nuovo file prenda il posto di un altro.
- **Log del kernel** filtra solo in base al testo visibile. I numeri di priorità nascosti non contano più.
- **Compilazione payload** attende quando GitHub ha un problema temporaneo. Prima segnalava un errore anche se la compilazione proseguiva.
- **Estrattore PUP** segnala ogni parte con un checksum errato.
- **File di risorse (RCO)** indica gli elementi danneggiati e li salta. Prima salvava i loro byte compressi senza alcun messaggio.

Altre console:

- **Strumenti ISO PS3** indica quale parte manca in un file diviso quando crei un'immagine o unisci le parti. Prima la nuova immagine risultava incompleta senza alcun messaggio.
- **Strumenti ISO PS3** decripta le immagini senza il programma ps3dec, che su Windows danneggiava singoli settori al di fuori delle aree criptate. Ora la pagina mostra l'avanzamento e riconosce una chiave errata prima di scrivere l'immagine.
- **Strumenti ISO PS3** elimina le vecchie parti o il vecchio file completo quando estrae un file con lo stesso nome. Prima le parti vecchie e quelle nuove si mescolavano. Una nuova immagine non contiene più due file con lo stesso nome.
- **Correzione TAR** scrive il proprietario presente negli archivi originali di Sony. Prima l'ID utente era sbagliato.
- **webMAN MOD** non mostra mai le temperature di un'altra console sotto un nuovo indirizzo.
- **Convertitore BIN/CUE** avvisa quando le sue opzioni non sono adatte a nessuna traccia di un disco e passa al disco successivo.
- **Convertitore BIN/CUE** e **Convertitore POPS** considerano un file CUE e i file BIN che si trovano accanto come un solo disco quando li aggiungi insieme. Prima ogni file diventava un'operazione a sé.
- **Convertitore CSO** sceglie la direzione giusta quando trascini un file sulla pagina.
- **Memory card** calcola e libera correttamente lo spazio delle memory card danneggiate quando due elementi portano alla stessa cartella. I nomi con uno spazio all'inizio o alla fine portano al file giusto.
- **Browser FTP** mantiene gli spazi alla fine di un nome. L'eliminazione di `/data/a ` non tocca più `/data/a`. Rinominare un file non ne sovrascrive mai un altro.
- Se immagini DAX, dischi UDF, archivi PAK o file CUE sono danneggiati, compare un messaggio chiaro.

Tutte le pagine:

- Un file trascinato due volte in un elenco non rimuove più gli altri file dall'elenco.
- Compare un messaggio chiaro quando una cartella ha già il nome di un nuovo file.
- I campi per file e cartelle accettano percorsi che terminano con uno spazio, un dettaglio importante su Linux e macOS.
- Le raccolte mostrano le copertine non appena le attivi nelle impostazioni.
- Il pulsante **Verifica** accanto all'indirizzo di una console mostra solo la risposta per l'indirizzo visibile.

## Novità della versione 17.0

- Una sola finestra con una barra laterale al posto di molte finestre separate. Ogni console ha raccolta, strumenti, download, connessione e guide in un'unica pagina.
- 18 lingue, comprese quelle scritte da destra a sinistra. Il programma si avvia nella lingua del sistema.
- Quattro temi: Mezzanotte, Grafite, Blu profondo e Chiaro.
- Ricerca tra tutti gli strumenti, i download e le console con Ctrl+K, su macOS con Cmd+K.
- File e cartelle si possono trascinare ovunque. Il programma li riconosce in base al contenuto.
- Ogni operazione mostra l'avanzamento, un log e un pulsante per annullare. La pagina Attività elenca tutte le operazioni e tutti i download.
- I download seguono la release più recente su GitHub, riprendono dopo un'interruzione e vengono controllati con SHA-256.
- Software di sistema più recente per PS3, PS4, PS5 e PS Vita direttamente da Sony.
- Le raccolte ricordano le loro cartelle, salvano le copertine accanto ai backup per webMAN MOD e salvano l'elenco come tabella.
- I collegamenti a file e cartelle funzionano in tutte le raccolte e in tutti gli strumenti, per esempio quelli a giochi su un'altra unità.
- I file `.pkg` si possono aprire con un doppio clic.
- Un archivio separato con emulatori per Windows, Linux e macOS.
- I pacchetti PS5 vengono creati senza gli strumenti di pubblicazione. Ricevono una firma fake per le console con `kstuff`, insieme a tutti i programmi che contengono.
- I pacchetti PS5 e le cartelle delle app si possono controllare prima di trasferirli sulla console. Il controllo indica i programmi che non possono avviarsi e trova i file danneggiati.
- Le parti di un disco PS5 vengono unite in un solo pacchetto e controllate con i checksum del disco.
- Il sito web [psmulti.tools](https://psmulti.tools) mostra tutti gli strumenti e la documentazione.
- Il programma si aggiorna da solo su tutti i sistemi. Se qualcosa va storto, la vecchia versione resta intatta.

## Modifiche tecniche nella versione 17.0

- .NET 10 con C# 14 e Avalonia 12.
- Il runtime .NET fa parte del programma. Su Windows e macOS non occorre installare nulla prima del primo avvio.
- La maggior parte dei programmi esterni è stata sostituita da codice proprio. Per quelli rimasti vedi [Programmi esterni](External-programs.md). Così, inoltre, le funzioni si comportano nello stesso modo su ogni sistema.
- Il browser Chromium integrato non c'è più. Le pagine usano il componente web del sistema.
- Le impostazioni si trovano nella cartella dell'utente e non più accanto al programma. Le vecchie impostazioni vengono importate.

## Problemi risolti nella versione 17.0

| Segnalazione | Soluzione |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Copertine e cartelle di rete sulla PS3 | Le raccolte salvano le copertine come immagini accanto ai backup. La raccolta PS3 legge dalla console il disco rigido, le unità USB e le cartelle di rete di ps3netsrv. Una nuova pagina rinomina i backup |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) Lo strumento per PS Classics si arresta in modo anomalo | Lo strumento è stato riscritto e non richiede alcun programma `crc` |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) La versione per macOS non si avvia | La versione per macOS usava componenti per Linux. Ora è un'app completa per Mac con Apple Silicon e Intel, con una firma, un proprio menu e le abbreviazioni da tastiera di macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) Pacchetti PS5 in formato FIH | Supportati nella raccolta, nel visualizzatore e nelle informazioni sui pacchetti |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Campi poco chiari nella decriptazione di un'immagine PS3 | Ogni operazione ha la propria pagina e ogni campo ha un nome |

### Intero programma

- Il controllo degli aggiornamenti mostrava sempre “Aggiornamento trovato” e, senza connessione, “Aggiornato”.
- I file, le cartelle e il file delle impostazioni venivano trovati solo se il programma veniva avviato dalla propria cartella.
- Una sola cartella illeggibile o un solo file danneggiato faceva chiudere il programma durante il caricamento di una raccolta. Ora questi elementi compaiono nell'elenco come saltati, con il motivo.
- La copia di un backup risultava sempre “riuscita”, anche dopo un errore. Su Linux e macOS la copia finiva nel posto sbagliato.
- Il caricamento delle raccolte, la ricerca di pacchetti e i trasferimenti FTP bloccavano la finestra per secondi o minuti.
- La musica continuava dopo la chiusura di una finestra e, se mancava un player, il programma si chiudeva.
- I download continuavano in modo invisibile dopo la chiusura della loro finestra o sostituivano un file senza chiedere conferma.
- Le impostazioni modificate andavano perse se il file delle impostazioni non esisteva ancora.
- Su Linux e macOS, dopo un aggiornamento, i programmi non avevano il permesso di esecuzione.
- Su FreeBSD il programma non aveva audio e le sue pagine indicavano pacchetti che FreeBSD non ha. Ora funzionano l'audio, le unità USB, la masterizzazione, il server di rete per la PS3 e i programmi Windows.

### PS1, PS2 e memory card

- La ricerca estesa degli ID titolo non ne trovava mai uno. I dischi con altri nomi di cartella o con ID giapponesi, coreani e asiatici restavano senza titolo.
- Le immagini CSO venivano elencate senza ID, titolo e copertina.
- “Invia a PS4 o PS5” inseriva il gioco nel campo per i payload.
- I file BIOS venivano copiati nel posto sbagliato, quindi ePSXe li chiedeva di nuovo a ogni avvio.
- Il convertitore POPS scriveva tempi errati per alcuni dischi e lasciava dati casuali nel silenzio che aggiunge.

### PS3

- Su Linux la decriptazione delle immagini non funzionava mai.
- Con i firmware più recenti l'estrattore firmware si fermava a metà del file.
- Il programma `fwpkg` incluso tagliava la fine dei pacchetti CoreOS quando li criptava.
- All'estrattore di risorse mancavano i file di definizione, quindi non poteva funzionare.
- Gli elenchi di cartelle per ps3netsrv mostravano sulla console solo la prima cartella.

### PS4

- I pacchetti homebrew e quelli di altre console facevano chiudere la raccolta.
- “Interrompi PPPwn” avviava un secondo PPPwn. Su Linux e macOS PPPwn non poteva funzionare affatto.
- Su Linux e macOS l'estrattore di pacchetti non riusciva ad avviarsi.
- Strumento per PS Classics: non funzionava su Windows, prendeva i file sbagliati per la memory card e la configurazione, perdeva le impostazioni, inseriva immagini distorte nel pacchetto e segnalava a caso la riuscita o un errore.

### PS5

- Rinominare un gioco o cambiarne il tipo rimuoveva da `param.json` tutti i valori che il programma non conosceva.
- I pacchetti in formato FIH venivano saltati e la finestra di avanzamento restava aperta.
- Un solo backup danneggiato impediva alla raccolta di caricare il resto.
- Blocca aggiornamenti app, Gestione notifiche e Installa browser web eliminavano il database sulla console prima dell'arrivo di quello nuovo. Se la connessione si interrompeva, la console poteva restare senza database.
- “Controlla prima dell'installazione” in Installa browser web e Dump via FTP non riuscivano a connettersi.
- Gli strumenti per creare collegamenti e pacchetti segnalavano “PKG creato!” anche dopo un errore.
- In un progetto di pacchetto una cartella riceveva il nome della cartella superiore.

### PSX DVR

- Nella versione 16 le pagine PSX non avevano alcuna funzione. Sono tornate tutte le funzioni della versione 15, ora anche per Linux.
- La versione 15 usava la prima unità che sembrava giusta. Ora sei tu a scegliere l'unità, che viene controllata di nuovo prima di ogni modifica.
- L'installazione proseguiva anche dopo un errore di un programma esterno. Ora si ferma e mostra il messaggio.

### PSP e PS Vita

- I numeri nei file PARAM.SFO venivano letti in modo errato, per esempio la regione.
- `pspdecrypt`, necessario per i pacchetti PSP per la PS4, non si avviava sulle distribuzioni Linux attuali.
- `pkg2zip` per Linux si avviava solo sulle distribuzioni dal 2023 in poi.
- Sui Mac con processore Apple, `pkg2zip` e `rcomage` richiedevano Rosetta.

## Rimosso nella versione 17.0

- Il browser NoPayStation con licenze automatiche e la ricerca online delle chiavi zRIF. L'estrattore pacchetti PS Vita usa una chiave zRIF inserita da te.
- Lo strumento di patch DNAS per i giochi PS2.
- La pagina per le immagini di backup PS Vita (`.psvimg`), che mostrava solo “Non ancora pronto”.
- I download che non esistono più da nessuna parte.
- Le copie incluse di ffplay, npcap e Chromium. Il programma riproduce i suoni da solo e Npcap proviene dalla sua pagina ufficiale.
