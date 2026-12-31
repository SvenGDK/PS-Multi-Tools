<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Einstellungen

Änderungen gelten sofort und werden sofort gespeichert.

## Darstellung und System

| Einstellung | Wirkung |
| --- | --- |
| Sprache | 18 Sprachen. „Systemsprache“ richtet sich nach deinem Computer. Die Änderung gilt sofort, laufende Aufgaben gehen weiter |
| Design | Mitternacht, Graphit, Tiefblau oder Hell |
| Helles Design verwenden, solange das System hell eingestellt ist | Richtet sich nach dem hellen und dunklen Modus des Systems |
| .pkg-Dateien mit PS Multi Tools öffnen | Ein Doppelklick auf ein Paket zeigt seinen Inhalt. Nur unter Windows und Linux, für den aktuellen Benutzer |

## Adressen der Konsolen

Alle Tools, die sich mit einer Konsole verbinden, verwenden diese Adressen. Die IP-Adresse findest du in den Netzwerkeinstellungen der Konsole.

| Feld | Standard |
| --- | --- |
| FTP-Port | 21 für die PS3, 2121 für PS4 und PS5 |
| Payload-Port | 9090 für die PS4, 9021 für die PS5 |
| FTP-Benutzer und FTP-Passwort | `anonymous` |

Welche Dienste die Konsole braucht, steht unter [Konsole verbinden](Connect-a-console.md).

## Downloads

| Einstellung | Wirkung |
| --- | --- |
| Download-Ordner | Hier werden Dateien gespeichert. „Zurücksetzen“ wechselt zurück zum Download-Ordner des Systems |
| Download-Server | Eigene Adresse des Servers für ältere Firmware und Dateien ohne offizielle Seite. Lass das Feld leer, um den Server des Builds zu verwenden |
| Beim Start nach neuen Versionen von PS Multi Tools suchen | Zeigt eine Meldung, wenn eine neue Version verfügbar ist. Ohne deine Zustimmung wird nichts installiert |

## Bibliotheken

| Einstellung | Wirkung |
| --- | --- |
| Musik des ausgewählten Spiels abspielen | Startet die Titelmusik, wenn du einen Eintrag auswählst |
| Fehlende Cover aus dem Internet herunterladen | Die Cover kommen aus dem [Cover-Repository](https://github.com/SvenGDK/PSMT-Covers) und bleiben im Cache gespeichert |
| Lautstärke | Für Titelmusik und Sounddateien |
| Icons laden, Hintergrundbilder laden | Schalte sie aus, wenn eine PS5-Bibliothek auf einem langsamen Laufwerk oder hinter einer langsamen Verbindung liegt. Beide Schalter gibt es einmal für Backups auf diesem Computer und einmal für die Konsole |
| Prüfen, welche Dateien ein Backup enthält | Markiert PS5-Backups mit fehlenden Dateien |
| Gleichzeitig gelesene Ordner | Eine höhere Zahl ist auf einer SSD schneller und auf einer Festplatte langsamer |
| usb2 bis usb7, ext0, ext1 durchsuchen | Orte auf der Konsole, an denen die Bibliothek nach Backups sucht |

## Speicherplatz

„Temporäre Dateien löschen“ entfernt Cover und andere Daten, die das Programm neu laden kann. „Einstellungsordner öffnen“ öffnet den Ordner mit `settings.json` und den Logs.
