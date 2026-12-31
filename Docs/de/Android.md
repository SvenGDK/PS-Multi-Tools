<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Android

PS Multi Tools läuft auf Smartphones, Faltgeräten und Tablets mit Android 8 oder neuer. Die App bietet die meisten Tools des Desktop-Programms, alle Downloads und Anleitungen und dieselben 18 Sprachen. [Installation](Installation.md#android) erklärt die Einrichtung und die Berechtigungen.

![Startseite, Tools und Downloads auf dem äußeren Display eines Faltgeräts](../images/android-phone.png)

## Erste Schritte

- **Start** zeigt die häufigsten Aktionen, den Button für Dateien, deine Bibliothek und die Konsolen.
- **Tools** listet alles nach Zweck auf. Unter **Downloads** findest du Homebrew, Payloads und Firmware. **Aktivität** zeigt laufende und abgeschlossene Aufgaben.
- Auf der Seite einer Konsole findest du ihre Adresse, Tools, Downloads und Anleitungen.
- Die Suche findet Tools, Downloads und Konsolen, zum Beispiel mit „webman“, „iso“ oder „kstuff“.
- Halte das App-Symbol auf dem Home-Bildschirm gedrückt, um **Pakete senden**, **Payloads senden**, **Konsolendateien** oder **Spiele freigeben** direkt zu öffnen.

Auf Smartphones findest du die Hauptseiten unten. Breite Bildschirme zeigen sie am Rand und haben zwei Spalten: links deine Eingaben, rechts Fortschritt und Ergebnisse. Deine Eingaben bleiben erhalten, wenn du das Gerät auf- oder zuklappst, es drehst oder eine andere Seite öffnest.

![Startseite und Downloads auf dem inneren Display eines Faltgeräts](../images/android-foldable.png)

## Pakete senden

Das Tool [PKGs senden](PS5.md#pkgs-senden) installiert Spiele, Updates und Add-ons auf einer PS4 oder PS5. Das Gerät und die Konsole müssen im selben Netzwerk sein.

1. Starte einen Installer auf der Konsole, zum Beispiel den Remote Package Installer auf der PS4 oder etaHEN auf der PS5. Die [Tabelle](PS5.md#pkgs-senden) zeigt alle.
2. Öffne **Pakete senden** und gib einmal die Adresse der Konsole ein. Der Button mit der Satellitenschüssel findet sie.
3. Tippe auf **Dateien hinzufügen** und wähle Pakete vom Gerät, von einem USB-Laufwerk oder aus der Cloud. Du kannst Pakete auch aus einem Dateimanager mit PS Multi Tools teilen.
4. Starte die Übertragung mit **Senden**.

Die Übertragung läuft weiter, wenn du eine andere App verwendest oder den Bildschirm ausschaltest. Eine Benachrichtigung zeigt den Fortschritt. Die Konsole lädt die Pakete vom Gerät. Bleibe deshalb im Netzwerk, bis auf der Seite **Gesendet** steht.

## Datei öffnen

| Wo | So geht es |
| --- | --- |
| PS Multi Tools | **Datei öffnen** oder **Ordner öffnen** auf der Startseite |
| Dateimanager oder Browser | **Teilen** oder **Öffnen mit**, dann **PS Multi Tools** |
| Zweites Fenster auf dem Bildschirm | Ziehe die Dateien in das Fenster von PS Multi Tools |

Die App sieht sich den Inhalt der Datei an und öffnet das passende Tool. Wenn mehrere Tools passen, wählst du eins aus.

## Wo Dateien landen

- Neue Dateien landen in `Download/PS Multi Tools`. Unter **Einstellungen > Dateien** kannst du den Ordner ändern, zum Beispiel auf eine Speicherkarte.
- Bei jedem Ergebnis gibt es Buttons, um den Ordner zu öffnen, die Datei zu teilen und sie mit einem anderen Tool zu öffnen.
- Die App sieht nur Dateien und Ordner, die du im Dialog von Android auswählst. Die Ordner der Bibliothek und des Netzwerkservers merkt sie sich, bis du sie entfernst.
- Bevor ein Tool eine Datei ersetzt, fragt es nach.
- Seit Android 11 kann eine App keine Dateien ändern, die eine andere App in `Download` gespeichert hat. PS Multi Tools verwendet dann einen freien Namen wie `game (2).pkg`. Das gilt auch für Dateien aus einer früheren Installation von PS Multi Tools.

## Bibliothek

Die Bibliothek zeigt die Spiele, Pakete und Disc-Images aller Konsolen an einem Ort, mit Covern, IDs, Versionen und Größen. Tippe auf **Ordner hinzufügen** und wähle einen Ordner auf dem Gerät, einer Speicherkarte oder einem USB-Laufwerk. Die App liest auch seine Unterordner ein.

- Die Buttons oben filtern nach Konsole und Gruppe, das Feld filtert nach Titel oder ID.
- Tippe auf ein Cover, um die Details und die passenden Tools zu sehen, zum Beispiel „PKGs senden“.
- **Öffnen mit** in den Details übergibt ein PS1-, PS2- oder PSP-Spiel an eine andere App, zum Beispiel an einen Emulator.
- Die Titel von PS1- und PS2-Spielen kommen aus den Dateien `ps1ids.txt` und `ps2ids.txt`. Wenn **Einstellungen > Titellisten** dafür keine Anzahl von Spielen zeigt, füge dort deine eigenen Dateien hinzu. Das vollständige Desktop-Programm hat sie in seinem Ordner `Tools`.

## Aufgaben

Übertragungen, Downloads und Konvertierungen laufen weiter, wenn du die Seite oder die App verlässt. Die Benachrichtigung zeigt den Fortschritt und hat einen Button zum Abbrechen. Android beendet Downloads und Konvertierungen, die länger als sechs Stunden im Hintergrund laufen. Öffne dann die App und tippe auf **Erneut versuchen**: Downloads werden an der Stelle fortgesetzt, an der sie abgebrochen sind.

Manche Hersteller beenden Apps im Hintergrund, um Strom zu sparen. Wenn eine lange Übertragung bei ausgeschaltetem Bildschirm abbricht, öffne die Android-Einstellungen für PS Multi Tools und erlaube die uneingeschränkte Akkunutzung.

Die App schreibt jeden Fehler in eine Logdatei. Unter **Einstellungen > Über PS Multi Tools > Logdateien** kannst du sie speichern oder teilen, um ein [Problem zu melden](Troubleshooting.md#problem-melden).

## Tools

Die Links führen zur Beschreibung der einzelnen Tools. Die Schritte sind dieselben wie am Computer.

### Verbindung zur Konsole

| Tool | Konsolen | Funktion |
| --- | --- | --- |
| [Konsolen suchen](Tools-for-all-consoles.md#konsolen-suchen) | PS3, PS4, PS5 | Durchsucht das Netzwerk und speichert die Adressen für alle Tools |
| [PKGs senden](PS5.md#pkgs-senden) | PS4, PS5 | Installiert Pakete über das Netzwerk |
| [Payloads senden](PS5.md#payloads-senden) | PS4, PS5 | Sendet Payloads und überträgt PS2-Spiele an den mast1c0re-Loader |
| [FTP-Browser](Tools-for-all-consoles.md#ftp-browser) | PS3, PS4, PS5 | Kopiert und löscht Dateien auf der Konsole und benennt sie um |
| [Screenshots und Videos](Tools-for-all-consoles.md#screenshots-und-videos) | PS4, PS5 | Kopiert sie auf das Gerät und speichert HDR-Bilder als JPG |
| [Für die PS3 freigeben](PS3.md#für-die-ps3-freigeben) | PS3 | Stellt Backups vom Gerät für die PS3 bereit |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Startet Spiele und wirft sie aus, installiert Pakete, öffnet die Weboberfläche |
| [Konsoleninfos und Schnellaktionen](PS5.md#tools-für-die-konsole) | PS5 | Liest Versionen und Temperaturen aus, schaltet kstuff aus und ein |
| [Ports prüfen](PS5.md#tools-für-die-konsole) | PS5 | Zeigt, welche Dienste antworten |
| [Kernel-Log](PS5.md#tools-für-die-konsole) | PS5 | Zeigt das Log live, mit Filtern |
| [FTP-Dump](PS5.md#tools-für-die-konsole) | PS5 | Kopiert das laufende Spiel, eine Disc, einen beliebigen Ordner oder Systembibliotheken |
| [Homebrew verwalten](PS5.md#homebrew-verwalten) | PS5 | Installiert und bearbeitet Homebrew für den Payload websrv |
| [Mitteilungen verwalten](PS5.md#funktionen-die-datenbanken-ändern) | PS5 | Fügt Verknüpfungen zu den Mitteilungen hinzu |
| [etaHEN-Einstellungen](PS5.md#tools-für-die-konsole) | PS5 | Ändert die Einstellungen von etaHEN |
| [App-Updates blockieren](PS5.md#funktionen-die-datenbanken-ändern) | PS5 | Verhindert, dass die PS5 nach dem Update einer App fragt |
| [YouTube-Toolbox](PS5.md#tools-für-die-konsole) | PS5 | Datendatei, USB-Update, Installation und Payloads für Y2JB |
| [Webbrowser installieren](PS5.md#funktionen-die-datenbanken-ändern) | PS5 | Bringt den Webbrowser auf den Home-Bildschirm |
| [SELF-Decrypter](PS5.md#self-decrypter) | PS5 | Sendet einen Decrypter-Payload und zeigt seine Meldungen |
| [Payloads erstellen](PS5.md#payloads-erstellen) | PS5 | Erstellt zwei Payloads mit deinen Einstellungen auf GitHub |

### Pakete

| Tool | Konsolen | Funktion |
| --- | --- | --- |
| [Paketinfo](Tools-for-all-consoles.md#paketinfo) | Alle | Zeigt Titel, Versionen, Bilder, Dateien und Trophäen |
| [Aufgeteilte Pakete zusammenfügen](PS5.md#aufgeteilte-pakete-zusammenfügen) | PS4, PS5 | Fügt die Teile eines Spiels oder Updates zusammen |
| [PS5-Paket erstellen](PS5.md#ps5-paket-erstellen) | PS5 | Packt den Ordner einer App in ein fake-signiertes Paket |
| [Verknüpfung für den Home-Bildschirm](PS5.md#verknüpfung-für-den-home-bildschirm) | PS5 | Erstellt ein Paket, das eine Webseite oder eine App öffnet |
| [PS5-Paket ansehen](PS5.md#ps5-paket-ansehen) | PS5 | Zeigt den Inhalt eines Pakets und speichert Teile davon |
| [PS5-Paket entpacken](PS5.md#ps5-paket-entpacken) | PS5 | Entpackt fake-signierte Pakete, andere mit ihrem Passcode |
| [PS5-Paket prüfen](PS5.md#ps5-paket-prüfen) | PS5 | Zeigt, ob kstuff ein Paket annimmt |
| [PS5-App prüfen](PS5.md#ps5-app-prüfen) | PS5 | Zeigt, was den Start einer App verhindert |
| [PS5-Disc-Backup](PS5.md#ps5-disc-backup) | PS5 | Fügt die Teile einer Disc zu einem Paket zusammen |
| [Spiel-Updates](PS5.md#spiel-updates) | PS5 | Findet offizielle Updates, lädt sie herunter und fügt sie zusammen |
| [PS4-Pakete entpacken](PS4.md#ps4-pakete-entpacken) | PS4 | Entpackt Fake-Pakete, andere mit ihrem Passcode |
| [Store-Infos](PS4.md#store-infos) | PS4 | Zeigt die Store-Seite eines Pakets |
| [PS3- und PSP-Pakete entpacken](PS3.md#ps3--und-psp-pakete-entpacken) | PS3, PSP | Entpackt alle Dateien |
| [PS-Vita-Pakete entpacken](PS-Vita.md#ps-vita-pakete-entpacken) | PS Vita | Entpackt Spiele, Updates, Add-ons und Designs |
| [PBP packen und entpacken](PSP.md#pbp-packen-und-entpacken) | PSP | Zerlegt eine PBP-Datei und erstellt eine neue |
| [PAK-Archive und STAR-Pakete](PS2.md#pak-archive-und-star-pakete) | PS2, PSX | Zeigt, entpackt und erstellt sie |

### Disc-Images und Editoren

| Tool | Konsolen | Funktion |
| --- | --- | --- |
| [BIN/CUE-Konverter](PS1.md#bincue-konverter) | PS1, PS2 | Konvertiert in ISO und WAV, fügt Tracks zusammen und teilt sie auf |
| [POPS-Konverter](PS1.md#pops-konverter) | PS1, PS2 | Konvertiert PS1-Images in VCD-Dateien und zurück |
| [CSO-Konverter](PSP.md#cso-konverter) | PSP | Komprimiert Images zu CSO oder ZSO und entpackt sie wieder |
| [ESR-Patcher](PS2.md#esr-patcher) | PS2 | Bereitet DVD-Images für ESR vor |
| [PS3-ISO-Tools](PS3.md#ps3-iso-tools) | PS3 | Erstellt, entpackt, patcht und entschlüsselt Images, teilt sie auf und fügt sie zusammen |
| [PARAM.SFO-Editor](Tools-for-all-consoles.md#paramsfo-editor) | PS3, PS4, PSP, PS Vita | Erstellt und bearbeitet PARAM.SFO-Dateien |
| [param.json-Editor und manifest.json-Editor](PS5.md#paramjson-editor-und-manifestjson-editor) | PS5 | Erstellt und bearbeitet beide Dateien |
| [Cheat-Konverter](PS2.md#cheat-konverter) | PS2 | Konvertiert PNACH-Cheats in RAW-Codes und zurück |

### Dateien, Laufwerke und Systemdateien

| Tool | Konsolen | Funktion |
| --- | --- | --- |
| [Backups umbenennen](Tools-for-all-consoles.md#backups-umbenennen) | Alle | Benennt Ordner, Pakete und Images nach einem Muster um |
| [Spielmedien](PS5.md#spielmedien) | PS5 | Zeigt Bilder und Schriftarten eines Spiels und spielt seine Videos und Sounds ab |
| [AT9-Sounds](PS5.md#at9-konverter) | PS4, PS5 | Spielt AT9-Dateien ab und speichert sie als WAV |
| [Ressourcendateien (RCO)](PS5.md#ressourcendateien-rco) | PS4, PS5, PS Vita | Zeigt und speichert Bilder, Sounds und Texte |
| [Memory Cards](PS2.md#memory-cards) | PS2 | Öffnet, erstellt und ändert Images von Memory Cards |
| [USB-Laufwerk beschreiben](PS4.md#usb-laufwerk-beschreiben) | PS4, PS5 | Schreibt ein Image auf ein USB-Laufwerk und vergleicht das Ergebnis |
| [Backport](PS5.md#backport) | PS5 | Senkt die SDK-Version, damit ein Spiel auf älterer Firmware startet |
| [Programme fake-signieren](PS5.md#programme-fake-signieren) | PS5 | Signiert entschlüsselte Programme für Homebrew-Enabler |
| [Bibliotheken patchen](PS5.md#bibliotheken-patchen) | PS5 | Erstellt BPS-Patches und wendet sie an |
| [PUP-Dateien entpacken](PS4.md#pup-dateien-entpacken) | PS4, PS5 | Zerlegt ein entschlüsseltes Update in seine Teile |
| [PS3-Firmware entpacken, TAR-Archive reparieren und SELF-Infos](PS3.md#weitere-tools) | PS3 | Entpackt Updates, korrigiert TAR-Archive, zeigt den Header von Programmen |

## Was nur das Desktop-Programm kann

| Funktion | Grund |
| --- | --- |
| Discs brennen | Android hat keine Funktionen für Disc-Laufwerke |
| Festplatte und Menü der PSX | Die Programme für diese Festplatte gibt es nicht für Android |
| PPPwn | PPPwn sendet Ethernet-Frames. Android erlaubt Apps das nicht |
| Emulatoren | PS Multi Tools startet Emulatoren für Computer. In der Bibliothek der App übergibt **Öffnen mit** ein PS1-, PS2- oder PSP-Spiel an eine Emulator-App |
| Paketprojekt-Editor | Ein GP5-Projekt beschreibt Ordner auf einem Computer |
| PS-Classics-Pakete | Sie brauchen Emulatordateien, die nur im vollständigen Desktop-Release enthalten sind |
| KELF-Wrapper, CoreOS-Tools, Ressourcendateien der PS3, PFS-Inhalte der PS Vita, PBP- und ISO-Konverter | Diese Tools starten Programme, die es nicht für Android gibt |
| AT9-Sounds erstellen | Der Encoder ist ein Windows-Programm. Die App spielt AT9-Dateien ab und konvertiert sie in WAV |
| Memory-Card-Adapter der PS3 | Die Programme dafür gibt es nicht für Android. Die App arbeitet mit Images von Memory Cards |
| RAR-Archive entpacken | Die Lizenz des RAR-Codes passt nicht zur Lizenz der App |
| Musik, Hintergründe und Export der Liste in der Bibliothek, Backups auf der Konsole | Die Bibliothek der App zeigt die Dateien auf deinem Gerät und ist für kleine Bildschirme einfach gehalten |
