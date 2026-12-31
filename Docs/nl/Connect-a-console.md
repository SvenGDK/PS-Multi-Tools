<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Console verbinden

De computer en de console moeten in hetzelfde netwerk zitten. Voer het IP-adres van de console één keer in onder **Instellingen > Adressen van consoles**. Alle tools gebruiken het.

Het adres vind je op de console:

| Console | Menu |
| --- | --- |
| PS3 | Instellingen > Netwerkinstellingen > Instellingen en verbindingsstatus |
| PS4 | Instellingen > Netwerk > Verbindingsstatus weergeven |
| PS5 | Instellingen > Netwerk > Verbindingsstatus > Verbindingsstatus weergeven |

Geef de console een vast adres in je router, anders kan het na een herstart veranderen.

[Consoles zoeken](Tools-for-all-consoles.md#consoles-zoeken) doorzoekt het netwerk en vult het adres voor je in.

## Services op de console

Een console antwoordt alleen als er een service op actief is. Deze services horen bij custom firmware of bij payloads.

### PS3

| Service | Poort | Aangeboden door |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Webinterface | 80 | webMAN MOD |

### PS4

| Service | Poort | Aangeboden door |
| --- | --- | --- |
| Payloadontvanger | 9090 | GoldHEN (BinLoader Server). Stopt na elke payload en moet dan opnieuw worden ingeschakeld |
| Payloadontvanger | 9020, 9021 | Exploithosts, ELF-loader |
| FTP | 2121 | GoldHEN |
| Pakketinstallatieprogramma | 12800 | Remote Package Installer |

### PS5

| Service | Poort | Aangeboden door |
| --- | --- | --- |
| ELF-loader | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Kernellog | 3232, 9081 | klogsrv, etaHEN |
| Pakketinstallatieprogramma | 9090, 12800 | etaHEN |
| Pakketinstallatieprogramma | 12800 | pkg-sender-ontvanger |
| Pakketinstallatieprogramma | 9040 | ezRemote |
| Webinterface | 8080 | websrv |
| Shell | 2323 | shsrv |
| Payloadbeheer | 8084 | Payload Manager |

De tool **Poortcontrole** op de PS5-pagina toont welke services antwoorden.

## Volgorde op de PS5

1. Start de exploit voor je firmware. De links staan op het tabblad **Handleidingen**.
2. Verzend een ELF-loader of etaHEN als de exploit er geen start.
3. Verzend `ftpsrv` of etaHEN voordat je een tool gebruikt die FTP nodig heeft.
4. Open de tool in PS Multi Tools.

De payloads staan op het tabblad **Downloads**. Je verzendt ze met de tool **Payloads verzenden**.

## Services op de computer

Bij sommige functies gaat het andersom en maakt de console verbinding met de computer:

| Functie | Poort op de computer |
| --- | --- |
| PS3-netwerkserver (ps3netsrv) | 38008 |
| PKG's verzenden | 19397, en 19398 voor de route via GoldHEN. De eerste poort kun je op de pagina van de tool wijzigen |

De firewall moet deze verbindingen toestaan. Windows vraagt ernaar als de service voor het eerst start. Kies dan privénetwerken. Sta op Linux de poort toe, bijvoorbeeld met `sudo ufw allow 38008/tcp`.

## De console antwoordt niet

1. Controleer of de service actief is. Na een herstart van de console moet je de service opnieuw starten.
2. Controleer het IP-adres op de console. Het kan veranderd zijn.
3. Open **Poortcontrole** voor de PS5, of de webinterface van webMAN MOD voor de PS3.
4. De rustmodus schakelt de netwerkservices uit.
5. Sta PS Multi Tools op macOS toe onder Systeeminstellingen > Privacy en beveiliging > Lokaal netwerk. Op iPhone en iPad doe je dat onder Instellingen > Privacy en beveiliging > Lokaal netwerk.
6. Een VPN op de computer, telefoon of tablet kan het thuisnetwerk verbergen. Schakel de VPN uit om dat te testen.
