<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Raccolta

Aggiungi una cartella con pacchetti (`.pkg`) o applicazioni estratte. I filtri separano giochi, aggiornamenti e contenuti aggiuntivi.

- Il pulsante grande estrae il pacchetto oppure avvia un gioco estratto con un emulatore.
- **Dettagli dello Store** mostra i dati del pacchetto nel PlayStation Store.
- **Altre azioni** contiene le informazioni sul pacchetto, l'editor PARAM.SFO, la copia, la rinomina e le altre funzioni per l'elemento.
- La musica del gioco selezionato viene riprodotta, se il gioco ne ha una.

## Strumenti

### Estrattore pacchetti PS4

Estrae i file dei pacchetti fake. Un pacchetto retail richiede i 32 caratteri del passcode con cui è stato creato. Senza una cartella di destinazione, i file vengono salvati in una cartella accanto al pacchetto.

| Struttura delle cartelle | Risultato |
| --- | --- |
| Una cartella | I file come li usa la PS4, con `sce_sys` al suo interno. Gli emulatori e la raccolta riconoscono questa struttura |
| Image0 e Sc0 | I file del programma e i file di sistema in cartelle separate, come li scrive lo strumento di Sony |

### Pacchetti PS Classics

Crea un pacchetto da un tuo gioco PS1, PS2 o PSP. Vedi [Strumenti per tutte le console](Tools-for-all-consoles.md#pacchetti-ps-classics).

### PPPwn

Avvia l'exploit di rete PPPwn per i firmware da 7.50 a 11.00.

1. Collega la PS4 a questo computer con un cavo di rete, direttamente o tramite uno switch.
2. Scegli la scheda Ethernet e il firmware della PS4.
3. Premi **Avvia PPPwn**.
4. Sulla PS4 apri Impostazioni > Rete > Configura connessione Internet > Usa un cavo LAN > Personalizzata > PPPoE. Inserisci un nome utente e una password qualsiasi e verifica la connessione.

Windows richiede il driver [Npcap](https://npcap.com/#download). Se manca, la pagina apre il download. Su Linux e macOS, per usare questa funzione, avvia PS Multi Tools con diritti di amministratore. Su FreeBSD non funziona.

Attiva **Riprova finché non riesce** se i primi tentativi non riescono. Per il primo avvio GoldHEN deve trovarsi su un'unità USB. I pulsanti alla fine della pagina lo copiano o lo scaricano.

### Scrittura su unità USB

Scrive un'immagine come `exfathax.img` su un'unità USB e confronta il risultato con l'immagine.

- Vengono elencate solo le unità USB rimovibili. Dischi rigidi, SSD e l'unità del sistema in uso non compaiono mai.
- Tutto il contenuto dell'unità viene cancellato. La richiesta di conferma indica l'unità e la sua dimensione.
- I diritti di amministratore vengono richiesti all'avvio della scrittura.

### Estrattore PUP

Divide un file di aggiornamento decriptato (`.PUP.dec` o `.PUP`) della PS4 o della PS5 nelle sue parti. Prima il file deve essere decriptato su una console.

### Dettagli dello Store

Mostra titolo, descrizione, prezzo e immagine di un prodotto in base al suo ID contenuto. Scegli lo Store della regione a cui appartiene il prodotto.

## Console

La scheda **Console** contiene [Invio PKG](PS5.md#invio-pkg), [Invio payload](PS5.md#invio-payload), [Browser FTP](Tools-for-all-consoles.md#browser-ftp) e [Screenshot e video](Tools-for-all-consoles.md#screenshot-e-video). GoldHEN fornisce i servizi per tutti questi strumenti, vedi [Collegare una console](Connect-a-console.md).
