<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Downloads

Im Tab **Downloads** einer Konsole findest du Homebrew, Payloads, Exploits, Firmware und Programme für den Computer.

| Spalte | Bedeutung |
| --- | --- |
| Name | Name, Autor und eine kurze Anmerkung |
| Kategorie | Gibt es auch als Filter-Buttons |
| Version und Quelle | GitHub, Sony, RetroArch oder Mirror |
| Größe | Größe der bekannten Version |
| Pfeil | Öffnet die Seite des Projekts |

**Herunterladen** startet den Download sofort. Den Fortschritt siehst du auf der Seite **Aktivität**. Wenn ein Archiv fertig ist, bietet die Meldung an, es zu entpacken.

## Welche Version geladen wird

- **GitHub**: Das Programm fragt nach dem neuesten Release, das die Datei enthält. Wenn GitHub nicht erreichbar ist, lädt es die Version aus der Liste.
- **Sony**: „Neueste Systemsoftware“ liest die Update-Liste, die auch die Konsole selbst verwendet, und lädt die Datei von Sony.
- **Mirror**: Ältere Firmware und Dateien ohne offizielle Seite kommen vom Server des Autors.

Downloads werden nach einer Unterbrechung fortgesetzt, wenn der Server das unterstützt. Dateien von GitHub werden mit ihrem SHA-256-Wert geprüft.

## Firmware

Firmware-Dateien haben auf jedem Server denselben Namen. Das Programm speichert sie mit ihrer Version, zum Beispiel `PS4UPDATE 9.00 recovery.PUP`. Benenne die Datei um, bevor du sie auf ein USB-Laufwerk kopierst:

| Konsole | Ordner auf dem Laufwerk | Dateiname |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Nach der Installation einer neueren Firmware lässt sich Homebrew möglicherweise nicht mehr starten. Prüfe vor dem Update, welche Firmware dein Exploit unterstützt.

## Eigener Server

Wenn du einen eigenen Mirror mit denselben Ordnern betreibst, gib seine Adresse in den Einstellungen unter **Downloads** ein.
