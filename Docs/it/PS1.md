<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Raccolta

Aggiungi una cartella con immagini disco: BIN con CUE, ISO e file VCD per POPS. Un gioco con più file BIN è un solo elemento.

- Il titolo e la regione derivano dall'ID titolo sul disco. La copertina e i dati del gioco provengono da psxdatacenter.com e vengono conservati per le volte successive.
- Il pulsante grande avvia il gioco con un emulatore. La prima volta scegli il programma, per esempio DuckStation. In seguito puoi cambiarlo nella pagina **Emulatori**.
- **Altre azioni** converte il gioco, mostra la sua pagina web, copia i file e crea un progetto per la PSX DVR.
- Se un disco non ha un ID titolo nel punto abituale, **Cerca l'ID nell'intero file** legge l'immagine completa.

## Strumenti

### Convertitore BIN/CUE

| Operazione | Risultato |
| --- | --- |
| Tracce in ISO e WAV | Ogni traccia in un file separato, i dati come ISO e l'audio come WAV |
| Unisci in un solo BIN | Un file BIN con tutte le tracce e un nuovo file CUE |
| Dividi in tracce | Un file BIN per ogni traccia e un nuovo file CUE |
| Crea TOC | Il file TOC che i pacchetti PS1 per la PS4 richiedono per i giochi con tracce musicali |

Scegli i file CUE: i file BIN vengono trovati in base a questi. Un file BIN senza file CUE conta come una sola traccia dati. Se non scegli una cartella, i nuovi file vengono scritti accanto al file di origine.

### Convertitore POPS

Crea file VCD, il formato dell'emulatore PS1 POPS sulla PS2 e sulla PSX, e li riconverte in BIN e CUE.

| Opzione | A che cosa serve |
| --- | --- |
| Inizio delle tracce | Giochi che riproducono la musica troppo presto o troppo tardi |
| Cambia la modalità video in NTSC e sposta l'immagine (vmode) | Giochi PAL con un'immagine spostata o nera |
| Attiva i trucchi (trainer) | Il menu di prova nascosto di tre edizioni note |

Su un disco rigido POPS richiede il nome file `IMAGE0.VCD`. POPStarter accetta qualsiasi nome.

### Altri strumenti

- **Memory card** salva come immagine una memory card PS1 inserita nell'adattatore per memory card della PS3, vedi [PS2](PS2.md#memory-card).
- **Pacchetti PS Classics** crea un pacchetto per la PS4 o la PS5, vedi [Strumenti per tutte le console](Tools-for-all-consoles.md#pacchetti-ps-classics).
- **Masterizzatore** scrive un'immagine su un CD-R, vedi [Strumenti per tutte le console](Tools-for-all-consoles.md#masterizzatore).
