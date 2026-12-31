<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Externe programma's

De meeste functies van PS Multi Tools zijn eigen code. Voor sommige functies start PS Multi Tools programma's van andere ontwikkelaars. Die staan in de map `Tools` naast het programma.

## Meegeleverde programma's

| Programma | Maker | Gebruikt voor | Systemen | Licentie |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany-project | PSX-partities sluiten die als station zijn geopend | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS van de PS3 | Alle | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Games op de schijf van de PSX | Alle | GPL-2.0 |
| IsoPbpConverter | LMAN | Converteren tussen ISO en PBP | Windows | Niet vermeld |
| make_fself voor PS5 | flatz, LightningMods | PS5-programma's ondertekenen | Alle | Niet vermeld |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partities en bestanden op de schijf van de PSX | Alle | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | PS Vita-pakketten | Alle | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn voor de PS4 | Alle | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | PS1-geheugenkaarten lezen | Alle | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2-geheugenkaarten | Alle | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra-team, aldostools | Back-ups delen met de PS3 | Alle | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PSP-games in PS Classics-pakketten | Alle | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | PS Vita-inhoud ontsleutelen | Windows, Linux | Niet vermeld |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Resourcebestanden van PS3 en PSP | Alle | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Meer details over ondertekende PS3-programma's | Alle | Niet vermeld |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Programma's verpakken voor PS2 en PSX | Alle | Niet vermeld |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Schijf van de PSX via het netwerk | Windows | LGPL-2.1 |

Nog twee programma's draaien op de console. Ook de apps voor Android en iOS hebben ze. Ze zitten in PS Multi Tools zelf, en **PKG's verzenden** stuurt een ervan naar de console als dat voor de installatie nodig is:

| Programma | Maker | Gebruikt voor | Console | Licentie |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Pakketten installeren via GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Pakketten installeren als er geen ander installatieprogramma actief is | PS5 | MIT |

Sommige van deze bestanden verschillen van die in eerdere versies:

| Programma | Wijziging |
| --- | --- |
| `fwpkg` | Op één plek gecorrigeerd. Het origineel laat bij het versleutelen van een pakket het einde van de gecomprimeerde data weg. De versie voor macOS is opnieuw gebouwd voor beide processors en gebruikt de versleutelingsbibliotheek van macOS |
| `pfsfuse` (Windows) | Officiële build van pfsshell uit december 2026. Eerder pasten het programma en de bibliotheek ervan niet bij elkaar |
| `ps3netsrv` | Officiële build 20261110. Voor Macs met een Intel-processor is er alleen een build uit 2019 |
| `pppwn` (Linux) | Officiële build van versie 1.1.0, waarvoor geen andere pakketten nodig zijn |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Gebouwd vanuit de ongewijzigde officiële broncode, zodat ze ook op oudere distributies starten |
| `pkg2zip`, `rcomage` (macOS) | Gebouwd vanuit de officiële broncode voor beide processors. `rcomage` bevat één kleine correctie, omdat het anders niet kan worden gebouwd |

De wijzigingen en het buildscript voor de macOS-programma's staan in de map [Build/macOS/Tools](../../Build/macOS/Tools).

## Programma's voor de verbinding met telefoons en tablets

De pagina [App voor telefoon en tablet](Tools-for-all-consoles.md#app-voor-telefoon-en-tablet) gebruikt deze programma's. Ze maken geen deel uit van PS Multi Tools:

| Programma | Maker | Gebruikt voor | Waar het vandaan komt |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Android-apparaten met een kabel | De pagina downloadt het van Google nadat je akkoord bent gegaan, of gebruikt de versie op je computer |
| [Apple apparaten (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone en iPad op Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone en iPad op Linux | Pakket van je distributie |

## Programma's die je zelf toevoegt

Deze bestanden zijn van Sony of bevatten sleutels. Ze maken geen deel uit van PS Multi Tools. De pagina's vragen erom. Als je de volledige versie 16.2 hebt, vind je de meeste in de map `Tools` daarvan.

| Programma of bestand | Gebruikt voor | Plaats |
| --- | --- | --- |
| `at9tool.exe` | Geluiden converteren naar AT9. Voor het afspelen van AT9 en het converteren naar WAV is het niet nodig | Een willekeurige map, of `Tools/PS5` |
| `prospero-pub-cmd.exe` | Optioneel: PS5-pakketten maken met de publicatietools | Een willekeurige map, of `Tools/PS5` |
| `orbis-pub-cmd.exe` | Optioneel: PS Classics-pakketten maken met de publicatietools | Een willekeurige map |
| Emulators voor PS Classics | PS Classics-pakketten | `Tools/PS4/emus` |
| `lua_include` | PS Classics-pakketten waarvan het Lua-script andere scripts laadt | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF-wrapper, projecten voor de PSX | `Tools` |
| `POPSTARTER.KELF` | Projecten met PS1-games voor de PSX | `Tools` |
| `dkeydb.html` | Discsleutels van PS3-images zoeken | `Tools` |
| `NPXS40169`, `NPXS20102` | Webbrowser installeren op de PS5 | `Tools` |

Op Linux en macOS worden de Windows-programma's via Wine uitgevoerd.

## Bestanden van de volledige release

De volledige release bevat meer bestanden dan een update. Een update behoudt de bestanden die je al hebt. Als zo'n bestand ontbreekt, is alleen de functie die het nodig heeft niet beschikbaar. De pagina van die functie noemt het bestand en de map.

| Bestand in `Tools` | Gebruikt voor | Project |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titels van PS1- en PS2-games | Overgenomen uit versie 16 |
| `libcrypt.txt` | PS Classics-pakketten met Europese PS1-games | Overgenomen uit versie 16 |
| `OPL-Launcher.elf` | Projecten met PS2-games voor de PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | FreeMcBoot installeren op een geheugenkaart | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Instellingen voor PS2-games in PS Classics-pakketten | Overgenomen uit versie 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn voor de PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN voor het USB-station na PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Discs installeren die om nieuwere firmware vragen | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programma's van het systeem

| Systeem | Programma's | Gebruikt voor |
| --- | --- | --- |
| Linux | `xorriso` | Discs branden |
| Linux | `nbd-client`, `fusermount` | Schijf van de PSX |
| Linux | `udisksctl` | Disc-images als stations |
| Linux | `pkexec` | Om administratorrechten vragen |
| FreeBSD | `geom`, `sockstat` | USB-stations, verbindingen van de PS3 |
| FreeBSD | `ffmpeg` of `mpv`, `xorriso`, `pkexec` | Geluid, discs branden, administratorrechten |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Discs, stations, administratorrechten |
| macOS | `codesign` | Handtekening vernieuwen na een update |
| Windows | PowerShell | Disc-images als stations |

## Niet meer meegeleverd

Versie 17 vervangt deze programma's door eigen code: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso en de andere PS3-ISO-tools, maxcso, mCiso, orbis-pub-cmd voor het uitpakken, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (sinds versie 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings en zPBPTool.

Programma's die door geen enkele functie werden gebruikt, zijn ook verwijderd, bijvoorbeeld scetool, psxpackager, psxtract, elf2pbp, unar en klicencebruteforce.
