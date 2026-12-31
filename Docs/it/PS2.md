<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Raccolta

Aggiungi una cartella con immagini disco: ISO, CSO, ZSO o BIN con CUE. I titoli derivano dall'ID titolo sul disco, le copertine e i dati dei giochi provengono da psxdatacenter.com.

- Il pulsante grande avvia il gioco con PCSX2.
- **Invia a PS4 o PS5** apre Invio payload con il gioco. La console lo avvia con mast1c0re e il suo Network Game Loader, vedi [PS5](PS5.md#invio-payload).
- **Crea progetto PSX** prepara il gioco per il disco rigido della PSX DVR.
- **Altre azioni** comprime, converte e copia il gioco.

## Strumenti

### Patch ESR

ESR avvia giochi masterizzati su una PS2 senza chip di modifica. Con la patch la console legge il disco come un DVD video.

1. Scegli l'ISO di un gioco su DVD. I giochi su CD non funzionano con ESR.
2. Premi **Applica patch**. Attiva **Mantieni l'originale e modifica una copia** se il file originale deve restare invariato.
3. Masterizza l'immagine su un DVD-R e avviala con ESR sulla PS2.

**Rimuovi la patch** ripristina esattamente l'immagine originale.

### Convertitore KELF

Inserisce un programma PS2 (`.elf`) nel contenitore richiesto dal disco rigido della PS2 e dal menu della PSX. Scegli la console a cui è destinato il file. La PSX e la PS2 cercano il nome `EXECUTE.KELF`.

### Archivi PAK e pacchetti STAR

Entrambe le pagine funzionano allo stesso modo. **Apri archivio** elenca i file e ne estrae uno, alcuni o tutti. **Crea archivio** ne crea uno nuovo:

- Un archivio PAK richiede un manifest, cioè un file di testo con una riga per ogni file. **Salva manifest** lo scrive per un archivio già esistente.
- Un pacchetto STAR richiede `metadata.xml` e `install.txt` nella cartella scelta.

### Convertitore di trucchi

Converte i trucchi PNACH di PCSX2 nei codici RAW di Open PS2 Loader e viceversa. Incolla il testo o apri un file: il risultato compare subito.

**Ricava nome dal gioco** legge l'ID e il checksum da un'immagine disco. PCSX2 e Open PS2 Loader trovano un file di trucchi in base a questo nome.

### Memory card

Legge e scrive memory card PS2. Sono possibili due tipi:

| Memory card | Come funziona |
| --- | --- |
| File immagine di PCSX2 (`.ps2`), PS3 (`.vm2`) e Open PS2 Loader (`.bin`) | Aprili oppure crea una memory card vuota con **Nuova immagine** |
| Memory card vere | Richiedono l'adattatore per memory card della PS3 (CECHZM1) e una memory card PS2 originale da 8 MB |

Con una memory card aperta puoi aggiungere file e cartelle, estrarli, creare cartelle, eliminare e formattare. **Memory card > Salva come immagine** conserva una copia di sicurezza di una memory card vera. Fallo prima di modificare una memory card.

**Installa FreeMcBoot 1.94** copia FreeMcBoot sulla memory card. Richiede da 4 a 5 minuti. Durante questo tempo non scollegare l'adattatore.

Su Windows l'adattatore richiede un driver. Se manca, la pagina propone di installarlo. Linux richiede una regola che consenta l'uso dell'adattatore: la pagina mostra la riga da copiare.

Una memory card PS1 nell'adattatore si può salvare come immagine. Non è possibile scrivere memory card PS1.

### Altri strumenti

- **Convertitore BIN/CUE** e **Convertitore POPS**: vedi [PS1](PS1.md#strumenti).
- **Convertitore CSO**: vedi [PSP](PSP.md#convertitore-cso). Open PS2 Loader legge i file ZSO, ma non i file CSO.
- **Masterizzatore**: vedi [Strumenti per tutte le console](Tools-for-all-consoles.md#masterizzatore).
