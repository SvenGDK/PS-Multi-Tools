<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

适用于 PS1、PS2、PSX（DESR）、PS3、PS4、PS5、PSP 和 PS Vita 的游戏备份管理器和工具箱。可在 Windows、Linux、macOS 和 FreeBSD 上运行，也有适用于 Android、iPhone 和 iPad 的应用。

- 列出您的游戏备份，并附带封面、详细信息和音乐
- 转换、提取、构建和编辑所有这些主机的文件
- 连接您的主机：软件包、payload、FTP、截图、日志、通知、webMAN MOD
- 从官方页面下载自制程序、payload 和固件
- 无需安装 .NET、编解码器或命令行程序
- 支持 18 种语言

网站：[psmulti.tools](https://psmulti.tools)

![主页](../images/home.png)

## 下载

从 [发布页面](https://github.com/SvenGDK/PS-Multi-Tools/releases) 获取最新版本。

| 系统 | 要求 |
| --- | --- |
| Windows | Windows 10 或 11，64 位 |
| Linux | 64 位电脑，2019 年或更新的发行版 |
| macOS | macOS 14 或更高版本，Apple Silicon 或 Intel |
| FreeBSD | FreeBSD 14 或更高版本，并启用 Linux 兼容层 |
| Android | Android 8 或更高版本的手机、折叠屏设备或平板电脑 |
| iPhone 和 iPad | iOS 17、iPadOS 17 或更高版本，一个 Apple 账户，首次安装时还需要一台电脑 |

将压缩包解压，然后启动 `PSMultiTools`。在 Linux 和 FreeBSD 上，先运行文件夹 `Installers` 中适用于您系统的脚本。在 macOS 上，需要在系统设置中允许此程序一次。在 Android 上，打开 `.apk` 文件并允许安装。详见 [安装](Installation.md)。

iPhone 和 iPad 应用未在 App Store 上架，其 `.ipa` 文件也没有签名。您需要用自己的 Apple 账户侧载该应用。电脑上的 PS Multi Tools 可以为您完成：在其主页上点击 **安装应用**。也可以使用 Sideloadly、AltStore 和 SideStore。使用免费账户时，您需要每 7 天续签一次应用。[在 iPhone 和 iPad 上安装](Installation.md#iphone-和-ipad) 说明了每个步骤。

要在电脑上运行游戏备份，还可以下载适用于您系统的模拟器压缩包。详见 [模拟器](Installation.md#模拟器)。

版本 16 会自动更新到版本 17，并保留您的设置。

## 文档

文档还提供以下语言版本：

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| 页面 | 内容 |
| --- | --- |
| [安装](Installation.md) | 系统要求、驱动程序、更新、卸载 |
| [入门](First-steps.md) | 窗口、打开文件、游戏库、任务 |
| [连接主机](Connect-a-console.md) | 服务、端口，以及主机没有响应时的检查方法 |
| [PS1](PS1.md)、[PS2](PS2.md)、[PSX](PSX.md)、[PS3](PS3.md)、[PS4](PS4.md)、[PS5](PS5.md)、[PSP](PSP.md)、[PS Vita](PS-Vita.md) | 每款主机的游戏库和工具 |
| [通用工具](Tools-for-all-consoles.md) | 软件包、PARAM.SFO、FTP、查找主机、截图、重命名、刻录 |
| [Android](Android.md) | 适用于手机、折叠屏设备和平板电脑的应用 |
| [iPhone 和 iPad](iOS.md) | 适用于 iPhone、iPhone Duo 和 iPad 的应用 |
| [下载](Downloads.md) | 文件的来源 |
| [设置](Settings.md) | 所有选项 |
| [外部程序](External-programs.md) | PS Multi Tools 会启动的程序，以及您可以添加的文件 |
| [故障排除](Troubleshooting.md) | 遇到问题时的解决方法 |
| [版本 17 的更新内容](Changes-in-17.md) | 新增和移除的内容 |
| [翻译](Translations.md) | 支持的语言，以及如何更正翻译 |
| [构建](Building.md) | 从源代码构建和发布 |

## 截图

| | |
| --- | --- |
| ![PS5 游戏库](../images/ps5-library.png) | ![PS3 工具](../images/ps3-tools.png) |
| ![软件包信息](../images/package-information.png) | ![下载](../images/downloads.png) |
| ![折叠屏设备外屏上的 Android 应用](../images/android-phone.png) | ![折叠屏设备内屏上的 Android 应用](../images/android-foldable.png) |
| ![iPhone 上的应用](../images/ios-phone.png) | ![iPhone Duo 内屏上的应用](../images/ios-duo.png) |

## 致谢

<!-- credits -->
PS Multi Tools 建立在许多人的工作成果之上，在此致谢。

### 附带的程序

| 程序 | 作者 |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller)，用于 PS4 的程序 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany 项目 |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow、evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| 用于 PS5 的 make_fself | flatz、LightningMods |
| [pfsshell、pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender)，用于 PS5 的接收程序 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko、lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW、xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra 团队、aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA、kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### 软件库

| 软件库 | 作者 |
| --- | --- |
| [AndroidX、Jetpack Compose](https://developer.android.com/jetpack/androidx) | The Android Open Source Project |
| [Apache Commons Compress](https://commons.apache.org/proper/commons-compress/) | The Apache Software Foundation |
| [Avalonia、AvaloniaEdit](https://github.com/AvaloniaUI/Avalonia) | AvaloniaUI |
| [BCnEncoder.NET](https://github.com/Nominom/BCnEncoder.NET) | Nominom |
| [CommunityToolkit.Mvvm](https://github.com/CommunityToolkit/dotnet) | .NET Foundation |
| [DiscUtils](https://github.com/LTRData/DiscUtils) | LTRData |
| [FluentFTP](https://github.com/robinrodricks/FluentFTP) | Robin Rodricks |
| [HtmlAgilityPack](https://github.com/zzzprojects/html-agility-pack) | ZZZ Projects |
| [Kotlin](https://kotlinlang.org) | JetBrains |
| [LibAtrac9](https://github.com/Thealexbarney/LibAtrac9) | Alex Barney |
| [LibOrbisPkg](https://github.com/OpenOrbis/LibOrbisPkg) | maxton、OpenOrbis |
| [LibProsperoPKG](https://github.com/SvenGDK/LibProsperoPKG) | SvenGDK |
| [LibVLCSharp、VLC](https://code.videolan.org/videolan/LibVLCSharp) | VideoLAN |
| [Lucide 图标](https://lucide.dev) | Lucide 贡献者 |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin 及其他贡献者 |

### 自有功能的参考项目

早期版本使用过其中的大多数程序。正是这些项目的成果和文档，让 PS Multi Tools 得以实现自有功能。

| 项目 | 作者 | 功能 |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | 手机和平板电脑应用 |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen、extramaster | BIN/CUE 转换 |
| [binmerge](https://github.com/putnam/binmerge) | putnam | BIN/CUE 转换 |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13、NRGDEAD | BIN/CUE 转换、PS Classics 软件包 |
| [ESR 补丁](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | ESR 补丁 |
| [etaHEN](https://github.com/etaHEN/etaHEN)、[ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods、cy33hc | 发送 PKG |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | 手机和平板电脑应用 |
| [用于 PS3 的 ISO 工具](https://github.com/bucanero/ps3iso-utils) | bucanero | PS3 ISO 工具 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | PS5 的 HDR 截图 |
| [KaKaRoTo 和 cfwprophet 的 PS3 实用工具](https://github.com/omgneeq/ps3utils) | KaKaRoTo、cfwprpht | TAR 修复、PS3 固件解包、CoreOS 工具 |
| [maxcso、mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets、sindastra | CSO 转换 |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o、Tustin | 合并分卷软件包 |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | PS3 ISO 工具 |
| ps3mca-tool | jimmikaelkael | PS2 记忆卡的文件系统 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | 软件包信息 |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | PUP 解包 |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | 软件包信息、奖杯 |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | 截图和视频 |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | 发送 PKG |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | 修补库文件 |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | PARAM.SFO 编辑器 |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | 资源文件（RCO） |

PS1、PS2 和 PS Vita 游戏的封面存放在仓库 [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers) 中。PS1 和 PS2 游戏的数据来自 [psxdatacenter.com](https://psxdatacenter.com)。主机的图标和名称归索尼互动娱乐（Sony Interactive Entertainment）所有。本项目与索尼没有任何关联。
<!-- end of credits -->

## 对 AI 抓取、训练和克隆的限制

此仓库包含十多年来积累的、与 PlayStation 相关的专用定制源代码。有关人工智能使用的所有权利均由仓库维护者严格保留。

- **禁止未经授权的训练：** 不允许任何第三方将本软件用作机器学习模型、大语言模型（LLM）或自动代码合成工具的训练数据。此权利仅由官方仓库维护者保留。
- **禁止未经授权的 AI 代理克隆：** 严禁第三方 AI 代理、自动抓取程序和自主代码生成机器人抓取、索引或克隆此仓库。只有仓库维护者明确授权或自行运行的工具，才可以自动抓取和克隆。
- **执行与 AGPLv3 合规性：** 任何第三方商业 AI 工具或 LLM 服务，如果被发现提供、生成或建议源自此仓库或以此仓库训练得出的代码片段，将被视为违反 AGPLv3 的衍生作品条款。不遵守上述规定的行为将被视为未经许可分发经修改的 AGPLv3 软件。

## 历史

- 2010 年末：以“PS3 Multi Tools”之名起步，没有公开源代码，仅支持 PS3
- 2011 年至 2013 年：支持 PS2 和 PSP
- 2013 年至 2015 年：支持 PS Vita
- 2016 年末：停止开发
- 2023 年初：重新启动开发，支持 PS4 和 PS5。版本 13 是第一个公开源代码的版本
- 2025 年末至 2026 年初：改用 C# 和 Avalonia，推出首批 macOS、Linux 和 FreeBSD 版本
- 版本 17：全新用户界面，大多数外部程序已由自有代码取代
- 版本 17.1：推出 Android、iPhone 和 iPad 应用

版本 15 之前的版本含有失效的链接，不应再使用。

## 许可证

PS Multi Tools 是自由软件，采用 [GNU Affero General Public License 3.0](../../LICENSE) 许可证。
PlayStation 和各款主机的名称是索尼互动娱乐（Sony Interactive Entertainment）的商标。本项目与索尼没有任何关联。
只能将其用于您自己拥有的软件。
