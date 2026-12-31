<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# 外部程序

PS Multi Tools 的大多数功能由自有代码实现。对于部分功能，它会启动其他开发者的程序。这些程序位于 PS Multi Tools 旁边的文件夹 `Tools` 中。

## 附带的程序

| 程序 | 作者 | 用途 | 系统 | 许可证 |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany 项目 | 关闭作为驱动器打开的 PSX 分区 | Windows | LGPL-3.0、MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow、evilsperm | PS3 的 CoreOS | 全部 | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | PSX 硬盘上的游戏 | 全部 | GPL-2.0 |
| IsoPbpConverter | LMAN | 在 ISO 和 PBP 之间转换 | Windows | 未说明 |
| 用于 PS5 的 make_fself | flatz、LightningMods | 为 PS5 程序签名 | 全部 | 未说明 |
| [pfsshell、pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | PSX 硬盘上的分区和文件 | 全部 | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko、lusid1 | PS Vita 软件包 | 全部 | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW、xfangfang | 用于 PS4 的 PPPwn | 全部 | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | 读取 PS1 记忆卡 | 全部 | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2 记忆卡 | 全部 | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra 团队、aldostools | 与 PS3 共享游戏备份 | 全部 | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PS Classics 软件包中的 PSP 游戏 | 全部 | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | 解密 PS Vita 内容 | Windows、Linux | 未说明 |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA、kakaroto | PS3 和 PSP 的资源文件 | 全部 | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | 已签名 PS3 程序的更多详细信息 | 全部 | 未说明 |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | 为 PS2 和 PSX 封装程序 | 全部 | 未说明 |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | 通过网络访问 PSX 的硬盘 | Windows | LGPL-2.1 |

另有两个程序在主机上运行，Android 和 iOS 应用也包含它们。这两个程序内置于 PS Multi Tools 中。安装需要时，工具 **发送 PKG** 会将其中一个发送到主机：

| 程序 | 作者 | 用途 | 主机 | 许可证 |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | 通过 GoldHEN 安装软件包 | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | 在没有其他安装程序运行时安装软件包 | PS5 | MIT |

其中部分文件与早期版本中的不同：

| 程序 | 改动 |
| --- | --- |
| `fwpkg` | 修正了一处问题。原版在加密软件包时会遗漏压缩数据的末尾部分。macOS 版已为两种处理器重新构建，并使用 macOS 的加密库 |
| `pfsfuse`（Windows） | 2026 年 12 月的 pfsshell 官方构建版本。之前程序与其库不匹配 |
| `ps3netsrv` | 官方构建版本 20261110。对于搭载 Intel 处理器的 Mac，只有 2019 年的构建版本 |
| `pppwn`（Linux） | 版本 1.1.0 的官方构建版本，不需要其他软件包 |
| `pkg2zip`、`pspdecrypt`、`rcomage`、`hdl_dump`（Linux） | 由未经修改的官方源代码构建，因此也能在较旧的发行版上启动 |
| `pkg2zip`、`rcomage`（macOS） | 由官方源代码为两种处理器构建。`rcomage` 有一处小修正，否则无法构建 |

macOS 程序的改动和构建脚本位于文件夹 [Build/macOS/Tools](../../Build/macOS/Tools) 中。

## 用于连接手机和平板电脑的程序

[手机和平板电脑应用](Tools-for-all-consoles.md#手机和平板电脑应用) 页面使用以下程序。PS Multi Tools 不附带这些程序：

| 程序 | 作者 | 用途 | 来源 |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | 用数据线连接 Android 设备 | 经您同意后，页面会从 Google 下载；如果电脑上已有，则直接使用 |
| [Apple 设备 (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | 在 Windows 上连接 iPhone 和 iPad | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | 在 Linux 上连接 iPhone 和 iPad | 您发行版的软件包 |

## 需要自行添加的程序

这些文件属于索尼或包含密钥，PS Multi Tools 不附带。需要时，页面会要求您提供。如果您有完整的版本 16.2，可以在其文件夹 `Tools` 中找到其中的大多数文件。

| 程序或文件 | 用途 | 位置 |
| --- | --- | --- |
| `at9tool.exe` | 将音频转换为 AT9。播放 AT9 以及将其转换为 WAV 不需要它 | 任意文件夹，或 `Tools/PS5` |
| `prospero-pub-cmd.exe` | 可选：用发布工具构建 PS5 软件包 | 任意文件夹，或 `Tools/PS5` |
| `orbis-pub-cmd.exe` | 可选：用发布工具构建 PS Classics 软件包 | 任意文件夹 |
| 用于 PS Classics 的模拟器 | PS Classics 软件包 | `Tools/PS4/emus` |
| `lua_include` | Lua 脚本会加载其他脚本的 PS Classics 软件包 | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF 封装、PSX 项目 | `Tools` |
| `POPSTARTER.KELF` | 包含 PS1 游戏的 PSX 项目 | `Tools` |
| `dkeydb.html` | 查找 PS3 映像的光盘密钥 | `Tools` |
| `NPXS40169`, `NPXS20102` | 为 PS5 安装网页浏览器 | `Tools` |

在 Linux 和 macOS 上，Windows 程序通过 Wine 运行。

## 完整版中的文件

完整版包含的文件比更新多。更新会保留您已有的文件。缺少某个文件时，只有需要该文件的功能不可用。相应页面会显示文件名和应放入的文件夹。

| `Tools` 中的文件 | 用途 | 项目 |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 和 PS2 游戏的标题 | 沿用自版本 16 |
| `libcrypt.txt` | 包含欧版 PS1 游戏的 PS Classics 软件包 | 沿用自版本 16 |
| `OPL-Launcher.elf` | 包含 PS2 游戏的 PSX 项目 | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | 在记忆卡上安装 FreeMcBoot | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | PS Classics 软件包中 PS2 游戏的设置 | 沿用自版本 16 |
| `PS4/stage1`, `PS4/stage2` | 用于 PS4 的 PPPwn | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn)、[SiSTR0](https://github.com/SiSTR0/PPPwn)，MIT |
| `PS4/goldhen.bin` | PPPwn 完成后从 U 盘加载的 GoldHEN | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | 安装要求更高固件的光盘 | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## 系统程序

| 系统 | 程序 | 用途 |
| --- | --- | --- |
| Linux | `xorriso` | 刻录光盘 |
| Linux | `nbd-client`, `fusermount` | PSX 的硬盘 |
| Linux | `udisksctl` | 将光盘映像挂载为驱动器 |
| Linux | `pkexec` | 请求管理员权限 |
| FreeBSD | `geom`, `sockstat` | U 盘、PS3 的连接 |
| FreeBSD | `ffmpeg` 或 `mpv`、`xorriso`、`pkexec` | 声音、刻录光盘、管理员权限 |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | 光盘、驱动器、管理员权限 |
| macOS | `codesign` | 更新后重新签名 |
| Windows | PowerShell | 将光盘映像挂载为驱动器 |

## 不再附带的程序

版本 17 用自有代码取代了以下程序：7-Zip、bchunk、binmerge、cos、cue2pops、cue2toc、dd、discore、ESR patcher、ffplay、fix_tar、hexdump、makeps3iso 和其他 PS3 ISO 工具、maxcso、mCiso、用于提取的 orbis-pub-cmd、PAKerUtility、pbppack、pbpunpack、pkg_merge、PS2 pnach converter、ps3dec（自版本 17.1 起）、ps5_pkg、PSN_get_pkg_info、pup_unpacker、pupunpack、sfo、sngre、stargazer、strings 和 zPBPTool。

没有任何功能使用的程序也已移除，例如 scetool、psxpackager、psxtract、elf2pbp、unar 和 klicencebruteforce。
