<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# 构建

## 要求

- [.NET 10 SDK](https://dotnet.microsoft.com/download) 或更高版本
- PowerShell 7.4 或更高版本，用于发布脚本
- Visual Studio 及其“使用 C++ 的桌面开发”工作负载，仅用于 `PSMT-Update.exe`
- Android SDK，仅用于 Android 应用。可以通过 [Android Studio](https://developer.android.com/studio) 安装。构建时会下载所需的平台和构建工具，并查找或下载正确版本的 Java
- 一台装有 Xcode 26 或更高版本的 Mac，仅用于 iPhone 和 iPad 应用

## 项目

| 文件夹 | 内容 |
| --- | --- |
| `PSMultiTools` | 程序：窗口、主题、页面 |
| `PSMultiTools.Core` | 文件格式、主机连接、游戏库扫描器、下载、设置。不依赖用户界面 |
| `PSMultiTools.Updater` | `PSMT-Update.exe`，用于在 Windows 上更新版本 17 之前的版本 |
| `PSMultiTools.Android` | Android 应用，详见 [Android 应用](#android-应用) |
| `PSMultiTools.iOS` | iPhone 和 iPad 应用，详见 [iOS 应用](#ios-应用) |
| `Libraries/Managed` | LibOrbisPkg 和 LibProsperoPkg，由其公开源代码构建 |
| `Tools`, `Libraries`, `Drivers` | 外部程序及其库和驱动程序，每个系统一个文件夹。`Tools/Common` 用于所有系统 |
| `Translations` | 所有语言的程序文本和文档文本，详见 [翻译](Translations.md) |
| `www` | 网站 [psmulti.tools](https://psmulti.tools)，详见 `www/README.md` |
| `Build` | 发布脚本，以及用于 macOS 和 Linux 的文件 |
| `Build/MacSignature` | 为 macOS 发布版签名，不需要 Mac |
| `Build/Translations` | 将程序、应用和文档的文本写入供译者使用的文件，检查这些文件，并生成翻译后的文档 |
| `Build/Website` | 将工具的名称和说明写入网站 |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | 为发布版打包模拟器 |
| `Build/macOS/Tools` | macOS 版 `fwpkg`、`pkg2zip` 和 `rcomage` 的脚本和改动 |
| `Installers` | 在 Linux 和 FreeBSD 上安装所需软件包的脚本 |
| `.github/workflows` | 发布网站，并向已安装的程序提供新版本，详见 [发布新版本](#发布新版本) |

每款主机在 `PSMultiTools/Features` 中都有自己的文件夹。其中的模块类负责注册游戏库、工具及其页面。
所有颜色都来自 `PSMultiTools/Theme/Palettes.axaml`。

## 构建和启动

```
dotnet build
dotnet run --project PSMultiTools
```

构建时会将适用于您系统的外部程序复制到输出文件夹。使用 `-p:CopyTools=false` 可跳过此步骤。

## Android 应用

该应用使用 Kotlin 和 Jetpack Compose。在 Android Studio 中打开文件夹 `PSMultiTools.Android`，或在命令行中构建，并在已连接的设备上启动：

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| 文件夹 | 内容 |
| --- | --- |
| `core` | 文件格式、主机连接、下载和工具的设置。不依赖 Android，因此其测试在电脑上运行 |
| `app` | 页面、存储、通知以及其他所有需要 Android 的部分 |
| `buildSrc` | 从桌面版的文件中获取文本、图标、颜色、图片、许可证和下载目录 |

应用和桌面版共用这些文件。新的翻译、图标或下载项只需添加一次。应用的版本号也取自 `Directory.Build.props`。

| 命令 | 作用 |
| --- | --- |
| `./gradlew :core:test` | 运行文件格式和连接的测试 |
| `./gradlew :app:connectedDebugAndroidTest` | 在已连接的设备上运行存储、数据库、图片和页面的测试。完成后，Gradle 会从设备中移除调试版 |
| `./gradlew :app:lintRelease` | 检查应用中的错误 |
| `./gradlew :app:assembleRelease -PtestSigning` | 用测试密钥构建发布版，供您自己的设备使用 |

调试版的名称是 `com.psmultitools.debug`，因此可以与发布版 `com.psmultitools` 同时安装在一台设备上。

### 签名密钥

只有更新的签名与已安装版本相同时，Android 才会安装更新。创建一个用于所有版本的密钥，并在安全的地方保存一份副本。没有此密钥，就无法再更新应用。

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

将该文件放入 `PSMultiTools.Android`，并在旁边创建 `keystore.properties`。git 会忽略这两个文件：

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS 应用

iPhone 和 iPad 应用使用 Swift 和 SwiftUI，不使用其他开发者的软件包。在 Xcode 中打开 `PSMultiTools.iOS/PSMultiTools.xcodeproj`，在 Scheme `PSMultiTools` 旁边选择一个模拟器，然后点击 **Run**。

在自己的设备上运行时，应用需要您的签名。免费的 Apple 账户即可：

1. 在 Xcode 的设置中登录您的 Apple 账户。
2. 选择项目，然后选择 Target `PSMultiTools` 和 **Signing & Capabilities**。选择您的团队，并输入自己的 Bundle Identifier，例如 `com.example.psmultitools`。
3. 连接设备，在 Scheme 旁边选择该设备，然后点击 **Run**。
4. 在设备上信任您的账户并开启开发者模式，详见 [首次启动](Installation.md#首次启动)。

| 文件夹 | 内容 |
| --- | --- |
| `Core` | 文件格式、主机连接、游戏库和下载。不依赖用户界面，因此 `CoreTests` 中的测试在 Mac 上运行 |
| `App` | 页面、设置、存储、后台任务以及其他所有需要 iOS 的部分 |
| `UITests` | 像真人一样操作应用的测试 |
| `Scripts` | `prepare.sh` 从桌面版的文件中获取文本、图标、颜色、图片、许可证和数据。Xcode 会在每次构建之前运行该脚本 |

该应用与桌面版和 Android 应用共用这些文件。其版本号也取自 `Directory.Build.props`。

| 命令 | 作用 |
| --- | --- |
| 在 `PSMultiTools.iOS` 中运行 `swift test` | 在 Mac 上运行文件格式和连接的测试。只有此命令需要 `Package.swift` |
| Xcode 中的 **Product > Test** | 在所选模拟器或设备上运行 UI 测试。Scheme 为 `PSMultiTools` |
| `./Build/iOS.sh` | 运行 `Core` 的测试，并创建发布文件 `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

发布文件没有签名。用户在 [安装](Installation.md#iphone-和-ipad) 时，用自己的 Apple 账户为其签名。

| `Build/iOS.sh` 的选项 | 作用 |
| --- | --- |
| `--lists <folder>` | 将此文件夹中的 `ps1ids.txt`、`ps2ids.txt` 和 `dkeydb.html` 添加到应用 |
| `--output <folder>` | 将发布文件写入其他文件夹 |
| `--no-tests` | 不运行测试 |

## 发布

```
./Build/Publish.ps1
```

脚本会在文件夹 `artifacts` 中创建：

- 每个系统一个文件夹，其中的程序可以直接启动
- `packages`，其中包含更新包、应用 `AndroidUpdate.apk` 和 `iOSUpdate.ipa`、记录其 SHA-256 值的 `LatestBuild.json`，以及 `PSMT-Update.exe`

脚本会先检查翻译，如有缺失就会停止。构建 Android 应用需要 [签名密钥](#签名密钥)。只有 Mac 才能构建 iOS 应用：在 Mac 上运行 `./Build/iOS.sh`，然后用 `-IosPackage` 指定生成的文件。

macOS 发布版使用不带证书的签名。该签名覆盖所有文件，因此 macOS 会询问用户，而不会提示程序已损坏。为此，`Contents/MacOS` 中只能存放程序。其他所有内容都在 `Contents/Resources` 中，并通过链接保留在原来的位置。如果有 Apple 的开发者证书，可以为 `PSMultiTools.app` 重新签名，并交由 Apple 检查。这样就完全不会出现询问。

| 选项 | 作用 |
| --- | --- |
| `-Targets win-x64` | 仅构建指定的系统。`android` 和 `ios` 是应用 |
| `-IosPackage <file>` | `Build/iOS.sh` 在 Mac 上生成的 `.ipa` 文件。如果在 Mac 上运行此脚本，它会自行构建应用 |
| `-DataFolder <folder>` | 添加仓库中没有的文件，并在 `artifacts/release` 中创建完整版，macOS 版为 `PSMultiTools.app`。应用是同一文件夹中的 `PS-Multi-Tools-<version>-android.apk` 和 `PS-Multi-Tools-<version>-ios.ipa` |
| `-PackageAddress <address>` | 互联网上的文件夹，已安装的程序从中下载更新包。不指定时，更新包来自仓库。详见 [发布新版本](#发布新版本) |
| `-UpdateRepository` | 将更新包复制到仓库的根目录，用于不在 GitHub Release 中的版本 |
| `-Notes "..."` | 关于该版本的简短说明 |

版本号位于 `Directory.Build.props` 中。

### 发布新版本

版本 17.1.0 及更高版本的更新包位于 GitHub Release 中，而不在仓库中，否则每个版本都会在仓库的历史记录中留下超过 400 MB 的数据。

1. 在 `Directory.Build.props` 中设置版本号，然后运行 `dotnet run --project Build/Website`。
2. 在 Mac 上运行 `./Build/iOS.sh --lists <folder>`。
3. 运行发布脚本，并指定新 Release 的地址：

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. 在 GitHub 上创建一个 Release，保存为 **草稿**，标签为 `v17.1.0`。上传 `artifacts/release` 和 `artifacts/packages` 中的文件。`FreeBSDUpdate.zip`、`LatestBuild.txt` 和 `PSMT-Update.exe` 仅用于版本 17 之前的版本，不应包含在此 Release 中。
5. 所有文件上传完成后，发布该 Release。

发布后，更新随即生效。已安装的程序会读取分支 `main` 上的 `LatestBuild.json`。工作流 **Update** 从已发布的 Release 中获取此文件，检查所有更新包是否齐全且大小正确，然后将其写入 `main`。从此时起，所有版本 17 的程序都会提供新版本。草稿或预发布版不会带来任何变化。工作流 **Website** 也会启动，因此下载页面会显示新文件。

版本 17 之前的版本会从仓库下载 `PSMT-Update.exe` 或 `PSMTUpdate.sh`。两者都会安装 `LatestBuild.json` 中注明的版本。这两个文件的旧副本则使用仓库中的更新包。这些更新包保持在 17.0.0，再由该版本查找最新版本。

### 完整版所需的文件

部分功能需要仓库中没有的文件，因为这些文件属于其他开发者，或者体积很大。将它们放入一个数据文件夹，并使用 `-DataFolder` 启动脚本。子文件夹 `Common` 用于所有系统，`Windows`、`Linux` 和 `macOS` 分别用于对应的系统。其中文件的位置与 `Tools` 中相同：

| 文件或文件夹 | 功能 |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 和 PS2 游戏的标题 |
| `libcrypt.txt` | 欧版 PS1 游戏的 PS Classics 软件包 |
| `dkeydb.html` | PS3 映像的光盘密钥、Redump 数据库中的名称 |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF 封装、PSX 项目 |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | PSX 项目 |
| `PS2/FMCB` | 在记忆卡上安装 FreeMcBoot |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classics 软件包 |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | 主机信息和快捷操作 |
| `NPXS40169`, `NPXS20102` | 安装网页浏览器 |

缺少某个文件只会影响对应的功能。页面会显示文件名和应放入的文件夹。

应用从子文件夹 `Common` 中获取 `ps1ids.txt`、`ps2ids.txt` 和 `dkeydb.html`。对于 iOS 应用，用 `Build/iOS.sh` 的选项 `--lists` 指定此子文件夹。如果应用中没有这些文件，用户可以在设置中添加自己的文件。

### 模拟器

程序不附带模拟器。以下脚本会从各项目的页面下载最新的模拟器，进行检查，并在 `artifacts/release` 中为每个系统创建一个压缩包：

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

第一个脚本创建 Windows 和 Linux 的压缩包，第二个脚本创建 macOS 的压缩包，并且需要在 Mac 上运行。将这些压缩包与 Release 一起上传。如果压缩包的名称包含 `Emulators`，且结尾与程序文件相同，例如 `Emulators-win-x64.zip`，网站就会提供下载。

## 下载服务器的地址

部分较旧的文件没有官方页面，程序会从作者的服务器下载。该服务器的地址不包含在源代码中。构建程序和应用的发布版时，会从 `PSMultiTools.Core/Data/mirror.txt` 读取该地址。这个文件只有一行内容，并且会被 git 忽略。没有此文件，程序和应用也都能正常运行，并且可以在设置中输入地址。
