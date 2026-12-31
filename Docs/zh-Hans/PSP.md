<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## 游戏库

添加包含光盘映像（`.iso`、`.cso`、`.zso`）、已提取的光盘、自制程序（`EBOOT.PBP`）或软件包的文件夹。游戏库会显示图标、背景、版本和所需固件，并播放音乐。

点击大按钮，即可用模拟器运行游戏。首次使用时需要选择程序，通常是 PPSSPP。之后可以在 **模拟器** 页面更改。

## 工具

### CSO 转换

压缩光盘映像，也可重新解压。

| 选项 | 含义 |
| --- | --- |
| CSO | 适用于所有自制固件和模拟器 |
| ZSO | 加载更快，需要较新的自制固件或 PPSSPP |
| 压缩级别 | 1 速度快，9 生成的文件最小 |
| 块大小 | 2 KB 在任何情况下都可用。较大的块会使文件更小，但并非所有程序都能读取 |

解压支持 CSO、ZSO 和 DAX。

### PBP 打包

- **解包 PBP** 会保存 `EBOOT.PBP` 的各个部分：PARAM.SFO、图标、背景、音频和程序数据。
- **构建 PBP** 用单独的文件创建 PBP 文件。只有 PARAM.SFO 是必需的，留空的字段会被略过。

### PBP 与 ISO 转换

将光盘映像打包为已签名的 `EBOOT.PBP`，也可从此类文件中提取映像。转换使用程序 IsoPbpConverter，仅适用于 Windows。
