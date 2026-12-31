<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Collegare una console

Il computer e la console devono essere nella stessa rete. Inserisci una sola volta l'indirizzo IP della console in **Impostazioni > Indirizzi delle console**. Lo usano tutti gli strumenti.

Trovi l'indirizzo sulla console:

| Console | Menu |
| --- | --- |
| PS3 | Impostazioni > Impostazioni di rete > Elenco impostazioni e stato di connessione |
| PS4 | Impostazioni > Rete > Visualizza stato connessione |
| PS5 | Impostazioni > Rete > Stato connessione > Visualizza stato connessione |

Assegna alla console un indirizzo fisso nel router, altrimenti può cambiare dopo un riavvio.

[Cerca console](Tools-for-all-consoles.md#cerca-console) cerca nella rete e inserisce l'indirizzo per te.

## Servizi sulla console

Una console risponde solo se è in esecuzione un servizio. Questi servizi fanno parte di un custom firmware o di un payload.

### PS3

| Servizio | Porta | Fornito da |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Interfaccia web | 80 | webMAN MOD |

### PS4

| Servizio | Porta | Fornito da |
| --- | --- | --- |
| Ricezione dei payload | 9090 | GoldHEN (BinLoader Server). Si disattiva dopo ogni payload e va attivato di nuovo |
| Ricezione dei payload | 9020, 9021 | Host degli exploit, ELF loader |
| FTP | 2121 | GoldHEN |
| Installazione pacchetti | 12800 | Remote Package Installer |

### PS5

| Servizio | Porta | Fornito da |
| --- | --- | --- |
| ELF loader | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Log del kernel | 3232, 9081 | klogsrv, etaHEN |
| Installazione pacchetti | 9090, 12800 | etaHEN |
| Installazione pacchetti | 12800 | Ricevitore pkg-sender |
| Installazione pacchetti | 9040 | ezRemote |
| Interfaccia web | 8080 | websrv |
| Shell | 2323 | shsrv |
| Gestione payload | 8084 | Payload Manager |

Lo strumento **Controllo porte** nella pagina PS5 mostra quali di questi servizi rispondono.

## Ordine sulla PS5

1. Avvia l'exploit per il tuo firmware. I link sono nella scheda **Guide**.
2. Se l'exploit non avvia un ELF loader, inviane uno oppure invia etaHEN.
3. Invia `ftpsrv` o etaHEN prima di usare uno strumento che richiede FTP.
4. Apri lo strumento in PS Multi Tools.

I payload sono nella scheda **Download**. Per inviarli usa lo strumento **Invio payload**.

## Servizi sul computer

Alcune funzioni operano nel senso opposto, cioè è la console a collegarsi al computer:

| Funzione | Porta sul computer |
| --- | --- |
| Server di rete PS3 (ps3netsrv) | 38008 |
| Invio PKG | 19397, e 19398 per l'invio tramite GoldHEN. Puoi cambiare la prima nella pagina dello strumento |

Il firewall deve consentire queste connessioni. Windows lo chiede al primo avvio del servizio: scegli le reti private. Su Linux apri la porta, per esempio con `sudo ufw allow 38008/tcp`.

## La console non risponde

1. Controlla che il servizio sia in esecuzione. Dopo un riavvio della console va avviato di nuovo.
2. Controlla l'indirizzo IP sulla console. Potrebbe essere cambiato.
3. Apri **Controllo porte** per la PS5 oppure l'interfaccia web di webMAN MOD per la PS3.
4. La modalità di riposo disattiva i servizi di rete.
5. Su macOS consenti l'accesso a PS Multi Tools in Impostazioni di Sistema > Privacy e sicurezza > Rete locale. Su iPhone e iPad consentilo in Impostazioni > Privacy e sicurezza > Rete locale.
6. Una VPN sul computer, sul telefono o sul tablet può nascondere la rete domestica. Disattivala per fare una prova.
