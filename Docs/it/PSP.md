<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Raccolta

Aggiungi una cartella con immagini disco (`.iso`, `.cso`, `.zso`), dischi estratti, homebrew (`EBOOT.PBP`) o pacchetti. La raccolta mostra icona, sfondo, musica, versione e firmware richiesto.

Il pulsante grande avvia il gioco con un emulatore. La prima volta scegli il programma, di solito PPSSPP. In seguito puoi cambiarlo nella pagina **Emulatori**.

## Strumenti

### Convertitore CSO

Comprime immagini disco e le decomprime.

| Opzione | Significato |
| --- | --- |
| CSO | Funziona con ogni custom firmware e ogni emulatore |
| ZSO | Si carica più velocemente, ma richiede un custom firmware più recente o PPSSPP |
| Livello di compressione | 1 è veloce, 9 crea il file più piccolo |
| Dimensione dei blocchi | 2 KB funziona ovunque. Blocchi più grandi creano file più piccoli, ma non tutti i programmi li leggono |

La decompressione legge CSO, ZSO e DAX.

### Estrai e crea PBP

- **Estrai un PBP** salva le parti di un `EBOOT.PBP`: PARAM.SFO, icona, sfondo, suono e dati del programma.
- **Crea un PBP** crea un file PBP da singoli file. È necessario solo PARAM.SFO, i campi vuoti vengono ignorati.

### Convertitore PBP e ISO

Inserisce un'immagine disco in un `EBOOT.PBP` firmato ed estrae l'immagine da un file di questo tipo. La conversione usa il programma IsoPbpConverter e funziona solo su Windows.
