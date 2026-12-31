<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Bibliothek

Füge einen Ordner mit Disc-Images hinzu: BIN mit CUE, ISO und VCD-Dateien für POPS. Ein Spiel mit mehreren BIN-Dateien ist ein Eintrag.

- Titel und Region ergeben sich aus der Titel-ID auf der Disc. Das Cover und die Spieldaten kommen von psxdatacenter.com und werden für später gespeichert.
- Der große Button startet das Spiel mit einem Emulator. Beim ersten Mal wählst du das Programm, zum Beispiel DuckStation. Auf der Seite **Emulatoren** kannst du es später ändern.
- Unter **Weitere Aktionen** kannst du das Spiel konvertieren, seine Webseite anzeigen, die Dateien kopieren und ein Projekt für die PSX DVR erstellen.
- Wenn eine Disc an der üblichen Stelle keine Titel-ID hat, liest **Ganze Datei nach der ID durchsuchen** das gesamte Image.

## Tools

### BIN/CUE-Konverter

| Aktion | Ergebnis |
| --- | --- |
| In ISO und WAV konvertieren | Jeder Track als eigene Datei, Daten als ISO und Audio als WAV |
| Zu einer BIN zusammenfügen | Eine BIN-Datei mit allen Tracks und ein neues CUE-Sheet |
| In Tracks aufteilen | Eine BIN-Datei pro Track und ein neues CUE-Sheet |
| TOC erstellen | Die TOC-Datei, die PS1-Pakete für die PS4 bei Spielen mit Musiktracks brauchen |

Wähle die CUE-Sheets, darüber werden die BIN-Dateien gefunden. Eine BIN-Datei ohne CUE-Sheet gilt als ein Datentrack. Wenn du keinen Ordner wählst, landen neue Dateien neben der Quelle.

### POPS-Konverter

Erstellt VCD-Dateien, das Format des PS1-Emulators POPS auf PS2 und PSX, und macht daraus wieder BIN und CUE.

| Option | Nützlich für |
| --- | --- |
| Beginn der Tracks | Spiele, die Musik zu früh oder zu spät abspielen |
| Videomodus auf NTSC ändern und Bild verschieben (vmode) | PAL-Spiele mit verschobenem oder schwarzem Bild |
| Cheats aktivieren (Trainer) | Das versteckte Testmenü in drei bekannten Veröffentlichungen |

POPS braucht auf einer Festplatte den Dateinamen `IMAGE0.VCD`. POPStarter nimmt jeden Namen.

### Weitere Tools

- **Memory Cards** speichert eine PS1-Karte im Memory-Card-Adapter der PS3 als Image, siehe [PS2](PS2.md#memory-cards).
- **PS-Classics-Pakete** erstellt ein Paket für die PS4 oder PS5, siehe [Tools für alle Konsolen](Tools-for-all-consoles.md#ps-classics-pakete).
- **Discs brennen** schreibt ein Image auf eine CD-R, siehe [Tools für alle Konsolen](Tools-for-all-consoles.md#discs-brennen).
