<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

La PSX (DESR) è la PS2 con videoregistratore a disco rigido. PS Multi Tools installa giochi e homebrew sul suo disco rigido e modifica i file del suo menu.

La tua PSX deve poter avviare programmi non firmati, per esempio con una memory card FreeMcBoot.

## Collegare il disco rigido

Ci sono due modi:

| Modo | Che cosa serve |
| --- | --- |
| Tramite la rete | Un server NBD sulla PSX. Open PS2 Loader ne contiene uno. Windows richiede anche il driver NBD, che viene installato dalla pagina **Progetti**. Linux richiede `nbd-client`. macOS non dispone di un driver adatto |
| Direttamente | Il disco rigido della PSX collegato al computer con un adattatore SATA o IDE |

1. Apri **PSX DVR > Progetti**.
2. Per la rete inserisci l'indirizzo IP della PSX e premi **Connetti**. Per un disco rigido premi **Cerca unità**.
3. Il sistema chiede i diritti di amministratore, perché senza questi i programmi non possono aprire le unità. Solo una piccola parte di PS Multi Tools riceve questi diritti.
4. Scegli l'unità. La richiesta di conferma indica modello e dimensione.

PS Multi Tools accetta solo unità formattate da una PS2 o da una PSX. Le unità con partizioni di un computer e l'unità del sistema in uso non vengono mai proposte. Prima di ogni modifica il programma controlla di nuovo che si tratti ancora della stessa unità. Non esiste alcuna funzione che formatti un'unità.

Fai una copia del disco rigido prima della prima modifica. Altrimenti le registrazioni e i giochi che contiene non si possono recuperare.

## Progetti

Un progetto è una cartella con un gioco o un programma, i suoi testi e le sue immagini per il menu della PSX.

1. Premi **Nuovo progetto** e scegli **Gioco PS2**, **Gioco PS1** o **Homebrew**.
2. Scegli l'immagine disco o il programma. I giochi PS2 sono file ISO o CUE, i giochi PS1 devono essere file VCD. Puoi crearli con il [convertitore POPS](PS1.md#convertitore-pops).
3. **Carica dati** prende titolo, testi e immagini da psxdatacenter.com. Puoi modificare tutto.
4. Salva il progetto e premi **Prepara**. Il programma di avvio viene convertito in un file KELF e vengono creati i file per il menu.
5. Apri **Installa progetto**, collega l'unità e premi **Installa**.

Nella stessa pagina puoi aggiornare e rimuovere i progetti installati. Un progetto installato solo in parte viene contrassegnato.

### File che devi fornire tu

Questi file appartengono ad altri sviluppatori e non fanno parte del codice sorgente. Se manca un file, la pagina lo indica insieme alla sua cartella.

| File | Usato per |
| --- | --- |
| `KRYPTO.KHN` | Creazione di file KELF per la PSX |
| `EXECUTE.KELF` o `OPL-Launcher.elf` | Avvio di giochi PS2. La pagina propone il download |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Avvio di giochi PS1 |

## Partizioni dell'unità

Elenca tutte le partizioni, i giochi installati e i file all'interno delle partizioni.

- Copia file in entrambe le direzioni, crea cartelle, rinomina ed elimina.
- Crea, rinomina ed elimina partizioni. Le partizioni di sistema sono protette.
- **Modifica gioco** imposta titolo, modalità di compatibilità e modalità di trasferimento di un gioco PS2.
- **Apri come unità** mostra una partizione nel gestore file. Per questa funzione Windows richiede [Dokan](https://github.com/dokan-dev/dokany/releases). Le altre modifiche all'unità attendono la chiusura della partizione.
- La scheda **File per POPS e OPL** controlla se POPS e Open PS2 Loader hanno tutto ciò di cui hanno bisogno.

## File del menu

Queste pagine lavorano con una copia del menu. Prima copia dall'unità la cartella `xosd` o `_system` con **Partizioni dell'unità**, conservane una copia intatta e alla fine ricopia sull'unità i file modificati.

| Pagina | Che cosa fa |
| --- | --- |
| File del menu | Mostra immagini, video, suoni, font e testi e li sostituisce. Con **Ripristina** recuperi l'originale |
| Testi del menu | Modifica file XML e DIC e li traduce con un server LibreTranslate. Inserisci l'indirizzo di un server che hai il permesso di usare |
| Colori delle immagini | Sostituisce un colore o sposta tutti i colori di un'immagine |
