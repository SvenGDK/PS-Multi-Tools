<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Tools für alle Konsolen

## App für Smartphone und Tablet

Installiert PS Multi Tools auf deinem [iPhone oder iPad](iOS.md) oder deinem [Android-Gerät](Android.md). Du öffnest das Tool auf der Startseite mit **App installieren** oder über die Suche.

![Installation der App auf einem Smartphone](../images/install-app.png)

| Gerät | Was du brauchst |
| --- | --- |
| iPhone und iPad | Ein Kabel und ein Apple Account, ein kostenloser genügt. [Installation](Installation.md#mit-ps-multi-tools-installieren) zeigt jeden Schritt |
| Android mit Kabel | USB-Debugging: Öffne **Einstellungen > Über das Telefon** und tippe siebenmal auf die Build-Nummer. Geräte von Samsung zeigen sie unter **Softwareinformationen**. Schalte dann in den Entwickleroptionen **USB-Debugging** ein, schließe das Gerät an und erlaube dort diesem Computer den Zugriff |
| Android ohne Kabel | Die Kamera: Scanne den QR-Code auf der Seite. Der Browser des Geräts lädt die App von GitHub herunter |

Für Android-Geräte mit Kabel verwendet PS Multi Tools das Programm `adb` von Google. Wenn es auf deinem Computer fehlt, lädt die Seite es nach deiner Zustimmung von Google herunter.

Die Seite installiert immer die neueste Version. Mit **Datei wählen** installierst du eine `.ipa`- oder `.apk`-Datei von deinem Computer. Deine Einstellungen bleiben erhalten, wenn du eine neue Version über die alte installierst.

Ein iPhone oder iPad startet nur signierte Apps. PS Multi Tools signiert die App mit einem Zertifikat, das Apple für deinen Account erstellt. Diese Server sind daran beteiligt:

| Server | Erhält |
| --- | --- |
| Apple | Deinen Account, einen Nachweis, dass du das Passwort kennst, sowie die Kennung und den Namen deines Geräts. Apple erstellt in deinem Account ein Zertifikat und eine App-ID |
| Ein Server, den Freiwillige betreiben, zum Beispiel ani.iloader.app oder ani.sidestore.io | Eine Zufallszahl für diesen Computer. Der Server berechnet die Codes, die ein Mac bei der Anmeldung mitschicken würde. Er erhält weder deinen Account noch dein Passwort |

Die Anmeldung bleibt auf deinem Computer gespeichert, deshalb brauchst du für die nächste Installation kein Passwort. **Abmelden** entfernt sie. Auf Wunsch werden dabei auch das Zertifikat und die App-ID aus deinem Account gelöscht. Dann startet die App auf deinen Geräten nicht mehr.

## Paketinfo

Öffnet Pakete von PS3, PS4, PS5, PSP und PS Vita, `EBOOT.PBP`, `PARAM.SFO` und Ordner mit Spielen.

| Tab | Inhalt |
| --- | --- |
| Details | Titel, IDs, Versionen, benötigte Firmware, Typ, Region, Größe, Sprachen. Jeder Wert lässt sich kopieren |
| Dateien | Alle Dateien des Pakets mit Größe. Du kannst einzelne oder alle Dateien speichern |
| PARAM.SFO oder param.json | Alle Parameter. Du kannst sie speichern oder im Editor öffnen |
| Bilder | Icon und Hintergründe, als PNG gespeichert |
| Trophäen | Trophäen mit ihren Bildern, wenn das Paket sie enthält |
| Änderungen | Text zu den Änderungen eines Updates (PS4) |
| Prüfsummen | CRC-32, MD5, SHA-1 und SHA-256 und ein Feld, um sie mit einem bekannten Wert zu vergleichen |

**Öffnen mit** übergibt die Datei an die anderen Tools für diese Konsole.

Manche Inhalte bleiben verschlossen: Dateien in PS-Vita-Paketen brauchen die Lizenz des Spiels, und die Namen von PS4-Trophäen sind verschlüsselt.

## PARAM.SFO-Editor

Erstellt und bearbeitet PARAM.SFO-Dateien von PS3, PS4, PSP und PS Vita.

1. Öffne eine Datei oder wähle unter **Neu** einen Typ.
2. **Formular** zeigt die bekannten Parameter mit ihrer Bedeutung. Ein Kreuz entfernt einen Parameter aus der Datei, die Eingabe eines Werts fügt ihn hinzu.
3. **Alle Parameter** zeigt den gesamten Inhalt der Datei als Tabelle, mit Typ und Feldgröße.
4. **Speichern** ersetzt die Datei, **Speichern unter** erstellt eine neue.

Eine Zahl hinter einem Feld zeigt, wie viele Bytes davon belegt sind. Der Editor warnt vor Werten, die eine Konsole nicht annehmen würde. Parameter, die er nicht kennt, bleiben unverändert in der Datei.

## FTP-Browser

Zeigt die Dateien dieses Computers und der Konsole nebeneinander.

1. Wähle PS3, PS4 oder PS5, prüfe die Adresse und klicke auf **Verbinden**.
2. Wähle Dateien oder Ordner aus und klicke auf **Hochladen** oder **Herunterladen**. Du kannst Dateien auch vom Desktop hineinziehen.
3. Mit den Buttons über den Listen kannst du Ordner erstellen, umbenennen und löschen. Vor dem Löschen erscheint eine Rückfrage mit den Namen der Dateien.

Wenn ein Ordner bereits vorhanden ist, wählst du zwischen Zusammenfügen, Ersetzen und Abbrechen.

Das Menü rechts enthält weitere Befehle. **Systemordner beschreibbar machen** ist auf PS4 und PS5 nötig, bevor sich Dateien in Systemordnern ändern lassen. Falsche Änderungen dort können die Konsole unbrauchbar machen. Behalte deshalb eine Kopie jeder Datei, die du ersetzt.

## Konsolen suchen

Sucht in deinem Netzwerk nach einer PS3, PS4 oder PS5 und speichert ihre Adresse für alle Tools. Jedes Adressfeld bietet dieselbe Suche über den Button mit der Satellitenschüssel.

- PS4 und PS5 antworten mit ihrem Namen und ihrer Systemsoftware, auch im Ruhemodus.
- Eine PS3 erkennt die Suche an der Weboberfläche oder am FTP-Server von webMAN MOD.
- Ein Gerät, das nur offene Ports hat, erscheint als unbekannt. Du wählst dann, welche Konsole es ist.

## Screenshots und Videos

Kopiert die Screenshots und Videos einer PS4 oder PS5 auf diesen Computer. Die Konsole braucht einen FTP-Server, zum Beispiel GoldHEN, etaHEN oder ftpsrv. Die Dateien auf der Konsole bleiben unverändert.

1. Wähle die Konsole und klicke auf **Liste einlesen**.
2. Wähle ein Spiel oder die gewünschten Dateien.
3. Klicke auf **Kopieren**.

Jedes Spiel erhält einen eigenen Ordner in `Captures`. Das Tool überspringt Dateien, die schon da sind. Du kannst das Kopieren also nach jeder Spielsitzung wiederholen.

Die PS5 speichert HDR-Screenshots als JPEG XR (`.jxr`). PS Multi Tools zeigt sie an und speichert sie als JPG. Schalte **HDR-Screenshots als JPG speichern** aus, um die Originaldateien zu behalten.

## Backups umbenennen

Gibt Backups Namen nach einem einheitlichen Muster, zum Beispiel `Title [BLES01234]`.

1. Wähle einen Ordner. Ordner, Pakete und Disc-Images werden gefunden, auf Wunsch auch in allen Unterordnern.
2. Wähle ein Muster oder schreibe ein eigenes. Die Buttons fügen die Felder ein:

| Feld | Inhalt |
| --- | --- |
| `{Title}` | Titel des Spiels |
| `{Id}` | Titel-ID |
| `{Region}` | Europe, USA, Japan, Asia, Korea oder China |
| `{Version}` | Version des Spiels |
| `{Type}` | Game, Update oder Add-on |
| `{Console}` | PS3, PS4 und so weiter |
| `{ContentId}` | Content-ID eines Pakets |
| `{Firmware}` | Niedrigste Firmware |
| `{Redump}` | Name der Disc in der Redump-Datenbank, für PS3-Images |
| `{Name}` | Der aktuelle Name |

3. Die Liste zeigt jeden neuen Namen, bevor sich etwas ändert. Bereits vorhandene Namen werden markiert und ausgelassen.
4. Klicke auf **Umbenennen**.

Mit **Auch Cover und Schlüssel umbenennen** erhalten auch Dateien mit gleichem Namen den neuen Namen. CUE-Sheets werden angepasst, damit sie ihre BIN-Dateien weiterhin finden. **Letzten Durchlauf rückgängig machen** gibt allen Einträgen ihre alten Namen zurück, auch nach einem Neustart des Programms.

## Discs brennen

Brennt ISO-Images auf CDs, DVDs und Blu-ray Discs.

1. Lege eine leere oder wiederbeschreibbare Disc ein und wähle das Laufwerk.
2. Wähle das Image. Die Seite zeigt, ob es auf die Disc passt.
3. Klicke auf **Disc brennen**.

| Option | Bedeutung |
| --- | --- |
| Disc danach prüfen | Liest die Disc noch einmal und vergleicht sie mit dem Image. Das dauert etwa so lange wie das Brennen |
| Disc abschließen | Danach lässt sich nichts mehr hinzufügen. Abgeschlossene Discs laufen in mehr Playern und Konsolen |
| Geschwindigkeit | Eine niedrigere Geschwindigkeit hilft, wenn Discs schlecht gelesen werden |

Wiederbeschreibbare Discs mit Inhalt werden nach einer Rückfrage gelöscht. **Disc löschen** macht nur das.

Windows und macOS brennen mit ihren eigenen Funktionen. Linux und FreeBSD brauchen das Paket `xorriso`.

## PS-Classics-Pakete

Erstellt aus einem eigenen PS1-, PS2- oder PSP-Spiel ein Paket für die PS4 oder PS5. Das Paket enthält einen Emulator, der nicht Teil des Quellcodes ist. Die Seite nennt den Ordner, in den er gehört: `Tools/PS4/emus`.

1. Wähle die Konsole des Spiels und füge die Discs in ihrer Reihenfolge hinzu.
2. Titel und Titel-ID kommen von der Disc. Ändere sie bei Bedarf. Zwei Pakete mit derselben Titel-ID ersetzen sich auf der Konsole gegenseitig.
3. Wähle Icon und Hintergrund oder behalte die Bilder des Emulators.
4. Ändere die Einstellungen des Emulators nur, wenn das Spiel es braucht. Für viele PS2-Spiele bietet die Seite Einstellungen aus einer Datenbank an.
5. Wähle einen Ausgabeordner und klicke auf **Paket erstellen**.

Die Konsole muss Fake-Pakete annehmen, zum Beispiel mit GoldHEN auf der PS4.

| Option | Nützlich für |
| --- | --- |
| Paket komprimieren | Ein kleineres Paket. Schalte die Option aus, wenn das Spiel nicht startet |
| LibCrypt-Wert (PS1) | Europäische PS1-Spiele mit diesem Kopierschutz. Bekannte Werte werden automatisch eingetragen |
| Memory Card (PS2) | Deine eigenen Spielstände auf den Memory Cards des Spiels |
| Breitbild-Patch (PS2) | Bild im Format 16:9 bei Spielen, für die es in der Datenbank einen Patch gibt |
| EBOOT.BIN entschlüsseln (PSP) | Die meisten PSP-Spiele. Der Emulator startet nur unverschlüsselte Programme |

## Emulatoren

Zeigt die Emulatoren für jede Konsole und das Programm, das dafür verwendet wird. PS Multi Tools findet installierte Emulatoren selbst, auch die aus dem [Archiv mit Emulatoren](Installation.md#emulatoren). Mit **Programm wählen** legst du ein anderes fest.

Manche Emulatoren brauchen Dateien deiner eigenen Konsole, bevor sie Spiele starten. **BIOS-Datei hinzufügen** kopiert ein PS1- oder PS2-BIOS in den richtigen Ordner. Die Firmware von PS3 und PS Vita wird installiert, wenn du zum ersten Mal ein Spiel startest.
