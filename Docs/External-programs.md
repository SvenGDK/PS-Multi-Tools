# External programs

Most functions of PS Multi Tools are own code. For some it starts programs of other developers. They are in the folder `Tools` next to the program.

## Included programs

| Program | By | Used for | Systems | License |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany project | Closing partitions of the PSX that are open as a drive | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS of the PS3 | all | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Games on the drive of the PSX | all | GPL-2.0 |
| IsoPbpConverter | LMAN | Converting between ISO and PBP | Windows | Not stated |
| make_fself for PS5 | flatz, LightningMods | Signing programs of the PS5 | all | Not stated |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partitions and files on the drive of the PSX | all | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Packages of the PS Vita | all | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn for the PS4 | all | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Reading PS1 memory cards | all | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2 memory cards | all | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team, aldostools | Sharing backups with the PS3 | all | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PSP games in PS Classics packages | all | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Decrypting content of the PS Vita | Windows, Linux | Not stated |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Resource files of PS3 and PSP | all | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | More details about signed PS3 programs | all | Not stated |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Wrapping programs for PS2 and PSX | all | Not stated |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Drive of the PSX over the network | Windows | LGPL-2.1 |

Two more programs run on the console. The apps for Android and iOS have them, too. They are inside of PS Multi Tools, and the **PKG sender** sends one of them to the console when the installation needs it:

| Program | By | Used for | Console | License |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Installing packages through GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Installing packages when no other installer runs | PS5 | MIT |

Some of these files differ from the ones of earlier versions:

| Program | Change |
| --- | --- |
| `fwpkg` | One place is corrected. The original leaves out the end of its compressed data when it encrypts a package. The version for macOS is built again for both processors and uses the encryption library of macOS |
| `pfsfuse` (Windows) | Official build of pfsshell from December 2026. The program and its library did not fit together before |
| `ps3netsrv` | Official build 20261110. For Macs with an Intel processor there is only a build from 2019 |
| `pppwn` (Linux) | Official build of version 1.1.0, which needs no other packages |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Built from the unchanged official source code, so that they also start on older distributions |
| `pkg2zip`, `rcomage` (macOS) | Built from the official source code for both processors. `rcomage` has one small correction, without which it cannot be built |

The changes and the build script for the macOS programs are in the folder [Build/macOS/Tools](../Build/macOS/Tools).

## Programs for the connection to phones and tablets

The page [App for phone and tablet](Tools-for-all-consoles.md#app-for-phone-and-tablet) uses these programs. They are not part of PS Multi Tools:

| Program | By | Used for | Where it comes from |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Android devices with a cable | The page loads it from Google after you agree, or uses the one on your computer |
| [Apple Devices](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone and iPad on Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone and iPad on Linux | Package of your distribution |

## Programs you add yourself

These files belong to Sony or contain keys. They are not part of PS Multi Tools. The pages ask for them. If you have the complete version 16.2, you find most of them in its folder `Tools`.

| Program or file | Used for | Place |
| --- | --- | --- |
| `at9tool.exe` | Converting sounds to AT9. Playing AT9 and converting it to WAV works without it | Any folder, or `Tools/PS5` |
| `prospero-pub-cmd.exe` | Optional: building PS5 packages with the publishing tools | Any folder, or `Tools/PS5` |
| `orbis-pub-cmd.exe` | Optional: building PS Classics packages with the publishing tools | Any folder |
| Emulators for PS Classics | PS Classics packages | `Tools/PS4/emus` |
| `lua_include` | PS Classics packages whose Lua script loads other scripts | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF wrapper, projects for the PSX | `Tools` |
| `POPSTARTER.KELF` | Projects with PS1 games for the PSX | `Tools` |
| `dkeydb.html` | Finding disc keys of PS3 images | `Tools` |
| `NPXS40169`, `NPXS20102` | Web browser installer for the PS5 | `Tools` |

On Linux and macOS the Windows programs run with Wine.

## Files of the complete release

The complete release contains more files than an update. An update keeps the files you already have. Without such a file only the function that needs it is not available. Its page names the file and the folder.

| File in `Tools` | Used for | Project |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titles of PS1 and PS2 games | Taken over from version 16 |
| `libcrypt.txt` | PS Classics packages with European PS1 games | Taken over from version 16 |
| `OPL-Launcher.elf` | Projects with PS2 games for the PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Installing FreeMcBoot on a memory card | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Settings for PS2 games in PS Classics packages | Taken over from version 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn for the PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN for the USB drive after PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Installing discs that ask for newer firmware | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programs of the system

| System | Programs | Used for |
| --- | --- | --- |
| Linux | `xorriso` | Burning discs |
| Linux | `nbd-client`, `fusermount` | Drive of the PSX |
| Linux | `udisksctl` | Disc images as drives |
| Linux | `pkexec` | Asking for administrator rights |
| FreeBSD | `geom`, `sockstat` | USB drives, connections of the PS3 |
| FreeBSD | `ffmpeg` or `mpv`, `xorriso`, `pkexec` | Sound, burning discs, administrator rights |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Discs, drives, administrator rights |
| macOS | `codesign` | Renewing the signature after an update |
| Windows | PowerShell | Disc images as drives |

## No longer included

Version 17 replaces these programs with own code: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso and the other PS3 ISO tools, maxcso, mCiso, orbis-pub-cmd for extracting, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (since version 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings and zPBPTool.

Programs that no function used are removed as well, for example scetool, psxpackager, psxtract, elf2pbp, unar and klicencebruteforce.
