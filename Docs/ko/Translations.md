<!-- This guide comes from Translations/Guides/ko.po. Change its texts there, see Docs/Translations.md. -->

# 번역

PS Multi Tools는 18개 언어를 지원합니다: 아랍어, 중국어(간체 및 번체), 네덜란드어, 영어, 프랑스어, 독일어, 이탈리아어, 일본어, 한국어, 페르시아어, 폴란드어, 포르투갈어(브라질 및 포르투갈), 러시아어, 스페인어(스페인 및 라틴 아메리카), 튀르키예어.

프로그램은 시스템 언어로 시작합니다. 지원하지 않는 언어이면 영어로 시작합니다. 언어는 [설정](Settings.md)에서 선택할 수 있습니다. 가이드와 웹사이트 [psmulti.tools](https://psmulti.tools)도 같은 언어를 지원합니다.

## 번역 고치기

텍스트는 `Translations` 폴더에 언어마다 파일 하나로 들어 있습니다(예: 독일어는 `de.po`). GitHub에서 고치거나 이런 파일을 편집하는 프로그램(예: [Poedit](https://poedit.net))으로 고칠 수 있습니다.

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| 줄 | 의미 |
| --- | --- |
| `#.` | 텍스트 또는 텍스트에 들어가는 값에 대한 설명 |
| `#:` | 소스 코드에서의 위치. 여러 프로그램에서 사용하는 텍스트이면 데스크톱 프로그램에서의 위치입니다 |
| `msgctxt` | 단어가 어떤 뜻으로 쓰였는지 알려 줍니다 |
| `msgid` | 영어 텍스트. 변경하지 마세요 |
| `msgstr` | 번역 |

- `{0}`, `{1}` 등은 이름과 숫자를 나타냅니다. 번역에 모두 들어 있어야 하며 순서는 상관없습니다.
- `\n`은 줄 바꿈입니다. 그 자리에 그대로 두세요.
- 숫자가 있는 텍스트에는 `msgstr[0]`, `msgstr[1]` 등 여러 형태가 있습니다. 어떤 형태가 어떤 숫자에 해당하는지는 파일의 시작 부분에 나와 있습니다.
- 프로그램, 파일, 형식의 이름은 그대로 둡니다.
- 라틴 아메리카(`es-419.po`)와 포르투갈(`pt-PT.po`)용 파일에는 스페인 및 브라질과 다른 텍스트만 있습니다.

`msgstr`이 비어 있으면 영어 텍스트가 표시됩니다. 변경 내용을 풀 리퀘스트로 보내거나 [이슈](https://github.com/SvenGDK/PS-Multi-Tools/issues)에 오류를 설명해 주세요.

웹사이트의 텍스트는 `www/src/texts`에 있습니다.

### 가이드

가이드의 텍스트는 `Translations/Guides` 폴더에 있습니다(예: 독일어는 `Translations/Guides/de.po`). `Docs/de`, `Docs/es` 등에 있는 번역된 가이드는 이 파일로 만들어지므로 그곳에서는 아무것도 변경하지 마세요.

- `[Settings](Settings.md)` 같은 링크의 주소는 그대로 두세요. 대괄호 안의 단어만 바꿉니다.
- `**Send packages**`는 프로그램의 버튼 또는 페이지입니다. 프로그램에 사용자의 언어로 표시되는 단어를 사용하세요.
- 백틱 사이의 내용은 모두 그대로 두세요(예: `param.json`).

## 개발자용

소스 코드에는 영어 텍스트가 있습니다. `T("Open folder")`는 텍스트를, `T($"{name} is saved.")`는 값이 있는 텍스트를, `T(count, $"{count} file", $"{count} files")`는 숫자가 있는 텍스트를 번역합니다. 뷰에서는 `{lang:T 'Open folder'}`를 사용합니다. 뜻이 여러 개인 단어에는 설명을 붙이면 도움이 됩니다: `T("Free", "space on a drive")`.

Android 및 iOS용 앱도 같은 파일을 사용합니다. 앱의 소스 코드에서 텍스트는 다음과 같은 모양입니다: `t("Open folder")`, `t("{0} is saved.", name)`, `t(count, "{0} file", "{0} files", count)`. 모든 프로그램에 공통으로 쓰이는 텍스트는 한 번만 번역하므로 같은 단어를 사용하세요. iOS가 직접 표시하는 텍스트(예: 권한을 요청할 때)는 `PSMultiTools.iOS/App/Shell/SystemTexts.swift`에 있습니다.

변경한 뒤에는 다음 명령을 실행하세요:

```
dotnet run --project Build/Translations
```

이 명령은 모든 파일에 새 텍스트를 넣고, 오래된 텍스트를 제거하고, 번역은 그대로 유지합니다. 번역된 가이드와 Linux의 프로그램 메뉴 및 macOS용 텍스트도 만듭니다. `-- check`를 붙이면 빠진 항목만 알려 줍니다. 릴리스 스크립트는 이 검사를 실행하고, 빠진 번역이 있으면 중지합니다.

### 언어 추가하기

1. `PSMultiTools.Core/Languages/Language.cs`의 목록에 언어와 그 언어의 숫자 규칙을 추가하세요. 앱에는 `Language.kt`와 `Language.swift`에 같은 목록이 있습니다. Android에는 `res/xml/languages.xml`에도, iOS에는 `Info.plist`에도 추가해야 합니다.
2. 위의 명령을 실행하세요. `Translations`와 `Translations/Guides`에 새 파일이 만들어집니다.
3. 새 파일을 번역하세요.
4. 다른 문자를 사용하는 언어에는 `PSMultiTools/Languages/AppLanguage.cs`에 글꼴을 지정해야 할 수 있습니다.
5. `dotnet run --project Build/Website`를 실행하고 웹사이트의 텍스트를 추가하세요. `www/README.md`를 참고하세요.
6. `README.md`의 목록에 언어를 추가하세요.
