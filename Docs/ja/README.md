<!-- This guide comes from Translations/Guides/ja.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

PS1、PS2、PSX（DESR）、PS3、PS4、PS5、PSP、PS Vita用のバックアップマネージャー兼ツールボックスです。Windows、Linux、macOS、FreeBSDで動作します。Android、iPhone、iPad用のアプリもあります。

- バックアップゲームを、カバー画像、詳細、音楽付きで一覧表示
- これらすべての機種のファイルを変換、展開、作成、編集
- 本体との連携: パッケージ、ペイロード、FTP、スクリーンショット、ログ、通知、webMAN MOD
- 自作ソフト、ペイロード、ファームウェアを公式ページからダウンロード
- .NET、コーデック、コマンドラインプログラムのインストールは不要
- 18の言語に対応

Webサイト: [psmulti.tools](https://psmulti.tools)

![「ホーム」ページ](../images/home.png)

## ダウンロード

最新バージョンは[リリースページ](https://github.com/SvenGDK/PS-Multi-Tools/releases)からダウンロードできます。

| OS | 動作環境 |
| --- | --- |
| Windows | Windows 10または11、64ビット |
| Linux | 64ビットPC、2019年以降のディストリビューション |
| macOS | macOS 14以降、AppleシリコンまたはIntel |
| FreeBSD | FreeBSD 14以降、Linux互換レイヤーを使用 |
| Android | Android 8以降のスマートフォン、折りたたみ端末、タブレット |
| iPhoneとiPad | iOS 17以降またはiPadOS 17以降、Apple Account、初回インストール用のパソコン |

アーカイブを展開し、`PSMultiTools`を起動します。LinuxとFreeBSDでは、先に`Installers`フォルダーにあるお使いのOS用のスクリプトを実行してください。macOSでは、システム設定でプログラムを一度だけ許可する必要があります。Androidでは、`.apk`ファイルを開いてインストールを許可します。詳しくは[インストール](Installation.md)を参照してください。

iPhoneとiPad用のアプリはApp Storeにはなく、`.ipa`ファイルには署名がありません。自分のApple Accountを使って、サイドロードする必要があります。この作業は、パソコンのPS Multi Toolsが代わりに行います。ホームで**アプリをインストール**を押してください。Sideloadly、AltStore、SideStoreも使えます。無料のアカウントでは、7日ごとにアプリを更新します。すべての手順は、[iPhoneとiPadへのインストール](Installation.md#iphoneとipad)で説明しています。

パソコンでバックアップゲームをプレイする場合は、お使いのOS用のエミュレーターが入ったアーカイブもダウンロードできます。[エミュレーター](Installation.md#エミュレーター)を参照してください。

バージョン16は、プログラム自体のアップデート機能でバージョン17にアップデートできます。設定はそのまま残ります。

## ドキュメント

ガイドは次の言語で読むことができます:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| ページ | 内容 |
| --- | --- |
| [インストール](Installation.md) | 動作環境、ドライバー、アップデート、アンインストール |
| [基本の使い方](First-steps.md) | ウィンドウ、ファイルの開き方、ライブラリ、処理 |
| [本体に接続する](Connect-a-console.md) | サービス、ポート、応答がないときの確認項目 |
| [PS1](PS1.md)、[PS2](PS2.md)、[PSX](PSX.md)、[PS3](PS3.md)、[PS4](PS4.md)、[PS5](PS5.md)、[PSP](PSP.md)、[PS Vita](PS-Vita.md) | 各機種のライブラリとツール |
| [全機種共通のツール](Tools-for-all-consoles.md) | パッケージ、PARAM.SFO、FTP、本体の検索、スクリーンショット、名前の変更、ディスクへの書き込み |
| [Android](Android.md) | スマートフォン、折りたたみ端末、タブレット用のアプリ |
| [iPhoneとiPad](iOS.md) | iPhone、iPhone Duo、iPad用のアプリ |
| [ダウンロード](Downloads.md) | ファイルの入手元 |
| [設定](Settings.md) | すべての設定項目 |
| [外部プログラム](External-programs.md) | PS Multi Toolsが起動するプログラムと、追加できるファイル |
| [トラブルシューティング](Troubleshooting.md) | うまく動作しないときの対処方法 |
| [バージョン17の変更点](Changes-in-17.md) | 新機能と廃止した機能 |
| [翻訳](Translations.md) | 対応言語と翻訳の修正方法 |
| [ビルド](Building.md) | ソースコードからのビルドとリリース |

## スクリーンショット

| | |
| --- | --- |
| ![PS5ライブラリ](../images/ps5-library.png) | ![PS3のツール](../images/ps3-tools.png) |
| ![パッケージ情報](../images/package-information.png) | ![ダウンロード](../images/downloads.png) |
| ![折りたたみ端末の外側ディスプレイに表示したAndroidアプリ](../images/android-phone.png) | ![折りたたみ端末の内側ディスプレイに表示したAndroidアプリ](../images/android-foldable.png) |
| ![iPhoneに表示したアプリ](../images/ios-phone.png) | ![iPhone Duoの内側ディスプレイに表示したアプリ](../images/ios-duo.png) |

## クレジット

<!-- credits -->
PS Multi Toolsは、多くの方々の成果の上に成り立っています。ありがとうございます。

### 同梱プログラム

| プログラム | 作者 |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller)（PS4用のプログラム） | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokanyプロジェクト |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow、evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself（PS5用） | flatz、LightningMods |
| [pfsshell、pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender)（PS5用のレシーバー） | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko、lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW、xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team、aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA、kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### ソフトウェアライブラリ

| ソフトウェアライブラリ | 作者 |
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
| [Lucideアイコン](https://lucide.dev) | Lucideのコントリビューター |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collinとコントリビューター |

### 独自機能の参考にしたプログラム

以前のバージョンでは、これらのプログラムのほとんどを使っていました。独自の機能を実現できたのは、これらのプログラムの成果とドキュメントのおかげです。

| プロジェクト | 作者 | 機能 |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | スマートフォン・タブレット用アプリ |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen、extramaster | BIN/CUE変換 |
| [binmerge](https://github.com/putnam/binmerge) | putnam | BIN/CUE変換 |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13、NRGDEAD | BIN/CUE変換、PS Classicsパッケージ |
| [ESRパッチ](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | ESRパッチ |
| [etaHEN](https://github.com/etaHEN/etaHEN)、[ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods、cy33hc | PKG送信 |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | スマートフォン・タブレット用アプリ |
| [PS3用ISOツール](https://github.com/bucanero/ps3iso-utils) | bucanero | PS3 ISOツール |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | PS5のHDRスクリーンショット |
| [KaKaRoToとcfwprophetのPS3ユーティリティ](https://github.com/omgneeq/ps3utils) | KaKaRoTo、cfwprpht | TAR修正、PS3ファームウェア展開、CoreOSツール |
| [maxcso、mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets、sindastra | CSO変換 |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o、Tustin | 分割パッケージを結合 |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | PS3 ISOツール |
| ps3mca-tool | jimmikaelkael | PS2メモリーカードのファイルシステム |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | パッケージ情報 |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | PUP展開 |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | パッケージ情報、トロフィー |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | スクリーンショットと動画 |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | PKG送信 |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | ライブラリパッチ |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | PARAM.SFOエディター |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | リソースファイル（RCO） |

PS1、PS2、PS Vitaのゲームのカバー画像は、リポジトリ[PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers)にあります。PS1とPS2のゲームデータは、[psxdatacenter.com](https://psxdatacenter.com)から取得しています。本体のアイコンと名称の権利は、ソニー・インタラクティブエンタテインメントに帰属します。このプロジェクトはソニーとは関係ありません。
<!-- end of credits -->

## AIによるスクレイピング、学習、クローンの制限

このリポジトリには、十年以上にわたって開発してきた、PlayStation関連の独自のソースコードが含まれています。人工知能での利用に関するすべての権利は、リポジトリのメンテナーが厳格に留保します。

- **無断学習の禁止:** 第三者が、このソフトウェアを機械学習モデル、大規模言語モデル（LLM）、自動コード生成ツールの学習データとして使用することは許可しません。この権利は、公式リポジトリのメンテナーだけが有します。
- **エージェントによる無断クローンの禁止:** 第三者のAIエージェント、自動スクレイパー、自律型コード生成ボットが、このリポジトリをスクレイピング、インデックス化、クローンすることを固く禁じます。自動化されたスクレイピングとクローンは、リポジトリのメンテナーが明示的に許可したツール、またはメンテナー自身が運用するツールにのみ認められます。
- **権利行使とAGPLv3の遵守:** 第三者の商用AIツールまたはLLMサービスが、このリポジトリから派生した、またはこのリポジトリで学習したコード断片を提供、生成、提案していることが判明した場合は、AGPLv3の派生物に関する条項に違反しているとみなします。遵守しない場合は、改変したAGPLv3ソフトウェアをライセンスなしで頒布したものとして扱います。

## 開発の歩み

- 2010年後半: 「PS3 Multi Tools」として開始。ソースコードは非公開で、PS3専用
- 2011～2013年: PS2とPSPに対応
- 2013～2015年: PS Vitaに対応
- 2016年後半: 開発を停止
- 2023年初頭: PS4とPS5に対応して開発を再開。バージョン13で初めてソースコードを公開
- 2025年後半～2026年初頭: C#とAvaloniaに移行。macOS、Linux、FreeBSD用の最初のバージョンを公開
- バージョン17: ユーザーインターフェースを一新し、ほとんどの外部プログラムを独自のコードに置き換え
- バージョン17.1: Android、iPhone、iPad用のアプリを追加

15より前のバージョンはリンクが切れているため、使用しないでください。

## ライセンス

PS Multi Toolsは、[GNU Affero General Public License 3.0](../../LICENSE)に基づくフリーソフトウェアです。
PlayStationおよび各機種の名称は、ソニー・インタラクティブエンタテインメントの商標です。このプロジェクトはソニーとは関係ありません。
自分が所有するソフトウェアにのみ使用してください。
