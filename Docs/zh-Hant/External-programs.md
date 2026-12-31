<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# 外部程式

PS Multi Tools 的大部分功能使用自行撰寫的程式碼。有些功能會啟動其他開發者的程式。這些程式位於與 PS Multi Tools 放在一起的資料夾 `Tools` 中。

## 內附的程式

| 程式 | 作者 | 用途 | 系統 | 授權 |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany 專案 | 關閉以磁碟機形式開啟的 PSX 分割區 | Windows | LGPL-3.0、MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow、evilsperm | PS3 的 CoreOS | 全部 | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | PSX 硬碟上的遊戲 | 全部 | GPL-2.0 |
| IsoPbpConverter | LMAN | 在 ISO 和 PBP 之間轉換 | Windows | 未註明 |
| 用於 PS5 的 make_fself | flatz、LightningMods | 簽署 PS5 程式 | 全部 | 未註明 |
| [pfsshell、pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | PSX 硬碟上的分割區和檔案 | 全部 | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko、lusid1 | PS Vita 的套件 | 全部 | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW、xfangfang | PS4 的 PPPwn | 全部 | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | 讀取 PS1 記憶卡 | 全部 | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2 記憶卡 | 全部 | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra 團隊、aldostools | 與 PS3 共用遊戲備份 | 全部 | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PS Classics 套件中的 PSP 遊戲 | 全部 | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | 解密 PS Vita 內容 | Windows、Linux | 未註明 |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA、kakaroto | PS3 和 PSP 的資源檔 | 全部 | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | 已簽署 PS3 程式的更多詳細資訊 | 全部 | 未註明 |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | 為 PS2 和 PSX 封裝程式 | 全部 | 未註明 |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | 透過網路使用 PSX 的硬碟 | Windows | LGPL-2.1 |

另外還有兩個程式在主機上執行，Android 和 iOS 應用程式也附有這兩個程式。它們內含於 PS Multi Tools，安裝需要時，**PKG 傳送工具** 會將其中一個傳送到主機：

| 程式 | 作者 | 用途 | 主機 | 授權 |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | 透過 GoldHEN 安裝套件 | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | 在沒有其他安裝程式執行時安裝套件 | PS5 | MIT |

其中有些檔案與較早版本中的不同：

| 程式 | 變更 |
| --- | --- |
| `fwpkg` | 修正了一個地方。原版在加密套件時會遺漏壓縮資料的結尾。macOS 版已針對兩種處理器重新建置，並使用 macOS 的加密函式庫 |
| `pfsfuse`（Windows） | pfsshell 在 2026 年 12 月的官方建置版本。先前程式與其函式庫不相符 |
| `ps3netsrv` | 官方建置版本 20261110。搭載 Intel 處理器的 Mac 只有 2019 年的建置版本可用 |
| `pppwn`（Linux） | 官方建置的版本 1.1.0，不需要其他套件 |
| `pkg2zip`、`pspdecrypt`、`rcomage`、`hdl_dump`（Linux） | 由未經變更的官方原始碼建置，因此也能在較舊的發行版上啟動 |
| `pkg2zip`、`rcomage`（macOS） | 由官方原始碼針對兩種處理器建置。`rcomage` 有一處小修正，沒有這項修正就無法建置 |

macOS 程式的變更和建置指令碼位於資料夾 [Build/macOS/Tools](../../Build/macOS/Tools)。

## 用於連接手機和平板電腦的程式

[手機和平板電腦應用程式](Tools-for-all-consoles.md#手機和平板電腦應用程式)頁面使用以下程式。這些程式不包含在 PS Multi Tools 中：

| 程式 | 作者 | 用途 | 來源 |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | 用連接線連接 Android 裝置 | 經您同意後，頁面會從 Google 下載；如果電腦上已有這個程式，則直接使用 |
| [Apple 裝置 (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | 在 Windows 上連接 iPhone 和 iPad | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | 在 Linux 上連接 iPhone 和 iPad | 您發行版的套件 |

## 需要自行加入的程式

這些檔案屬於 Sony 或包含金鑰，不包含在 PS Multi Tools 中。頁面會要求您提供。如果您有完整的版本 16.2，可以在它的資料夾 `Tools` 中找到大部分檔案。

| 程式或檔案 | 用途 | 位置 |
| --- | --- | --- |
| `at9tool.exe` | 將聲音轉換為 AT9。播放 AT9 以及將 AT9 轉換為 WAV 時不需要它 | 任何資料夾，或 `Tools/PS5` |
| `prospero-pub-cmd.exe` | 選用：使用發行工具建立 PS5 套件 | 任何資料夾，或 `Tools/PS5` |
| `orbis-pub-cmd.exe` | 選用：使用發行工具建立 PS Classics 套件 | 任何資料夾 |
| PS Classics 用的模擬器 | PS Classics 套件 | `Tools/PS4/emus` |
| `lua_include` | Lua 指令碼會載入其他指令碼的 PS Classics 套件 | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF 封裝工具、PSX 的專案 | `Tools` |
| `POPSTARTER.KELF` | 含有 PS1 遊戲的 PSX 專案 | `Tools` |
| `dkeydb.html` | 尋找 PS3 映像檔的光碟金鑰 | `Tools` |
| `NPXS40169`, `NPXS20102` | PS5 的網頁瀏覽器安裝工具 | `Tools` |

在 Linux 和 macOS 上，Windows 程式透過 Wine 執行。

## 完整版本的檔案

完整版本包含的檔案比更新多。更新會保留您已有的檔案。缺少這類檔案時，只有需要它的功能無法使用。該功能的頁面會指出檔案和資料夾。

| `Tools` 中的檔案 | 用途 | 專案 |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 和 PS2 遊戲的標題 | 沿用自版本 16 |
| `libcrypt.txt` | 含有歐洲版 PS1 遊戲的 PS Classics 套件 | 沿用自版本 16 |
| `OPL-Launcher.elf` | 含有 PS2 遊戲的 PSX 專案 | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | 將 FreeMcBoot 安裝到記憶卡 | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | PS Classics 套件中 PS2 遊戲的設定 | 沿用自版本 16 |
| `PS4/stage1`, `PS4/stage2` | PS4 的 PPPwn | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn)、[SiSTR0](https://github.com/SiSTR0/PPPwn)，MIT |
| `PS4/goldhen.bin` | 放在 USB 隨身碟上的 GoldHEN，在 PPPwn 之後使用 | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | 安裝要求較新韌體的光碟 | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## 系統的程式

| 系統 | 程式 | 用途 |
| --- | --- | --- |
| Linux | `xorriso` | 燒錄光碟 |
| Linux | `nbd-client`, `fusermount` | PSX 的硬碟 |
| Linux | `udisksctl` | 將光碟映像檔掛載為磁碟機 |
| Linux | `pkexec` | 要求系統管理員權限 |
| FreeBSD | `geom`, `sockstat` | USB 隨身碟、PS3 的連線 |
| FreeBSD | `ffmpeg` 或 `mpv`、`xorriso`、`pkexec` | 聲音、燒錄光碟、系統管理員權限 |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | 光碟、磁碟機、系統管理員權限 |
| macOS | `codesign` | 更新後重新簽署 |
| Windows | PowerShell | 將光碟映像檔掛載為磁碟機 |

## 不再包含的程式

版本 17 以自行撰寫的程式碼取代這些程式：7-Zip、bchunk、binmerge、cos、cue2pops、cue2toc、dd、discore、ESR patcher、ffplay、fix_tar、hexdump、makeps3iso 和其他 PS3 ISO 工具、maxcso、mCiso、用於解壓縮的 orbis-pub-cmd、PAKerUtility、pbppack、pbpunpack、pkg_merge、PS2 pnach converter、ps3dec（從版本 17.1 開始）、ps5_pkg、PSN_get_pkg_info、pup_unpacker、pupunpack、sfo、sngre、stargazer、strings 和 zPBPTool。

沒有任何功能使用的程式也已移除，例如 scetool、psxpackager、psxtract、elf2pbp、unar 和 klicencebruteforce。
