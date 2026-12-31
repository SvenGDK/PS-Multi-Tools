<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Bibliothek

Füge einen Ordner mit Backups hinzu. Die Bibliothek findet:

- Disc-Images (`.iso`), auch aufgeteilte (`.iso.0`, `.iso.1`)
- Spielordner mit `PS3_GAME`
- Pakete (`.pkg`)
- PS1-, PS2- und PSP-Backups in den Ordnern `PSXISO`, `PS2ISO` und `PSPISO`

Die Details zeigen die ID, die Version, die benötigte Firmware und ob ein Image verschlüsselt ist.

### Backups auf der Konsole

**Von der Konsole laden** liest die Backups der PS3 ein: von der Festplatte, von USB-Laufwerken und aus allen Netzwerkordnern, die webMAN MOD verwendet. Die PS3 muss eingeschaltet sein, und webMAN MOD muss laufen. Gib vorher ihre Adresse auf der Seite **Konsole** ein.

Wenn es an beiden Orten Backups gibt, erscheinen die Filter **Dieser Computer** und **Auf der Konsole**.

### Aktionen

| Backup | Aktionen |
| --- | --- |
| Image oder Ordner auf diesem Computer | Mit RPCS3 spielen, ISO erstellen oder entpacken, patchen, aufteilen, entschlüsseln, auf die PS3 kopieren |
| Paket | Entpacken, Details anzeigen, auf die PS3 kopieren |
| Backup auf der Konsole | Mounten und spielen, mounten, starten, installieren, auf diesen Computer kopieren |

Ein ISO-Image wird für RPCS3 als Laufwerk gemountet, weil RPCS3 Spielordner liest. RPCS3 braucht die PS3-Firmware, die du einmal auswählst.

## Tools

### PS3-ISO-Tools

| Aktion | Funktion | Was du auswählst |
| --- | --- | --- |
| Erstellen | Erstellt ein Image aus einem Spielordner | Der Ordner, der `PS3_GAME` enthält |
| Entpacken | Schreibt alle Dateien eines Images in einen Ordner | Die ISO-Datei |
| Patchen | Senkt die Firmware, die das Spiel verlangt | Die ISO-Datei und die niedrigste Firmware |
| Aufteilen | Teilt ein Image in Teile für FAT32-Laufwerke auf | Die ISO-Datei |
| Zusammenfügen | Fügt die Teile wieder zusammen | Der Teil, der mit `.iso.0` oder `.66600` endet |
| Entschlüsseln | Entschlüsselt ein Disc-Image | Die verschlüsselte ISO-Datei und ihr Disc-Schlüssel |

#### Image entschlüsseln

1. Wähle **Entschlüsseln** und die verschlüsselte ISO-Datei.
2. PS Multi Tools sucht den Disc-Schlüssel: in `.dkey`- und `.key`-Dateien neben dem Image und in der Liste `Tools/dkeydb.html`, wenn es sie gibt. Ein gefundener Schlüssel wird automatisch eingetragen.
3. Wenn kein Schlüssel gefunden wird, gib die 32 Zeichen selbst ein oder wähle die Schlüsseldatei.
4. Klicke auf **Entschlüsseln**. Die Originaldatei bleibt erhalten, das neue Image erhält einen anderen Namen.

Das Programm testet den Schlüssel, bevor es das Image schreibt. Wenn die Spieldateien unlesbar bleiben, meldet es den falschen Schlüssel und schreibt nichts.

### PS3- und PSP-Pakete entpacken

Entpackt alle Dateien eines Pakets, auch von Homebrew-Paketen. Dateien von Spielen aus dem Store bleiben mit ihrer Lizenz verschlüsselt (EDAT, SDAT).

### Für die PS3 freigeben

Startet `ps3netsrv`, damit die PS3 Backups von diesem Computer über das Netzwerk abspielt.

1. Wähle einen Ordner. Die PS3 sucht Backups in seinen Unterordnern `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` und `PSPISO`. **Unterordner erstellen** legt die fehlenden an.
2. Klicke auf **Freigabe starten**. Windows fragt einmal, ob das Programm das Netzwerk verwenden darf. Erlaube es für private Netzwerke.
3. Öffne auf der PS3 das Setup von webMAN MOD, schalte einen Netzwerkserver (net0 bis net4) ein und gib die Adresse und den Port ein, die auf der Seite stehen.
4. Lass webMAN MOD nach Spielen suchen. Die Backups erscheinen im XMB.

Wenn die Backups auf mehreren Laufwerken liegen, verwende **Ordnerlisten für ps3netsrv** und gib statt eines Ordners die Listen frei. Auf einem Mac mit Intel-Prozessor lässt sich nur ein Ordner freigeben, weil es dafür nur ein älteres `ps3netsrv` gibt.

### webMAN MOD

Sendet Befehle an die PS3: Discs starten, auswerfen und unmounten, Videos aufnehmen, nach Spielen suchen, eine Webseite öffnen, Pakete und Designs installieren, Temperaturen anzeigen, neu starten und ausschalten. Der Tab **Weboberfläche** zeigt die Seiten von webMAN MOD im Programm.

Mit **Paket herunterladen** lädt die PS3 ein Paket selbst von einer Adresse. webMAN MOD schneidet Adressen beim Zeichen `&` ab, solche Adressen funktionieren nicht.

### CoreOS-Tools

Bearbeitet das CoreOS einer PS3-Firmware: entschlüsseln, entpacken, packen und verschlüsseln. Geänderte Firmware-Dateien können eine Konsole unbrauchbar machen. Nach dem Verschlüsseln entschlüsselt PS Multi Tools das neue Paket wieder und vergleicht es. Ein beschädigtes Paket wird gelöscht, und du siehst eine Meldung.

### Weitere Tools

- **PS3-Firmware entpacken** zerlegt `PS3UPDAT.PUP` mit allen Archiven darin.
- **PS3- und PSP-Ressourcendateien** zerlegt RCO-Dateien in XML, Bilder und Sounds und baut sie wieder zusammen.
- **TAR-Archive reparieren** korrigiert die Eigentümerdaten in TAR-Archiven für den PS3-Updater.
- **SELF-Infos** zeigt den Header signierter Programme.
- **PARAM.SFO-Editor**, **Paketinfo** und **FTP-Browser**: siehe [Tools für alle Konsolen](Tools-for-all-consoles.md).
