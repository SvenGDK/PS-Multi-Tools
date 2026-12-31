<!-- This guide comes from Translations/Guides/ja.po. Change its texts there, see Docs/Translations.md. -->

# 外部プログラム

PS Multi Toolsのほとんどの機能は、独自のコードで動作します。一部の機能では、他の開発者のプログラムを起動します。これらのプログラムは、PS Multi Toolsと同じ場所にある`Tools`フォルダーに入っています。

## 同梱プログラム

| プログラム | 作者 | 用途 | 対応OS | ライセンス |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokanyプロジェクト | ドライブとして開いたPSXのパーティションのマウント解除 | Windows | LGPL-3.0、MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow、evilsperm | PS3のCoreOS | すべて | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | PSXのドライブにあるゲーム | すべて | GPL-2.0 |
| IsoPbpConverter | LMAN | ISOとPBPの相互変換 | Windows | 記載なし |
| make_fself（PS5用） | flatz、LightningMods | PS5のプログラムへの署名 | すべて | 記載なし |
| [pfsshell、pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | PSXのドライブのパーティションとファイルの操作 | すべて | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko、lusid1 | PS Vitaのパッケージ | すべて | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW、xfangfang | PS4用PPPwn | すべて | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | PS1メモリーカードの読み込み | すべて | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2メモリーカード | すべて | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team、aldostools | PS3とのバックアップゲームの共有 | すべて | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PS Classicsパッケージに使うPSPゲーム | すべて | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | PS Vitaのコンテンツの復号 | Windows、Linux | 記載なし |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA、kakaroto | PS3とPSPのリソースファイル | すべて | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | 署名済みPS3プログラムの詳細情報 | すべて | 記載なし |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | PS2とPSX用のプログラムの変換 | すべて | 記載なし |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | ネットワーク経由でのPSXのドライブへの接続 | Windows | LGPL-2.1 |

さらに2つのプログラムが、本体で動作します。AndroidとiOSのアプリにも含まれています。どちらもPS Multi Toolsに組み込まれており、インストールに必要なときに、**PKG送信**がそのうちの1つを本体に送信します:

| プログラム | 作者 | 用途 | 本体 | ライセンス |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | GoldHENを介してパッケージをインストール | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | 他のインストーラーが動作していないときに、パッケージをインストール | PS5 | MIT |

一部のファイルは、以前のバージョンのものと異なります:

| プログラム | 変更点 |
| --- | --- |
| `fwpkg` | 1か所を修正しました。元のプログラムでは、パッケージを暗号化するときに、圧縮データの末尾が抜け落ちます。macOS用は、両方のプロセッサー向けにビルドし直したもので、macOSの暗号化ライブラリを使います。 |
| `pfsfuse`（Windows） | 2026年12月のpfsshellの公式ビルドです。以前は、プログラムとライブラリの組み合わせが合っていませんでした。 |
| `ps3netsrv` | 公式ビルド20261110です。Intelプロセッサーを搭載したMac用には、2019年のビルドしかありません。 |
| `pppwn`（Linux） | バージョン1.1.0の公式ビルドです。他のパッケージは必要ありません。 |
| `pkg2zip`、`pspdecrypt`、`rcomage`、`hdl_dump`（Linux） | 古いディストリビューションでも起動するように、公式のソースコードを変更せずにビルドしたものです。 |
| `pkg2zip`、`rcomage`（macOS） | 公式のソースコードから、両方のプロセッサー向けにビルドしたものです。`rcomage`には、ビルドに必要な小さな修正が1つ加えられています。 |

macOS用プログラムの変更点とビルドスクリプトは、[Build/macOS/Tools](../../Build/macOS/Tools)フォルダーにあります。

## スマートフォンやタブレットとの接続用プログラム

[スマートフォン・タブレット用アプリ](Tools-for-all-consoles.md#スマートフォンタブレット用アプリ)ページでは、次のプログラムを使います。PS Multi Toolsには含まれていません:

| プログラム | 作者 | 用途 | 入手元 |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Androidデバイスへのケーブル接続 | 同意すると、ページがGoogleからダウンロードします。パソコンにすでにある場合は、それを使います。 |
| [Appleデバイス (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | WindowsでのiPhoneとiPadへの接続 | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | LinuxでのiPhoneとiPadへの接続 | お使いのディストリビューションのパッケージ |

## 自分で追加するプログラム

これらのファイルは、ソニーのものか、キーを含むものです。PS Multi Toolsには含まれていません。必要なときに、ページで指定を求められます。バージョン16.2の完全版がある場合、ほとんどのファイルはその`Tools`フォルダーにあります。

| プログラムまたはファイル | 用途 | 場所 |
| --- | --- | --- |
| `at9tool.exe` | サウンドのAT9への変換。AT9の再生とWAVへの変換は、このプログラムがなくてもできます。 | 任意のフォルダー、または`Tools/PS5` |
| `prospero-pub-cmd.exe` | 省略可: パブリッシングツールによるPS5パッケージの作成 | 任意のフォルダー、または`Tools/PS5` |
| `orbis-pub-cmd.exe` | 省略可: パブリッシングツールによるPS Classicsパッケージの作成 | 任意のフォルダー |
| PS Classics用のエミュレーター | PS Classicsパッケージ | `Tools/PS4/emus` |
| `lua_include` | Luaスクリプトが他のスクリプトを読み込むPS Classicsパッケージ | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF変換、PSXのプロジェクト | `Tools` |
| `POPSTARTER.KELF` | PS1ゲームを使うPSXのプロジェクト | `Tools` |
| `dkeydb.html` | PS3イメージのディスクキーの検索 | `Tools` |
| `NPXS40169`, `NPXS20102` | PS5のWebブラウザーのインストール | `Tools` |

LinuxとmacOSでは、Windows用のプログラムはWineを介して動作します。

## 完全版のファイル

完全版のリリースには、アップデートよりも多くのファイルが含まれています。アップデートしても、すでにあるファイルは残ります。これらのファイルがない場合、使えないのは、そのファイルが必要な機能だけです。該当するページに、ファイル名とフォルダーが表示されます。

| `Tools`内のファイル | 用途 | プロジェクト |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1とPS2のゲームのタイトル | バージョン16から引き継ぎ |
| `libcrypt.txt` | ヨーロッパ版PS1ゲームを使うPS Classicsパッケージ | バージョン16から引き継ぎ |
| `OPL-Launcher.elf` | PS2ゲームを使うPSXのプロジェクト | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | メモリーカードへのFreeMcBootのインストール | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | PS Classicsパッケージで使うPS2ゲームの設定 | バージョン16から引き継ぎ |
| `PS4/stage1`, `PS4/stage2` | PS4用PPPwn | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn)、[SiSTR0](https://github.com/SiSTR0/PPPwn)、MIT |
| `PS4/goldhen.bin` | PPPwnの後に使う、USBドライブ用のGoldHEN | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | 新しいファームウェアを要求するディスクのインストール | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## システムのプログラム

| OS | プログラム | 用途 |
| --- | --- | --- |
| Linux | `xorriso` | ディスクへの書き込み |
| Linux | `nbd-client`, `fusermount` | PSXのドライブ |
| Linux | `udisksctl` | ディスクイメージのマウント |
| Linux | `pkexec` | 管理者権限の要求 |
| FreeBSD | `geom`, `sockstat` | USBドライブ、PS3の接続 |
| FreeBSD | `ffmpeg`または`mpv`、`xorriso`、`pkexec` | サウンド、ディスクへの書き込み、管理者権限 |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | ディスク、ドライブ、管理者権限 |
| macOS | `codesign` | アップデート後の署名の更新 |
| Windows | PowerShell | ディスクイメージのマウント |

## 同梱しなくなったプログラム

バージョン17では、次のプログラムを独自のコードに置き換えました: 7-Zip、bchunk、binmerge、cos、cue2pops、cue2toc、dd、discore、ESR patcher、ffplay、fix_tar、hexdump、makeps3isoとその他のPS3 ISOツール、maxcso、mCiso、orbis-pub-cmd（展開用）、PAKerUtility、pbppack、pbpunpack、pkg_merge、PS2 pnach converter、ps3dec（バージョン17.1以降）、ps5_pkg、PSN_get_pkg_info、pup_unpacker、pupunpack、sfo、sngre、stargazer、strings、zPBPTool。

どの機能でも使われていなかったプログラムも削除しました（例: scetool、psxpackager、psxtract、elf2pbp、unar、klicencebruteforce）。
