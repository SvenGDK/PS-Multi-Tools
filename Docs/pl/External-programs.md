<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Programy zewnętrzne

Większość funkcji PS Multi Tools to własny kod. Niektóre uruchamiają programy innych deweloperów. Są one w folderze `Tools` obok programu.

## Dołączone programy

| Program | Autor | Zastosowanie | Systemy | Licencja |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Projekt Dokany | Zamykanie partycji PSX otwartych jako dysk | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS z PS3 | Wszystkie | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Gry na dysku PSX | Wszystkie | GPL-2.0 |
| IsoPbpConverter | LMAN | Konwersja między ISO a PBP | Windows | Nie podano |
| make_fself dla PS5 | flatz, LightningMods | Podpisywanie programów PS5 | Wszystkie | Nie podano |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partycje i pliki na dysku PSX | Wszystkie | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Pakiety PS Vita | Wszystkie | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn dla PS4 | Wszystkie | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Odczytywanie kart pamięci PS1 | Wszystkie | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | Karty pamięci PS2 | Wszystkie | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Zespół Cobra, aldostools | Udostępnianie kopii gier dla PS3 | Wszystkie | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | Gry PSP w pakietach PS Classics | Wszystkie | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Odszyfrowywanie danych PS Vita | Windows, Linux | Nie podano |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Pliki zasobów PS3 i PSP | Wszystkie | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Więcej szczegółów o podpisanych programach PS3 | Wszystkie | Nie podano |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Pakowanie programów PS2 i PSX do KELF | Wszystkie | Nie podano |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Dysk PSX przez sieć | Windows | LGPL-2.1 |

Dwa kolejne programy działają na konsoli. Mają je też aplikacje na Androida i iOS. Są wbudowane w PS Multi Tools, a **Wysyłanie PKG** wysyła jeden z nich na konsolę, gdy wymaga tego instalacja:

| Program | Autor | Zastosowanie | Konsola | Licencja |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Instalowanie pakietów przez GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Instalowanie pakietów, gdy nie działa żaden inny instalator | PS5 | MIT |

Niektóre z tych plików różnią się od plików z wcześniejszych wersji:

| Program | Zmiana |
| --- | --- |
| `fwpkg` | Jedno miejsce jest poprawione. Oryginał pomija koniec skompresowanych danych, gdy szyfruje pakiet. Wersja dla macOS jest skompilowana od nowa dla obu procesorów i używa biblioteki szyfrującej systemu macOS |
| `pfsfuse` (Windows) | Oficjalna kompilacja pfsshell z grudnia 2026 roku. Wcześniej program i jego biblioteka nie pasowały do siebie |
| `ps3netsrv` | Oficjalna kompilacja 20261110. Dla Maców z procesorem Intel istnieje tylko kompilacja z 2019 roku |
| `pppwn` (Linux) | Oficjalna kompilacja wersji 1.1.0, która nie potrzebuje innych pakietów |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Skompilowane z niezmienionego oficjalnego kodu źródłowego, aby uruchamiały się też w starszych dystrybucjach |
| `pkg2zip`, `rcomage` (macOS) | Skompilowane z oficjalnego kodu źródłowego dla obu procesorów. `rcomage` ma jedną małą poprawkę, bez której nie da się go skompilować |

Zmiany i skrypt kompilacji programów dla macOS są w folderze [Build/macOS/Tools](../../Build/macOS/Tools).

## Programy do połączenia z telefonami i tabletami

Strona [Aplikacja na telefon i tablet](Tools-for-all-consoles.md#aplikacja-na-telefon-i-tablet) używa tych programów. Nie są one częścią PS Multi Tools:

| Program | Autor | Zastosowanie | Skąd pochodzi |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Urządzenia z Androidem podłączone kablem | Strona pobiera go od Google za twoją zgodą lub używa programu, który jest już na twoim komputerze |
| [Urządzenia Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone i iPad w systemie Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone i iPad w systemie Linux | Pakiet twojej dystrybucji |

## Programy, które dodajesz samodzielnie

Te pliki należą do Sony lub zawierają klucze. Nie są częścią PS Multi Tools. Strony programu o nie proszą. Jeśli masz pełną wersję 16.2, większość z nich znajdziesz w jej folderze `Tools`.

| Program lub plik | Zastosowanie | Miejsce |
| --- | --- | --- |
| `at9tool.exe` | Konwersja dźwięków na AT9. Odtwarzanie AT9 i konwersja na WAV działają bez niego | Dowolny folder lub `Tools/PS5` |
| `prospero-pub-cmd.exe` | Opcjonalnie: budowanie pakietów PS5 za pomocą narzędzi do publikowania | Dowolny folder lub `Tools/PS5` |
| `orbis-pub-cmd.exe` | Opcjonalnie: tworzenie pakietów PS Classics za pomocą narzędzi do publikowania | Dowolny folder |
| Emulatory dla PS Classics | Pakiety PS Classics | `Tools/PS4/emus` |
| `lua_include` | Pakiety PS Classics, których skrypt Lua wczytuje inne skrypty | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Pakowanie do KELF, projekty dla PSX | `Tools` |
| `POPSTARTER.KELF` | Projekty z grami PS1 dla PSX | `Tools` |
| `dkeydb.html` | Wyszukiwanie kluczy płyt dla obrazów PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | Instalator przeglądarki dla PS5 | `Tools` |

W systemach Linux i macOS programy Windows działają przez Wine.

## Pliki pełnego wydania

Pełne wydanie zawiera więcej plików niż aktualizacja. Aktualizacja zachowuje pliki, które już masz. Bez takiego pliku niedostępna jest tylko funkcja, która go potrzebuje. Jej strona podaje nazwę pliku i folder.

| Plik w `Tools` | Zastosowanie | Projekt |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Tytuły gier PS1 i PS2 | Przejęte z wersji 16 |
| `libcrypt.txt` | Pakiety PS Classics z europejskimi grami PS1 | Przejęte z wersji 16 |
| `OPL-Launcher.elf` | Projekty z grami PS2 dla PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Instalowanie FreeMcBoot na karcie pamięci | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Ustawienia dla gier PS2 w pakietach PS Classics | Przejęte z wersji 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn dla PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN na dysk USB, do wczytania po PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Instalowanie płyt, które wymagają nowszego firmware'u | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programy systemowe

| System | Programy | Zastosowanie |
| --- | --- | --- |
| Linux | `xorriso` | Nagrywanie płyt |
| Linux | `nbd-client`, `fusermount` | Dysk PSX |
| Linux | `udisksctl` | Obrazy płyt jako napędy |
| Linux | `pkexec` | Prośba o uprawnienia administratora |
| FreeBSD | `geom`, `sockstat` | Dyski USB, połączenia PS3 |
| FreeBSD | `ffmpeg` lub `mpv`, `xorriso`, `pkexec` | Dźwięk, nagrywanie płyt, uprawnienia administratora |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Płyty, dyski, uprawnienia administratora |
| macOS | `codesign` | Odnawianie podpisu po aktualizacji |
| Windows | PowerShell | Obrazy płyt jako napędy |

## Programy, które nie są już dołączone

Wersja 17 zastępuje te programy własnym kodem: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso i pozostałe narzędzia ISO dla PS3, maxcso, mCiso, orbis-pub-cmd do wypakowywania, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (od wersji 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings i zPBPTool.

Usunięte zostały też programy, których nie używała żadna funkcja, na przykład scetool, psxpackager, psxtract, elf2pbp, unar i klicencebruteforce.
