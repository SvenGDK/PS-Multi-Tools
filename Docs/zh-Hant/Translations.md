<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# 翻譯

PS Multi Tools 支援 18 種語言：阿拉伯文、中文（簡體和繁體）、荷蘭文、英文、法文、德文、義大利文、日文、韓文、波斯文、波蘭文、葡萄牙文（巴西和葡萄牙）、俄文、西班牙文（西班牙和拉丁美洲）和土耳其文。

程式會以您系統的語言啟動，如果系統使用的是其他語言，則以英文啟動。可以在[設定](Settings.md)中選擇語言。指南和網站 [psmulti.tools](https://psmulti.tools) 也有相同的語言。

## 修正翻譯

文字位於資料夾 `Translations`，每種語言一個檔案，例如德文為 `de.po`。可以在 GitHub 上變更，或使用處理這種檔案的程式，例如 [Poedit](https://poedit.net)。

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| 行 | 說明 |
| --- | --- |
| `#.` | 對文字或其中的值的說明 |
| `#:` | 在原始碼中的位置。如果多個程式都有這段文字，則為在桌面版中的位置 |
| `msgctxt` | 說明字詞採用哪一種意思 |
| `msgid` | 英文文字。不要變更 |
| `msgstr` | 譯文 |

- `{0}`、`{1}` 等代表名稱和數字。每一個都必須出現在譯文中，順序不限。
- `\n` 是換行。讓它保留在原來的位置。
- 含有數字的文字有多種形式：`msgstr[0]`、`msgstr[1]` 等。檔案的開頭說明了哪種形式對應哪個數字。
- 程式、檔案和格式的名稱維持不變。
- 拉丁美洲（`es-419.po`）和葡萄牙（`pt-PT.po`）的檔案只包含與西班牙和巴西不同的文字。

如果 `msgstr` 是空白的，會顯示英文文字。以 pull request 提交您的變更，或在 [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues) 中說明錯誤。

網站的文字位於 `www/src/texts`。

### 指南

指南的文字位於資料夾 `Translations/Guides`，例如德文為 `Translations/Guides/de.po`。`Docs/de`、`Docs/es` 等資料夾中翻譯後的指南由這些檔案產生，因此不要變更那裡的任何內容。

- `[Settings](Settings.md)` 等連結會保留其位址。只變更方括號中的文字。
- `**Send packages**` 是程式的按鈕或頁面。使用程式在您的語言中顯示的字詞。
- 反引號之間的所有內容維持不變，例如 `param.json`。

## 開發者說明

原始碼中的文字是英文。`T("Open folder")` 會翻譯一段文字，`T($"{name} is saved.")` 會翻譯含有值的文字，`T(count, $"{count} file", $"{count} files")` 會翻譯含有數字的文字。View 使用 `{lang:T 'Open folder'}`。對於有多種意思的字詞，加上說明會有幫助：`T("Free", "space on a drive")`。

Android 和 iOS 應用程式使用相同的檔案。在它們的原始碼中，文字的形式如下：`t("Open folder")`、`t("{0} is saved.", name)` 和 `t(count, "{0} file", "{0} files", count)`。所有程式共用的文字，譯者只需處理一次，因此要使用相同的字詞。由 iOS 本身顯示的文字，例如要求權限時的文字，位於 `PSMultiTools.iOS/App/Shell/SystemTexts.swift`。

變更後，執行：

```
dotnet run --project Build/Translations
```

它會將新文字寫入所有檔案、移除舊文字，並保留譯文。它也會寫入翻譯後的指南，以及 Linux 應用程式選單和 macOS 用的文字。加上 `-- check` 時，它只會回報缺少的內容。發行指令碼會執行這項檢查，如果有翻譯缺漏就會停止。

### 新增語言

1. 將語言及其數字規則加入 `PSMultiTools.Core/Languages/Language.cs` 中的清單。應用程式在 `Language.kt` 和 `Language.swift` 中有相同的清單。Android 還需要將它加入 `res/xml/languages.xml`，iOS 則需要加入 `Info.plist`。
2. 執行上方的指令。它會在 `Translations` 和 `Translations/Guides` 中建立新檔案。
3. 翻譯這些檔案。
4. 使用其他文字的語言，可能需要在 `PSMultiTools/Languages/AppLanguage.cs` 中指定字型。
5. 執行 `dotnet run --project Build/Website`，並加入網站的文字，詳見 `www/README.md`。
6. 將語言加入 `README.md` 中的清單。
