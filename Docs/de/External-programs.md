<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Externe Programme

Die meisten Funktionen von PS Multi Tools bestehen aus eigenem Code. Für einige startet es Programme anderer Entwickler. Sie liegen im Ordner `Tools` neben dem Programm.

## Enthaltene Programme

| Programm | Von | Verwendet für | Systeme | Lizenz |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany-Projekt | Schließen von PSX-Partitionen, die als Laufwerk geöffnet sind | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS der PS3 | Alle | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Spiele auf der Festplatte der PSX | Alle | GPL-2.0 |
| IsoPbpConverter | LMAN | Konvertieren zwischen ISO und PBP | Windows | Nicht angegeben |
| make_fself für PS5 | flatz, LightningMods | Signieren von PS5-Programmen | Alle | Nicht angegeben |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partitionen und Dateien auf der Festplatte der PSX | Alle | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Pakete der PS Vita | Alle | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn für die PS4 | Alle | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Lesen von PS1-Memory-Cards | Alle | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2-Memory-Cards | Alle | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra-Team, aldostools | Freigeben von Backups für die PS3 | Alle | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PSP-Spiele in PS-Classics-Paketen | Alle | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Entschlüsseln von PS-Vita-Inhalten | Windows, Linux | Nicht angegeben |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Ressourcendateien von PS3 und PSP | Alle | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Mehr Details zu signierten PS3-Programmen | Alle | Nicht angegeben |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Verpacken von Programmen für PS2 und PSX | Alle | Nicht angegeben |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Festplatte der PSX über das Netzwerk | Windows | LGPL-2.1 |

Zwei weitere Programme laufen auf der Konsole. Auch die Apps für Android und iOS enthalten sie. Sie sind in PS Multi Tools eingebaut, und das Tool **PKGs senden** überträgt eins davon an die Konsole, wenn die Installation es braucht:

| Programm | Von | Verwendet für | Konsole | Lizenz |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Installieren von Paketen über GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Installieren von Paketen, wenn kein anderer Installer läuft | PS5 | MIT |

Einige dieser Dateien unterscheiden sich von denen früherer Versionen:

| Programm | Änderung |
| --- | --- |
| `fwpkg` | Eine Stelle ist korrigiert. Das Original lässt beim Verschlüsseln eines Pakets das Ende seiner komprimierten Daten weg. Die Version für macOS ist für beide Prozessoren neu erstellt und verwendet die Verschlüsselungsbibliothek von macOS |
| `pfsfuse` (Windows) | Offizieller Build von pfsshell vom Dezember 2026. Vorher passten das Programm und seine Bibliothek nicht zusammen |
| `ps3netsrv` | Offizieller Build 20261110. Für Macs mit Intel-Prozessor gibt es nur einen Build von 2019 |
| `pppwn` (Linux) | Offizieller Build von Version 1.1.0, der keine anderen Pakete braucht |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Aus dem unveränderten offiziellen Quellcode erstellt, damit sie auch auf älteren Distributionen starten |
| `pkg2zip`, `rcomage` (macOS) | Aus dem offiziellen Quellcode für beide Prozessoren erstellt. `rcomage` hat eine kleine Korrektur, ohne die es sich nicht kompilieren lässt |

Die Änderungen und das Build-Skript für die macOS-Programme liegen im Ordner [Build/macOS/Tools](../../Build/macOS/Tools).

## Programme für die Verbindung mit Smartphones und Tablets

Die Seite [App für Smartphone und Tablet](Tools-for-all-consoles.md#app-für-smartphone-und-tablet) verwendet diese Programme. Sie gehören nicht zu PS Multi Tools:

| Programm | Von | Verwendet für | Woher es kommt |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Android-Geräte mit Kabel | Die Seite lädt es nach deiner Zustimmung von Google herunter oder verwendet das vorhandene auf deinem Computer |
| [Apple-Geräte](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone und iPad unter Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone und iPad unter Linux | Paket deiner Distribution |

## Programme, die du selbst hinzufügst

Diese Dateien gehören Sony oder enthalten Schlüssel. Sie sind nicht Teil von PS Multi Tools. Die Seiten fragen danach. Wenn du die vollständige Version 16.2 hast, findest du die meisten davon in ihrem Ordner `Tools`.

| Programm oder Datei | Verwendet für | Ort |
| --- | --- | --- |
| `at9tool.exe` | Konvertieren von Sounds in AT9. Das Abspielen von AT9 und das Konvertieren in WAV funktionieren ohne das Programm | Beliebiger Ordner oder `Tools/PS5` |
| `prospero-pub-cmd.exe` | Optional: Erstellen von PS5-Paketen mit den Publishing-Tools | Beliebiger Ordner oder `Tools/PS5` |
| `orbis-pub-cmd.exe` | Optional: Erstellen von PS-Classics-Paketen mit den Publishing-Tools | Beliebiger Ordner |
| Emulatoren für PS Classics | PS-Classics-Pakete | `Tools/PS4/emus` |
| `lua_include` | PS-Classics-Pakete, deren Lua-Skript andere Skripte lädt | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF-Wrapper, Projekte für die PSX | `Tools` |
| `POPSTARTER.KELF` | Projekte mit PS1-Spielen für die PSX | `Tools` |
| `dkeydb.html` | Suchen von Disc-Schlüsseln für PS3-Images | `Tools` |
| `NPXS40169`, `NPXS20102` | Installieren des Webbrowsers auf der PS5 | `Tools` |

Unter Linux und macOS laufen die Windows-Programme mit Wine.

## Dateien des vollständigen Releases

Das vollständige Release enthält mehr Dateien als ein Update. Ein Update behält die Dateien, die du schon hast. Wenn eine solche Datei fehlt, ist nur die Funktion nicht verfügbar, die sie braucht. Die Seite der Funktion nennt die Datei und den Ordner.

| Datei in `Tools` | Verwendet für | Projekt |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titel von PS1- und PS2-Spielen | Aus Version 16 übernommen |
| `libcrypt.txt` | PS-Classics-Pakete mit europäischen PS1-Spielen | Aus Version 16 übernommen |
| `OPL-Launcher.elf` | Projekte mit PS2-Spielen für die PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Installieren von FreeMcBoot auf einer Memory Card | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Einstellungen für PS2-Spiele in PS-Classics-Paketen | Aus Version 16 übernommen |
| `PS4/stage1`, `PS4/stage2` | PPPwn für die PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN für das USB-Laufwerk nach PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Installieren von Discs, die eine neuere Firmware verlangen | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programme des Systems

| System | Programme | Verwendet für |
| --- | --- | --- |
| Linux | `xorriso` | Brennen von Discs |
| Linux | `nbd-client`, `fusermount` | Festplatte der PSX |
| Linux | `udisksctl` | Disc-Images als Laufwerke |
| Linux | `pkexec` | Abfragen von Administratorrechten |
| FreeBSD | `geom`, `sockstat` | USB-Laufwerke, Verbindungen der PS3 |
| FreeBSD | `ffmpeg` oder `mpv`, `xorriso`, `pkexec` | Ton, Brennen von Discs, Administratorrechte |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Discs, Laufwerke, Administratorrechte |
| macOS | `codesign` | Erneuern der Signatur nach einem Update |
| Windows | PowerShell | Disc-Images als Laufwerke |

## Nicht mehr enthalten

Version 17 ersetzt diese Programme durch eigenen Code: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso und die anderen PS3-ISO-Tools, maxcso, mCiso, orbis-pub-cmd zum Entpacken, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (seit Version 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings und zPBPTool.

Auch Programme, die keine Funktion verwendet hat, sind entfernt, zum Beispiel scetool, psxpackager, psxtract, elf2pbp, unar und klicencebruteforce.
