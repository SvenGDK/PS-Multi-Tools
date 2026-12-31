<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Traduções

O PS Multi Tools está disponível em 18 idiomas: alemão, árabe, chinês (simplificado e tradicional), coreano, espanhol (Espanha e América Latina), francês, inglês, italiano, japonês, neerlandês, persa, polaco, português (Portugal e Brasil), russo e turco.

Inicia no idioma do seu sistema ou em inglês, se o sistema usar outro idioma. Pode escolher um idioma nas [Definições](Settings.md). Os guias e o site [psmulti.tools](https://psmulti.tools) têm os mesmos idiomas.

## Corrigir uma tradução

Os textos estão na pasta `Translations`, um ficheiro por idioma, por exemplo `de.po` para alemão. Pode alterá-los no GitHub ou com um programa para estes ficheiros, por exemplo o [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Linha | Significado |
| --- | --- |
| `#.` | Explicação do texto ou dos seus valores |
| `#:` | Local no código-fonte. Para um texto de vários programas, é o local no programa para computador |
| `msgctxt` | Indica qual dos significados de uma palavra se aplica |
| `msgid` | O texto em inglês. Não o altere |
| `msgstr` | A tradução |

- `{0}`, `{1}` e assim por diante representam nomes e números. Todos têm de estar na tradução, em qualquer ordem.
- `\n` é uma quebra de linha. Mantenha-a no lugar.
- Os textos com um número têm várias formas, `msgstr[0]`, `msgstr[1]` e assim por diante. O início do ficheiro indica que forma corresponde a cada número.
- Os nomes de programas, ficheiros e formatos permanecem como estão.
- Os ficheiros para a América Latina (`es-419.po`) e Portugal (`pt-PT.po`) só têm os textos diferentes dos de Espanha e do Brasil.

Um `msgstr` vazio mostra o texto em inglês. Envie as suas alterações como pull request ou descreva o erro numa [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

Os textos do site estão em `www/src/texts`.

### Guias

Os textos dos guias estão na pasta `Translations/Guides`, por exemplo `Translations/Guides/de.po` para alemão. Os guias traduzidos em `Docs/de`, `Docs/es` e assim por diante são criados a partir destes ficheiros, por isso não altere nada lá.

- Os links como `[Settings](Settings.md)` mantêm o endereço. Só mudam as palavras entre parênteses retos.
- `**Send packages**` é um botão ou uma página do programa. Use a palavra que o programa mostra no seu idioma.
- Tudo o que está entre acentos graves permanece como está, por exemplo `param.json`.

## Para programadores

O código-fonte contém os textos em inglês. `T("Open folder")` traduz um texto. `T($"{name} is saved.")` traduz um texto com valores, e `T(count, $"{count} file", $"{count} files")` traduz um texto com um número. As views usam `{lang:T 'Open folder'}`. Uma explicação ajuda com palavras que têm vários significados: `T("Free", "space on a drive")`.

As aplicações para Android e iOS usam os mesmos ficheiros. No respetivo código-fonte, os textos têm esta forma: `t("Open folder")`, `t("{0} is saved.", name)` e `t(count, "{0} file", "{0} files", count)`. Os tradutores trabalham uma única vez num texto usado em todos os programas, por isso use as mesmas palavras. Os textos que o próprio iOS mostra, por exemplo quando pede uma permissão, estão em `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Depois de fazer alterações, execute:

```
dotnet run --project Build/Translations
```

O comando grava os novos textos em todos os ficheiros, remove os antigos e mantém as traduções. Também grava os guias traduzidos e os textos para o menu de aplicações do Linux e para o macOS. Com `-- check`, só indica o que falta. O script de publicação executa esta verificação e interrompe a execução quando falta uma tradução.

### Adicionar um idioma

1. Adicione o idioma à lista em `PSMultiTools.Core/Languages/Language.cs`, com a respetiva regra para números. As aplicações têm a mesma lista em `Language.kt` e `Language.swift`. O Android também precisa dele em `res/xml/languages.xml`, e o iOS, em `Info.plist`.
2. Execute o comando acima. Este cria os novos ficheiros em `Translations` e `Translations/Guides`.
3. Traduza-os.
4. Os idiomas com outros caracteres podem precisar de um tipo de letra em `PSMultiTools/Languages/AppLanguage.cs`.
5. Execute `dotnet run --project Build/Website` e adicione os textos do site, veja `www/README.md`.
6. Adicione o idioma à lista em `README.md`.
