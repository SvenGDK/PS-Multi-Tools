<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Raccolta

Aggiungi una cartella che contiene cartelle di applicazioni (per esempio `PCSB00360`) o pacchetti. Le copertine provengono dal repository delle copertine, lo sfondo e la musica dal backup.

Il pulsante grande avvia il gioco con l'emulatore Vita3K. Nella pagina **Emulatori** puoi cambiare il programma.

## Strumenti

### Estrattore pacchetti PS Vita

Estrae un pacchetto con il programma pkg2zip. Per essere utilizzabile, un gioco Vita richiede la sua chiave zRIF. Devi inserirla tu: PS Multi Tools non cerca le chiavi. I pacchetti con giochi PSP, giochi PS1 e temi non richiedono alcuna chiave.

### Decripta contenuti PFS

Decripta i file protetti di una cartella di gioco con il programma psvpfsparser. La cartella deve contenere `sce_pfs`. Inserisci la chiave zRIF del gioco, anche per i dump creati con NoNpDrm. Solo le cartelle con un proprio file della chiave (`sealedkey`) funzionano senza.

psvpfsparser chiede al servizio `cma.henkaku.xyz` una chiave che dipende dai file. Il servizio è gestito da altre persone e può essere offline. Il programma funziona su Windows e Linux.

### File di risorse (RCO)

Mostra e salva le immagini, i suoni e i testi dei file RCO, vedi [PS5](PS5.md#file-di-risorse-rco).
