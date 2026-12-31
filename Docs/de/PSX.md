<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

Die PSX (DESR) ist die PS2 mit Festplattenrekorder. PS Multi Tools installiert Spiele und Homebrew auf ihrer Festplatte und ändert Dateien ihres Menüs.

Deine PSX muss unsignierte Programme starten können, zum Beispiel mit einer FreeMcBoot-Memory-Card.

## Festplatte verbinden

Es gibt zwei Wege:

| Weg | Was du brauchst |
| --- | --- |
| Über das Netzwerk | Ein NBD-Server auf der PSX. Open PS2 Loader enthält einen. Windows braucht außerdem den NBD-Treiber, die Seite **Projekte** installiert ihn. Linux braucht `nbd-client`. macOS hat dafür keinen Treiber |
| Direkt | Die Festplatte der PSX, mit einem SATA- oder IDE-Adapter an den Computer angeschlossen |

1. Öffne **PSX DVR > Projekte**.
2. Für das Netzwerk gibst du die IP-Adresse der PSX ein und klickst auf **Verbinden**. Für eine Festplatte klickst du auf **Festplatten suchen**.
3. Das System fragt nach Administratorrechten, weil Programme ohne sie keine Festplatten öffnen können. Nur ein kleiner Teil von PS Multi Tools erhält diese Rechte.
4. Wähle die Festplatte. Die Rückfrage nennt Modell und Größe.

PS Multi Tools nimmt nur Festplatten an, die von einer PS2 oder PSX formatiert wurden. Festplatten mit Partitionen eines Computers und die Festplatte des laufenden Systems werden nie angeboten. Vor jeder Änderung prüft das Programm erneut, ob es noch dieselbe Festplatte ist. Es gibt keine Funktion, die eine Festplatte formatiert.

Erstelle vor der ersten Änderung eine Kopie der Festplatte. Aufnahmen und Spiele darauf lassen sich sonst nicht wiederherstellen.

## Projekte

Ein Projekt ist ein Ordner mit einem Spiel oder Programm, seinen Texten und seinen Bildern für das Menü der PSX.

1. Klicke auf **Neues Projekt** und wähle **PS2-Spiel**, **PS1-Spiel** oder **Homebrew**.
2. Wähle das Disc-Image oder das Programm. PS2-Spiele sind ISO-Dateien oder CUE-Sheets, PS1-Spiele müssen VCD-Dateien sein. Der [POPS-Konverter](PS1.md#pops-konverter) erstellt sie.
3. **Daten laden** holt Titel, Texte und Bilder von psxdatacenter.com. Du kannst alles ändern.
4. Speichere das Projekt und klicke auf **Vorbereiten**. Damit wird das Startprogramm verpackt, und die Dateien für das Menü werden erstellt.
5. Öffne **Projekt installieren**, verbinde die Festplatte und klicke auf **Installieren**.

Installierte Projekte kannst du auf derselben Seite aktualisieren und entfernen. Ein nur teilweise installiertes Projekt ist markiert.

### Dateien, die du bereitstellen musst

Diese Dateien gehören anderen Entwicklern und sind nicht Teil des Quellcodes. Die Seite nennt eine fehlende Datei und ihren Ordner.

| Datei | Verwendet für |
| --- | --- |
| `KRYPTO.KHN` | Verpacken von Programmen für die PSX |
| `EXECUTE.KELF` oder `OPL-Launcher.elf` | Starten von PS2-Spielen. Die Seite bietet den Download an |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Starten von PS1-Spielen |

## Partitionen der Festplatte

Listet alle Partitionen, die installierten Spiele und die Dateien in den Partitionen auf.

- Du kannst Dateien in beide Richtungen kopieren, Ordner erstellen, umbenennen und löschen.
- Du kannst Partitionen erstellen, umbenennen und löschen. Partitionen des Systems sind geschützt.
- **Spiel bearbeiten** ändert Titel, Kompatibilitätsmodi und Übertragungsmodus eines PS2-Spiels.
- **Als Laufwerk öffnen** zeigt eine Partition im Dateimanager. Windows braucht dafür [Dokan](https://github.com/dokan-dev/dokany/releases). Andere Änderungen an der Festplatte warten, bis die Partition geschlossen ist.
- Der Tab **Dateien für POPS und OPL** prüft, ob POPS und Open PS2 Loader alles haben, was sie brauchen.

## Dateien des Menüs

Diese Seiten arbeiten mit einer Kopie des Menüs. Kopiere zuerst mit **Partitionen der Festplatte** den Ordner `xosd` oder `_system` von der Festplatte, behalte eine unveränderte Kopie und kopiere am Ende die geänderten Dateien zurück.

| Seite | Funktion |
| --- | --- |
| Menüdateien | Zeigt und ersetzt Bilder, Videos, Sounds, Schriftarten und Texte. **Wiederherstellen** bringt das Original zurück |
| Menütexte | Bearbeitet XML- und DIC-Dateien und übersetzt sie mit einem LibreTranslate-Server. Gib die Adresse eines Servers ein, den du verwenden darfst |
| Bildfarben | Ersetzt eine Farbe oder verschiebt alle Farben eines Bildes |
