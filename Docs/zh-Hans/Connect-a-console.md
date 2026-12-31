<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# 连接主机

电脑和主机必须在同一网络中。在 **设置 > 主机地址** 中输入主机的 IP 地址，只需输入一次，所有工具都会使用该地址。

可以在主机上查看地址：

| 主机 | 菜单 |
| --- | --- |
| PS3 | 设定 > 网络设定 > 设定与连接状态列表 |
| PS4 | 设定 > 网络 > 查看连接状态 |
| PS5 | 设定 > 网络 > 连接状态 > 查看连接状态 |

在路由器中为主机分配固定地址，否则重新启动后地址可能会改变。

[查找主机](Tools-for-all-consoles.md#查找主机) 会搜索网络，并自动填入地址。

## 主机上的服务

只有主机上运行着相应的服务时，主机才会响应。这些服务来自自制固件或 payload。

### PS3

| 服务 | 端口 | 提供者 |
| --- | --- | --- |
| FTP | 21 | webMAN MOD、multiMAN、IRISMAN |
| Web 界面 | 80 | webMAN MOD |

### PS4

| 服务 | 端口 | 提供者 |
| --- | --- | --- |
| Payload 接收服务 | 9090 | GoldHEN (BinLoader Server)。每接收一个 payload 后就会关闭，需要重新开启 |
| Payload 接收服务 | 9020, 9021 | 漏洞利用网页、ELF 加载器 |
| FTP | 2121 | GoldHEN |
| 软件包安装程序 | 12800 | Remote Package Installer |

### PS5

| 服务 | 端口 | 提供者 |
| --- | --- | --- |
| ELF 加载器 | 9020, 9021 | 漏洞利用、elfldr |
| FTP | 1337 | etaHEN、FTPS5 |
| FTP | 2121 | ftpsrv |
| 内核日志 | 3232, 9081 | klogsrv、etaHEN |
| 软件包安装程序 | 9090, 12800 | etaHEN |
| 软件包安装程序 | 12800 | pkg-sender 接收程序 |
| 软件包安装程序 | 9040 | ezRemote |
| Web 界面 | 8080 | websrv |
| Shell | 2323 | shsrv |
| Payload 管理器 | 8084 | Payload Manager |

PS5 页面上的工具 **端口检查** 会显示其中哪些服务有响应。

## PS5 上的操作顺序

1. 启动适用于您固件的漏洞利用。链接位于 **教程** 标签页。
2. 如果漏洞利用没有启动 ELF 加载器，发送一个 ELF 加载器或 etaHEN。
3. 使用需要 FTP 的工具之前，先发送 `ftpsrv` 或 etaHEN。
4. 在 PS Multi Tools 中打开工具。

这些 payload 位于 **下载** 标签页，可以用工具 **发送 payload** 发送。

## 电脑上的服务

有些功能的连接方向相反，由主机连接到电脑：

| 功能 | 电脑上的端口 |
| --- | --- |
| PS3 网络服务器（ps3netsrv） | 38008 |
| 发送 PKG | 19397；通过 GoldHEN 发送时还会使用 19398。第一个端口可以在该工具的页面上更改 |

防火墙必须允许这些连接。首次启动服务时，Windows 会询问，此时选择专用网络。在 Linux 上需要允许该端口，例如使用 `sudo ufw allow 38008/tcp`。

## 主机没有响应

1. 检查服务是否正在运行。主机重新启动后，需要重新启动服务。
2. 在主机上检查 IP 地址，它可能已经改变。
3. 对于 PS5，打开 **端口检查**；对于 PS3，打开 webMAN MOD 的 Web 界面。
4. 待机模式会关闭网络服务。
5. 在 macOS 上，在“系统设置”>“隐私与安全”>“本地网络”中允许 PS Multi Tools。在 iPhone 和 iPad 上，在“设置”>“隐私与安全”>“本地网络”中允许。
6. 电脑、手机或平板电脑上的 VPN 可能会使家庭网络不可见。可以关闭 VPN 进行测试。
