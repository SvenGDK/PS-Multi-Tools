<!-- This guide comes from Translations/Guides/ja.po. Change its texts there, see Docs/Translations.md. -->

# 翻訳

PS Multi Toolsは、18の言語に対応しています: アラビア語、中国語（簡体字、繁体字）、オランダ語、英語、フランス語、ドイツ語、イタリア語、日本語、韓国語、ペルシア語、ポーランド語、ポルトガル語（ブラジル、ポルトガル）、ロシア語、スペイン語（スペイン、ラテンアメリカ）、トルコ語。

プログラムは、システムの言語で起動します。その言語に対応していない場合は、英語で起動します。言語は[設定](Settings.md)で選択できます。ガイドとWebサイト[psmulti.tools](https://psmulti.tools)も、同じ言語に対応しています。

## 翻訳を修正する

テキストは`Translations`フォルダーにあり、言語ごとに1つのファイルになっています（例: ドイツ語は`de.po`）。GitHub上で変更することも、[Poedit](https://poedit.net)のような専用のプログラムで変更することもできます。

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| 行 | 意味 |
| --- | --- |
| `#.` | テキストまたはその値の説明 |
| `#:` | ソースコード内の場所。複数のプログラムで使われるテキストの場合は、パソコン版での場所です。 |
| `msgctxt` | 単語がどの意味で使われているかを示します。 |
| `msgid` | 英語のテキスト。変更しないでください。 |
| `msgstr` | 翻訳 |

- `{0}`、`{1}`などは、名前や数値を表します。翻訳には、これらをすべて含めてください。順序は自由です。
- `\n`は改行です。位置を変えないでください。
- 数を含むテキストには、`msgstr[0]`、`msgstr[1]`など、複数の形があります。どの形がどの数に対応するかは、ファイルの先頭に書かれています。
- プログラム、ファイル、形式の名前は、そのまま残します。
- ラテンアメリカ（`es-419.po`）とポルトガル（`pt-PT.po`）のファイルには、スペインとブラジルのものと異なるテキストだけが入っています。

`msgstr`が空の場合は、英語のテキストが表示されます。変更はプルリクエストとして送るか、間違いを[Issue](https://github.com/SvenGDK/PS-Multi-Tools/issues)で報告してください。

Webサイトのテキストは、`www/src/texts`にあります。

### ガイド

ガイドのテキストは、`Translations/Guides`フォルダーにあります（例: ドイツ語は`Translations/Guides/de.po`）。`Docs/de`や`Docs/es`などにある翻訳済みのガイドは、これらのファイルから作成されます。そのため、翻訳済みのガイドは直接変更しないでください。

- `[Settings](Settings.md)`のようなリンクでは、アドレスをそのまま残します。変更するのは、角かっこの中の言葉だけです。
- `**Send packages**`は、プログラムのボタンまたはページです。お使いの言語でプログラムに表示される言葉を使ってください。
- バッククォートで囲まれた部分は、すべてそのまま残します（例: `param.json`）。

## 開発者向け

ソースコードには、英語のテキストが入っています。`T("Open folder")`はテキスト、`T($"{name} is saved.")`は値を含むテキスト、`T(count, $"{count} file", $"{count} files")`は数を含むテキストを翻訳します。ビューでは、`{lang:T 'Open folder'}`を使います。複数の意味がある単語には、説明を付けると役立ちます: `T("Free", "space on a drive")`。

AndroidとiOSのアプリも、同じファイルを使います。アプリのソースコードでは、テキストは次のように書きます: `t("Open folder")`、`t("{0} is saved.", name)`、`t(count, "{0} file", "{0} files", count)`。同じテキストを使えば、すべてのプログラムの翻訳が一度で済みます。そのため、同じ言葉を使ってください。権限を求めるときなど、iOS自体が表示するテキストは、`PSMultiTools.iOS/App/Shell/SystemTexts.swift`にあります。

変更した後は、次のコマンドを実行します:

```
dotnet run --project Build/Translations
```

このコマンドは、新しいテキストをすべてのファイルに書き込み、古いテキストを削除します。翻訳はそのまま残ります。翻訳済みのガイドと、Linuxのアプリケーションメニュー用とmacOS用のテキストも書き出します。`-- check`を付けると、足りないものを報告するだけになります。リリーススクリプトはこのチェックを実行し、翻訳が足りない場合は停止します。

### 言語を追加する

1. `PSMultiTools.Core/Languages/Language.cs`の一覧に、数の規則とともに言語を追加します。アプリでは、`Language.kt`と`Language.swift`に同じ一覧があります。さらに、Androidでは`res/xml/languages.xml`、iOSでは`Info.plist`にも追加が必要です。
2. 上のコマンドを実行します。`Translations`と`Translations/Guides`に、新しいファイルが作成されます。
3. 新しいファイルを翻訳します。
4. 別の文字を使う言語では、`PSMultiTools/Languages/AppLanguage.cs`にフォントが必要な場合があります。
5. `dotnet run --project Build/Website`を実行し、Webサイトのテキストを追加します。`www/README.md`を参照してください。
6. `README.md`の一覧に、言語を追加します。
