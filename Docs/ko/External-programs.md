<!-- This guide comes from Translations/Guides/ko.po. Change its texts there, see Docs/Translations.md. -->

# 외부 프로그램

PS Multi Tools의 기능은 대부분 자체 코드로 작동합니다. 일부 기능을 위해 다른 개발자의 프로그램을 실행합니다. 이 프로그램들은 PS Multi Tools와 같은 위치의 `Tools` 폴더에 있습니다.

## 포함된 프로그램

| 프로그램 | 제작자 | 용도 | 운영 체제 | 라이선스 |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany 프로젝트 | 드라이브로 열린 PSX 파티션 닫기 | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | PS3의 CoreOS | 모두 | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | PSX 드라이브의 게임 | 모두 | GPL-2.0 |
| IsoPbpConverter | LMAN | ISO와 PBP 간 변환 | Windows | 명시되지 않음 |
| PS5용 make_fself | flatz, LightningMods | PS5 프로그램 서명 | 모두 | 명시되지 않음 |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | PSX 드라이브의 파티션 및 파일 | 모두 | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | PS Vita 패키지 | 모두 | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PS4용 PPPwn | 모두 | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | PS1 메모리 카드 읽기 | 모두 | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2 메모리 카드 | 모두 | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra 팀, aldostools | PS3와 백업 게임 공유 | 모두 | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PS Classics 패키지의 PSP 게임 | 모두 | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | PS Vita 콘텐츠 복호화 | Windows, Linux | 명시되지 않음 |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | PS3 및 PSP의 리소스 파일 | 모두 | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | 서명된 PS3 프로그램의 추가 정보 | 모두 | 명시되지 않음 |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | PS2 및 PSX용 프로그램 변환 | 모두 | 명시되지 않음 |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | 네트워크를 통한 PSX 드라이브 연결 | Windows | LGPL-2.1 |

다음 두 프로그램은 콘솔에서 실행됩니다. Android 및 iOS용 앱에도 들어 있습니다. PS Multi Tools에 내장되어 있으며, 설치에 필요하면 **PKG 전송**이 둘 중 하나를 콘솔로 보냅니다:

| 프로그램 | 제작자 | 용도 | 콘솔 | 라이선스 |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | GoldHEN을 통한 패키지 설치 | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | 다른 설치 프로그램이 실행 중이 아닐 때 패키지 설치 | PS5 | MIT |

이 파일 중 일부는 이전 버전에 들어 있던 파일과 다릅니다:

| 프로그램 | 변경 내용 |
| --- | --- |
| `fwpkg` | 한 곳을 수정했습니다. 원본은 패키지를 암호화할 때 압축된 데이터의 끝부분을 빠뜨립니다. macOS용 버전은 두 종류의 프로세서용으로 다시 빌드했으며 macOS의 암호화 라이브러리를 사용합니다 |
| `pfsfuse`(Windows) | 2026년 12월에 나온 pfsshell의 공식 빌드입니다. 이전에는 프로그램과 라이브러리가 서로 맞지 않았습니다 |
| `ps3netsrv` | 공식 빌드 20261110입니다. Intel 프로세서를 사용하는 Mac용으로는 2019년 빌드만 있습니다 |
| `pppwn`(Linux) | 다른 패키지가 필요 없는 버전 1.1.0의 공식 빌드입니다 |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump`(Linux) | 오래된 배포판에서도 시작되도록 공식 소스 코드를 바꾸지 않고 직접 빌드했습니다 |
| `pkg2zip`, `rcomage`(macOS) | 공식 소스 코드를 두 종류의 프로세서용으로 빌드했습니다. `rcomage`에는 작은 수정이 하나 있습니다. 이 수정이 없으면 빌드할 수 없습니다 |

macOS용 프로그램의 변경 내용과 빌드 스크립트는 [Build/macOS/Tools](../../Build/macOS/Tools) 폴더에 있습니다.

## 휴대전화 및 태블릿 연결용 프로그램

[휴대전화 및 태블릿용 앱](Tools-for-all-consoles.md#휴대전화-및-태블릿용-앱) 페이지에서는 다음 프로그램을 사용합니다. 이 프로그램은 PS Multi Tools에 포함되어 있지 않습니다:

| 프로그램 | 제작자 | 용도 | 받는 곳 |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | 케이블로 연결한 Android 기기 | 사용자의 동의를 받아 Google에서 다운로드하거나, 컴퓨터에 있는 프로그램을 사용합니다 |
| [Apple Devices(Apple 기기)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | Windows에 연결한 iPhone 및 iPad | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | Linux에 연결한 iPhone 및 iPad | 배포판의 패키지 |

## 직접 추가하는 프로그램

이 파일은 Sony의 소유이거나 키를 포함하고 있어 PS Multi Tools에 들어 있지 않습니다. 파일이 필요하면 도구 페이지에서 요청합니다. 버전 16.2의 전체 릴리스가 있으면 대부분의 파일을 `Tools` 폴더에서 찾을 수 있습니다.

| 프로그램 또는 파일 | 용도 | 위치 |
| --- | --- | --- |
| `at9tool.exe` | 사운드를 AT9로 변환. AT9를 재생하거나 WAV로 변환할 때는 필요하지 않습니다 | 원하는 폴더 또는 `Tools/PS5` |
| `prospero-pub-cmd.exe` | 선택 사항: 퍼블리싱 도구로 PS5 패키지 만들기 | 원하는 폴더 또는 `Tools/PS5` |
| `orbis-pub-cmd.exe` | 선택 사항: 퍼블리싱 도구로 PS Classics 패키지 만들기 | 원하는 폴더 |
| PS Classics용 에뮬레이터 | PS Classics 패키지 | `Tools/PS4/emus` |
| `lua_include` | Lua 스크립트가 다른 스크립트를 불러오는 PS Classics 패키지 | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF 변환, PSX용 프로젝트 | `Tools` |
| `POPSTARTER.KELF` | PSX용 PS1 게임 프로젝트 | `Tools` |
| `dkeydb.html` | PS3 이미지의 디스크 키 찾기 | `Tools` |
| `NPXS40169`, `NPXS20102` | PS5용 웹 브라우저 설치 | `Tools` |

Linux와 macOS에서는 Windows 프로그램을 Wine으로 실행합니다.

## 전체 릴리스의 파일

전체 릴리스에는 업데이트보다 더 많은 파일이 들어 있습니다. 업데이트해도 이미 있는 파일은 유지됩니다. 이런 파일이 없으면 그 파일이 필요한 기능만 사용할 수 없습니다. 필요한 파일과 폴더는 도구 페이지에 표시됩니다.

| `Tools`의 파일 | 용도 | 프로젝트 |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 및 PS2 게임의 제목 | 버전 16에서 가져옴 |
| `libcrypt.txt` | 유럽판 PS1 게임이 들어 있는 PS Classics 패키지 | 버전 16에서 가져옴 |
| `OPL-Launcher.elf` | PSX용 PS2 게임 프로젝트 | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | 메모리 카드에 FreeMcBoot 설치 | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | PS Classics 패키지의 PS2 게임용 설정 | 버전 16에서 가져옴 |
| `PS4/stage1`, `PS4/stage2` | PS4용 PPPwn | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | PPPwn을 실행한 뒤 사용할 USB 드라이브용 GoldHEN | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | 더 높은 펌웨어를 요구하는 디스크 설치 | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## 운영 체제의 프로그램

| 운영 체제 | 프로그램 | 용도 |
| --- | --- | --- |
| Linux | `xorriso` | 디스크 굽기 |
| Linux | `nbd-client`, `fusermount` | PSX 드라이브 |
| Linux | `udisksctl` | 디스크 이미지를 드라이브로 사용 |
| Linux | `pkexec` | 관리자 권한 요청 |
| FreeBSD | `geom`, `sockstat` | USB 드라이브, PS3 연결 |
| FreeBSD | `ffmpeg` 또는 `mpv`, `xorriso`, `pkexec` | 사운드, 디스크 굽기, 관리자 권한 |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | 디스크, 드라이브, 관리자 권한 |
| macOS | `codesign` | 업데이트 후 서명 갱신 |
| Windows | PowerShell | 디스크 이미지를 드라이브로 사용 |

## 더 이상 포함되지 않는 프로그램

버전 17에서는 다음 프로그램을 자체 코드로 대체했습니다: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso 및 다른 PS3 ISO 도구, maxcso, mCiso, 추출용 orbis-pub-cmd, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec(버전 17.1부터), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings, zPBPTool.

어떤 기능에서도 사용하지 않던 프로그램도 제거했습니다(예: scetool, psxpackager, psxtract, elf2pbp, unar, klicencebruteforce).
