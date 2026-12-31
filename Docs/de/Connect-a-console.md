<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Konsole verbinden

Computer und Konsole müssen im selben Netzwerk sein. Gib die IP-Adresse der Konsole einmal unter **Einstellungen > Adressen der Konsolen** ein. Alle Tools verwenden sie.

Du findest die Adresse auf der Konsole:

| Konsole | Menü |
| --- | --- |
| PS3 | Einstellungen > Netzwerk-Einstellungen > Liste der Einstellungen und des Verbindungsstatus |
| PS4 | Einstellungen > Netzwerk > Verbindungsstatus anzeigen |
| PS5 | Einstellungen > Netzwerk > Verbindungsstatus > Verbindungsstatus anzeigen |

Gib der Konsole in deinem Router eine feste Adresse, sonst kann sie sich nach einem Neustart ändern.

[Konsolen suchen](Tools-for-all-consoles.md#konsolen-suchen) durchsucht das Netzwerk und trägt die Adresse für dich ein.

## Dienste auf der Konsole

Eine Konsole antwortet nur, wenn auf ihr ein Dienst läuft. Diese Dienste gehören zu einer Custom Firmware oder zu Payloads.

### PS3

| Dienst | Port | Bereitgestellt von |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Weboberfläche | 80 | webMAN MOD |

### PS4

| Dienst | Port | Bereitgestellt von |
| --- | --- | --- |
| Payload-Empfänger | 9090 | GoldHEN (BinLoader Server). Er wird nach jedem Payload beendet und muss dann wieder eingeschaltet werden |
| Payload-Empfänger | 9020, 9021 | Exploit-Hosts, ELF-Loader |
| FTP | 2121 | GoldHEN |
| Paket-Installer | 12800 | Remote Package Installer |

### PS5

| Dienst | Port | Bereitgestellt von |
| --- | --- | --- |
| ELF-Loader | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Kernel-Log | 3232, 9081 | klogsrv, etaHEN |
| Paket-Installer | 9090, 12800 | etaHEN |
| Paket-Installer | 12800 | pkg-sender-Empfänger |
| Paket-Installer | 9040 | ezRemote |
| Weboberfläche | 8080 | websrv |
| Shell | 2323 | shsrv |
| Payload-Manager | 8084 | Payload Manager |

Das Tool **Ports prüfen** auf der PS5-Seite zeigt, welche davon antworten.

## Reihenfolge auf der PS5

1. Starte den Exploit für deine Firmware. Im Tab **Anleitungen** findest du die Links.
2. Sende einen ELF-Loader oder etaHEN, wenn der Exploit keinen startet.
3. Sende `ftpsrv` oder etaHEN, bevor du ein Tool verwendest, das FTP braucht.
4. Öffne das Tool in PS Multi Tools.

Die Payloads findest du im Tab **Downloads**. Das Tool **Payloads senden** überträgt sie.

## Dienste auf dem Computer

Bei manchen Funktionen ist es umgekehrt, die Konsole verbindet sich mit dem Computer:

| Funktion | Port auf dem Computer |
| --- | --- |
| PS3-Netzwerkserver (ps3netsrv) | 38008 |
| PKGs senden | 19397, für den Weg über GoldHEN auch 19398. Den ersten Port kannst du auf der Seite des Tools ändern |

Die Firewall muss diese Verbindungen erlauben. Windows fragt beim ersten Start des Dienstes nach, wähle dort private Netzwerke. Unter Linux gibst du den Port frei, zum Beispiel mit `sudo ufw allow 38008/tcp`.

## Die Konsole antwortet nicht

1. Prüfe, ob der Dienst läuft. Nach einem Neustart der Konsole musst du ihn wieder starten.
2. Prüfe die IP-Adresse auf der Konsole. Sie kann sich geändert haben.
3. Öffne **Ports prüfen** für die PS5 oder die Weboberfläche von webMAN MOD für die PS3.
4. Der Ruhemodus schaltet die Netzwerkdienste aus.
5. Erlaube PS Multi Tools unter macOS in Systemeinstellungen > Datenschutz & Sicherheit > Lokales Netzwerk. Auf iPhone und iPad erlaubst du es unter Einstellungen > Datenschutz & Sicherheit > Lokales Netzwerk.
6. Ein VPN auf dem Computer, Smartphone oder Tablet kann das Heimnetzwerk verbergen. Schalte es zum Testen aus.
