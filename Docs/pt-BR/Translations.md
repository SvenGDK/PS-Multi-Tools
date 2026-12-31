<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Traduções

O PS Multi Tools está disponível em 18 idiomas: alemão, árabe, chinês (simplificado e tradicional), coreano, espanhol (Espanha e América Latina), francês, holandês, inglês, italiano, japonês, persa, polonês, português (Brasil e Portugal), russo e turco.

Ele inicia no idioma do seu sistema ou em inglês, se o sistema usar outro idioma. Você escolhe um idioma nas [Configurações](Settings.md). Os guias e o site [psmulti.tools](https://psmulti.tools) têm os mesmos idiomas.

## Corrigir uma tradução

Os textos estão na pasta `Translations`, um arquivo por idioma, por exemplo `de.po` para alemão. Você pode alterá-los no GitHub ou com um programa para esses arquivos, por exemplo o [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Linha | Significado |
| --- | --- |
| `#.` | Explicação do texto ou dos valores dele |
| `#:` | Local no código-fonte. Para um texto de vários programas, é o local no programa para computador |
| `msgctxt` | Indica qual significado de uma palavra se aplica |
| `msgid` | O texto em inglês. Não o altere |
| `msgstr` | A tradução |

- `{0}`, `{1}` e assim por diante representam nomes e números. Todos eles precisam estar na tradução, em qualquer ordem.
- `\n` é uma quebra de linha. Mantenha-a no lugar.
- Textos com um número têm várias formas, `msgstr[0]`, `msgstr[1]` e assim por diante. O início do arquivo informa qual forma corresponde a qual número.
- Nomes de programas, arquivos e formatos permanecem como estão.
- Os arquivos para a América Latina (`es-419.po`) e Portugal (`pt-PT.po`) só têm os textos que são diferentes dos da Espanha e do Brasil.

Um `msgstr` vazio mostra o texto em inglês. Envie as suas alterações como pull request ou descreva o erro em uma [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

Os textos do site estão em `www/src/texts`.

### Guias

Os textos dos guias estão na pasta `Translations/Guides`, por exemplo `Translations/Guides/de.po` para alemão. Os guias traduzidos em `Docs/de`, `Docs/es` e assim por diante são criados a partir desses arquivos, por isso não altere nada lá.

- Links como `[Settings](Settings.md)` mantêm o endereço. Só as palavras entre colchetes mudam.
- `**Send packages**` é um botão ou uma página do programa. Use a palavra que o programa mostra no seu idioma.
- Tudo o que está entre crases permanece como está, por exemplo `param.json`.

## Para desenvolvedores

O código-fonte contém os textos em inglês. `T("Open folder")` traduz um texto. `T($"{name} is saved.")` traduz um texto com valores, e `T(count, $"{count} file", $"{count} files")` traduz um texto com um número. As views usam `{lang:T 'Open folder'}`. Uma explicação ajuda com palavras que têm vários significados: `T("Free", "space on a drive")`.

Os aplicativos para Android e iOS usam os mesmos arquivos. No código-fonte deles, os textos têm esta forma: `t("Open folder")`, `t("{0} is saved.", name)` e `t(count, "{0} file", "{0} files", count)`. Os tradutores trabalham uma única vez em um texto usado em todos os programas, por isso use as mesmas palavras. Os textos que o próprio iOS mostra, por exemplo quando pede uma permissão, estão em `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Depois de fazer alterações, execute:

```
dotnet run --project Build/Translations
```

O comando grava os novos textos em todos os arquivos, remove os antigos e mantém as traduções. Ele também grava os guias traduzidos e os textos para o menu de aplicativos do Linux e para o macOS. Com `-- check`, ele só informa o que falta. O script de publicação executa essa verificação e para quando falta uma tradução.

### Adicionar um idioma

1. Adicione o idioma à lista em `PSMultiTools.Core/Languages/Language.cs`, com a regra dele para números. Os aplicativos têm a mesma lista em `Language.kt` e `Language.swift`. O Android também precisa dele em `res/xml/languages.xml`, e o iOS, em `Info.plist`.
2. Execute o comando acima. Ele cria os novos arquivos em `Translations` e `Translations/Guides`.
3. Traduza-os.
4. Idiomas com outros caracteres podem precisar de uma fonte em `PSMultiTools/Languages/AppLanguage.cs`.
5. Execute `dotnet run --project Build/Website` e adicione os textos do site, veja `www/README.md`.
6. Adicione o idioma à lista em `README.md`.
