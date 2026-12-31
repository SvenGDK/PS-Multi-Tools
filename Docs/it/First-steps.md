<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Primi passi

## La finestra

- **Barra laterale**: Home, Attività, una voce per ogni console, Impostazioni e Informazioni.
- **Pagina della console**: ogni console ha le stesse schede.
  - **Raccolta** elenca i tuoi backup. La PSX ha invece **Progetti**.
  - **Strumenti** elenca tutti gli strumenti per questa console, ordinati per scopo.
  - **Download** elenca homebrew, payload, firmware e altro.
  - **Console** contiene l'indirizzo della console e gli strumenti che comunicano con essa.
  - **Guide** contiene link a exploit, host web e server DNS.
- **Indietro**: il pulsante in alto a sinistra in uno strumento oppure Alt+Freccia sinistra. Uno strumento mantiene i suoi valori finché non chiudi il programma.

Questa pagina descrive il programma per computer. Le app hanno le loro pagine: [Android](Android.md), [iPhone e iPad](iOS.md).

## Aprire un file

Trascina un file o una cartella in un punto qualsiasi della finestra oppure scegli il file o la cartella nella pagina Home. Il programma riconosce il contenuto e apre lo strumento adatto. Se gli strumenti adatti sono più di uno, scegli tu quale usare.

| File | Apre |
| --- | --- |
| PKG | Informazioni pacchetto, estrattore, unione di pacchetti |
| ISO, BIN/CUE, CSO | Strumenti per immagini disco |
| PARAM.SFO | Editor PARAM.SFO |
| param.json, manifest.json | Editor PS5 |
| PBP | Strumenti PBP |
| RCO | Estrattore RCO |
| ELF, BIN, JAR, JS | Invio payload |
| PUP | Estrattore firmware |
| BPS | Patch BPS |
| Cartella di un gioco | Gli strumenti per questa console |

Puoi anche trascinare un file sull'icona del programma o avviare il programma con un percorso come argomento.

## Ricerca

Ctrl+K, su macOS Cmd+K, apre la ricerca. Trova strumenti, download e console in base al nome, per esempio “webman”, “iso” o “kstuff”. I tasti freccia servono a scegliere, Invio apre, Esc chiude.

## Raccolte

1. Apri una console e premi **Aggiungi cartella**. Il programma cerca in tutte le sottocartelle e ricorda la cartella per il prossimo avvio.
2. Seleziona un elemento per vederne i dettagli. Il pulsante grande è l'azione più comune, le altre si trovano in **Altre azioni** e nel menu contestuale.
3. I pulsanti di filtro mostrano giochi, aggiornamenti e altri gruppi. Il campo in alto a destra filtra per titolo o ID.
4. Il pulsante accanto a “Aggiungi cartella” elenca le cartelle della raccolta. Lì puoi rileggerle, rimuoverle, salvare tutte le copertine come immagini o salvare l'elenco come tabella.

Nelle tue cartelle non cambia nulla finché non scegli un'azione che lo indica. Se rimuovi una cartella dalla raccolta, i file non vengono eliminati.

Sulla PS3 webMAN MOD mostra le copertine che si trovano accanto a un backup con lo stesso nome, per esempio `Game.iso` e `Game.jpg`. “Salva copertine” le crea.

## Operazioni

Ogni strumento mostra nella sua pagina l'avanzamento, un log e un pulsante per annullare. **Attività** elenca tutte le operazioni e tutti i download della sessione. Puoi lasciare una pagina mentre la sua operazione è in corso. Un messaggio ti avvisa quando è terminata.

Un file riceve il suo nome definitivo solo quando è completo. Le operazioni annullate non lasciano file parziali.

## Tastiera

| Windows, Linux, FreeBSD | macOS | Azione |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Ricerca |
| Alt+Freccia sinistra | Cmd+[ | Indietro |
| Ctrl+Invio | Cmd+Invio | Avvia lo strumento |
| Ctrl+S | Cmd+S | Salva, negli editor |
| Canc | Cmd+Backspace | Elimina i file selezionati sulla console o sulla memory card |
| | Cmd+, | Impostazioni |
| Esc | Esc | Chiudi una finestra di dialogo o la ricerca |
