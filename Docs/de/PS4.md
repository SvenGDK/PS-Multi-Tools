<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Bibliothek

Füge einen Ordner mit Paketen (`.pkg`) oder entpackten Apps hinzu. Die Filter trennen Spiele, Updates und Add-ons.

- Der große Button entpackt das Paket oder startet ein entpacktes Spiel mit einem Emulator.
- **Store-Infos** zeigt den Eintrag im PlayStation Store.
- Unter **Weitere Aktionen** findest du die Paketinfo, den PARAM.SFO-Editor, Kopieren, Umbenennen und die anderen Funktionen für den Eintrag.
- Wenn das ausgewählte Spiel eine Titelmusik hat, wird sie abgespielt.

## Tools

### PS4-Pakete entpacken

Entpackt die Dateien von Fake-Paketen. Ein Retail-Paket braucht die 32 Zeichen des Passcodes, mit dem es erstellt wurde. Ohne Zielordner landen die Dateien in einem Ordner neben dem Paket.

| Ordnerstruktur | Ergebnis |
| --- | --- |
| Ein Ordner | Die Dateien, wie die PS4 sie verwendet, mit `sce_sys` darin. Emulatoren und die Bibliothek können sie lesen |
| Image0 und Sc0 | Programmdateien und Systemdateien in getrennten Ordnern, wie sie auch Sonys Tool schreibt |

### PS-Classics-Pakete

Erstellt ein Paket aus einem eigenen PS1-, PS2- oder PSP-Spiel. Siehe [Tools für alle Konsolen](Tools-for-all-consoles.md#ps-classics-pakete).

### PPPwn

Startet den Netzwerk-Exploit PPPwn für Firmware 7.50 bis 11.00.

1. Verbinde die PS4 per Netzwerkkabel mit diesem Computer, direkt oder über einen Switch.
2. Wähle den Ethernet-Adapter und die Firmware der PS4.
3. Klicke auf **PPPwn starten**.
4. Öffne auf der PS4 Einstellungen > Netzwerk > Internetverbindung einrichten > LAN-Kabel verwenden > Benutzerdefiniert > PPPoE. Gib einen beliebigen Benutzernamen und ein beliebiges Passwort ein und teste die Verbindung.

Windows braucht den Treiber [Npcap](https://npcap.com/#download). Die Seite öffnet den Download, wenn er fehlt. Unter Linux und macOS startest du PS Multi Tools für diese Funktion mit Administratorrechten. Unter FreeBSD funktioniert sie nicht.

Schalte **Wiederholen, bis es klappt** ein, wenn die ersten Versuche fehlschlagen. Beim ersten Start muss GoldHEN auf einem USB-Laufwerk liegen. Die Buttons am Ende der Seite kopieren es oder laden es herunter.

### USB-Laufwerk beschreiben

Schreibt ein Image wie `exfathax.img` auf ein USB-Laufwerk und vergleicht das Ergebnis mit dem Image.

- Nur USB-Wechsellaufwerke werden aufgelistet. Festplatten, SSDs und das Laufwerk des laufenden Systems erscheinen nie.
- Alles auf dem Laufwerk wird gelöscht. Die Rückfrage nennt das Laufwerk mit seiner Größe.
- Wenn das Schreiben beginnt, werden Administratorrechte abgefragt.

### PUP-Dateien entpacken

Zerlegt eine entschlüsselte Update-Datei (`.PUP.dec` oder `.PUP`) der PS4 oder PS5 in ihre Teile. Die Datei muss zuerst auf einer Konsole entschlüsselt werden.

### Store-Infos

Zeigt Titel, Beschreibung, Preis und Bild eines Produkts anhand seiner Content-ID. Wähle den Store der Region, zu der das Produkt gehört.

## Konsole

Im Tab **Konsole** findest du [PKGs senden](PS5.md#pkgs-senden), [Payloads senden](PS5.md#payloads-senden), den [FTP-Browser](Tools-for-all-consoles.md#ftp-browser) und [Screenshots und Videos](Tools-for-all-consoles.md#screenshots-und-videos). GoldHEN stellt die Dienste für alle bereit, siehe [Konsole verbinden](Connect-a-console.md).
