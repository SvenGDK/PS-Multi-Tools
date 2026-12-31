<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# 安装

PS Multi Tools 可在 Windows、Linux、macOS 和 FreeBSD 上运行，也有适用于 Android、iPhone 和 iPad 的应用。程序自带 .NET 运行时，无需另外安装。

| 系统 | 要求 |
| --- | --- |
| Windows | Windows 10 或 11，64 位 |
| Linux | 带有桌面环境的 64 位电脑（x86-64），2019 年或更新的发行版（glibc 2.28） |
| macOS | macOS 14 或更高版本，Apple Silicon 或 Intel |
| FreeBSD | FreeBSD 14 或更高版本，并启用 Linux 兼容层 |
| Android | Android 8 或更高版本的手机、折叠屏设备或平板电脑 |
| iPhone 和 iPad | iOS 17、iPadOS 17 或更高版本，一个 Apple 账户，首次安装时还需要一台电脑 |

## Windows

1. 从 [发布页面](https://github.com/SvenGDK/PS-Multi-Tools/releases) 下载最新的 Windows 版。
2. 将压缩包解压到您有写入权限的文件夹，例如 `C:\PS Multi Tools`。不要使用 `C:\Program Files`，因为更新需要写入权限。
3. 启动 `PSMultiTools.exe`。

部分工具需要驱动程序。缺少驱动程序时，工具的页面会给出提示：

| 驱动程序 | 用途 |
| --- | --- |
| 记忆卡适配器（可在 **记忆卡** 页面安装） | 实体 PS2 记忆卡 |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD 驱动程序（可在 PSX 的 **项目** 页面安装） | 通过网络访问 PSX 的硬盘 |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | 将 PSX 的分区显示为驱动器 |

少数外部程序需要 Microsoft 的 C++ 运行时。大多数电脑已安装第一个：

| 运行时 | 用途 |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | 通过网络访问 PSX 的硬盘 |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | 解密 PS Vita 内容 |

## Linux

1. 下载最新的 Linux 版并解压，例如解压到 `~/PS Multi Tools`。
2. 运行一次适用于您发行版的安装脚本。它会安装程序所需的软件包，并将程序添加到应用程序菜单：

| 发行版 | 脚本 |
| --- | --- |
| Debian、Ubuntu、Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux、Manjaro、CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. 启动 `./PSMultiTools`，或从应用程序菜单启动。

脚本支持两个选项。`--minimal` 仅安装程序启动所需的内容。`--dry-run` 只显示命令，不做任何更改。
如果系统中没有 `sudo`，用 `su` 切换到 root 用户，然后运行脚本。程序仍然属于拥有其文件夹的用户。

如果您想自行安装软件包，可以参考以下分组：

| 用途 | Debian 和 Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| 启动程序 | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| 声音和视频 | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| 程序内的网页 | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| 刻录光盘 | xorriso | xorriso | libisoburn |
| PS3 的记忆卡适配器 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| 解密 PS Vita 内容 | libcurl4 | libcurl | curl |
| PSX 的硬盘 | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| 将光盘映像挂载为驱动器 | udisks2 | udisks2 | udisks2 |
| 模拟器（来自发布页面的压缩包） | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| 日文、韩文和中文字符 | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows 程序 | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

除第一行外，其余均为可选。缺少某个软件包时，只有对应的功能不可用。

程序本身可以在 2019 年及以后的发行版上启动。有两个外部程序需要较新的发行版：

| 功能 | 最低要求的发行版 |
| --- | --- |
| 在 PSX 的硬盘上安装游戏 | Debian 12、Ubuntu 22.04、Fedora 35 |
| 为 PS5 程序签名 | Debian 13、Ubuntu 24.04、Fedora 39 |

如果通过 Wine 使用 `at9tool` 等 Windows 程序，运行一次 `./Installers/WineVCRuntimes.sh`，不要使用 sudo。它会安装这些程序所需的 C++ 运行时。

## macOS

1. 下载适用于您 Mac 的版本：Apple Silicon 选择 `osx-arm64`，Intel 选择 `osx-x64`。
2. 解压后，将 `PSMultiTools.app` 移到文件夹 `Applications`（“应用程序”）。只有在该文件夹中，更新和您自己的文件才能正常使用。
3. 启动程序。由于没有 Apple 的付费证书，macOS 会提示无法验证该程序。点击 **完成**。
4. 打开 **系统设置 > 隐私与安全**，向下滚动，然后点击 **仍要打开**。此步骤只需进行一次。
5. macOS 会询问是否允许程序查找本地网络上的设备。选择允许，否则无法连接任何主机。

也可以在终端中移除下载标记，以代替第 3 步和第 4 步：

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

部分功能使用 [Homebrew](https://brew.sh) 的软件包：

| Homebrew 软件包 | 用途 |
| --- | --- |
| `brew install libusb libusb-compat` | PS3 的记忆卡适配器 |
| `brew install openssl@3` | 解密 PSP 程序 |
| `brew install --cask macfuse` | 将 PSX 的分区显示为文件夹 |
| `brew install --cask wine-stable` | `at9tool` 等 Windows 程序 |

附带的所有程序都能在 Apple 和 Intel 处理器上运行。在 Apple 处理器上，Wine 和部分模拟器需要 Rosetta，可以用 `softwareupdate --install-rosetta` 安装。

## FreeBSD

FreeBSD 版 PS Multi Tools 就是 Linux 版程序，在 Linux 兼容层中运行。

1. 下载 Linux 版并解压。
2. 用 `su` 切换到 root 用户，或使用 `sudo` 或 `doas`，然后运行 `./Installers/FreeBSD_Installer.sh`。脚本会启用 Linux 兼容层，并安装所需的软件包。已安装的软件包不会改变。
3. 以普通用户身份启动 `./PSMultiTools`，或从应用程序菜单启动。

要显示日文、韩文或中文，安装 `noto-jp`、`noto-kr`、`noto-sc` 或 `noto-tc`。

如果 `pkg` 询问有关较新 FreeBSD 版本的问题，回答 `n`，并先用 `freebsd-update` 更新系统。较新版本的软件包可能无法在您的版本上启动。

以下功能在 FreeBSD 上无法使用，因为其 Linux 兼容层无法访问硬件，或缺少某个库。相应页面会给出提示：

- PSX 的硬盘
- PS3 的记忆卡适配器。记忆卡的映像文件可以使用
- PPPwn
- 为 PS5 程序签名
- 程序内的网页和视频。网页会在您的浏览器中打开

## Android

1. 在设备上打开 [发布页面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下载名称以 `android.apk` 结尾的文件。
2. 打开该文件。Android 会询问是否允许浏览器安装应用。选择允许。
3. 启动 **PS Multi Tools**。

您也可以用电脑上的 PS Multi Tools，通过数据线[安装应用](Tools-for-all-consoles.md#手机和平板电脑应用)。没有数据线时，它会显示一个二维码，扫描即可代替第 1 步。

工具首次需要某项权限时，应用会请求该权限：

| 权限 | 用途 |
| --- | --- |
| 附近的设备（Android 17 及更高版本） | 所有连接到您网络中主机的功能 |
| 通知（Android 13 及更高版本） | 使用其他应用时，显示传输和下载的进度 |
| 文件（仅限 Android 8 至 10） | 将文件保存到文件夹 `Download/PS Multi Tools` |
| 访问 U 盘（每个 U 盘单独授权） | 工具“写入 U 盘” |

[Android](Android.md) 页面介绍应用并列出其工具。

## iPhone 和 iPad

App Store 中没有这款应用，其文件也没有签名。iOS 只启动已签名的应用，因此需要您自己为应用签名：电脑上的程序会用您的 Apple 账户完成签名并安装应用。这种方式称为侧载。免费的 Apple 账户即可。

### 使用 PS Multi Tools 安装

适用于 Windows、macOS 和 Linux 的 PS Multi Tools 可以直接为应用签名并安装。您需要一根 USB 数据线。

1. 在 Windows 上，从 Microsoft Store 安装免费应用 [Apple 设备 (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k)，并打开一次。在 Linux 上，安装软件包 `usbmuxd`。在 Mac 上无需安装任何内容。
2. 启动 PS Multi Tools，在主页上点击 **安装应用**。
3. 用数据线连接设备，并将其解锁。设备会出现在列表中。
4. 点击 **安装**。当设备询问是否信任此电脑时，点按 **信任**，然后输入设备密码。
5. 输入您的 Apple 账户及其密码。然后输入验证码，Apple 会将其发送到您的其他设备，或通过短信发送。
6. 继续进行 [首次启动](#首次启动)。安装完成后，页面也会显示这些步骤。

程序会从 GitHub 下载最新版本，并检查其 SHA-256 值。然后从 Apple 获取证书、App ID 和描述文件，用它们为应用签名，再将应用复制到设备。下次只需点击 **重新安装**。

您的密码仅由 Apple 验证，程序绝不会保存。如果您不想为此使用自己的账户，可以另外创建一个账户。它不必是设备上使用的账户。[手机和平板电脑应用](Tools-for-all-consoles.md#手机和平板电脑应用) 说明了谁会获得哪些数据。

### 使用其他程序安装

以下程序也可以安装应用。AltStore 和 SideStore 无需数据线即可续签应用：

| 程序 | 电脑 | 续签方式 |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows、macOS | 您需要每 7 天重新安装一次应用。设备已连接或在同一 Wi-Fi 网络中时，Sideloadly 可以自动完成 |
| [AltStore Classic](https://altstore.io) | Windows、macOS | 由设备上的 AltStore 续签应用。电脑必须开机，并处于同一 Wi-Fi 网络中 |
| [SideStore](https://sidestore.io) | Windows、macOS、Linux | 由设备上的 SideStore 续签应用。仅首次安装时需要电脑 |
| [Xcode](https://developer.apple.com/xcode/) | macOS | 面向开发者。从源代码构建应用，详见 [构建](Building.md#ios-应用) |

这些程序属于其他开发者，因此只应从链接的页面下载。它们同样会要求输入您的 Apple 账户及其密码。

### 使用 Sideloadly 安装

1. 在 Windows 上，从 Apple 网页安装 iTunes 和 iCloud。Microsoft Store 中的版本无法使用。Sideloadly 的下载页面提供了正确版本的链接。
2. 安装并启动 [Sideloadly](https://sideloadly.io)。
3. 在电脑上打开 [发布页面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下载名称以 `ios.ipa` 结尾的文件。
4. 用数据线连接设备，解锁设备，然后点按 **信任**。
5. 将文件拖到 Sideloadly 的窗口中，输入您的 Apple 账户，然后点击 **Start**。输入 Apple 发送给您的验证码。
6. 继续进行 [首次启动](#首次启动)。

### 使用 AltStore 安装

1. 在电脑上安装 AltServer，在设备上安装 AltStore。AltStore 提供了 [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) 和 [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos) 的完整步骤。使用 AltStore Classic。AltStore PAL 只能安装经 Apple 检查的应用。
2. 在设备上打开 [发布页面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下载名称以 `ios.ipa` 结尾的文件。
3. 打开 AltStore，前往 **My Apps**，点按 **+** 并选择该文件。电脑上必须正在运行 AltServer。
4. 继续进行 [首次启动](#首次启动)。

AltStore 需要 iOS 17.4 或更高版本。

### 使用 SideStore 安装

1. 在电脑上用程序 iloader 安装 SideStore。SideStore 提供了 Windows、macOS 和 Linux 的 [完整步骤](https://docs.sidestore.io/docs/installation/prerequisites)。
2. 在设备上打开 [发布页面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下载名称以 `ios.ipa` 结尾的文件。
3. 开启您在设置 SideStore 时配置的 VPN。它只连回您自己的设备，不使用任何服务器。
4. 打开 SideStore，前往 **My Apps**，点按 **+** 并选择该文件。
5. 继续进行 [首次启动](#首次启动)。

SideStore 仍是测试版。在 Linux 上，也可以用 [iloader](https://iloader.app) 直接安装该文件，但之后每 7 天需要重复一次。

### 首次启动

1. 在设备上打开 **设置 > 通用 > VPN 与设备管理**，点按您的 Apple 账户，然后点按 **信任**。从 iOS 18 开始，设备会为此重新启动：点按 **允许并重启** 确认。
2. 打开 **设置 > 隐私与安全 > 开发者模式**，开启该模式并重新启动设备。重新启动后，确认提示并输入设备密码。iOS 会提示这会降低设备的安全性。没有开启开发者模式时，iOS 不会启动任何侧载的应用。
3. 启动 **PS Multi Tools**。首次连接主机时，iOS 会询问是否允许应用查找本地网络上的设备。选择允许，否则无法连接任何主机。

第 1 步和第 2 步只需进行一次。AltStore 和 SideStore 在自身的安装过程中就会要求完成这两步。

| 权限 | 用途 |
| --- | --- |
| 本地网络 | 所有连接主机的功能 |
| 通知 | 使用其他应用时，显示有关任务的消息 |
| 照片（仅添加） | 将主机的截图和视频保存到照片图库 |

### 续签或更新应用

- 7 天后，iOS 不再启动应用，并提示应用不再可用。使用相同的程序和相同的 Apple 账户重新安装该文件。
- AltStore 和 SideStore 会在后台续签应用。如果续签失败，打开它们并点按 **Refresh All**。
- 有新版本时，应用会提示您。在 **关于** 页面点击 **下载**，然后按首次安装的方法安装新文件。

续签或更新之前不要删除应用，这样您的设置和文件就会保留。

### 免费 Apple 账户的限制

[Apple 设定了以下限制](https://developer.apple.com/help/account/basics/about-your-developer-account)，所有侧载的应用合并计算：

| 限制 | 含义 |
| --- | --- |
| 7 天 | 应用可以使用 7 天，之后需要续签 |
| 每台设备 3 个应用 | AltStore 和 SideStore 也计算在内 |
| 7 天内 10 个 App ID | 每个侧载的应用至少需要一个。PS Multi Tools 需要一个 |
| 7 天内 3 台设备 | 最多可以在 3 台设备上安装应用 |

加入付费的 [Apple Developer Program](https://developer.apple.com/programs/) 后，应用最长可以使用一年。

[iPhone 和 iPad](iOS.md) 页面介绍应用并列出其工具。

## 模拟器

发布页面还提供适用于您系统的模拟器压缩包，例如 `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`。只有在电脑上运行游戏备份时才需要它。

| 系统 | 模拟器 | 操作方法 |
| --- | --- | --- |
| Windows | PCSX2、RPCS3、shadPS4、PPSSPP、Vita3K、ePSXe | 将压缩包解压到 PS Multi Tools 的文件夹。解压后，文件夹 `Emulators` 应与 `PSMultiTools.exe` 位于同一位置 |
| Linux | PCSX2、RPCS3、shadPS4、PPSSPP、Vita3K | 将压缩包解压到 PS Multi Tools 的文件夹。解压后，文件夹 `Emulators` 应与 `PSMultiTools` 位于同一位置 |
| macOS，Apple Silicon | RPCS3、PPSSPP、Vita3K | 将模拟器移到文件夹 `Applications`（“应用程序”） |
| macOS，Intel | PCSX2、RPCS3、shadPS4、Vita3K | 将模拟器移到文件夹 `Applications`（“应用程序”） |

要在 Linux 和 macOS 上运行 PS1 游戏，需自行安装 [DuckStation](https://www.duckstation.org)。其许可证不允许他人分发。**模拟器** 页面会显示找到了哪些模拟器，也会使用您自行安装的模拟器。在 FreeBSD 上，用 `pkg` 安装模拟器。

## 更新

程序会在启动时检查新版本。可以在设置中关闭此功能。

1. 打开 **关于**，点击 **检查更新**。
2. 点击 **安装并重新启动**。程序会下载更新包，检查其 SHA-256 值，替换自身的文件，然后重新启动。您的设置和 `Tools` 中您自己的文件会保留。

如果某个文件无法替换，旧版本会保持完整，并在重新启动后告诉您原因。

版本 17 之前的版本使用自带的更新功能。它会下载版本 17，并在首次启动时移除旧版本的约 300 个文件。

Android 应用也会提示有新版本。在 **关于** 页面点击 **下载**，然后打开下载的文件。您的设置会保留。

iPhone 和 iPad 应用同样会提示有新版本。[直接覆盖安装](#续签或更新应用) 即可。

## 程序保存文件的位置

| | Windows | Linux 和 FreeBSD | macOS |
| --- | --- | --- | --- |
| 设置和日志 | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| 封面和临时文件 | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

首次启动时，会沿用版本 16 的设置（`psmt-config.ini`）。

在 iPhone 或 iPad 上安装后，设置文件夹中还会有文件 `apple.dat`。其中包含您的登录信息和签名所用的密钥，但不包含您的密码。只有您自己的用户可以读取该文件。在 **手机和平板电脑应用** 页面点击 **退出登录** 即可移除登录信息。

在 Android 上，设置、封面和临时文件保存在应用内部。工具创建的文件保存在 `Download/PS Multi Tools` 中。可以在设置中选择其他文件夹。

在 iPhone 和 iPad 上，设置、封面和临时文件同样保存在应用内部。工具创建的文件位于“文件”应用的 **我的 iPhone > PS Multi Tools** 或 **我的 iPad > PS Multi Tools** 中。可以在设置中选择其他文件夹。

## 卸载程序

删除程序的文件夹，以及上表中的两个文件夹。在 Linux 上，还需删除 `~/.local/share/applications/ps-multi-tools.desktop`。
如果您已将 `.pkg` 文件设置为用 PS Multi Tools 打开，先在设置中关闭此选项。

在 Android 上，像卸载其他应用一样卸载即可。`Download/PS Multi Tools` 中的文件会保留。

在 iPhone 和 iPad 上，像删除其他应用一样删除即可。iOS 也会删除应用在“文件”应用中的文件夹，因此先将要保留的文件移到其他位置。
