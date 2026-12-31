<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Viele Funktionen brauchen einen Dienst auf der Konsole, zum Beispiel einen FTP-Server oder einen ELF-Loader. [Konsole verbinden](Connect-a-console.md) erklärt, welcher Payload welchen Dienst bereitstellt.

## Bibliothek

Füge einen Ordner mit Backups hinzu. Die Bibliothek findet entpackte Spiele und Apps, Pakete (fake-signierte, Debug-, Retail-, Metadaten- und aufgeteilte Pakete) und PS4-Titel. Die Filter trennen Spiele, Apps, Updates, Add-ons und Homebrew.

**Von der Konsole laden** liest die Titel auf der PS5 über FTP ein: vom internen Laufwerk, von der M.2-SSD und von USB-Laufwerken.

| Backup | Aktionen |
| --- | --- |
| Ordner auf diesem Computer | Auf die Konsole hochladen, `param.json` bearbeiten, Titel, Versionen, Icon, Hintergrund und Musik ändern, Typ ändern, als Paket packen, Programme signieren, Backport |
| Paket | An die Konsole senden, entpacken, Details anzeigen, Teile zusammenfügen, nach Updates suchen |
| Titel auf der Konsole | Starten, auf diesen Computer kopieren, auf ein anderes Laufwerk verschieben, bearbeiten, Größe berechnen, löschen |

Ein unterbrochener Upload oder Kopiervorgang wird an der Stelle fortgesetzt, an der er abgebrochen ist. Vor dem Löschen auf der Konsole erscheint eine Rückfrage mit dem Namen des Ordners. Das Verschieben zwischen Laufwerken der Konsole läuft über diesen Computer, weil FTP nicht zwischen Laufwerken kopieren kann.

**Auf der Konsole starten** braucht den Payload `websrv` und das Programm `dump_runner.elf`. PS Multi Tools fragt nach der Datei, wenn sie auf der Konsole fehlt.

## Editoren

### param.json-Editor und manifest.json-Editor

1. Öffne eine Datei von diesem Computer, von der Konsole oder aus einem Paket oder beginne eine neue.
2. **Werte** zeigt jeden bekannten Wert mit seiner Bedeutung, nach Gruppen sortiert. **Hinzufügen** trägt einen fehlenden Wert in die Datei ein, das Kreuz entfernt einen.
3. **Text** zeigt die Datei so, wie sie geschrieben ist.
4. **Speichern** prüft die Datei und schreibt sie zurück. Werte, die der Editor nicht kennt, bleiben unverändert.

Dateien, die zu einem Paket gehören, lassen sich nur lesen.

## Dateien senden

### Payloads senden

Sendet Payloads (ELF, BIN, JAR, JS, LUA) an eine PS4 oder PS5. Mehrere Dateien in der Liste werden nacheinander gesendet, mit einer Pause dazwischen, wenn du eine einstellst. Die Liste bleibt für das nächste Mal erhalten. GoldHEN auf der PS4 schaltet seinen BinLoader nach jedem Payload aus. Die Seite wartet dann, bis du ihn wieder eingeschaltet hast.

Der Tab **PS2-Spiel** sendet ein Disc-Image an den Network Game Loader von mast1c0re. Die Konsole lädt zuerst den Loader, dann das Image und, wenn du eine hast, eine Konfigurationsdatei.

### PKGs senden

Installiert Pakete über das Netzwerk auf einer PS4 oder PS5. Die Konsole lädt sie von einem kleinen Webserver in PS Multi Tools oder direkt von einer Webadresse.

1. Wähle die Konsole und prüfe ihre Adresse.
2. Starte auf der Konsole einen der Installer aus der Tabelle.
3. Füge die Pakete hinzu: über **Dateien hinzufügen** oder, bei einer Datei im Internet, über **Adresse hinzufügen**. Du kannst Dateien und Ordner auch auf die Seite ziehen.
4. Starte die Übertragung mit **Senden**.

| Installer | Konsole | Was du auf der Konsole tust |
| --- | --- | --- |
| Remote Package Installer | PS4 | Öffne die App und lass sie geöffnet. Sie ist der einzige Installer, der seinen Fortschritt meldet und pausieren kann |
| GoldHEN (BinLoader Server) | PS4 | Schalte „BinLoader Server“ in den Einstellungen von GoldHEN ein. PS Multi Tools sendet einen kleinen Installer dorthin |
| etaHEN | PS5 | Schalte den Direct Package Installer (V1 oder V2) in der etaHEN-Toolbox unter **Services** ein |
| pkg-sender-Empfänger | PS5 | Nichts, wenn ein ELF-Loader läuft. PS Multi Tools startet den Empfänger dort nach einer Rückfrage. Er läuft, bis du die PS5 neu startest |
| ezRemote | PS5 | Starte den Paket-Installer von ezRemote |

**Installer prüfen** fragt die Konsole, welche davon antworten, und sendet nichts.

- PS Multi Tools sortiert die Pakete eines Spiels: zuerst das Spiel, dann das Update, dann die Add-ons.
- Füge alle Teile eines aufgeteilten Pakets (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`) auf einmal hinzu. Die Konsole erhält sie als eine Datei, du musst sie also nicht vorher zusammenfügen.
- Ein fehlgeschlagenes Paket hält die anderen nicht auf. Der Button **Erneut versuchen** sendet es noch einmal.
- Bleibe im Netzwerk, bis bei einem Paket **Gesendet** steht. Die Mitteilungen der Konsole zeigen, wann die Installation fertig ist.
- Wenn die Firewall die Konsole blockiert, fügt das Menü **Firewall** nach einer Rückfrage eine Regel hinzu und entfernt sie auch wieder.
- Unter **Optionen** findest du die Adresse dieses Computers, den Port des Webservers und einen Schalter für Konsolen ohne Internetzugang: Damit lädt PS Multi Tools Pakete von Webadressen selbst herunter und gibt sie weiter.

### Homebrew verwalten

Installiert Homebrew für den Payload `websrv`, bearbeitet ihre `homebrew.js` und startet sie.

## Tools für die Konsole

| Tool | Funktion |
| --- | --- |
| Konsoleninfos und Schnellaktionen | Liest Modell, Versionen, Temperaturen und Disc-Daten aus, schaltet kstuff ein und aus, leert den Fehlerverlauf |
| Ports prüfen | Zeigt, welche Dienste antworten |
| Kernel-Log | Zeigt das Log live, mit Filtern und farbigen Wörtern |
| FTP-Dump | Kopiert das laufende Spiel mit seinen Metadaten, eine Disc, einen beliebigen Ordner, entschlüsselte Programme oder Systembibliotheken |
| FTP-Browser | Siehe [Tools für alle Konsolen](Tools-for-all-consoles.md#ftp-browser) |
| Mitteilungen verwalten | Fügt Verknüpfungen zu den Mitteilungen hinzu, zum Beispiel zu den Debug-Einstellungen |
| etaHEN-Einstellungen | Ändert die Einstellungen von etaHEN |
| App-Updates blockieren | Verhindert, dass die Konsole nach dem Update einer App fragt |
| YouTube-Toolbox | Datendatei, USB-Update und Installation für Y2JB |
| Webbrowser installieren | Bringt den versteckten Webbrowser auf den Home-Bildschirm |
| Verknüpfung für den Home-Bildschirm | Erstellt ein Paket, das eine Webseite oder eine App öffnet |

### Funktionen, die Datenbanken ändern

**Mitteilungen verwalten**, **App-Updates blockieren** und **Webbrowser installieren** ändern Datenbanken des PS5-Systems. Die Konsole verwendet diese Dateien im laufenden Betrieb. Bei einer beschädigten Datenbank kann sie installierte Pakete und Spielstände löschen.

PS Multi Tools verringert das Risiko: Es sichert zuerst das Original auf diesem Computer, prüft die neue Datei, liest sie nach dem Hochladen zurück und stellt bei Abweichungen das Original wieder her. Halte dich trotzdem an diese Regeln:

1. Sichere deine Spielstände vor der ersten Änderung.
2. Schließe alle Spiele und warte, bis laufende Installationen fertig sind.
3. Öffne die Einstellungen der PS5 und bleibe dort, bis die Funktion fertig ist.
4. Starte die Konsole neu, wenn die Seite dich dazu auffordert.

**Sicherung wiederherstellen** bringt jedes gesicherte Original zurück. Die Sicherungen liegen im Ordner `Backups` neben den Einstellungen des Programms. **Einstellungen > Einstellungsordner öffnen** zeigt ihn.

## Spiel-Updates

**Spiel-Updates** findet die offiziellen Updates eines Spiels über seine Titel-ID auf prosperopatches.com. Alle nummerierten Teile und die Datei `SC` gehören zu einem Update. Die Teile werden in der Liste **Downloads** gesammelt. Wenn alle da sind, macht **Zusammenfügen** daraus ein Paket.

## Pakete

### PS5-Paket erstellen

Packt eine entpackte App oder ein GP5-Projekt in ein fake-signiertes Paket (`fPKG`). Die Konsole braucht einen Homebrew-Enabler mit `kstuff`, um es zu installieren und zu starten.

1. Wähle den Ordner der App. Er muss `eboot.bin` und `sce_sys/param.json` enthalten.
2. Wähle, wo das Paket gespeichert werden soll.
3. Klicke auf **Paket erstellen**.

Alle Programme werden auf dem Weg in das Paket signiert. Die Dateien im Ordner bleiben unverändert. Verschlüsselte Programme können nicht starten. Dumps enthalten oft lesbare Kopien davon im Ordner `decrypted`. Das Paket erhält dann diese Kopien, und das Log nennt sie.

| Option | Bedeutung |
| --- | --- |
| Passcode | Verschlüsselt die Netzwerkdateien und die Lizenz im Paket. Üblich sind 32 Nullen |
| Erstellen mit | **PS Multi Tools** braucht kein anderes Programm. **Publishing-Tools** verwendet deine eigene `prospero-pub-cmd.exe`. Diese Pakete sind verschlüsselt und nur für Entwicklerkonsolen, `kstuff` lehnt sie ab |
| Dateien komprimieren | Ein kleineres Paket, genau wie bei den Publishing-Tools. Das Erstellen dauert länger |

PS Multi Tools packt alle Dateien in einen Chunk. Projekte mit mehreren Chunks brauchen die Publishing-Tools.

Die Seite nennt Programme, die nicht starten können, noch bevor du das Paket erstellst.

### PS5-Paket prüfen

Zeigt, ob `kstuff` ein Paket annimmt, ob die App darin starten kann und ob die Datei beschädigt ist. Die Antwort steht oben, die einzelnen Ergebnisse stehen darunter. Das Log enthält alle Details.

| Antwort | Was zu tun ist |
| --- | --- |
| kstuff nimmt dieses Paket an | Installiere es |
| kstuff nimmt dieses Paket an, aber die App darin kann nicht starten | Die Zeilen darunter nennen die Programme. Erstelle das Paket erneut mit lesbaren Programmen |
| kstuff lehnt dieses Paket ab | Erstelle es erneut mit PS Multi Tools. Pakete der Publishing-Tools funktionieren nur auf Entwicklerkonsolen |
| Das Paket stammt aus dem Store | Nur eine Konsole mit einer Lizenz dafür kann es verwenden |
| Das Paket ist beschädigt | Lade es erneut herunter oder kopiere es noch einmal |
| Das ist ein Teil eines aufgeteilten Pakets | Füge zuerst die Teile zusammen |

**Auf Schäden prüfen** liest die gesamte Datei und vergleicht sie mit ihren Prüfsummen. Die Spieldateien von Store-Paketen sind verschlüsselt, deshalb kann nur eine Konsole sie prüfen.

Das Feld **Erwartete Content-ID** ist für Updates gedacht. Sie brauchen die Content-ID des installierten Spiels.

### PS5-App prüfen

Zeigt, was den Start der App oder des Spiels in einem Ordner verhindert, noch bevor du ein Paket erstellst oder den Ordner auf die Konsole kopierst. Die Dateien werden nur gelesen.

| Zeile | Bedeutung |
| --- | --- |
| Verschlüsselt | Diese Programme stammen von einer Disc oder aus dem Store. Sie brauchen lesbare Kopien, siehe [Programme und Bibliotheken](#programme-und-bibliotheken). Wenn ein Dump sie im Ordner `decrypted` enthält, kommen sie in das Paket |
| Nicht signiert | Beim Erstellen eines Pakets werden diese Programme signiert. Für einen Start aus dem Ordner verwendest du [Programme fake-signieren](#programme-fake-signieren) |
| eboot.bin | Das Programm der App fehlt, oder die Datei ist etwas anderes |
| param.json, param.sfo | Die Konsole braucht `param.json`. Apps mit einer `param.sfo` startet sie nicht |

Die Prüfung kennt deine Konsole nicht. Vergleiche ihre Systemsoftware mit der Firmware, die auf der Seite für die App steht. Eine Konsole mit älterer Systemsoftware braucht einen [Backport](#backport).

### PS5-Disc-Backup

Das Spiel auf einer PS5-Disc ist ein Paket in mehreren Teilen. Im Ordner `app/PPSA00000` liegen `app_0.pkg` und `app_sc.pkg`, die Liste `app.json` und die Prüfsummen `app.crc`. Diese Seite fügt die Teile zu einem Paket zusammen und vergleicht dabei alles mit den Prüfsummen.

1. Wähle das Laufwerk mit der Disc oder eine Kopie der Disc. **FTP-Dump** kann eine Disc von der Konsole kopieren.
2. Wähle, wo das Paket gespeichert werden soll.
3. Klicke auf **Zusammenfügen**.

**Nur prüfen** schreibt kein Paket und nennt jede beschädigte Datei. Kopiere eine solche Datei noch einmal von der Disc.

Viele Blu-ray-Laufwerke von Computern können keine PS5-Discs lesen. Die Spiele auf einer Disc sind verschlüsselt wie die aus dem Store: Bilder und Details lassen sich entpacken, aber nur eine Konsole mit einer Lizenz kann das Paket verwenden.

### PS5-Paket entpacken

Entpackt fake-signierte Pakete. Sie brauchen ihren Passcode nur für Netzwerkdateien und Lizenzen. Pakete der Publishing-Tools brauchen ihn für alle Dateien. Aus Store-Paketen lassen sich nur Bilder und Details speichern, weil die Spieldateien mit einem Schlüssel verschlüsselt sind, den nur eine Konsole hat.

### PS5-Paket ansehen

Zeigt Titel, Bilder, `param.json`, Tabellen und Dateien eines Pakets und speichert einzelne Teile.

### Paketprojekt-Editor

Erstellt und bearbeitet GP5-Projekte. Füge Dateien und Ordner hinzu oder übernimm einen ganzen App-Ordner, lege den Passcode und den Chunk jeder Datei fest und erstelle dann das Paket. Ein Add-on kann einen Schlüssel haben, den sein Spiel verlangt. Für alle anderen Add-ons sind Nullen richtig.

### Verknüpfung für den Home-Bildschirm

Erstellt eine kleine App für den Home-Bildschirm. Sie öffnet eine Webseite, eine Homebrew-App von `websrv`, eine Systemseite wie die Debug-Einstellungen oder eine beliebige Adresse. Wähle Titel, Icon, Hintergrund und Musik. Das Bild links zeigt das Ergebnis. Jede Verknüpfung auf der Konsole braucht eine eigene Content-ID.

### Aufgeteilte Pakete zusammenfügen

Spiele und Updates aus dem Store kommen in Teilen: `name_0.pkg`, `name_1.pkg` und `name_sc.pkg`. Manche Updates haben nur zwei Dateien, `name.pkg` und `name_sc.pkg`. Wähle den Ordner mit allen Teilen und klicke auf **Zusammenfügen**.

## Programme und Bibliotheken

Diese Funktionen arbeiten mit entschlüsselten Programmen. Die Payloads zum Entschlüsseln findest du im Tab **Downloads**.

### SELF-Decrypter

Sendet einen Decrypter-Payload an die Konsole und zeigt seine Meldungen. Der Payload speichert die entschlüsselten Dateien auf der Konsole oder auf einem USB-Laufwerk.

### Backport

Senkt die SDK-Version in entschlüsselten Programmen, damit ein Spiel auf älterer Firmware startet. Wähle den Ordner des Spiels und die Firmware deiner Konsole. Die Option **Systembibliotheken patchen und fake-signiert in fakelib speichern** nimmt auch die Bibliotheken, die solche Spiele brauchen, ändert sie mit den Patches in `Tools/PS5/patches` und legt sie im Ordner `fakelib` ab.

### Programme fake-signieren

Signiert alle entschlüsselten Programme eines Ordners für Konsolen mit einem Homebrew-Enabler. Das ist für Spiele gedacht, die aus einem Ordner starten. Bei Paketen ist es nicht nötig, weil ihre Programme immer signiert werden. Die Originale bleiben mit der Endung `.esbak` erhalten. **Originale wiederherstellen** bringt sie zurück.

### Bibliotheken patchen

Erstellt BPS-Patches und wendet sie an. Die Seite zeigt die Prüfsummen der Bibliothek sowie die Konsole und die Version, für die der Patch gemacht ist.

### Payloads erstellen

Erstellt den SELF-Decrypter und den Payload **App-Titel** mit deinen eigenen Einstellungen. Der Build läuft auf GitHub in deinem eigenen Repository, das den Quellcode und den Workflow dieser Payloads enthalten muss. Die Seite braucht ein Zugriffstoken mit den Rechten für „Contents“ und „Actions“ dieses Repositorys. Das Token wird nur an GitHub gesendet und beim Beenden des Programms vergessen.

## Sounds, Bilder und Ressourcen

### Spielmedien

Zeigt Bilder und Schriftarten eines entpackten Spiels, spielt seine Videos und Sounds ab und speichert alles in gängigen Formaten.

### AT9-Konverter

Spielt AT9-Sounds ab und speichert sie als WAV. Um AT9-Dateien zu erstellen, zum Beispiel für die Musik einer Verknüpfung, brauchst du deine eigene `at9tool.exe`.

### Ressourcendateien (RCO)

Öffnet die Ressourcendateien der System-Apps von PS Vita, PS4 und PS5, auch direkt von einer PS5. Du kannst Bilder, Sounds und Texte ansehen und speichern.
