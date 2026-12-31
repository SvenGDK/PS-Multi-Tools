<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# iPhone und iPad

PS Multi Tools läuft auf iPhone, iPhone Duo und iPad mit iOS 17, iPadOS 17 oder neuer. Die App bietet die meisten Tools des Desktop-Programms, alle Downloads und Anleitungen und dieselben 18 Sprachen. Es gibt sie nicht im App Store. PS Multi Tools auf deinem Computer installiert sie mit deinem eigenen Apple Account, und [Installation](Installation.md#iphone-und-ipad) zeigt jeden Schritt.

![Startseite, Tools und Downloads auf einem iPhone](../images/ios-phone.png)

## Erste Schritte

- **Start** zeigt die häufigsten Aktionen, den Button für Dateien, deine Bibliothek und die Konsolen.
- **Tools** listet alles nach Zweck auf. Unter **Downloads** findest du Homebrew, Payloads und Firmware. **Aktivität** zeigt laufende und abgeschlossene Aufgaben.
- Auf der Seite einer Konsole findest du ihre Adresse, Tools, Downloads und Anleitungen.
- Die Suche findet Tools, Downloads und Konsolen, zum Beispiel mit „webman“, „iso“ oder „kstuff“.
- Halte das App-Symbol auf dem Home-Bildschirm gedrückt, um **Pakete senden**, **Payloads senden**, **Konsolendateien** oder **Spiele freigeben** direkt zu öffnen.

Die Hauptseiten findest du unten auf dem Bildschirm, beim iPhone Duo am Rand. Ab iPadOS 18 zeigt ein iPad sie oben oder in einer Seitenleiste. Breite Bildschirme, zum Beispiel ein iPad oder das innere Display des iPhone Duo, haben zwei Spalten: links deine Eingaben, rechts Fortschritt und Ergebnisse. Deine Eingaben bleiben erhalten, wenn du das Gerät auf- oder zuklappst, es drehst oder eine andere Seite öffnest.

![Startseite und Downloads auf dem inneren Display des iPhone Duo](../images/ios-duo.png)

## Lokales Netzwerk erlauben

Wenn du dich zum ersten Mal mit einer Konsole verbindest, fragt iOS, ob die App Geräte in deinem lokalen Netzwerk finden darf. Erlaube es. Ohne diese Berechtigung kann die App keine Konsole erreichen.

Du kannst deine Antwort später in den Einstellungen von iOS ändern: **Einstellungen > Datenschutz & Sicherheit > Lokales Netzwerk > PS Multi Tools**.

## Pakete senden

Das Tool [PKGs senden](PS5.md#pkgs-senden) installiert Spiele, Updates und Add-ons auf einer PS4 oder PS5. Das Gerät und die Konsole müssen im selben Netzwerk sein.

1. Starte einen Installer auf der Konsole, zum Beispiel den Remote Package Installer auf der PS4 oder etaHEN auf der PS5. Die [Tabelle](PS5.md#pkgs-senden) zeigt alle.
2. Öffne **Pakete senden** und gib einmal die Adresse der Konsole ein. Der Button mit der Satellitenschüssel findet sie.
3. Tippe auf **Dateien hinzufügen** und wähle Pakete vom Gerät, von einem USB-Laufwerk oder aus der Cloud. Du kannst Pakete auch aus der App „Dateien“ mit PS Multi Tools teilen.
4. Starte die Übertragung mit **Senden**.

Die Konsole lädt die Pakete vom Gerät. Bleibe im Netzwerk und lass die App geöffnet, bis auf der Seite **Gesendet** steht, weil iOS die Übertragung im Hintergrund pausieren kann.

## Datei öffnen

| Wo | So geht es |
| --- | --- |
| PS Multi Tools | **Datei öffnen** oder **Ordner öffnen** auf der Startseite |
| App „Dateien“ oder eine andere App | **Teilen** oder **Öffnen in**, dann **PS Multi Tools** |
| Zweites Fenster auf dem Bildschirm | Ziehe die Dateien in das Fenster von PS Multi Tools |

Die App sieht sich den Inhalt der Datei an und öffnet das passende Tool. Wenn mehrere Tools passen, wählst du eins aus.

iOS gibt der App nur die Dateien, die du auswählst, nicht die daneben. Wähle den ganzen Ordner, wenn ein Tool mehrere Dateien braucht oder ihre Namen ändert. Ein CUE-Sheet braucht zum Beispiel seine BIN-Dateien: Wähle alle zusammen aus oder öffne ihren Ordner.

## Wo Dateien landen

- Neue Dateien landen in der App „Dateien“ unter **Auf meinem iPhone > PS Multi Tools**, auf einem iPad unter **Auf meinem iPad > PS Multi Tools**. Unter **Einstellungen > Dateien** kannst du den Ordner ändern, zum Beispiel auf ein USB-Laufwerk, eine Netzwerkfreigabe oder iCloud Drive.
- Bei jedem Ergebnis gibt es Buttons, um den Ordner zu öffnen, die Datei zu teilen und sie mit einem anderen Tool zu öffnen.
- Die App sieht nur Dateien und Ordner, die du auswählst. Die Ordner der Bibliothek und des Netzwerkservers merkt sie sich, bis du sie entfernst.
- Bevor ein Tool eine Datei ersetzt, fragt es nach.
- iOS löscht den Ordner **PS Multi Tools** zusammen mit der App. Verschiebe die Dateien, die du behalten möchtest, bevor du die App löschst. Bei einer neuen Version ist das nicht nötig: Du [installierst sie über die alte](Installation.md#app-erneuern-oder-aktualisieren).

## Bibliothek

Die Bibliothek zeigt die Spiele, Pakete und Disc-Images aller Konsolen an einem Ort, mit Covern, IDs, Versionen und Größen. Tippe auf **Ordner hinzufügen** und wähle einen Ordner auf dem Gerät, einem USB-Laufwerk oder einer Netzwerkfreigabe. Die App liest auch seine Unterordner ein.

- Die Buttons oben filtern nach Konsole und Gruppe, das Feld filtert nach Titel oder ID.
- Tippe auf ein Cover, um die Details und die passenden Tools zu sehen, zum Beispiel „PKGs senden“.
- **Öffnen mit** in den Details übergibt ein PS1-, PS2- oder PSP-Spiel an eine andere App, zum Beispiel an einen Emulator.
- Die Titel von PS1- und PS2-Spielen kommen aus den Dateien `ps1ids.txt` und `ps2ids.txt`. Wenn **Einstellungen > Titellisten** dafür keine Anzahl von Spielen zeigt, füge dort deine eigenen Dateien hinzu. Das vollständige Desktop-Programm hat sie in seinem Ordner `Tools`.

## Aufgaben

Übertragungen, Downloads und Konvertierungen laufen weiter, wenn du die Seite verlässt. Wenn du eine andere App öffnest, hängt es von der iOS-Version ab:

| Version | Was passiert |
| --- | --- |
| iOS 26 und neuer | Die Aufgabe läuft weiter. iOS zeigt ihren Fortschritt, und du kannst sie dort stoppen |
| iOS 17 und 18 | iOS pausiert die App nach etwa einer halben Minute. Die Aufgabe läuft weiter, wenn du die App wieder öffnest |

Die App lässt den Bildschirm eingeschaltet, solange eine Aufgabe läuft, weil iOS die App pausiert, kurz nachdem der Bildschirm ausgeht. iOS kann eine Aufgabe auch pausieren, um Strom zu sparen. Eine Mitteilung weist dich darauf hin, und die Aufgabe läuft weiter, wenn du die App öffnest. Wenn eine Konsole oder ein Server die Verbindung bis dahin geschlossen hat, tippe auf **Erneut versuchen**: Downloads werden an der Stelle fortgesetzt, an der sie abgebrochen sind.

Die App schreibt jeden Fehler in eine Logdatei. Unter **Einstellungen > Über PS Multi Tools > Logdateien** kannst du sie teilen, um ein [Problem zu melden](Troubleshooting.md#problem-melden).

## Tools

Die Links führen zur Beschreibung der einzelnen Tools. Die Schritte sind dieselben wie am Computer. WebM-Videos, zum Beispiel die Aufnahmen der PS5, brauchen iOS 17.4 oder neuer.

### Verbindung zur Konsole

| Tool | Konsolen | Funktion |
| --- | --- | --- |
| [Konsolen suchen](Tools-for-all-consoles.md#konsolen-suchen) | PS3, PS4, PS5 | Durchsucht das Netzwerk und speichert die Adressen für alle Tools |
| [PKGs senden](PS5.md#pkgs-senden) | PS4, PS5 | Installiert Pakete über das Netzwerk |
| [Payloads senden](PS5.md#payloads-senden) | PS4, PS5 | Sendet Payloads und überträgt PS2-Spiele an den mast1c0re-Loader |
| [FTP-Browser](Tools-for-all-consoles.md#ftp-browser) | PS3, PS4, PS5 | Kopiert und löscht Dateien auf der Konsole und benennt sie um |
| [Screenshots und Videos](Tools-for-all-consoles.md#screenshots-und-videos) | PS4, PS5 | Kopiert sie auf das Gerät oder in deine Fotomediathek und speichert HDR-Bilder als JPG |
| [Für die PS3 freigeben](PS3.md#für-die-ps3-freigeben) | PS3 | Stellt Backups vom Gerät für die PS3 bereit, solange die App geöffnet ist |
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

### Dateien und Systemdateien

| Tool | Konsolen | Funktion |
| --- | --- | --- |
| [Backups umbenennen](Tools-for-all-consoles.md#backups-umbenennen) | Alle | Benennt Ordner, Pakete und Images nach einem Muster um |
| [Spielmedien](PS5.md#spielmedien) | PS5 | Zeigt Bilder und Schriftarten eines Spiels und spielt seine Videos und Sounds ab |
| [AT9-Sounds](PS5.md#at9-konverter) | PS4, PS5 | Spielt AT9-Dateien ab und speichert sie als WAV |
| [Ressourcendateien (RCO)](PS5.md#ressourcendateien-rco) | PS4, PS5, PS Vita | Zeigt und speichert Bilder, Sounds und Texte |
| [Memory Cards](PS2.md#memory-cards) | PS2 | Öffnet, erstellt und ändert Images von Memory Cards |
| [Backport](PS5.md#backport) | PS5 | Senkt die SDK-Version, damit ein Spiel auf älterer Firmware startet |
| [Programme fake-signieren](PS5.md#programme-fake-signieren) | PS5 | Signiert entschlüsselte Programme für Homebrew-Enabler |
| [Bibliotheken patchen](PS5.md#bibliotheken-patchen) | PS5 | Erstellt BPS-Patches und wendet sie an |
| [PUP-Dateien entpacken](PS4.md#pup-dateien-entpacken) | PS4, PS5 | Zerlegt ein entschlüsseltes Update in seine Teile |
| [PS3-Firmware entpacken, TAR-Archive reparieren und SELF-Infos](PS3.md#weitere-tools) | PS3 | Entpackt Updates, korrigiert TAR-Archive, zeigt den Header von Programmen |

## Was nur das Desktop-Programm kann

| Funktion | Grund |
| --- | --- |
| USB-Laufwerk beschreiben | Das Tool schreibt direkt auf das Laufwerk. iOS lässt Apps nur mit den Dateien auf einem USB-Laufwerk arbeiten. Die [Android-App](Android.md) hat dieses Tool |
| Discs brennen | iOS hat keine Funktionen für Disc-Laufwerke |
| Festplatte und Menü der PSX | Sie brauchen direkten Zugriff auf die Festplatte. iOS erlaubt ihn Apps nicht |
| PPPwn | PPPwn sendet Ethernet-Frames. iOS erlaubt Apps das nicht |
| Emulatoren | PS Multi Tools startet Emulatoren für Computer. In der Bibliothek der App übergibt **Öffnen mit** ein PS1-, PS2- oder PSP-Spiel an eine Emulator-App |
| Paketprojekt-Editor | Ein GP5-Projekt beschreibt Ordner auf einem Computer |
| PS-Classics-Pakete | Sie brauchen Emulatordateien, die nur im vollständigen Desktop-Release enthalten sind |
| KELF-Wrapper, CoreOS-Tools, Ressourcendateien der PS3, PFS-Inhalte der PS Vita, PBP- und ISO-Konverter | Diese Tools starten andere Programme. iOS erlaubt Apps das nicht |
| AT9-Sounds erstellen | Der Encoder ist ein Windows-Programm. Die App spielt AT9-Dateien ab und konvertiert sie in WAV |
| Memory-Card-Adapter der PS3 | iOS lässt die App nicht mit USB-Geräten kommunizieren. Die App arbeitet mit Images von Memory Cards |
| RAR-Archive entpacken | Die Lizenz des RAR-Codes passt nicht zur Lizenz der App |
| Musik, Hintergründe und Export der Liste in der Bibliothek, Backups auf der Konsole | Die Bibliothek der App zeigt die Dateien auf deinem Gerät und ist für kleine Bildschirme einfach gehalten |
