<!-- This guide comes from Translations/Guides/ja.po. Change its texts there, see Docs/Translations.md. -->

# インストール

PS Multi Toolsは、Windows、Linux、macOS、FreeBSDで動作します。Android、iPhone、iPad用のアプリもあります。.NETランタイムはプログラムに含まれているため、インストールする必要はありません。

| OS | 動作環境 |
| --- | --- |
| Windows | Windows 10または11、64ビット |
| Linux | デスクトップ環境のある64ビットPC（x86-64）、2019年以降のディストリビューション（glibc 2.28） |
| macOS | macOS 14以降、AppleシリコンまたはIntel |
| FreeBSD | FreeBSD 14以降、Linux互換レイヤーを使用 |
| Android | Android 8以降のスマートフォン、折りたたみ端末、タブレット |
| iPhoneとiPad | iOS 17以降またはiPadOS 17以降、Apple Account、初回インストール用のパソコン |

## Windows

1. [リリースページ](https://github.com/SvenGDK/PS-Multi-Tools/releases)から、Windows用の最新リリースをダウンロードします。
2. 書き込みができるフォルダー（例: `C:\PS Multi Tools`）にアーカイブを展開します。アップデートには書き込みアクセスが必要なため、`C:\Program Files`は使わないでください。
3. `PSMultiTools.exe`を起動します。

一部のツールには、ドライバーが必要です。ドライバーがない場合は、ツールのページに表示されます:

| ドライバー | 用途 |
| --- | --- |
| メモリーカードアダプター（**メモリーカード**ページでインストール） | 実物のPS2メモリーカード |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBDドライバー（PSXの**プロジェクト**ページでインストール） | PSXのハードディスクにネットワーク経由で接続 |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | PSXのパーティションをドライブとして表示 |

一部の外部プログラムには、MicrosoftのC++ランタイムが必要です。1つ目のランタイムは、ほとんどのパソコンにすでに入っています:

| ランタイム | 用途 |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | PSXのハードディスクにネットワーク経由で接続 |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | PS Vitaのコンテンツの復号 |

## Linux

1. Linux用の最新リリースをダウンロードし、`~/PS Multi Tools`などに展開します。
2. お使いのディストリビューション用のインストーラーを一度だけ実行します。プログラムに必要なパッケージがインストールされ、アプリケーションメニューに項目が追加されます:

| ディストリビューション | スクリプト |
| --- | --- |
| Debian、Ubuntu、Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux、Manjaro、CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. `./PSMultiTools`を起動するか、アプリケーションメニューの項目を使います。

スクリプトには2つのオプションがあります。`--minimal`は、プログラムの起動に必要なものだけをインストールします。`--dry-run`は、コマンドを表示するだけで、何も変更しません。
システムに`sudo`がない場合は、`su`でrootになってからスクリプトを実行してください。その場合も、プログラムの所有者は、プログラムのフォルダーを所有するユーザーのままです。

パッケージを自分でインストールする場合は、次の表を参考にしてください:

| 用途 | DebianとUbuntu | Fedora | Arch |
| --- | --- | --- | --- |
| プログラムの起動 | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| サウンドと動画 | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| プログラム内のWebページ | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| ディスクへの書き込み | xorriso | xorriso | libisoburn |
| PS3用メモリーカードアダプター | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| PS Vitaのコンテンツの復号 | libcurl4 | libcurl | curl |
| PSXのドライブ | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| ディスクイメージのマウント | udisks2 | udisks2 | udisks2 |
| リリースのアーカイブに入っているエミュレーター | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| 日本語、韓国語、中国語の文字 | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows用プログラム | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

最初の行以外は、すべて省略できます。パッケージがない場合、使えないのはその行の機能だけです。

プログラム自体は、2019年以降のディストリビューションで起動します。次の2つの外部プログラムには、より新しいディストリビューションが必要です:

| 機能 | 対応する最も古いディストリビューション |
| --- | --- |
| PSXのドライブへのゲームのインストール | Debian 12、Ubuntu 22.04、Fedora 35 |
| PS5のプログラムへの署名 | Debian 13、Ubuntu 24.04、Fedora 39 |

`at9tool`などのWindows用プログラムをWineで使う場合は、`./Installers/WineVCRuntimes.sh`をsudoなしで一度だけ実行してください。これらのプログラムに必要なC++ランタイムがインストールされます。

## macOS

1. お使いのMac用のリリースをダウンロードします。Appleシリコンの場合は`osx-arm64`、Intelの場合は`osx-x64`です。
2. 展開し、`PSMultiTools.app`を「アプリケーション」フォルダー（`Applications`）に移動します。アップデートと、自分で追加したファイルは、このフォルダーでのみ機能します。
3. プログラムを起動します。Appleの有料の証明書がないため、検証できなかったというメッセージがmacOSに表示されます。**完了**を押します。
4. **システム設定 > プライバシーとセキュリティ**を開き、下にスクロールして、**このまま開く**を押します。この操作が必要なのは1回だけです。
5. プログラムがローカルネットワーク上のデバイスを見つけることを許可するかどうか、macOSが確認します。許可してください。許可しないと、本体に接続できません。

手順3と4の代わりに、ダウンロードしたファイルに付く印をターミナルで削除することもできます:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

一部の機能では、[Homebrew](https://brew.sh)のパッケージを使います:

| Homebrewパッケージ | 用途 |
| --- | --- |
| `brew install libusb libusb-compat` | PS3用メモリーカードアダプター |
| `brew install openssl@3` | PSPのプログラムの復号 |
| `brew install --cask macfuse` | PSXのパーティションをフォルダーとして表示 |
| `brew install --cask wine-stable` | `at9tool`などのWindows用プログラム |

同梱プログラムはすべて、AppleシリコンとIntelプロセッサーで動作します。AppleシリコンでWineや一部のエミュレーターを使うには、Rosettaが必要です。Rosettaは`softwareupdate --install-rosetta`でインストールできます。

## FreeBSD

FreeBSD用のPS Multi Toolsは、Linux用のプログラムです。Linux互換レイヤーで動作します。

1. Linux用のリリースをダウンロードし、展開します。
2. `su`でrootになるか、`sudo`または`doas`を使って、`./Installers/FreeBSD_Installer.sh`を実行します。スクリプトがLinux互換レイヤーを有効にし、必要なパッケージをインストールします。すでにあるパッケージは変更されません。
3. 通常のユーザーとして`./PSMultiTools`を起動するか、アプリケーションメニューの項目を使います。

日本語、韓国語、中国語の文字を表示するには、`noto-jp`、`noto-kr`、`noto-sc`、`noto-tc`のうち必要なものをインストールしてください。

`pkg`がFreeBSDの新しいバージョンについて確認してきた場合は、`n`と答え、先に`freebsd-update`でシステムをアップデートしてください。新しいバージョン用のパッケージは、お使いのバージョンで起動しないことがあります。

次の機能は、FreeBSDでは動作しません。FreeBSDのLinux互換レイヤーがハードウェアにアクセスできないか、必要なライブラリがないためです。該当するページにも、その旨が表示されます:

- PSXのドライブ
- PS3用メモリーカードアダプター（メモリーカードのイメージファイルは使えます）
- PPPwn
- PS5のプログラムへの署名
- プログラム内のWebページと動画（Webページはブラウザーで開きます）

## Android

1. デバイスで[リリースページ](https://github.com/SvenGDK/PS-Multi-Tools/releases)を開き、名前が`android.apk`で終わるファイルをダウンロードします。
2. ファイルを開きます。ブラウザーにアプリのインストールを許可するかどうか、Androidが確認します。許可してください。
3. **PS Multi Tools**を起動します。

パソコンのPS Multi Toolsでも、ケーブルを使って[アプリをインストール](Tools-for-all-consoles.md#スマートフォンタブレット用アプリ)できます。ケーブルがない場合は、手順1の代わりに読み取れるQRコードを表示します。

ツールが初めて権限を必要とするときに、アプリが許可を求めます:

| 権限 | 用途 |
| --- | --- |
| 付近のデバイス（Android 17以降） | ネットワーク内の本体に接続するすべての機能 |
| 通知（Android 13以降） | 別のアプリの使用中に、転送とダウンロードの進行状況を表示 |
| ファイル（Android 8～10のみ） | `Download/PS Multi Tools`フォルダーにファイルを保存 |
| USBドライブへのアクセス（ドライブごと） | USBドライブ書き込み |

アプリの説明とツールの一覧は、[Android](Android.md)にあります。

## iPhoneとiPad

アプリはApp Storeにはなく、ファイルには署名がありません。iOSは署名済みのアプリしか起動しないため、自分で署名する必要があります。パソコンのプログラムが、自分のApple Accountでアプリに署名し、インストールします。この方法をサイドロードと呼びます。無料のApple Accountで十分です。

### PS Multi Toolsでインストール

Windows、macOS、Linux用のPS Multi Toolsは、それだけでアプリに署名し、インストールできます。USBケーブルが必要です。

1. Windowsでは、無料アプリ[Appleデバイス (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k)をMicrosoft Storeからインストールし、一度開きます。Linuxでは、`usbmuxd`パッケージをインストールします。Macでは、何も必要ありません。
2. PS Multi Toolsを起動し、ホームで**アプリをインストール**を押します。
3. デバイスをケーブルで接続し、ロックを解除します。デバイスが一覧に表示されます。
4. **インストール**を押します。パソコンを信頼するかどうかの確認がデバイスに表示されたら、**信頼**をタップし、パスコードを入力します。
5. Apple Accountとパスワードを入力します。次に、Appleから他のデバイスに、またはSMSで送られてくる確認コードを入力します。
6. [初回起動](#初回起動)に進みます。インストール後は、ページにもこれらの手順が表示されます。

プログラムは、GitHubから最新バージョンをダウンロードし、SHA-256の値を確認します。Appleから証明書、App ID、プロファイルを取得し、それらを使ってアプリに署名して、デバイスにコピーします。次回からは、**再インストール**を押すだけです。

パスワードを確認するのはAppleだけで、プログラムがパスワードを保存することはありません。この用途に自分のアカウントを使いたくない場合は、2つ目のアカウントを作成してください。デバイスで使っているアカウントである必要はありません。どのデータが誰に渡るかは、[スマートフォン・タブレット用アプリ](Tools-for-all-consoles.md#スマートフォンタブレット用アプリ)で説明しています。

### 別のプログラムでインストール

次のプログラムでも、アプリをインストールできます。AltStoreとSideStoreでは、ケーブルなしでアプリを更新できます:

| プログラム | パソコン | アプリを使い続ける方法 |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows、macOS | 7日ごとにアプリをインストールし直します。デバイスがケーブルで接続されているか、同じWi-Fiネットワークにあれば、この作業をSideloadlyに任せることもできます。 |
| [AltStore Classic](https://altstore.io) | Windows、macOS | デバイスのAltStoreがアプリを更新します。パソコンの電源が入っていて、同じWi-Fiネットワークに接続されている必要があります。 |
| [SideStore](https://sidestore.io) | Windows、macOS、Linux | デバイスのSideStoreがアプリを更新します。パソコンが必要なのは、初回のインストールのときだけです。 |
| [Xcode](https://developer.apple.com/xcode/) | macOS | 開発者向けです。ソースコードからアプリをビルドします。[ビルド](Building.md#iosアプリ)を参照してください。 |

これらのプログラムは、他の開発者のものです。必ずリンク先のページからダウンロードしてください。これらのプログラムでも、Apple Accountとパスワードの入力を求められます。

### Sideloadlyでインストール

1. Windowsでは、AppleのWebページからiTunesとiCloudをインストールします。Microsoft Store版は使えません。正しいバージョンへのリンクは、Sideloadlyのダウンロードページにあります。
2. [Sideloadly](https://sideloadly.io)をインストールして起動します。
3. パソコンで[リリースページ](https://github.com/SvenGDK/PS-Multi-Tools/releases)を開き、名前が`ios.ipa`で終わるファイルをダウンロードします。
4. デバイスをケーブルで接続し、ロックを解除して、**信頼**をタップします。
5. ファイルをSideloadlyのウィンドウにドラッグし、Apple Accountを入力して、**Start**を押します。Appleから届いたコードを入力します。
6. [初回起動](#初回起動)に進みます。

### AltStoreでインストール

1. パソコンにAltServer、デバイスにAltStoreをインストールします。すべての手順は、AltStoreのページで説明されています（[Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)、[macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos)）。AltStore Classicを使ってください。AltStore PALでインストールできるのは、Appleが確認したアプリだけです。
2. デバイスで[リリースページ](https://github.com/SvenGDK/PS-Multi-Tools/releases)を開き、名前が`ios.ipa`で終わるファイルをダウンロードします。
3. AltStoreを開き、**My Apps**で「**+**」を押して、ファイルを選択します。パソコンでAltServerが動作している必要があります。
4. [初回起動](#初回起動)に進みます。

AltStoreには、iOS 17.4以降が必要です。

### SideStoreでインストール

1. パソコンのプログラムiloaderを使って、SideStoreをインストールします。SideStoreのページで、Windows、macOS、Linuxでの[すべての手順](https://docs.sidestore.io/docs/installation/prerequisites)が説明されています。
2. デバイスで[リリースページ](https://github.com/SvenGDK/PS-Multi-Tools/releases)を開き、名前が`ios.ipa`で終わるファイルをダウンロードします。
3. SideStoreのセットアップで追加したVPNをオンにします。このVPNは自分のデバイスに戻るだけで、サーバーは使いません。
4. SideStoreを開き、**My Apps**で「**+**」を押して、ファイルを選択します。
5. [初回起動](#初回起動)に進みます。

SideStoreは、まだベータ版です。Linuxでは、[iloader](https://iloader.app)でファイルを直接インストールすることもできます。その場合は、7日ごとにこの操作を繰り返します。

### 初回起動

1. デバイスで**設定 > 一般 > VPNとデバイス管理**を開き、自分のApple Accountをタップしてから、**信頼**をタップします。iOS 18以降では、このときにデバイスが再起動します。**許可して再起動**をタップして確認してください。
2. **設定 > プライバシーとセキュリティ > デベロッパモード**を開いてオンにし、デバイスを再起動します。再起動後に表示される確認に同意し、パスコードを入力します。デバイスのセキュリティが低下するという警告が、iOSに表示されます。デベロッパモードがオフの場合、サイドロードしたアプリは一切起動しません。
3. **PS Multi Tools**を起動します。初めて本体に接続するときに、アプリがローカルネットワーク上のデバイスを見つけることを許可するかどうか、iOSが確認します。許可してください。許可しないと、本体に接続できません。

手順1と2が必要なのは1回だけです。AltStoreとSideStoreでは、それら自体をインストールするときに、この操作を求められます。

| 権限 | 用途 |
| --- | --- |
| ローカルネットワーク | 本体に接続するすべての機能 |
| 通知 | 別のアプリの使用中に、処理に関するメッセージを表示 |
| 写真（追加のみ） | 本体のスクリーンショットと動画を写真ライブラリに保存 |

### アプリの更新とアップデート

- 7日が過ぎると、アプリは起動しなくなり、もう利用できないというメッセージがiOSに表示されます。同じプログラムと同じApple Accountで、ファイルをもう一度インストールしてください。
- AltStoreとSideStoreは、バックグラウンドでアプリを更新します。更新されていない場合は、AltStoreまたはSideStoreを開いて**Refresh All**を押してください。
- 新しいバージョンがあると、アプリが知らせます。**バージョン情報**ページで**ダウンロード**を押し、新しいファイルを最初と同じ方法でインストールしてください。

更新やアップデートの前に、アプリを削除しないでください。削除しなければ、設定とファイルは残ります。

### 無料のApple Accountの制限

サイドロードしたすべてのアプリの合計に、[Appleが定めた次の制限](https://developer.apple.com/help/account/basics/about-your-developer-account)が適用されます:

| 制限 | 意味 |
| --- | --- |
| 7日間 | アプリを起動できるのは7日間です。その後は、更新が必要です。 |
| 1台のデバイスに3個のアプリ | AltStoreとSideStoreも数に含まれます。 |
| 7日間に10個のApp ID | サイドロードするアプリごとに、少なくとも1つ必要です。PS Multi Toolsに必要なのは1つです。 |
| 7日間に3台のデバイス | アプリをインストールできるデバイスは3台までです。 |

有料の[Apple Developer Program](https://developer.apple.com/programs/)に登録している場合、アプリは最長1年間動作します。

アプリの説明とツールの一覧は、[iPhoneとiPad](iOS.md)にあります。

## エミュレーター

リリースには、OSごとにエミュレーターのアーカイブもあります（例: `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`）。必要なのは、パソコンでバックアップゲームをプレイする場合だけです。

| OS | エミュレーター | 必要な操作 |
| --- | --- | --- |
| Windows | PCSX2、RPCS3、shadPS4、PPSSPP、Vita3K、ePSXe | アーカイブをPS Multi Toolsのフォルダーに展開します。`Emulators`フォルダーが`PSMultiTools.exe`と同じ場所に置かれます。 |
| Linux | PCSX2、RPCS3、shadPS4、PPSSPP、Vita3K | アーカイブをPS Multi Toolsのフォルダーに展開します。`Emulators`フォルダーが`PSMultiTools`と同じ場所に置かれます。 |
| macOS（Appleシリコン） | RPCS3、PPSSPP、Vita3K | エミュレーターを「アプリケーション」フォルダー（`Applications`）に移動します。 |
| macOS（Intel） | PCSX2、RPCS3、shadPS4、Vita3K | エミュレーターを「アプリケーション」フォルダー（`Applications`）に移動します。 |

LinuxとmacOSでPS1ゲームをプレイするには、[DuckStation](https://www.duckstation.org)を自分でインストールしてください。DuckStationのライセンスでは、第三者による再配布が認められていないためです。見つかったエミュレーターは、**エミュレーター**ページで確認できます。自分でインストールしたエミュレーターも使えます。FreeBSDでは、`pkg`でインストールしてください。

## アップデート

プログラムは、起動時に新しいバージョンを確認します。この確認は、設定でオフにできます。

1. **バージョン情報**を開き、**アップデートを確認**を押します。
2. **インストールして再起動**を押します。プログラムはパッケージをダウンロードし、SHA-256の値を確認してからファイルを置き換え、再起動します。設定と、`Tools`にある自分で追加したファイルは残ります。

置き換えられないファイルがある場合は、以前のバージョンがそのまま残り、再起動後に理由が表示されます。

17より前のバージョンは、それぞれのアップデート機能でアップデートします。バージョン17がダウンロードされ、初回起動時に、以前のバージョンのファイル約300個が削除されます。

Android用のアプリも、新しいバージョンがあると知らせます。**バージョン情報**ページで**ダウンロード**を押し、ダウンロードしたファイルを開いてください。設定は残ります。

iPhoneとiPad用のアプリも、新しいバージョンがあると知らせます。[以前のバージョンに上書きインストール](#アプリの更新とアップデート)してください。

## プログラムのファイルの保存場所

| | Windows | LinuxとFreeBSD | macOS |
| --- | --- | --- | --- |
| 設定とログ | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| カバー画像と一時ファイル | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

バージョン16の設定（`psmt-config.ini`）は、初回起動時に引き継がれます。

iPhoneまたはiPadにインストールすると、設定フォルダーに`apple.dat`ファイルも作成されます。このファイルには、サインイン情報と署名用のキーが含まれますが、パスワードは含まれません。読み取れるのは、自分のユーザーだけです。**スマートフォン・タブレット用アプリ**ページで**サインアウト**を押すと、サインイン情報が削除されます。

Androidでは、設定、カバー画像、一時ファイルは、アプリの中に保存されます。ツールが作成したファイルは、`Download/PS Multi Tools`にあります。別のフォルダーを設定で選択できます。

iPhoneとiPadでも、設定、カバー画像、一時ファイルは、アプリの中に保存されます。ツールが作成したファイルは、「ファイル」アプリの**このiPhone内 > PS Multi Tools**または**このiPad内 > PS Multi Tools**にあります。別のフォルダーを設定で選択できます。

## プログラムのアンインストール

プログラムのフォルダーと、上の表にある2つのフォルダーを削除します。Linuxでは、`~/.local/share/applications/ps-multi-tools.desktop`も削除します。
`.pkg`ファイルをPS Multi Toolsで開くように設定している場合は、先に設定でオフにしてください。

Androidでは、他のアプリと同じ方法でアンインストールします。`Download/PS Multi Tools`のファイルは残ります。

iPhoneとiPadでは、他のアプリと同じ方法で削除します。「ファイル」アプリにあるPS Multi ToolsのフォルダーもiOSによって削除されるため、残したいファイルは、先に別の場所に移動してください。
