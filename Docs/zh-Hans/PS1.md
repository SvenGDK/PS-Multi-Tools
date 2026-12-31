<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## 游戏库

添加包含光盘映像的文件夹：带 CUE 的 BIN、ISO，以及用于 POPS 的 VCD 文件。包含多个 BIN 文件的游戏显示为一项。

- 标题和地区取自光盘上的标题 ID。封面和游戏数据来自 psxdatacenter.com，并会保留供以后使用。
- 点击大按钮，即可用模拟器运行游戏。首次使用时需要选择程序，例如 DuckStation。之后可以在 **模拟器** 页面更改。
- **更多操作** 可以转换游戏、显示其网页、复制文件，以及为 PSX DVR 创建项目。
- 如果光盘的常规位置没有标题 ID，**在整个文件中搜索 ID** 会读取整个映像。

## 工具

### BIN/CUE 转换

| 操作 | 结果 |
| --- | --- |
| 将轨道转换为 ISO 和 WAV | 每条轨道一个文件，数据保存为 ISO，音频保存为 WAV |
| 合并为一个 BIN | 一个包含所有轨道的 BIN 文件，以及新的 CUE 文件 |
| 按轨道拆分 | 每条轨道一个 BIN 文件，以及新的 CUE 文件 |
| 创建 TOC | TOC 文件。用于 PS4 的 PS1 软件包需要此文件，才能支持带有音乐轨道的游戏 |

选择 CUE 文件，程序会通过它们找到 BIN 文件。没有 CUE 文件的 BIN 文件视为一条数据轨道。未选择文件夹时，新文件会保存在源文件旁边。

### POPS 转换

创建 VCD 文件，即 PS2 和 PSX 上的 PS1 模拟器 POPS 所用的格式，也可将其转换回 BIN 和 CUE。

| 选项 | 用途 |
| --- | --- |
| 轨道起始位置 | 音乐播放过早或过晚的游戏 |
| 将视频模式改为 NTSC 并移动画面（vmode） | 画面偏移或黑屏的 PAL 游戏 |
| 启用金手指（trainer） | 三个已知发行版本中的隐藏测试菜单 |

硬盘上的 POPS 要求文件名为 `IMAGE0.VCD`。POPStarter 接受任意名称。

### 更多工具

- **记忆卡** 可将 PS3 记忆卡适配器中的 PS1 记忆卡保存为映像，详见 [PS2](PS2.md#记忆卡)。
- **PS Classics 软件包** 可构建用于 PS4 或 PS5 的软件包，详见 [通用工具](Tools-for-all-consoles.md#ps-classics-软件包)。
- **光盘刻录** 可将映像写入 CD-R，详见 [通用工具](Tools-for-all-consoles.md#光盘刻录)。
