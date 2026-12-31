<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## 游戏库

添加包含软件包（`.pkg`）或已提取应用的文件夹。筛选器可以区分游戏、更新和追加内容。

- 点击大按钮，可以提取软件包，或用模拟器运行已提取的游戏。
- **商店信息** 显示 PlayStation Store 中的商品信息。
- **更多操作** 包含软件包信息、PARAM.SFO 编辑器、复制、重命名以及适用于该项的其他功能。
- 如果所选游戏带有音乐，会自动播放。

## 工具

### 提取 PS4 软件包

提取假签名软件包中的文件。零售版软件包需要构建时设置的 32 个字符的密码。未选择目标文件夹时，文件会保存到软件包旁边的文件夹中。

| 文件夹结构 | 结果 |
| --- | --- |
| 单个文件夹 | 文件按 PS4 使用的结构存放，其中包含 `sce_sys`。模拟器和游戏库可以读取 |
| Image0 和 Sc0 | 程序文件和系统文件位于不同的文件夹中，与索尼工具的输出相同 |

### PS Classics 软件包

用您自己的 PS1、PS2 或 PSP 游戏构建软件包。详见 [通用工具](Tools-for-all-consoles.md#ps-classics-软件包)。

### PPPwn

启动网络漏洞利用 PPPwn，适用于固件 7.50 至 11.00。

1. 用网线将 PS4 连接到此电脑，可以直接连接，也可以通过交换机连接。
2. 选择以太网适配器和 PS4 的固件。
3. 点击 **启动 PPPwn**。
4. 在 PS4 上打开“设定”>“网络”>“设定互联网连接”>“使用 LAN 连接线”>“自定义”>“PPPoE”。输入任意用户名和密码，然后测试连接。

Windows 需要驱动程序 [Npcap](https://npcap.com/#download)。缺少该驱动程序时，可以从页面打开其下载网页。在 Linux 和 macOS 上，使用此功能需要以管理员权限启动 PS Multi Tools。此功能在 FreeBSD 上无法使用。

如果前几次尝试失败，开启 **重试直到成功**。首次启动时，GoldHEN 必须位于 U 盘中。页面末尾的按钮可以复制或下载 GoldHEN。

### 写入 U 盘

将 `exfathax.img` 等映像写入 U 盘，并将结果与映像进行比较。

- 仅列出可移动 U 盘。硬盘、固态硬盘和当前系统所在的驱动器都不会出现。
- U 盘上的所有内容都会被擦除。确认提示中会显示 U 盘的名称和容量。
- 开始写入时会请求管理员权限。

### PUP 解包

将 PS4 或 PS5 的已解密更新文件（`.PUP.dec` 或 `.PUP`）拆分为各个部分。文件必须先在主机上解密。

### 商店信息

按内容 ID 显示产品的标题、说明、价格和图片。选择产品所属地区的商店。

## 主机

**主机** 标签页包含 [发送 PKG](PS5.md#发送-pkg)、[发送 payload](PS5.md#发送-payload)、[FTP 浏览器](Tools-for-all-consoles.md#ftp-浏览器) 以及 [截图和视频](Tools-for-all-consoles.md#截图和视频)。GoldHEN 为所有这些工具提供服务，详见 [连接主机](Connect-a-console.md)。
