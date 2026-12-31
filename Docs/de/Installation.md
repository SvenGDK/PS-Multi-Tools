<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Installation

PS Multi Tools läuft unter Windows, Linux, macOS und FreeBSD. Für Android, iPhone und iPad gibt es eine App. Die .NET-Laufzeitumgebung ist Teil des Programms, du musst sie also nicht installieren.

| System | Voraussetzung |
| --- | --- |
| Windows | Windows 10 oder 11, 64 Bit |
| Linux | 64-Bit-PC (x86-64) mit grafischer Oberfläche, Distribution ab 2019 (glibc 2.28) |
| macOS | macOS 14 oder neuer, Apple Silicon oder Intel |
| FreeBSD | FreeBSD 14 oder neuer mit der Linux-Kompatibilitätsschicht |
| Android | Smartphone, Faltgerät oder Tablet mit Android 8 oder neuer |
| iPhone und iPad | iOS 17, iPadOS 17 oder neuer, ein Apple Account und ein Computer für die erste Installation |

## Windows

1. Lade das neueste Release für Windows von der [Release-Seite](https://github.com/SvenGDK/PS-Multi-Tools/releases) herunter.
2. Entpacke das Archiv in einen Ordner, in dem du Schreibrechte hast, zum Beispiel `C:\PS Multi Tools`. Verwende nicht den Ordner „Programme“ (`C:\Program Files`), denn Updates brauchen Schreibzugriff.
3. Starte `PSMultiTools.exe`.

Manche Tools brauchen einen Treiber. Die Seite des Tools sagt dir, wenn er fehlt:

| Treiber | Nötig für |
| --- | --- |
| Memory-Card-Adapter (die Seite **Memory Cards** installiert ihn) | Echte PS2-Memory-Cards |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD-Treiber (die Seite **Projekte** der PSX installiert ihn) | Festplatte der PSX über das Netzwerk |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Anzeigen einer Partition der PSX als Laufwerk |

Einige wenige externe Programme brauchen eine C++-Runtime von Microsoft. Die erste haben die meisten Computer schon:

| Runtime | Nötig für |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Festplatte der PSX über das Netzwerk |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Entschlüsseln von PS-Vita-Inhalten |

## Linux

1. Lade das neueste Release für Linux herunter und entpacke es, zum Beispiel nach `~/PS Multi Tools`.
2. Führe das Installationsskript für deine Distribution einmal aus. Es installiert die Pakete, die das Programm braucht, und fügt einen Eintrag zum Anwendungsmenü hinzu:

| Distribution | Skript |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Starte `./PSMultiTools` oder verwende den Eintrag im Anwendungsmenü.

Die Skripte kennen zwei Optionen. `--minimal` installiert nur, was das Programm zum Starten braucht. `--dry-run` zeigt die Befehle und ändert nichts.
Wenn es auf deinem System kein `sudo` gibt, werde mit `su` zu root und führe das Skript aus. Das Programm gehört trotzdem dem Benutzer, dem sein Ordner gehört.

Wenn du die Pakete lieber selbst installieren möchtest, sind das die Gruppen:

| Zweck | Debian und Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Start des Programms | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Ton und Video | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Webseiten im Programm | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Brennen von Discs | xorriso | xorriso | libisoburn |
| Memory-Card-Adapter der PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Entschlüsseln von PS-Vita-Inhalten | libcurl4 | libcurl | curl |
| Festplatte der PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Disc-Images als Laufwerke | udisks2 | udisks2 | udisks2 |
| Emulatoren aus dem Archiv des Releases | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Japanische, koreanische und chinesische Schriftzeichen | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows-Programme | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Alles außer der ersten Zeile ist optional. Ohne ein Paket fehlt nur die genannte Funktion.

Das Programm selbst startet auf Distributionen ab 2019. Zwei externe Programme brauchen eine neuere:

| Funktion | Älteste Distributionen |
| --- | --- |
| Installieren von Spielen auf der Festplatte der PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Signieren von PS5-Programmen | Debian 13, Ubuntu 24.04, Fedora 39 |

Wenn du Windows-Programme wie `at9tool` über Wine verwendest, führe `./Installers/WineVCRuntimes.sh` einmal ohne sudo aus. Das Skript installiert die C++-Runtimes, die diese Programme brauchen.

## macOS

1. Lade das Release für deinen Mac herunter: `osx-arm64` für Apple Silicon, `osx-x64` für Intel.
2. Entpacke es und verschiebe `PSMultiTools.app` in den Ordner „Programme“ (`Applications`). Updates und eigene Dateien funktionieren nur dort.
3. Starte das Programm. Es hat kein kostenpflichtiges Zertifikat von Apple, deshalb meldet macOS, dass es nicht überprüft werden konnte. Klicke auf **Fertig**.
4. Öffne **Systemeinstellungen > Datenschutz & Sicherheit**, scrolle nach unten und klicke auf **Dennoch öffnen**. Das ist nur einmal nötig.
5. macOS fragt, ob das Programm Geräte im lokalen Netzwerk finden darf. Erlaube es, sonst ist keine Konsole erreichbar.

Statt der Schritte 3 und 4 kannst du die Download-Markierung im Terminal entfernen:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Manche Funktionen verwenden Pakete von [Homebrew](https://brew.sh):

| Homebrew-Paket | Nötig für |
| --- | --- |
| `brew install libusb libusb-compat` | Memory-Card-Adapter der PS3 |
| `brew install openssl@3` | Entschlüsseln von PSP-Programmen |
| `brew install --cask macfuse` | Anzeigen einer Partition der PSX als Ordner |
| `brew install --cask wine-stable` | Windows-Programme wie `at9tool` |

Alle enthaltenen Programme laufen auf Apple- und Intel-Prozessoren. Wine und manche Emulatoren brauchen auf Apple-Prozessoren Rosetta. Du installierst es mit `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools für FreeBSD ist das Linux-Programm. Es läuft in der Linux-Kompatibilitätsschicht.

1. Lade das Release für Linux herunter und entpacke es.
2. Werde mit `su` zu root oder verwende `sudo` oder `doas` und führe `./Installers/FreeBSD_Installer.sh` aus. Das Skript schaltet die Linux-Kompatibilitätsschicht ein und installiert die nötigen Pakete. Pakete, die du schon hast, ändert es nicht.
3. Starte `./PSMultiTools` als normaler Benutzer oder verwende den Eintrag im Anwendungsmenü.

Für japanische, koreanische oder chinesische Schriftzeichen installierst du `noto-jp`, `noto-kr`, `noto-sc` oder `noto-tc`.

Wenn `pkg` wegen einer neueren Version von FreeBSD nachfragt, antworte mit `n` und aktualisiere zuerst das System mit `freebsd-update`. Die Pakete der neueren Version starten auf deiner möglicherweise nicht.

Diese Funktionen gibt es unter FreeBSD nicht, weil die Linux-Kompatibilitätsschicht keinen Zugriff auf die Hardware hat oder ihr eine Bibliothek fehlt. Die Seiten weisen darauf hin:

- Festplatte der PSX
- Memory-Card-Adapter der PS3. Image-Dateien von Memory Cards funktionieren
- PPPwn
- Signieren von PS5-Programmen
- Webseiten und Videos im Programm. Webseiten öffnen sich in deinem Browser

## Android

1. Öffne die [Release-Seite](https://github.com/SvenGDK/PS-Multi-Tools/releases) auf deinem Gerät und lade die Datei herunter, deren Name mit `android.apk` endet.
2. Öffne die Datei. Android fragt, ob dein Browser Apps installieren darf. Erlaube es.
3. Starte **PS Multi Tools**.

Auch PS Multi Tools auf deinem Computer kann über ein Kabel [die App installieren](Tools-for-all-consoles.md#app-für-smartphone-und-tablet). Ohne Kabel zeigt es einen QR-Code, den du statt Schritt 1 scannen kannst.

Die App fragt nach einer Berechtigung, wenn ein Tool sie zum ersten Mal braucht:

| Berechtigung | Nötig für |
| --- | --- |
| Geräte in der Nähe, ab Android 17 | Alles, was sich mit einer Konsole in deinem Netzwerk verbindet |
| Benachrichtigungen, ab Android 13 | Fortschritt von Übertragungen und Downloads, während du eine andere App verwendest |
| Dateien, nur Android 8 bis 10 | Speichern von Dateien im Ordner `Download/PS Multi Tools` |
| Zugriff auf ein USB-Laufwerk, für jedes Laufwerk einzeln | Das Tool „USB-Laufwerk beschreiben“ |

[Android](Android.md) beschreibt die App und listet ihre Tools auf.

## iPhone und iPad

Die App gibt es nicht im App Store, und ihre Datei hat keine Signatur. iOS startet nur signierte Apps. Deshalb signierst du die App selbst: Ein Programm auf deinem Computer erledigt das mit deinem Apple Account und installiert die App. Das nennt sich Sideloading. Ein kostenloser Apple Account genügt.

### Mit PS Multi Tools installieren

PS Multi Tools für Windows, macOS und Linux signiert und installiert die App selbst. Du brauchst ein USB-Kabel.

1. Installiere unter Windows die kostenlose App [„Apple-Geräte“](https://apps.microsoft.com/detail/9np83lwlpz9k) aus dem Microsoft Store und öffne sie einmal. Installiere unter Linux das Paket `usbmuxd`. Auf einem Mac ist nichts nötig.
2. Starte PS Multi Tools und klicke auf der Startseite auf **App installieren**.
3. Schließe das Gerät mit dem Kabel an und entsperre es. Es erscheint in der Liste.
4. Klicke auf **Installieren**. Wenn das Gerät fragt, ob es dem Computer vertrauen soll, tippe auf **Vertrauen** und gib den Gerätecode ein.
5. Gib deinen Apple Account und das Passwort ein. Gib danach den Code ein, den Apple an deine anderen Geräte oder per SMS schickt.
6. Fahre mit dem [ersten Start](#erster-start) fort. Die Seite zeigt diese Schritte nach der Installation ebenfalls an.

Das Programm lädt die neueste Version von GitHub herunter und prüft ihren SHA-256-Wert. Es holt bei Apple ein Zertifikat, eine App-ID und ein Profil, signiert damit die App und kopiert sie auf das Gerät. Beim nächsten Mal klickst du nur noch auf **Erneut installieren**.

Dein Passwort wird nur von Apple geprüft, und das Programm speichert es nie. Wenn du dafür nicht deinen eigenen Account verwenden möchtest, erstelle einen zweiten. Es muss nicht der Account sein, mit dem das Gerät angemeldet ist. [App für Smartphone und Tablet](Tools-for-all-consoles.md#app-für-smartphone-und-tablet) zeigt, wer welche Daten erhält.

### Mit einem anderen Programm installieren

Auch diese Programme installieren die App. AltStore und SideStore können sie ohne Kabel erneuern:

| Programm | Computer | So bleibt die App gültig |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Du installierst die App alle 7 Tage neu. Sideloadly kann das für dich übernehmen, wenn das Gerät angeschlossen oder im selben WLAN ist |
| [AltStore Classic](https://altstore.io) | Windows, macOS | AltStore auf dem Gerät erneuert die App. Dein Computer muss eingeschaltet und im selben WLAN sein |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | SideStore auf dem Gerät erneuert die App. Den Computer brauchst du nur für die erste Installation |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Für Entwickler. Xcode erstellt die App aus dem Quellcode, siehe [Kompilieren](Building.md#ios-app) |

Diese Programme stammen von anderen Entwicklern. Lade sie deshalb nur von den verlinkten Seiten herunter. Auch sie fragen nach deinem Apple Account und dem Passwort.

### Mit Sideloadly installieren

1. Installiere unter Windows iTunes und iCloud von der Website von Apple. Die Versionen aus dem Microsoft Store funktionieren nicht. Die Download-Seite von Sideloadly verlinkt die richtigen.
2. Installiere [Sideloadly](https://sideloadly.io) und starte es.
3. Öffne die [Release-Seite](https://github.com/SvenGDK/PS-Multi-Tools/releases) auf dem Computer und lade die Datei herunter, deren Name mit `ios.ipa` endet.
4. Schließe das Gerät mit dem Kabel an, entsperre es und tippe auf **Vertrauen**.
5. Ziehe die Datei in das Fenster von Sideloadly, gib deinen Apple Account ein und klicke auf **Start**. Gib den Code ein, den Apple dir schickt.
6. Fahre mit dem [ersten Start](#erster-start) fort.

### Mit AltStore installieren

1. Installiere AltServer auf dem Computer und AltStore auf dem Gerät. AltStore zeigt jeden Schritt für [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) und [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Verwende AltStore Classic. AltStore PAL installiert nur Apps, die Apple geprüft hat.
2. Öffne die [Release-Seite](https://github.com/SvenGDK/PS-Multi-Tools/releases) auf dem Gerät und lade die Datei herunter, deren Name mit `ios.ipa` endet.
3. Öffne AltStore, gehe zu **My Apps**, tippe auf **+** und wähle die Datei. AltServer muss auf dem Computer laufen.
4. Fahre mit dem [ersten Start](#erster-start) fort.

AltStore braucht iOS 17.4 oder neuer.

### Mit SideStore installieren

1. Installiere SideStore am Computer mit dem Programm iloader. SideStore zeigt [jeden Schritt](https://docs.sidestore.io/docs/installation/prerequisites) für Windows, macOS und Linux.
2. Öffne die [Release-Seite](https://github.com/SvenGDK/PS-Multi-Tools/releases) auf dem Gerät und lade die Datei herunter, deren Name mit `ios.ipa` endet.
3. Schalte das VPN aus der Einrichtung von SideStore ein. Es führt nur zurück zu deinem eigenen Gerät und verwendet keinen Server.
4. Öffne SideStore, gehe zu **My Apps**, tippe auf **+** und wähle die Datei.
5. Fahre mit dem [ersten Start](#erster-start) fort.

SideStore ist noch eine Betaversion. Unter Linux kann [iloader](https://iloader.app) die Datei auch direkt installieren. Das wiederholst du dann alle 7 Tage.

### Erster Start

1. Öffne auf dem Gerät **Einstellungen > Allgemein > VPN und Geräteverwaltung**, tippe auf deinen Apple Account und dann auf **Vertrauen**. Ab iOS 18 startet das Gerät dafür neu: Bestätige mit **Erlauben und neu starten**.
2. Öffne **Einstellungen > Datenschutz & Sicherheit > Entwicklermodus**, schalte ihn ein und starte das Gerät neu. Bestätige nach dem Neustart die Frage und gib deinen Code ein. iOS weist dich darauf hin, dass die Sicherheit des Geräts dadurch sinkt. Ohne Entwicklermodus startet es keine App, die du per Sideloading installiert hast.
3. Starte **PS Multi Tools**. Wenn du dich zum ersten Mal mit einer Konsole verbindest, fragt iOS, ob die App Geräte in deinem lokalen Netzwerk finden darf. Erlaube es, sonst ist keine Konsole erreichbar.

Die Schritte 1 und 2 sind nur einmal nötig. AltStore und SideStore verlangen sie schon bei ihrer eigenen Installation.

| Berechtigung | Nötig für |
| --- | --- |
| Lokales Netzwerk | Alles, was sich mit einer Konsole verbindet |
| Mitteilungen | Meldungen zu deinen Aufgaben, während du eine andere App verwendest |
| Fotos, nur zum Hinzufügen | Speichern von Screenshots und Videos einer Konsole in deiner Fotomediathek |

### App erneuern oder aktualisieren

- Nach 7 Tagen startet iOS die App nicht mehr und meldet, dass sie nicht mehr verfügbar ist. Installiere die Datei dann erneut mit demselben Programm und demselben Apple Account.
- AltStore und SideStore erneuern die App im Hintergrund. Wenn das nicht geklappt hat, öffne sie und tippe auf **Refresh All**.
- Die App weist dich auf eine neue Version hin. Tippe auf der Seite **Info** auf **Herunterladen** und installiere die neue Datei genauso wie die erste.

Lösche die App nicht, bevor du sie erneuerst oder aktualisierst. Dann bleiben deine Einstellungen und Dateien erhalten.

### Grenzen eines kostenlosen Apple Accounts

[Apple legt diese Grenzen fest](https://developer.apple.com/help/account/basics/about-your-developer-account). Sie gelten für alle per Sideloading installierten Apps zusammen:

| Grenze | Bedeutung |
| --- | --- |
| 7 Tage | Die App startet 7 Tage lang. Danach erneuerst du sie |
| 3 Apps auf einem Gerät | AltStore und SideStore zählen mit |
| 10 App-IDs in 7 Tagen | Jede per Sideloading installierte App braucht mindestens eine. PS Multi Tools braucht eine |
| 3 Geräte in 7 Tagen | Du kannst Apps auf bis zu drei Geräten installieren |

Mit einer kostenpflichtigen Mitgliedschaft im [Apple Developer Program](https://developer.apple.com/programs/) läuft die App bis zu einem Jahr.

[iPhone und iPad](iOS.md) beschreibt die App und listet ihre Tools auf.

## Emulatoren

Zum Release gehört auch ein Archiv mit Emulatoren für dein System, zum Beispiel `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Du brauchst es nur, um Backups auf deinem Computer zu spielen.

| System | Emulatoren | Was zu tun ist |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Entpacke das Archiv in den Ordner von PS Multi Tools. Der Ordner `Emulators` liegt dann neben `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Entpacke das Archiv in den Ordner von PS Multi Tools. Der Ordner `Emulators` liegt dann neben `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Verschiebe die Emulatoren in den Ordner „Programme“ (`Applications`) |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Verschiebe die Emulatoren in den Ordner „Programme“ (`Applications`) |

Für PS1-Spiele unter Linux und macOS installierst du [DuckStation](https://www.duckstation.org) selbst. Die Lizenz erlaubt anderen die Weitergabe nicht. Die Seite **Emulatoren** zeigt, welche Emulatoren gefunden wurden. Sie verwendet auch Emulatoren, die du selbst installiert hast. Unter FreeBSD installierst du sie mit `pkg`.

## Update

Das Programm sucht beim Start nach einer neuen Version. Das kannst du in den Einstellungen ausschalten.

1. Öffne **Info** und klicke auf **Nach Updates suchen**.
2. Klicke auf **Installieren und neu starten**. Das Programm lädt das Paket, prüft den SHA-256-Wert, ersetzt seine Dateien und startet neu. Deine Einstellungen und deine eigenen Dateien in `Tools` bleiben erhalten.

Wenn sich eine Datei nicht ersetzen lässt, bleibt die alte Version vollständig erhalten und nennt dir nach dem Neustart den Grund.

Versionen vor 17 aktualisieren sich mit ihrer eigenen Funktion. Sie lädt Version 17 und entfernt beim ersten Start etwa 300 Dateien der alten Version.

Auch die App für Android weist dich auf eine neue Version hin. Tippe auf der Seite **Info** auf **Herunterladen** und öffne die geladene Datei. Deine Einstellungen bleiben erhalten.

Die App für iPhone und iPad weist dich ebenfalls auf eine neue Version hin. Du [installierst sie über die alte](#app-erneuern-oder-aktualisieren).

## Wo das Programm seine Dateien speichert

| | Windows | Linux und FreeBSD | macOS |
| --- | --- | --- | --- |
| Einstellungen und Logs | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Cover und temporäre Dateien | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Einstellungen von Version 16 (`psmt-config.ini`) werden beim ersten Start übernommen.

Nach einer Installation auf einem iPhone oder iPad liegt im Ordner mit den Einstellungen auch die Datei `apple.dat`. Sie enthält deine Anmeldung und den Schlüssel für die Signatur, aber nicht dein Passwort. Nur dein eigener Benutzer kann sie lesen. **Abmelden** auf der Seite **App für Smartphone und Tablet** entfernt die Anmeldung.

Unter Android liegen Einstellungen, Cover und temporäre Dateien in der App. Was die Tools erstellen, findest du in `Download/PS Multi Tools`. In den Einstellungen kannst du einen anderen Ordner wählen.

Auch auf iPhone und iPad liegen Einstellungen, Cover und temporäre Dateien in der App. Was die Tools erstellen, findest du in der App „Dateien“ unter **Auf meinem iPhone > PS Multi Tools** oder **Auf meinem iPad > PS Multi Tools**. In den Einstellungen kannst du einen anderen Ordner wählen.

## Programm entfernen

Lösche den Ordner des Programms und die zwei Ordner aus der Tabelle oben. Unter Linux löschst du auch `~/.local/share/applications/ps-multi-tools.desktop`.
Wenn du `.pkg`-Dateien mit PS Multi Tools öffnest, schalte das vorher in den Einstellungen aus.

Unter Android deinstallierst du die App wie jede andere. Die Dateien in `Download/PS Multi Tools` bleiben erhalten.

Auf iPhone und iPad löschst du die App wie jede andere. iOS löscht dabei auch ihren Ordner in der App „Dateien“. Verschiebe deshalb vorher die Dateien, die du behalten möchtest, an einen anderen Ort.
