<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Traduzioni

PS Multi Tools è disponibile in 18 lingue: arabo, cinese (semplificato e tradizionale), olandese, inglese, francese, tedesco, italiano, giapponese, coreano, persiano, polacco, portoghese (Brasile e Portogallo), russo, spagnolo (Spagna e America Latina) e turco.

Si avvia nella lingua del tuo sistema oppure in inglese se il sistema ne usa un'altra. Puoi scegliere la lingua nelle [Impostazioni](Settings.md). Le guide e il sito web [psmulti.tools](https://psmulti.tools) sono disponibili nelle stesse lingue.

## Correggere una traduzione

I testi si trovano nella cartella `Translations`, un file per ogni lingua, per esempio `de.po` per il tedesco. Puoi modificarli su GitHub o con un programma per questo tipo di file, per esempio [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Riga | Significato |
| --- | --- |
| `#.` | Spiegazione del testo o dei suoi valori |
| `#:` | Posizione nel codice sorgente. Per un testo usato da più programmi è la posizione nel programma per computer |
| `msgctxt` | Indica in quale significato è usata una parola |
| `msgid` | Il testo inglese. Non modificarlo |
| `msgstr` | La traduzione |

- `{0}`, `{1}` e così via stanno per nomi e numeri. Devono essere tutti presenti nella traduzione, in qualsiasi ordine.
- `\n` è un'interruzione di riga. Lasciala al suo posto.
- I testi con un numero hanno più forme: `msgstr[0]`, `msgstr[1]` e così via. L'inizio del file indica quale forma vale per quale numero.
- I nomi di programmi, file e formati restano invariati.
- I file per l'America Latina (`es-419.po`) e il Portogallo (`pt-PT.po`) contengono solo i testi diversi da quelli per la Spagna e il Brasile.

Se un `msgstr` è vuoto, viene mostrato il testo inglese. Invia le tue modifiche come pull request oppure descrivi l'errore in una [segnalazione](https://github.com/SvenGDK/PS-Multi-Tools/issues).

I testi del sito web si trovano in `www/src/texts`.

### Guide

I testi delle guide si trovano nella cartella `Translations/Guides`, per esempio `Translations/Guides/de.po` per il tedesco. Le guide tradotte in `Docs/de`, `Docs/es` e così via vengono create da questi file, quindi lì non modificare nulla.

- I link come `[Settings](Settings.md)` mantengono il loro indirizzo. Cambiano solo le parole tra parentesi quadre.
- `**Send packages**` è un pulsante o una pagina del programma. Usa la parola che il programma mostra nella tua lingua.
- Tutto ciò che si trova tra apici inversi resta invariato, per esempio `param.json`.

## Per sviluppatori

Il codice sorgente contiene i testi inglesi. `T("Open folder")` traduce un testo, `T($"{name} is saved.")` un testo con valori e `T(count, $"{count} file", $"{count} files")` uno con un numero. Le view usano `{lang:T 'Open folder'}`. Una spiegazione aiuta con le parole che hanno più significati: `T("Free", "space on a drive")`.

Le app per Android e iOS usano gli stessi file. Nel loro codice sorgente i testi hanno questo aspetto: `t("Open folder")`, `t("{0} is saved.", name)` e `t(count, "{0} file", "{0} files", count)`. I traduttori lavorano una sola volta su un testo comune a tutti i programmi, quindi usa le stesse parole. I testi mostrati da iOS stesso, per esempio quando chiede un'autorizzazione, si trovano in `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Dopo le modifiche esegui:

```
dotnet run --project Build/Translations
```

Questo comando scrive i nuovi testi in tutti i file, rimuove quelli vecchi e mantiene le traduzioni. Scrive anche le guide tradotte e i testi per il menu dei programmi di Linux e per macOS. Con `-- check` segnala soltanto che cosa manca. Lo script di release esegue questo controllo e si ferma se manca una traduzione.

### Aggiungere una lingua

1. Aggiungila all'elenco in `PSMultiTools.Core/Languages/Language.cs`, con la sua regola per i numeri. Le app contengono lo stesso elenco in `Language.kt` e `Language.swift`. Android la richiede anche in `res/xml/languages.xml` e iOS in `Info.plist`.
2. Esegui il comando indicato sopra. Crea i nuovi file in `Translations` e `Translations/Guides`.
3. Traducili.
4. Le lingue con altri caratteri possono richiedere un font in `PSMultiTools/Languages/AppLanguage.cs`.
5. Esegui `dotnet run --project Build/Website` e aggiungi i testi del sito web, vedi `www/README.md`.
6. Aggiungi la lingua all'elenco in `README.md`.
