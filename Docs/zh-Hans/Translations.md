<!-- This guide comes from Translations/Guides/zh-Hans.po. Change its texts there, see Docs/Translations.md. -->

# 翻译

PS Multi Tools 支持 18 种语言：阿拉伯语、中文（简体和繁体）、荷兰语、英语、法语、德语、意大利语、日语、韩语、波斯语、波兰语、葡萄牙语（巴西和葡萄牙）、俄语、西班牙语（西班牙和拉丁美洲）以及土耳其语。

程序启动时使用系统的语言，如果不支持系统语言，则使用英语。可以在 [设置](Settings.md) 中选择语言。文档和网站 [psmulti.tools](https://psmulti.tools) 也支持这些语言。

## 更正翻译

文本位于文件夹 `Translations` 中，每种语言一个文件，例如德语为 `de.po`。可以在 GitHub 上更改，也可以使用处理此类文件的程序，例如 [Poedit](https://poedit.net)。

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| 行 | 含义 |
| --- | --- |
| `#.` | 对文本或其中各值的说明 |
| `#:` | 在源代码中的位置。对于多个程序共用的文本，这是其在桌面版中的位置 |
| `msgctxt` | 说明词语所指的含义 |
| `msgid` | 英语文本，不要更改 |
| `msgstr` | 译文 |

- `{0}`、`{1}` 等代表名称和数字。译文中必须包含所有这些占位符，顺序不限。
- `\n` 是换行符，应保留在原来的位置。
- 带数字的文本有多种形式：`msgstr[0]`、`msgstr[1]` 等。文件开头说明了每种形式对应的数字。
- 程序、文件和格式的名称保持不变。
- 拉丁美洲（`es-419.po`）和葡萄牙（`pt-PT.po`）的文件只包含与西班牙和巴西不同的文本。

`msgstr` 为空时会显示英语文本。以 pull request 的形式提交您的更改，或在 [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues) 中描述错误。

网站的文本位于 `www/src/texts` 中。

### 文档

文档的文本位于文件夹 `Translations/Guides` 中，例如德语为 `Translations/Guides/de.po`。`Docs/de`、`Docs/es` 等文件夹中翻译后的文档由这些文件生成，因此不要在其中更改任何内容。

- `[Settings](Settings.md)` 等链接的地址保持不变，只更改方括号中的文字。
- `**Send packages**` 是程序的按钮或页面。使用程序在您的语言中显示的词语。
- 反引号之间的所有内容保持不变，例如 `param.json`。

## 面向开发者

源代码中使用英语文本。`T("Open folder")` 翻译一条文本，`T($"{name} is saved.")` 翻译带值的文本，`T(count, $"{count} file", $"{count} files")` 翻译带数字的文本。视图使用 `{lang:T 'Open folder'}`。对于有多种含义的词语，可以附加说明：`T("Free", "space on a drive")`。

Android 和 iOS 应用使用相同的文件。在其源代码中，文本的写法如下：`t("Open folder")`、`t("{0} is saved.", name)` 和 `t(count, "{0} file", "{0} files", count)`。所有程序共用的文本只需翻译一次，因此应使用相同的措辞。由 iOS 自身显示的文本（例如请求权限时）位于 `PSMultiTools.iOS/App/Shell/SystemTexts.swift` 中。

更改后运行：

```
dotnet run --project Build/Translations
```

它会将新文本写入所有文件，移除旧文本，并保留译文。它还会生成翻译后的文档，以及用于 Linux 应用程序菜单和 macOS 的文本。加上 `-- check` 时，它只报告缺失的内容。发布脚本会运行此检查，如果缺少译文就会停止。

### 添加语言

1. 将语言及其复数规则添加到 `PSMultiTools.Core/Languages/Language.cs` 的列表中。应用在 `Language.kt` 和 `Language.swift` 中有相同的列表。Android 还需要在 `res/xml/languages.xml` 中添加，iOS 还需要在 `Info.plist` 中添加。
2. 运行上面的命令。它会在 `Translations` 和 `Translations/Guides` 中创建新文件。
3. 翻译这些文件。
4. 使用其他文字的语言可能需要在 `PSMultiTools/Languages/AppLanguage.cs` 中指定字体。
5. 运行 `dotnet run --project Build/Website`，并添加网站的文本，详见 `www/README.md`。
6. 将该语言添加到 `README.md` 的列表中。
