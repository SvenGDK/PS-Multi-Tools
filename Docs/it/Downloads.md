<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Download

La scheda **Download** di una console elenca homebrew, payload, exploit, firmware e programmi per computer.

| Colonna | Significato |
| --- | --- |
| Nome | Nome, autore e una breve nota |
| Categoria | Disponibile anche sotto forma di pulsanti di filtro |
| Versione e origine | GitHub, Sony, RetroArch o Mirror |
| Dimensione | Dimensione della versione conosciuta |
| Freccia | Apre la pagina del progetto |

**Scarica** avvia subito il download. L'avanzamento è nella pagina **Attività**. Quando il download di un archivio è terminato, il messaggio propone di estrarlo.

## Quale versione viene scaricata

- **GitHub**: il programma cerca la release più recente che contiene il file. Se GitHub non è raggiungibile, scarica la versione indicata nell'elenco.
- **Sony**: “Software di sistema più recente” legge l'elenco degli aggiornamenti usato dalla console stessa e scarica il file da Sony.
- **Mirror**: i firmware meno recenti e i file senza una pagina ufficiale provengono dal server dell'autore.

I download riprendono dopo un'interruzione se il server lo supporta. I file provenienti da GitHub vengono controllati con il loro valore SHA-256.

## Firmware

I file del firmware hanno lo stesso nome su ogni server. Il programma li salva aggiungendo la versione al nome, per esempio `PS4UPDATE 9.00 recovery.PUP`. Rinomina il file prima di copiarlo su un'unità USB:

| Console | Cartella sull'unità | Nome file |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

L'installazione di un firmware più recente può togliere la possibilità di avviare homebrew. Prima di aggiornare, controlla quali firmware sono supportati dal tuo exploit.

## Un tuo server

Se gestisci un tuo mirror con le stesse cartelle, inserisci il suo indirizzo nelle impostazioni, in **Download**.
