<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

PS1、PS2、PSX（DESR）、PS3、PS4、PS5、PSP 和 PS Vita 的遊戲備份管理工具與工具箱。可在 Windows、Linux、macOS 和 FreeBSD 上執行，也有 Android、iPhone 和 iPad 應用程式。

- 列出您的遊戲備份，並附上封面、詳細資訊和音樂
- 轉換、解壓縮、建立和編輯上述所有主機的檔案
- 連線到主機：套件、payload、FTP、螢幕截圖、記錄、通知、webMAN MOD
- 從官方頁面下載自製程式、payload 和韌體
- 不需要安裝 .NET、編解碼器或命令列程式
- 支援 18 種語言

網站：[psmulti.tools](https://psmulti.tools)

![首頁](../images/home.png)

## 下載

從[發行頁面](https://github.com/SvenGDK/PS-Multi-Tools/releases)下載最新版本。

| 系統 | 需求 |
| --- | --- |
| Windows | Windows 10 或 11，64 位元 |
| Linux | 64 位元電腦，2019 年或之後推出的發行版 |
| macOS | macOS 14 或更新版本，Apple Silicon 或 Intel |
| FreeBSD | FreeBSD 14 或更新版本，並啟用 Linux 相容層 |
| Android | Android 8 或更新版本的手機、摺疊裝置或平板電腦 |
| iPhone 和 iPad | iOS 17、iPadOS 17 或更新版本，一個 Apple 帳號，以及首次安裝時使用的電腦 |

將壓縮檔解壓縮，然後啟動 `PSMultiTools`。在 Linux 和 FreeBSD 上，先執行資料夾 `Installers` 中適用於您系統的指令碼。在 macOS 上，需要在系統設定中允許程式一次。在 Android 上，開啟 `.apk` 檔案並允許安裝。詳見[安裝](Installation.md)。

iPhone 和 iPad 應用程式沒有在 App Store 上架，它的 `.ipa` 檔案也沒有簽章。您必須用自己的 Apple 帳號側載。電腦上的 PS Multi Tools 可以為您完成這項工作：在它的首頁上按 **安裝應用程式**。也可以使用 Sideloadly、AltStore 和 SideStore。使用免費帳號時，您需要每 7 天續簽一次應用程式。[在 iPhone 和 iPad 上安裝](Installation.md#iphone-和-ipad)說明了每個步驟。

如果要在電腦上執行遊戲備份，也可以下載適用於您系統的模擬器壓縮檔。詳見[模擬器](Installation.md#模擬器)。

版本 16 會自行更新到版本 17，並保留您的設定。

## 說明文件

這些指南也有您的語言版本：

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| 頁面 | 內容 |
| --- | --- |
| [安裝](Installation.md) | 系統需求、驅動程式、更新、移除 |
| [開始使用](First-steps.md) | 視窗、開啟檔案、遊戲庫、工作 |
| [連線到主機](Connect-a-console.md) | 服務、連接埠，以及沒有回應時要檢查的項目 |
| [PS1](PS1.md)、[PS2](PS2.md)、[PSX](PSX.md)、[PS3](PS3.md)、[PS4](PS4.md)、[PS5](PS5.md)、[PSP](PSP.md)、[PS Vita](PS-Vita.md) | 各款主機的遊戲庫和工具 |
| [適用於所有主機的工具](Tools-for-all-consoles.md) | 套件、PARAM.SFO、FTP、尋找主機、螢幕截圖、重新命名、燒錄 |
| [Android](Android.md) | 適用於手機、摺疊裝置和平板電腦的應用程式 |
| [iPhone 和 iPad](iOS.md) | 適用於 iPhone、iPhone Duo 和 iPad 的應用程式 |
| [下載](Downloads.md) | 檔案的來源 |
| [設定](Settings.md) | 所有選項 |
| [外部程式](External-programs.md) | PS Multi Tools 會啟動的程式，以及可以自行加入的檔案 |
| [疑難排解](Troubleshooting.md) | 遇到問題時的解決方法 |
| [版本 17 的更新內容](Changes-in-17.md) | 新增和移除的內容 |
| [翻譯](Translations.md) | 支援的語言，以及如何修正翻譯 |
| [建置](Building.md) | 從原始碼建置和發行 |

## 螢幕截圖

| | |
| --- | --- |
| ![PS5 遊戲庫](../images/ps5-library.png) | ![PS3 工具](../images/ps3-tools.png) |
| ![套件資訊](../images/package-information.png) | ![下載](../images/downloads.png) |
| ![摺疊裝置外螢幕上的 Android 應用程式](../images/android-phone.png) | ![摺疊裝置內螢幕上的 Android 應用程式](../images/android-foldable.png) |
| ![iPhone 上的應用程式](../images/ios-phone.png) | ![iPhone Duo 內螢幕上的應用程式](../images/ios-duo.png) |

## 致謝

<!-- credits -->
PS Multi Tools 建立在許多人的成果之上。感謝所有人。

### 內附的程式

| 程式 | 作者 |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller)，用於 PS4 的程式 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany 專案 |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow、evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| 用於 PS5 的 make_fself | flatz、LightningMods |
| [pfsshell、pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender)，用於 PS5 的接收程式 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko、lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW、xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra 團隊、aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA、kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### 軟體函式庫

| 軟體函式庫 | 作者 |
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
| [Lucide 圖示](https://lucide.dev) | Lucide 貢獻者 |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin 和貢獻者 |

### 自行開發功能的參考專案

較早的版本使用了其中大部分的程式。有了這些專案的成果和說明文件，才得以自行開發這些功能。

| 專案 | 作者 | 功能 |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | 手機和平板電腦應用程式 |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen、extramaster | BIN/CUE 轉換工具 |
| [binmerge](https://github.com/putnam/binmerge) | putnam | BIN/CUE 轉換工具 |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13、NRGDEAD | BIN/CUE 轉換工具、PS Classics 套件 |
| [ESR 修補工具](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | ESR 修補工具 |
| [etaHEN](https://github.com/etaHEN/etaHEN)、[ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods、cy33hc | PKG 傳送工具 |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | 手機和平板電腦應用程式 |
| [用於 PS3 的 ISO 工具](https://github.com/bucanero/ps3iso-utils) | bucanero | PS3 ISO 工具 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | PS5 的 HDR 螢幕截圖 |
| [KaKaRoTo 和 cfwprophet 的 PS3 公用程式](https://github.com/omgneeq/ps3utils) | KaKaRoTo、cfwprpht | TAR 修正工具、PS3 韌體解包工具、CoreOS 工具 |
| [maxcso、mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets、sindastra | CSO 轉換工具 |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o、Tustin | 合併分割套件 |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | PS3 ISO 工具 |
| ps3mca-tool | jimmikaelkael | PS2 記憶卡的檔案系統 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | 套件資訊 |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | PUP 解包工具 |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | 套件資訊、獎盃 |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | 螢幕截圖與影片 |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | PKG 傳送工具 |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | 函式庫修補工具 |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | PARAM.SFO 編輯器 |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | 資源檔（RCO） |

PS1、PS2 和 PS Vita 遊戲的封面位於存放庫 [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers)。PS1 和 PS2 的遊戲資料來自 [psxdatacenter.com](https://psxdatacenter.com)。主機的圖示和名稱屬於 Sony Interactive Entertainment。這個專案與 Sony 沒有任何關聯。
<!-- end of credits -->

## AI 抓取、訓練和複製的限制

這個存放庫包含十多年來累積的自訂原始碼，專為 PlayStation 撰寫。與人工智慧使用相關的所有權利，均由存放庫維護者嚴格保留。

- **禁止未經授權的訓練：** 不允許任何第三方將本軟體用作機器學習模型、大型語言模型（LLM）或自動化程式碼合成工具的訓練資料。這項權利專屬於官方存放庫的維護者。
- **禁止未經授權的 AI 代理程式複製：** 嚴禁第三方 AI 代理程式、自動化抓取程式和自主產生程式碼的機器人抓取、索引或複製這個存放庫。只有存放庫維護者明確授權或自行營運的工具，才能進行自動化抓取和複製。
- **強制執行與 AGPLv3 合規：** 任何第三方商業 AI 工具或 LLM 服務，如果被發現提供、產生或建議衍生自這個存放庫或以其訓練而得的程式碼片段，將視為違反 AGPLv3 的衍生著作條款。不遵守上述規定的行為，將視為未經授權散布經修改的 AGPLv3 軟體。

## 發展歷程

- 2010 年底：以「PS3 Multi Tools」之名推出，沒有公開原始碼，僅支援 PS3
- 2011 至 2013 年：支援 PS2 和 PSP
- 2013 至 2015 年：支援 PS Vita
- 2016 年底：停止開發
- 2023 年初：重新開始開發，並支援 PS4 和 PS5。版本 13 是第一個公開原始碼的版本
- 2025 年底至 2026 年初：改用 C# 和 Avalonia，推出第一批 macOS、Linux 和 FreeBSD 版本
- 版本 17：全新使用者介面，大部分外部程式改由自行撰寫的程式碼取代
- 版本 17.1：推出 Android、iPhone 和 iPad 應用程式

版本 15 之前的版本含有失效的連結，不應再使用。

## 授權

PS Multi Tools 是採用 [GNU Affero General Public License 3.0](../../LICENSE) 授權的自由軟體。
PlayStation 和各款主機的名稱是 Sony Interactive Entertainment 的商標。這個專案與 Sony 沒有關聯。
只能用於您自己擁有的軟體。
