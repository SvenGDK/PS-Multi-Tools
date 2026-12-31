<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Fehlerbehebung

## Das Programm startet nicht

| System | Was zu tun ist |
| --- | --- |
| Windows | Entpacke zuerst das gesamte Archiv. Starte das Programm nicht direkt im Archiv. |
| Linux | Führe das Installationsskript für deine Distribution aus, siehe [Installation](Installation.md). Starte das Programm in einem Terminal, um die Meldung zu sehen. `Couldn't find a valid ICU package` bedeutet, dass das Paket `libicu` fehlt. |
| macOS | „PSMultiTools.app nicht geöffnet“: Klicke auf **Fertig** und dann unter **Systemeinstellungen > Datenschutz & Sicherheit** auf **Dennoch öffnen**. „PSMultiTools.app ist beschädigt“ erscheint, wenn vor dem ersten Start Dateien zum Programm hinzugefügt wurden. Entferne die Download-Markierung mit `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Prüfe mit `kldstat`, ob das Modul `linux64.ko` geladen ist. `service linux start` lädt es. |
| Android | Die App braucht Android 8 oder neuer. „Die App wurde nicht installiert, da das Paket in Konflikt mit einem bestehenden Paket steht“ bedeutet, dass auf dem Gerät eine Version mit einer anderen Signatur ist, zum Beispiel dein eigener Build. Deinstalliere diese Version zuerst. |
| iPhone und iPad | „Entwicklungsteam, dem nicht vertraut wird“: Vertraue deinem Apple Account unter **Einstellungen > Allgemein > VPN und Geräteverwaltung**. „Entwicklermodus erforderlich“: Schalte ihn unter **Einstellungen > Datenschutz & Sicherheit** ein. „App konnte nicht überprüft werden“: Verbinde das Gerät mit dem Internet und versuche es erneut. „PS Multi Tools“ ist nicht mehr verfügbar: Die 7 Tage deiner Signatur sind vorbei, [erneuere die App](Installation.md#app-erneuern-oder-aktualisieren). |

## Die App lässt sich nicht auf einem iPhone oder iPad installieren

| Problem | Was zu tun ist |
| --- | --- |
| Der Computer findet das Gerät nicht | Entsperre das Gerät und tippe auf **Vertrauen**. Versuche es mit einem anderen Kabel. Unter Windows braucht PS Multi Tools die App „Apple-Geräte“ aus dem Microsoft Store. Öffne sie einmal. Sideloadly braucht stattdessen iTunes und iCloud von der Website von Apple. |
| „This device has reached the maximum number of installed apps using a free developer profile“ | Ein kostenloser Apple Account erlaubt drei per Sideloading installierte Apps auf einem Gerät. Lösche eine der anderen. |
| „Your maximum App ID limit has been reached“ | Ein kostenloser Apple Account kann in 7 Tagen zehn verschiedene Apps signieren. Warte einige Tage oder verwende einen anderen Apple Account. |
| „Could not find AltServer“ | Starte AltServer auf dem Computer. Das Gerät muss im selben WLAN oder per Kabel verbunden sein. |
| Die Anmeldung mit deinem Apple Account schlägt fehl | Prüfe das Passwort auf [account.apple.com](https://account.apple.com). Aktualisiere dann PS Multi Tools oder das andere Programm. Apple ändert seine Anmeldung von Zeit zu Zeit. |
| „Apple hat diesen Account gesperrt“ | Entsperre ihn auf [iforgot.apple.com](https://iforgot.apple.com) oder verwende einen anderen Account. Apple sperrt Accounts zum Beispiel nach falschen Passwörtern oder wenn du dich lange nicht angemeldet hast. |
| „Keiner der Server, die diesen Computer gegenüber Apple identifizieren, ist im Moment erreichbar“ | Freiwillige betreiben diese Server. Versuche es später erneut oder verwende ein anderes Programm. |
| Dein Account hat zu viele Zertifikate | PS Multi Tools zeigt die Zertifikate deines Accounts. Wähle ein altes, das ersetzt werden darf. Apps, die damit installiert wurden, funktionieren dann nicht mehr, bis du sie erneut installierst. |

[Installation](Installation.md#iphone-und-ipad) beschreibt jeden Schritt.

## Die App lässt sich nicht per Kabel auf einem Android-Gerät installieren

| Problem | Was zu tun ist |
| --- | --- |
| Der Computer findet das Gerät nicht | Schalte in den Entwickleroptionen **USB-Debugging** ein und verwende ein Kabel, das auch Daten überträgt. Manche Hersteller bieten auf ihrer Website einen Treiber für Windows an. |
| „Erlaube das USB-Debugging auf dem Gerät“ | Entsperre das Gerät und bestätige die Frage. Wenn sie nicht erscheint, zieh das Kabel ab und schließe es erneut an. |
| „Dein Benutzer hat keine Rechte für dieses Gerät“ unter Linux | Installiere das Paket mit den udev-Regeln, zum Beispiel `android-sdk-platform-tools-common` unter Debian und Ubuntu oder `android-udev` unter Arch. Schließe das Gerät dann erneut an. |
| „Das Gerät hat die Installation nicht erlaubt“ | Bestätige die Frage auf dem Gerät. Schalte bei Geräten von Xiaomi in den Entwickleroptionen **Installieren über USB** ein. |

## Ein Tool meldet, dass ein Programm oder eine Datei fehlt

Die Meldung nennt die Datei und ihren Ordner. Kopiere die Datei dorthin oder lade das vollständige Release herunter, das mehr Dateien als ein Update enthält.
Manche Programme gehören Sony und sind nicht Teil von PS Multi Tools. Siehe [Externe Programme](External-programs.md).

Ein Virenscanner kann manche der Programme löschen, weil sie ausführbare Dateien oder Laufwerke ändern. Stelle die Datei wieder her und füge eine Ausnahme für den Ordner von PS Multi Tools hinzu.

## Kein Ton und kein Video unter Linux und FreeBSD

Installiere unter Linux VLC, siehe [Installation](Installation.md). PS Multi Tools verwendet dessen Bibliotheken. Ohne sie werden Sounds mit `mpv`, `ffplay` oder `cvlc` abgespielt, wenn eines dieser Programme installiert ist.
Installiere unter FreeBSD `ffmpeg` oder `mpv`. Videos lassen sich dort nicht im Programm abspielen.

## macOS meldet, dass ein Programm Rosetta braucht

Wine und manche Emulatoren sind für Intel-Prozessoren gemacht. Gib einmal `softwareupdate --install-rosetta` im Terminal ein.

## macOS startet das Programm aus einem temporären Ordner

Das passiert, bis du `PSMultiTools.app` mit dem Finder verschoben hast. Beende das Programm, verschiebe es in den Ordner „Programme“ (`Applications`) und starte es dort. Sonst funktionieren Updates und Dateien in `Tools` nicht.

## Seiten im Programm bleiben leer

Diese Seiten brauchen die Webansicht des Systems: WebView2 unter Windows (Teil von Windows 11, für Windows 10 von [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)), WebKitGTK unter Linux. Ohne sie zeigt die Seite einen Button, der deinen Browser öffnet. Unter FreeBSD ist das immer so.

## Ein Download schlägt fehl

- „Die Datei ist auf dem Server nicht mehr verfügbar“: Das Projekt hat die Datei entfernt. Öffne die Projektseite mit dem Pfeil-Button.
- „Dieser Build hat keine Adresse für den Download-Server“: Gib unter **Einstellungen > Downloads** eine Adresse ein oder verwende das offizielle Release.
- „Die Prüfsumme der heruntergeladenen Datei ist falsch“: Die Datei wurde bei der Übertragung beschädigt. Starte den Download erneut.

## Problem melden

1. Öffne **Info > Logdateien**. Die neueste Datei trägt das heutige Datum. In der App für Android kannst du sie speichern oder teilen, in der App für iPhone und iPad kannst du sie teilen.
2. Öffne **Info > Problem melden** und beschreibe die Schritte, dein System und die Version.
3. Füge die Logdatei hinzu. Sie enthält Pfade deiner Dateien. Entferne deshalb, was du nicht teilen möchtest.
