<!-- This guide comes from Translations/Guides/ja.po. Change its texts there, see Docs/Translations.md. -->

# ビルド

## 必要なもの

- [.NET 10 SDK](https://dotnet.microsoft.com/download)以降
- PowerShell 7.4以降（リリーススクリプト用）
- ワークロード「C++によるデスクトップ開発」を含むVisual Studio（`PSMT-Update.exe`にのみ必要）
- Android SDK（Androidアプリにのみ必要）。[Android Studio](https://developer.android.com/studio)と一緒にインストールされます。必要なプラットフォームとビルドツールは、ビルド時に自動でダウンロードされます。適切なバージョンのJavaも、自動で検出またはダウンロードされます。
- Xcode 26以降をインストールしたMac（iPhoneとiPad用のアプリにのみ必要）

## プロジェクト

| フォルダー | 内容 |
| --- | --- |
| `PSMultiTools` | プログラム: ウィンドウ、テーマ、ページ |
| `PSMultiTools.Core` | ファイル形式、本体との接続、ライブラリのスキャナー、ダウンロード、設定。ユーザーインターフェースは使いません。 |
| `PSMultiTools.Updater` | Windowsで17より前のバージョンをアップデートする`PSMT-Update.exe` |
| `PSMultiTools.Android` | Android用のアプリ（[Androidアプリ](#androidアプリ)を参照） |
| `PSMultiTools.iOS` | iPhoneとiPad用のアプリ（[iOSアプリ](#iosアプリ)を参照） |
| `Libraries/Managed` | 公開されているソースコードからビルドしたLibOrbisPkgとLibProsperoPkg |
| `Tools`, `Libraries`, `Drivers` | 外部プログラムと、そのライブラリとドライバー。フォルダーはOSごとに1つです。`Tools/Common`はすべてのOSで共通です。 |
| `Translations` | プログラムとガイドの全言語のテキスト（[翻訳](Translations.md)を参照） |
| `www` | Webサイト[psmulti.tools](https://psmulti.tools)（`www/README.md`を参照） |
| `Build` | リリーススクリプトと、macOSとLinux用のファイル |
| `Build/MacSignature` | macOS用のリリースに署名します。Macは不要です。 |
| `Build/Translations` | プログラム、アプリ、ガイドのテキストを翻訳者用のファイルに書き出し、翻訳をチェックして、翻訳済みのガイドを作成します。 |
| `Build/Website` | ツールの名前と説明をWebサイトに書き出します。 |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | リリース用にエミュレーターをまとめます。 |
| `Build/macOS/Tools` | macOS用の`fwpkg`、`pkg2zip`、`rcomage`のスクリプトと変更点 |
| `Installers` | LinuxとFreeBSDに必要なパッケージをインストールするスクリプト |
| `.github/workflows` | Webサイトを公開し、インストール済みのプログラムに新しいリリースを提供します（[バージョンの公開](#バージョンの公開)を参照）。 |

`PSMultiTools/Features`には、機種ごとに専用のフォルダーがあります。その中のモジュールクラスが、ライブラリ、ツール、それらのページを登録します。
色はすべて`PSMultiTools/Theme/Palettes.axaml`で定義しています。

## ビルドと起動

```
dotnet build
dotnet run --project PSMultiTools
```

ビルドすると、お使いのOS用の外部プログラムが出力フォルダーにコピーされます。`-p:CopyTools=false`を指定すると、コピーを省略できます。

## Androidアプリ

アプリはKotlinとJetpack Composeで作られています。Android Studioで`PSMultiTools.Android`フォルダーを開くか、コマンドラインでビルドして、接続したデバイスで起動します:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| フォルダー | 内容 |
| --- | --- |
| `core` | ファイル形式、本体との接続、ダウンロード、ツールの設定。Androidを使わないため、テストはパソコンで実行できます。 |
| `app` | ページ、ストレージ、通知など、Androidが必要なものすべて |
| `buildSrc` | テキスト、アイコン、色、画像、ライセンス、ダウンロードの一覧を、パソコン版のファイルから取り込みます。 |

アプリとパソコン版は、これらのファイルを共有しています。新しい翻訳、アイコン、ダウンロードは、一度追加するだけで済みます。アプリのバージョン番号も`Directory.Build.props`から取得します。

| コマンド | 説明 |
| --- | --- |
| `./gradlew :core:test` | ファイル形式と接続のテストを実行します。 |
| `./gradlew :app:connectedDebugAndroidTest` | 接続したデバイスで、ストレージ、データベース、画像、ページのテストを実行します。テストの後、Gradleがデバイスからデバッグ版を削除します。 |
| `./gradlew :app:lintRelease` | アプリに誤りがないかをチェックします。 |
| `./gradlew :app:assembleRelease -PtestSigning` | 自分のデバイス用に、テストキーを使ってリリース版をビルドします。 |

デバッグ版の名前は`com.psmultitools.debug`なので、リリース版の`com.psmultitools`と同じデバイスに同時にインストールできます。

### 署名キー

Androidは、インストール済みのバージョンと署名が同じアップデートしかインストールしません。すべてのバージョンに使うキーを1つ作成し、そのコピーを安全な場所に保管してください。このキーがないと、アプリをアップデートできなくなります。

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

ファイルを`PSMultiTools.Android`に置き、同じ場所に`keystore.properties`を作成します。gitはどちらのファイルも無視します:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOSアプリ

iPhoneとiPad用のアプリはSwiftとSwiftUIで作られており、他の開発者のパッケージは使っていません。Xcodeで`PSMultiTools.iOS/PSMultiTools.xcodeproj`を開き、スキーム`PSMultiTools`の隣でシミュレーターを選択して、**Run**を押します。

自分のデバイスでアプリを使うには、自分の署名が必要です（無料のApple Accountで十分です）:

1. Xcodeの設定で、自分のApple Accountにサインインします。
2. プロジェクトを選択し、続けてターゲット`PSMultiTools`と**Signing & Capabilities**を選択します。自分のチームを選び、独自のバンドルID（例: `com.example.psmultitools`）を入力します。
3. デバイスを接続し、スキームの隣でそのデバイスを選択して、**Run**を押します。
4. デバイスで自分のアカウントを信頼し、デベロッパモードをオンにします。[初回起動](Installation.md#初回起動)を参照してください。

| フォルダー | 内容 |
| --- | --- |
| `Core` | ファイル形式、本体との接続、ライブラリ、ダウンロード。ユーザーインターフェースを使わないため、`CoreTests`のテストはMacで実行できます。 |
| `App` | ページ、設定、ストレージ、バックグラウンド処理など、iOSが必要なものすべて |
| `UITests` | 人が操作するのと同じようにアプリを使うテスト |
| `Scripts` | `prepare.sh`は、テキスト、アイコン、色、画像、ライセンス、データをパソコン版のファイルから取り込みます。Xcodeは、ビルドの前に毎回このスクリプトを実行します。 |

アプリは、これらのファイルをパソコン版やAndroidアプリと共有しています。バージョン番号も`Directory.Build.props`から取得します。

| コマンド | 説明 |
| --- | --- |
| `PSMultiTools.iOS`での`swift test` | ファイル形式と接続のテストをMacで実行します。`Package.swift`が必要なのは、このコマンドだけです。 |
| Xcodeの**Product > Test** | 選択したシミュレーターまたはデバイスでUIテストを実行します。スキームは`PSMultiTools`です。 |
| `./Build/iOS.sh` | `Core`のテストを実行し、リリースファイル`artifacts/release/PS-Multi-Tools-<version>-ios.ipa`を作成します。 |

リリースファイルには署名がありません。ユーザーは、[インストール](Installation.md#iphoneとipad)するときに自分のApple Accountで署名します。

| `Build/iOS.sh`のオプション | 説明 |
| --- | --- |
| `--lists <folder>` | このフォルダーの`ps1ids.txt`、`ps2ids.txt`、`dkeydb.html`をアプリに追加します。 |
| `--output <folder>` | リリースファイルを別のフォルダーに保存します。 |
| `--no-tests` | テストを実行しません。 |

## リリース

```
./Build/Publish.ps1
```

スクリプトは、`artifacts`フォルダーに次のものを作成します:

- OSごとのフォルダー（すぐに起動できるプログラム入り）
- `packages`: アップデートパッケージ、アプリ`AndroidUpdate.apk`と`iOSUpdate.ipa`、これらのSHA-256の値を記録した`LatestBuild.json`、`PSMT-Update.exe`

スクリプトは最初に翻訳をチェックし、足りないものがあれば停止します。Androidアプリには[署名キー](#署名キー)が必要です。iOSアプリをビルドできるのはMacだけです。Macで`./Build/iOS.sh`を実行し、作成されたファイルを`-IosPackage`で指定してください。

macOS用のリリースには、証明書なしの署名が付きます。署名はすべてのファイルを対象とするため、macOSはプログラムが壊れていると表示せずに、ユーザーに確認します。そのためには、`Contents/MacOS`にプログラム以外のファイルを置くことはできません。それ以外はすべて`Contents/Resources`にあり、リンクによって通常の場所からも使えます。Appleのデベロッパ証明書があれば、`PSMultiTools.app`に署名し直して、Appleの公証を受けることができます。その場合、確認は一切表示されません。

| オプション | 説明 |
| --- | --- |
| `-Targets win-x64` | 指定したOS用だけをビルドします。`android`と`ios`はアプリです。 |
| `-IosPackage <file>` | Macで`Build/iOS.sh`を使って作成した`.ipa`ファイルです。スクリプトをMacで実行する場合は、スクリプト自体がアプリをビルドします。 |
| `-DataFolder <folder>` | リポジトリに含まれないファイルを追加し、完全版のリリースを`artifacts/release`に作成します。macOS用は`PSMultiTools.app`になります。アプリは、同じフォルダーの`PS-Multi-Tools-<version>-android.apk`と`PS-Multi-Tools-<version>-ios.ipa`です。 |
| `-PackageAddress <address>` | インストール済みのプログラムがパッケージをダウンロードする、インターネット上のフォルダーです。指定しない場合は、リポジトリからダウンロードします。[バージョンの公開](#バージョンの公開)を参照してください。 |
| `-UpdateRepository` | パッケージをリポジトリのルートにコピーします。GitHubのリリースに含まれないバージョン用です。 |
| `-Notes "..."` | バージョンについての短い説明です。 |

バージョン番号は`Directory.Build.props`にあります。

### バージョンの公開

バージョン17.1.0以降のパッケージは、リポジトリではなくGitHubのリリースにあります。リポジトリに置くと、バージョンごとに400MBを超えるデータが履歴に残るためです。

1. `Directory.Build.props`にバージョン番号を設定し、`dotnet run --project Build/Website`を実行します。
2. Macで`./Build/iOS.sh --lists <folder>`を実行します。
3. 新しいリリースのアドレスを指定して、リリーススクリプトを実行します:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. GitHubで、タグ`v17.1.0`のリリースを**下書き**（Draft）として作成します。`artifacts/release`と`artifacts/packages`のファイルをアップロードします。`FreeBSDUpdate.zip`、`LatestBuild.txt`、`PSMT-Update.exe`は17より前のバージョン専用なので、このリリースには含めません。
5. すべてのファイルがそろったら、リリースを公開します。

リリースを公開すると、アップデートの配信が始まります。インストール済みのプログラムは、ブランチ`main`の`LatestBuild.json`を確認します。ワークフロー**Update**は、公開されたリリースからこのファイルを取得し、すべてのパッケージが正しいサイズでそろっていることを確認してから、`main`に書き込みます。それ以降は、バージョン17系のすべてのプログラムに、新しいバージョンが表示されます。下書きやプレリリースでは、何も変わりません。ワークフロー**Website**も開始されるため、ダウンロードページに新しいファイルが表示されます。

17より前のバージョンは、リポジトリから`PSMT-Update.exe`または`PSMTUpdate.sh`をダウンロードします。どちらも`LatestBuild.json`に記載されたバージョンをインストールします。この2つのファイルの古いコピーは、代わりにリポジトリにあるパッケージを使います。これらのパッケージは17.0.0のままで、その後、17.0.0が最新バージョンを検出します。

### 完全版のリリースに必要なファイル

一部の機能には、リポジトリに含まれないファイルが必要です。他の開発者のファイルや、サイズが非常に大きいファイルです。これらをデータフォルダーに置き、`-DataFolder`を付けてスクリプトを実行してください。サブフォルダー`Common`はすべてのOSで共通、`Windows`、`Linux`、`macOS`はそれぞれのOS専用です。その中のファイルの配置は、`Tools`と同じです:

| ファイルまたはフォルダー | 機能 |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1とPS2のゲームのタイトル |
| `libcrypt.txt` | ヨーロッパ版PS1ゲームのPS Classicsパッケージ |
| `dkeydb.html` | PS3イメージのディスクキー、Redumpデータベースの名前 |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF変換、PSXのプロジェクト |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | PSXのプロジェクト |
| `PS2/FMCB` | メモリーカードへのFreeMcBootのインストール |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classicsパッケージ |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | 本体情報とクイック操作 |
| `NPXS40169`, `NPXS20102` | Webブラウザーのインストール |

ファイルがない場合、影響を受けるのはその機能だけです。ページにファイル名とフォルダーが表示されます。

アプリは、サブフォルダー`Common`の`ps1ids.txt`、`ps2ids.txt`、`dkeydb.html`を使います。iOSアプリの場合は、`Build/iOS.sh`のオプション`--lists`でこのサブフォルダーを指定してください。これらのファイルがないアプリでは、ユーザーが設定で手持ちのファイルを追加します。

### エミュレーター

エミュレーターはプログラムに含まれていません。次のスクリプトは、各プロジェクトのページから最新のエミュレーターをダウンロードしてチェックし、OSごとに1つのアーカイブを`artifacts/release`に作成します:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

1つ目のスクリプトはWindowsとLinux用、2つ目はmacOS用のアーカイブを作成します。2つ目の実行にはMacが必要です。アーカイブは、リリースと一緒にアップロードしてください。名前に`Emulators`が含まれ、末尾がプログラムのファイルと同じ場合（例: `Emulators-win-x64.zip`）、Webサイトに表示されます。

## ダウンロードサーバーのアドレス

一部の古いファイルには、公式ページがありません。プログラムは、これらのファイルを作者のサーバーからダウンロードします。このサーバーのアドレスは、ソースコードに含まれていません。プログラムとアプリのリリースビルドは、`PSMultiTools.Core/Data/mirror.txt`からアドレスを読み込みます。これは1行だけのファイルで、gitはこのファイルを無視します。このファイルがなくてもプログラムとアプリは動作し、アドレスは設定で入力できます。
