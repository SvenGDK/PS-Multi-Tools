<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# 故障排除

## 程序无法启动

| 系统 | 操作方法 |
| --- | --- |
| Windows | 先解压整个压缩包。不要在压缩包内直接启动程序。 |
| Linux | 运行适用于您发行版的安装脚本，详见 [安装](Installation.md)。在终端中启动程序以查看消息。`Couldn't find a valid ICU package` 表示缺少软件包 `libicu`。 |
| macOS | “未打开 PSMultiTools.app”：点击 **完成**，然后在 **系统设置 > 隐私与安全** 中点击 **仍要打开**。如果在首次启动之前向程序中添加了文件，会出现“PSMultiTools.app 已损坏”。用 `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app` 移除下载标记。 |
| FreeBSD | 用 `kldstat` 检查模块 `linux64.ko` 是否已加载。`service linux start` 会加载该模块。 |
| Android | 应用需要 Android 8 或更高版本。“应用未安装：软件包与现有软件包存在冲突”表示设备上已有签名不同的版本，例如您自己构建的版本。先卸载该版本。 |
| iPhone 和 iPad | “不受信任的开发者”：在 **设置 > 通用 > VPN 与设备管理** 中信任您的 Apple 账户。“需要启用开发者模式”：在 **设置 > 隐私与安全** 中开启。“无法验证 App”：将设备连接到互联网，然后重试。“PS Multi Tools”不再可用：签名的 7 天有效期已过，[续签应用](Installation.md#续签或更新应用) 即可。 |

## 无法在 iPhone 或 iPad 上安装应用

| 问题 | 操作方法 |
| --- | --- |
| 电脑找不到设备 | 将设备解锁，然后点按 **信任**。尝试其他数据线。在 Windows 上，PS Multi Tools 需要 Microsoft Store 中的应用 Apple 设备 (Apple Devices)。将该应用打开一次。Sideloadly 需要的则是 Apple 网页上的 iTunes 和 iCloud。 |
| “This device has reached the maximum number of installed apps using a free developer profile” | 免费的 Apple 账户在每台设备上最多允许 3 个侧载的应用。删除其他应用中的一个。 |
| “Your maximum App ID limit has been reached” | 免费的 Apple 账户在 7 天内最多可以为 10 个不同的应用签名。等待几天，或使用其他 Apple 账户。 |
| “Could not find AltServer” | 在电脑上启动 AltServer。设备必须处于同一 Wi-Fi 网络中，或用数据线连接。 |
| Apple 账户登录失败 | 在 [account.apple.com](https://account.apple.com) 上检查密码。然后更新 PS Multi Tools 或您使用的其他程序。Apple 会不时更改其登录方式。 |
| “Apple 已锁定此账户” | 在 [iforgot.apple.com](https://iforgot.apple.com) 上解锁，或使用其他账户。例如，输错密码后，或长时间没有登录后，Apple 会锁定账户。 |
| “用于向 Apple 标识此电脑的服务器目前均不可用” | 这些服务器由志愿者运营。稍后重试，或使用其他程序。 |
| 您的账户中证书过多 | PS Multi Tools 会显示您账户中的证书。选择一个可以替换的旧证书。用该证书安装的应用将无法使用，重新安装后才能再次使用。 |

[安装](Installation.md#iphone-和-ipad) 说明了每个步骤。

## 无法用数据线在 Android 设备上安装应用

| 问题 | 操作方法 |
| --- | --- |
| 电脑找不到设备 | 在开发者选项中开启 **USB 调试**，并使用能够传输数据的 USB 线。部分厂商在其网页上提供 Windows 驱动程序。 |
| “在设备上允许 USB 调试” | 将设备解锁，并在设备询问时选择允许。如果没有出现询问，拔下数据线，然后重新连接。 |
| Linux 上的“您的用户没有使用此设备的权限” | 安装包含 udev 规则的软件包，例如 Debian 和 Ubuntu 上的 `android-sdk-platform-tools-common`，或 Arch 上的 `android-udev`。然后重新连接设备。 |
| “设备未允许安装” | 设备询问时，选择允许。如果是小米设备，在开发者选项中开启 **USB 安装**。 |

## 工具提示缺少程序或文件

消息会显示文件名和应放入的文件夹。将文件复制到该文件夹，或下载完整版。完整版包含的文件比更新多。
部分程序属于索尼，PS Multi Tools 不附带。详见 [外部程序](External-programs.md)。

杀毒软件可能会删除部分程序，因为这些程序会更改可执行文件或驱动器。恢复该文件，并将 PS Multi Tools 的文件夹添加到排除项。

## Linux 和 FreeBSD 上没有声音或视频

在 Linux 上安装 VLC，详见 [安装](Installation.md)。PS Multi Tools 会使用其库。没有这些库时，如果安装了 `mpv`、`ffplay` 或 `cvlc`，则用其播放音频。
在 FreeBSD 上安装 `ffmpeg` 或 `mpv`。在 FreeBSD 上无法在程序内播放视频。

## macOS 提示程序需要 Rosetta

Wine 和部分模拟器是为 Intel 处理器制作的。在终端中输入一次 `softwareupdate --install-rosetta` 即可。

## macOS 从临时文件夹启动程序

在您用“访达”移动 `PSMultiTools.app` 之前，都会出现这种情况。退出程序，将其移到文件夹 `Applications`（“应用程序”），然后从那里启动。否则更新和 `Tools` 中的文件无法使用。

## 程序内的页面显示为空白

这些页面需要系统的 WebView 组件：Windows 上为 WebView2（Windows 11 自带，Windows 10 可从 [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/) 获取），Linux 上为 WebKitGTK。如果缺少该组件，页面会显示一个用于打开浏览器的按钮，在 FreeBSD 上则始终如此。

## 下载失败

- “服务器上已没有该文件”：项目已移除该文件。点击箭头按钮打开项目页面。
- “此版本没有下载服务器的地址”：在 **设置 > 下载** 中输入地址，或使用官方版本。
- “下载文件的校验和错误”：传输过程中数据已损坏。重新开始下载。

## 报告问题

1. 打开 **关于 > 日志文件**。最新的文件带有今天的日期。在 Android 应用中可以保存或分享该文件，在 iPhone 和 iPad 应用中可以分享该文件。
2. 打开 **关于 > 报告问题**，描述操作步骤、您的系统和版本。
3. 附上日志文件。其中包含您文件的路径，因此先删除不想分享的内容。
