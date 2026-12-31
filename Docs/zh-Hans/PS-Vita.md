<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## 游戏库

添加包含应用文件夹（例如 `PCSB00360`）或软件包的文件夹。封面来自封面仓库，背景和音乐来自游戏备份。

点击大按钮，即可用模拟器 Vita3K 运行游戏。可以在 **模拟器** 页面更换程序。

## 工具

### 提取 PS Vita 软件包

使用程序 pkg2zip 解包软件包。Vita 游戏需要其 zRIF 密钥才能使用。密钥需自行输入，PS Multi Tools 不会查找密钥。包含 PSP 游戏、PS1 游戏和主题的软件包不需要密钥。

### 解密 PFS 内容

使用程序 psvpfsparser 解密游戏文件夹中受保护的文件。该文件夹必须包含 `sce_pfs`。输入游戏的 zRIF 密钥，用 NoNpDrm 制作的转储文件也需要密钥。只有自带密钥文件（`sealedkey`）的文件夹才不需要。

psvpfsparser 会向服务 `cma.henkaku.xyz` 请求一个取决于文件的密钥。该服务由他人运营，可能处于离线状态。此程序可在 Windows 和 Linux 上运行。

### 资源文件（RCO）

显示和保存 RCO 文件中的图片、音频和文本，详见 [PS5](PS5.md#资源文件rco)。
