<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## 游戏库

添加包含光盘映像的文件夹：ISO、CSO、ZSO 或带 CUE 的 BIN。标题取自光盘上的标题 ID，封面和游戏数据来自 psxdatacenter.com。

- 点击大按钮，即可用 PCSX2 运行游戏。
- **发送到 PS4 或 PS5** 会打开“发送 payload”并填入该游戏。主机通过 mast1c0re 及其 Network Game Loader 启动游戏，详见 [PS5](PS5.md#发送-payload)。
- **创建 PSX 项目** 会为 PSX DVR 的硬盘准备游戏。
- **更多操作** 可以压缩、转换和复制游戏。

## 工具

### ESR 补丁

ESR 可以在没有改装芯片的 PS2 上启动刻录的游戏。该补丁会让主机将光盘识别为视频 DVD。

1. 选择 DVD 游戏的 ISO。CD 游戏无法使用 ESR。
2. 点击 **添加补丁**。如果文件本身必须保持不变，开启 **保留原文件，更改副本**。
3. 将映像刻录到 DVD-R，然后在 PS2 上用 ESR 启动。

**移除补丁** 可将映像完全恢复原样。

### KELF 封装

将 PS2 程序（`.elf`）放入 PS2 硬盘和 PSX 菜单能够启动的容器。选择文件所用的主机。PSX 和 PS2 会查找名为 `EXECUTE.KELF` 的文件。

### PAK 归档文件和 STAR 软件包

两个页面的使用方法相同。**打开归档文件** 会列出其中的文件，并可提取一个、多个或全部文件。**创建归档文件** 会构建新的归档文件：

- PAK 归档文件需要清单，即每个文件占一行的文本文件。**保存清单** 可为现有归档文件生成清单。
- STAR 软件包要求所选文件夹中有 `metadata.xml` 和 `install.txt`。

### 金手指转换

将 PCSX2 的 PNACH 金手指转换为 Open PS2 Loader 的 RAW 代码，也可反向转换。粘贴文本或打开文件，结果会立即显示。

**从游戏获取名称** 会从光盘映像中读取 ID 和校验和。PCSX2 和 Open PS2 Loader 会按此名称查找金手指文件。

### 记忆卡

读取和写入 PS2 记忆卡。支持以下两种：

| 记忆卡 | 使用方法 |
| --- | --- |
| PCSX2（`.ps2`）、PS3（`.vm2`）和 Open PS2 Loader（`.bin`）的映像文件 | 直接打开，或用 **新建映像** 创建空的记忆卡 |
| 实体记忆卡 | 需要 PS3 的记忆卡适配器（CECHZM1）和 8 MB 的原装 PS2 记忆卡 |

打开记忆卡后，可以添加和提取文件与文件夹、创建文件夹、删除以及格式化。**记忆卡 > 将记忆卡保存为映像** 可为实体记忆卡保留一份安全备份。更改记忆卡之前，先进行此操作。

**安装 FreeMcBoot 1.94** 会将 FreeMcBoot 复制到记忆卡，需要 4 到 5 分钟。在此期间不要断开适配器。

在 Windows 上，适配器需要驱动程序。缺少驱动程序时，页面会提供安装。Linux 需要一条允许使用适配器的规则，页面会显示要复制的那一行。

适配器中的 PS1 记忆卡可以保存为映像，但无法写入 PS1 记忆卡。

### 更多工具

- **BIN/CUE 转换** 和 **POPS 转换**：详见 [PS1](PS1.md#工具)。
- **CSO 转换**：详见 [PSP](PSP.md#cso-转换)。Open PS2 Loader 可以读取 ZSO 文件，但不能读取 CSO 文件。
- **光盘刻录**：详见 [通用工具](Tools-for-all-consoles.md#光盘刻录)。
