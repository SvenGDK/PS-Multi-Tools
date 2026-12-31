<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Änderungen in Version 17

## Version 17.1

### Neu

- Eine [App für iPhone und iPad](iOS.md) bringt die meisten Tools, alle Downloads und alle Anleitungen auf iOS 17 und neuer. Sie passt sich auch an das iPhone Duo an. Die App gibt es nicht im App Store, du [installierst sie mit deinem eigenen Apple Account](Installation.md#iphone-und-ipad).
- Eine [App für Android](Android.md) bringt sie auf Smartphones, Faltgeräte und Tablets mit Android 8 und neuer.
- PS Multi Tools [installiert diese Apps](Tools-for-all-consoles.md#app-für-smartphone-und-tablet) auf deinem Gerät. Das Programm signiert die App für iPhone und iPad mit deinem Apple Account, du brauchst also kein anderes. Für Android-Geräte genügt ein Kabel oder ein QR-Code.
- Das Tool [PKGs senden](PS5.md#pkgs-senden) installiert Pakete auch auf einer PS4. Es funktioniert mit dem Remote Package Installer, GoldHEN, etaHEN, ezRemote und dem Empfänger von pkg-sender. Es sendet mehrere Pakete nacheinander und fügt aufgeteilte Pakete unterwegs zusammen.
- [Konsolen suchen](Tools-for-all-consoles.md#konsolen-suchen) durchsucht dein Netzwerk nach einer PS3, PS4 oder PS5 und trägt ihre Adresse ein.
- [Screenshots und Videos](Tools-for-all-consoles.md#screenshots-und-videos) kopiert deine Aufnahmen von einer PS4 oder PS5 und macht aus HDR-Screenshots JPG-Dateien.
- PS Multi Tools zeigt JPEG-XR-Bilder (`.jxr`) an.
- Alle Anleitungen gibt es in 18 Sprachen, in diesem Repository und auf [psmulti.tools](https://psmulti.tools).
- Die Installationsskripte für Linux und FreeBSD zeigen ihre Meldungen in der Sprache deines Systems.

### Behobene Probleme

PS5 und PS4:

- Die PS5-Bibliothek öffnet **Weitere Aktionen** jetzt auch bei Spielordnern. Vorher stürzte das Programm dabei ab. [moisesbueno](https://github.com/moisesbueno) hat dieses Problem gefunden und eine Korrektur geschickt.
- **PS5-Paket erstellen** packt alle Dateien eines Ordners. Vorher fehlten im Paket Dateien neben einem Programm, von dem es im Ordner `decrypted` eine lesbare Kopie gibt.
- **PS5-Paket entpacken** liest eine weitere Form komprimierter Dateien, die in Paketen anderer Tools vorkommen kann.
- **PS5-Paket prüfen** zeigt seinen Bericht auch dann, wenn die Content-ID des Pakets beschädigt ist.
- **Aufgeteilte Pakete zusammenfügen** findet alle anderen Pakete eines Ordners, auch wenn eins davon beschädigt ist, und erkennt jeden unvollständigen letzten Teil.
- **Spiel-Updates** und **Aufgeteilte Pakete zusammenfügen** verbinden auch Updates, die nur aus zwei Dateien bestehen, zum Beispiel das von YouTube.
- Die PS5-Bibliothek und **Backups umbenennen** halten die zwei Dateien eines solchen Updates zusammen.
- **Spiel-Updates** fragt erneut nach, wenn ein Server ein anderes Zertifikat zeigt als das, das du akzeptiert hast.
- **Homebrew verwalten** liest und speichert Pfade wie `${window.workingDir}/media` in `homebrew.js`. Das Tool zeigt auch die Umgebungsvariablen von Skripten, die sie `ENV` nennen. ROMs und Mediendateien dürfen außerhalb des Homebrew-Ordners liegen, zum Beispiel in `/mnt/usb0/roms`. Kommentare in den Argumenten machen das Skript beim Speichern nicht mehr unbrauchbar.
- Der **param.json-Editor** und der **manifest.json-Editor** sagen dir, was zu tun ist, wenn in einer Datei ein Text steht, wo eine Liste hingehört. Sie fragen nach, bevor eine neue Datei eine andere ersetzt.
- **Kernel-Log** filtert nur nach dem Text, den du siehst. Die ausgeblendeten Prioritätsnummern zählen nicht mehr mit.
- **Payloads erstellen** wartet, wenn GitHub kurz gestört ist. Vorher meldete das Tool einen Fehler, obwohl der Build weiterlief.
- **PUP-Dateien entpacken** meldet jeden Teil mit falscher Prüfsumme.
- **Ressourcendateien (RCO)** nennt beschädigte Einträge und lässt sie aus. Vorher speicherte das Tool ihre gepackten Bytes ohne Meldung.

Andere Konsolen:

- Die **PS3-ISO-Tools** nennen einen fehlenden Teil einer aufgeteilten Datei, wenn du ein Image erstellst oder seine Teile zusammenfügst. Vorher war das neue Image ohne Meldung unvollständig.
- Die **PS3-ISO-Tools** entschlüsseln Images ohne das Programm ps3dec. Unter Windows beschädigte es einzelne Sektoren außerhalb der verschlüsselten Bereiche. Die Seite zeigt jetzt den Fortschritt und erkennt einen falschen Schlüssel, bevor sie das Image schreibt.
- Die **PS3-ISO-Tools** löschen alte Teile oder die alte vollständige Datei, wenn sie eine Datei mit demselben Namen entpacken. Vorher gerieten alte und neue Teile durcheinander. Ein neues Image enthält nicht mehr zwei Dateien mit demselben Namen.
- **TAR-Archive reparieren** schreibt den Eigentümer, den auch Sonys eigene Archive haben. Vorher war die Benutzer-ID falsch.
- **webMAN MOD** zeigt unter einer neuen Adresse nicht mehr die Temperaturen einer anderen Konsole.
- Der **BIN/CUE-Konverter** meldet, wenn seine Optionen zu keinem Track einer Disc passen, und macht mit der nächsten Disc weiter.
- **BIN/CUE-Konverter** und **POPS-Konverter** behandeln ein CUE-Sheet und die BIN-Dateien daneben als eine Disc, wenn du sie zusammen hinzufügst. Vorher wurde jede Datei zu einer eigenen Aufgabe.
- Der **CSO-Konverter** wählt die richtige Richtung, wenn du eine Datei auf die Seite ziehst.
- **Memory Cards** berechnet den Speicherplatz beschädigter Karten richtig und gibt ihn richtig frei, wenn zwei Einträge zum selben Ordner führen. Namen mit einem Leerzeichen am Anfang oder Ende führen zur richtigen Datei.
- Der **FTP-Browser** behält Leerzeichen am Ende eines Namens. Wenn du `/data/a ` löschst, bleibt `/data/a` jetzt unberührt. Beim Umbenennen einer Datei wird nie eine andere überschrieben.
- Bei beschädigten DAX-Images, UDF-Discs, PAK-Archiven und CUE-Sheets erscheint eine verständliche Meldung.

Alle Seiten:

- Wenn du eine Datei zweimal auf eine Liste ziehst, verschwinden die anderen Dateien nicht mehr aus der Liste.
- Es erscheint eine verständliche Meldung, wenn ein Ordner bereits den Namen einer neuen Datei hat.
- Felder für Dateien und Ordner nehmen Pfade an, die mit einem Leerzeichen enden. Das ist unter Linux und macOS wichtig.
- Die Bibliotheken zeigen Cover, sobald du sie in den Einstellungen einschaltest.
- Der Button **Testen** neben der Adresse einer Konsole zeigt nur die Antwort für die Adresse, die du siehst.

## Neu in Version 17.0

- Ein Fenster mit einer Seitenleiste statt vieler einzelner Fenster. Jede Konsole hat ihre Bibliothek, Tools, Downloads, Verbindung und Anleitungen auf einer Seite.
- 18 Sprachen, auch mit Schrift von rechts nach links. Das Programm startet in der Sprache des Systems.
- Vier Designs: Mitternacht, Graphit, Tiefblau und Hell.
- Suche über alle Tools, Downloads und Konsolen mit Strg+K, unter macOS mit Cmd+K.
- Dateien und Ordner kannst du an jede Stelle des Fensters ziehen. Das Programm erkennt sie an ihrem Inhalt.
- Jede Aufgabe zeigt den Fortschritt, ein Log und einen Button zum Abbrechen. Die Seite „Aktivität“ listet alle Aufgaben und Downloads auf.
- Downloads richten sich nach dem neuesten Release auf GitHub, werden nach einer Unterbrechung fortgesetzt und mit SHA-256 geprüft.
- Neueste Systemsoftware für PS3, PS4, PS5 und PS Vita direkt von Sony.
- Bibliotheken merken sich ihre Ordner, speichern Cover für webMAN MOD neben den Backups und speichern die Liste als Tabelle.
- Links zu Dateien und Ordnern funktionieren in allen Bibliotheken und Tools, zum Beispiel zu Spielen auf einem anderen Laufwerk.
- `.pkg`-Dateien lassen sich mit einem Doppelklick öffnen.
- Ein eigenes Archiv mit Emulatoren für Windows, Linux und macOS.
- PS5-Pakete werden ohne die Publishing-Tools erstellt. Sie sind mit allen Programmen darin für Konsolen mit `kstuff` fake-signiert.
- PS5-Pakete und App-Ordner lassen sich prüfen, bevor sie auf die Konsole kommen. Die Prüfung nennt Programme, die nicht starten können, und findet beschädigte Dateien.
- Die Teile einer PS5-Disc werden zu einem Paket zusammengefügt und mit den Prüfsummen der Disc geprüft.
- Die Website [psmulti.tools](https://psmulti.tools) zeigt alle Tools und die Dokumentation.
- Das Programm aktualisiert sich auf allen Systemen selbst. Wenn dabei etwas schiefgeht, bleibt die alte Version vollständig erhalten.

## Technische Änderungen in Version 17.0

- .NET 10 mit C# 14 und Avalonia 12.
- Die .NET-Laufzeitumgebung ist Teil des Programms. Unter Windows und macOS musst du vor dem ersten Start nichts installieren.
- Die meisten externen Programme sind durch eigenen Code ersetzt, die übrigen stehen unter [Externe Programme](External-programs.md). Dadurch arbeiten die Funktionen auf jedem System gleich.
- Den eingebetteten Chromium-Browser gibt es nicht mehr. Seiten verwenden die Webansicht des Systems.
- Die Einstellungen liegen im Ordner des Benutzers und nicht mehr neben dem Programm. Die alten Einstellungen werden übernommen.

## Behobene Probleme in Version 17.0

| Issue | Lösung |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Cover und Netzwerkordner auf der PS3 | Bibliotheken speichern Cover als Bilder neben den Backups. Die PS3-Bibliothek liest die Festplatte, USB-Laufwerke und die Netzwerkordner von ps3netsrv von der Konsole ein. Eine neue Seite benennt Backups um |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) PS-Classics-Builder stürzt ab | Der Builder ist neu geschrieben und braucht das Programm `crc` nicht mehr |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) macOS-Version startet nicht | Die macOS-Version verwendete Teile für Linux. Sie ist jetzt eine vollständige Mac-App für Apple Silicon und Intel, mit Signatur, eigenem Menü und den Tastenkürzeln von macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) PS5-Pakete im FIH-Format | Werden in der Bibliothek, in der Paketansicht und in der Paketinfo unterstützt |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Unklare Felder beim Entschlüsseln eines PS3-Images | Jede Aktion hat eine eigene Seite mit beschrifteten Feldern |

### Gesamtes Programm

- Die Suche nach Updates meldete immer „Update gefunden“ und ohne Verbindung „aktuell“.
- Dateien, Ordner und die Einstellungsdatei wurden nur gefunden, wenn das Programm aus seinem eigenen Ordner gestartet wurde.
- Ein einziger unlesbarer Ordner oder eine beschädigte Datei brachte das Programm beim Laden einer Bibliothek zum Absturz. Solche Einträge stehen jetzt mit dem Grund in der Liste der übersprungenen Elemente.
- Das Kopieren eines Backups meldete immer Erfolg, auch nach einem Fehler. Unter Linux und macOS landete die Kopie am falschen Ort.
- Das Laden von Bibliotheken, die Suche nach Paketen und FTP-Übertragungen blockierten das Fenster für Sekunden oder Minuten.
- Musik lief weiter, nachdem ein Fenster geschlossen war, und ein fehlender Player brachte das Programm zum Absturz.
- Downloads liefen nach dem Schließen ihres Fensters unsichtbar weiter oder ersetzten eine Datei ohne Rückfrage.
- Geänderte Einstellungen gingen verloren, wenn es die Einstellungsdatei noch nicht gab.
- Unter Linux und macOS waren Programme nach einem Update nicht mehr ausführbar.
- Unter FreeBSD hatte das Programm keinen Ton, und seine Seiten nannten Pakete, die es für FreeBSD nicht gibt. Ton, USB-Laufwerke, das Brennen, der Netzwerkserver für die PS3 und Windows-Programme funktionieren dort jetzt.

### PS1, PS2 und Memory Cards

- Die erweiterte Suche nach Titel-IDs fand nie eine. Discs mit anderen Ordnernamen oder mit japanischen, koreanischen und asiatischen IDs blieben ohne Titel.
- CSO-Images standen ohne ID, Titel und Cover in der Liste.
- „An PS4 oder PS5 senden“ trug das Spiel in das Feld für Payloads ein.
- BIOS-Dateien wurden an den falschen Ort kopiert, deshalb fragte ePSXe bei jedem Start erneut danach.
- Der POPS-Konverter schrieb bei manchen Discs falsche Zeiten und ließ in der Stille, die er einfügt, zufällige Daten stehen.

### PS3

- Das Entschlüsseln von Images funktionierte unter Linux nie.
- Das Entpacken neuerer Firmware-Dateien brach mittendrin ab.
- Das mitgelieferte `fwpkg` schnitt beim Verschlüsseln das Ende von CoreOS-Paketen ab.
- Dem Tool für Ressourcendateien fehlten seine Definitionsdateien, deshalb konnte es nicht funktionieren.
- Ordnerlisten für ps3netsrv zeigten auf der Konsole nur den ersten Ordner.

### PS4

- Homebrew-Pakete und Pakete anderer Konsolen brachten die Bibliothek zum Absturz.
- „PPPwn beenden“ startete ein zweites PPPwn. Unter Linux und macOS konnte PPPwn gar nicht funktionieren.
- Unter Linux und macOS ließ sich das Tool zum Entpacken von Paketen nicht starten.
- PS-Classics-Builder: Er funktionierte unter Windows nicht, nahm die falschen Dateien für Memory Card und Konfiguration, verlor Einstellungen, packte verzerrte Bilder ein und meldete zufällig Erfolg oder Fehler.

### PS5

- Beim Umbenennen eines Spiels oder beim Ändern seines Typs gingen alle Werte aus der `param.json` verloren, die das Programm nicht kannte.
- Pakete im FIH-Format wurden übersprungen, und das Fortschrittsfenster blieb offen.
- Ein einziges beschädigtes Backup verhinderte, dass die Bibliothek den Rest lud.
- „App-Updates blockieren“, „Mitteilungen verwalten“ und „Webbrowser installieren“ löschten die Datenbank auf der Konsole, bevor die neue angekommen war. Nach einem Verbindungsabbruch konnte die Konsole ohne Datenbank dastehen.
- „Vor der Installation prüfen“ beim Webbrowser konnte keine Verbindung herstellen, der FTP-Dump auch nicht.
- Die Builder für Verknüpfungen und Pakete meldeten nach einem Fehler „PKG erstellt!“.
- Ein Ordner in einem Paketprojekt erhielt den Namen seines übergeordneten Ordners.

### PSX DVR

- Die Seiten für die PSX hatten in Version 16 keine Funktion. Alle Funktionen aus Version 15 sind zurück, jetzt auch für Linux.
- Version 15 nahm die erste Festplatte, die richtig aussah. Jetzt wählst du die Festplatte selbst, und sie wird vor jeder Änderung erneut geprüft.
- Die Installation lief nach einem Fehler eines externen Programms weiter. Jetzt bricht sie mit der Meldung ab.

### PSP und PS Vita

- Zahlen in PARAM.SFO-Dateien wurden falsch gelesen, zum Beispiel die Region.
- `pspdecrypt`, das PSP-Pakete für die PS4 brauchen, startete auf aktuellen Linux-Distributionen nicht.
- `pkg2zip` für Linux startete nur auf Distributionen ab 2023.
- Auf Macs mit Apple-Prozessor brauchten `pkg2zip` und `rcomage` Rosetta.

## Entfernt in Version 17.0

- Der NoPayStation-Browser mit automatischen Lizenzen und die Online-Suche nach zRIF-Schlüsseln. „PS-Vita-Pakete entpacken“ verwendet einen zRIF-Schlüssel, den du eingibst.
- Der DNAS-Patcher für PS2-Spiele.
- Die Seite für Backup-Images der PS Vita (`.psvimg`), auf der nur „Noch nicht fertig“ stand.
- Downloads, die es nirgends mehr gibt.
- Die mitgelieferten Programme ffplay, npcap und Chromium. PS Multi Tools spielt Sounds selbst ab, Npcap kommt von seiner offiziellen Seite.
