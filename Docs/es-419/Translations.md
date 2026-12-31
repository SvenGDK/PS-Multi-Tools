<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Traducciones

PS Multi Tools está disponible en 18 idiomas: alemán, árabe, chino (simplificado y tradicional), coreano, español (España y Latinoamérica), francés, holandés, inglés, italiano, japonés, persa, polaco, portugués (Brasil y Portugal), ruso y turco.

Se inicia en el idioma de tu sistema, o en inglés si el sistema tiene otro. Puedes elegir un idioma en la [Configuración](Settings.md). Las guías y el sitio web [psmulti.tools](https://psmulti.tools) están en los mismos idiomas.

## Corregir una traducción

Los textos están en la carpeta `Translations`, un archivo por idioma, por ejemplo, `de.po` para el alemán. Puedes cambiarlos en GitHub o con un programa para este tipo de archivos, por ejemplo, [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Línea | Significado |
| --- | --- |
| `#.` | Explicación del texto o de sus valores |
| `#:` | Lugar en el código fuente. Si un texto pertenece a varios programas, es el lugar en el programa de escritorio |
| `msgctxt` | Indica a qué significado de una palabra se refiere el texto |
| `msgid` | El texto en inglés. No lo cambies |
| `msgstr` | La traducción |

- `{0}`, `{1}`, etc. representan nombres y números. Todos ellos tienen que estar en la traducción, en cualquier orden.
- `\n` es un salto de línea. Déjalo en su lugar.
- Los textos con un número tienen varias formas: `msgstr[0]`, `msgstr[1]`, etc. El principio del archivo indica qué forma corresponde a cada número.
- Los nombres de programas, archivos y formatos no se traducen.
- Los archivos para Latinoamérica (`es-419.po`) y Portugal (`pt-PT.po`) solo contienen los textos que se diferencian de los de España y Brasil.

Si un `msgstr` está vacío, se muestra el texto en inglés. Envía tus cambios como pull request o describe el error en un [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

Los textos del sitio web están en `www/src/texts`.

### Guías

Los textos de las guías están en la carpeta `Translations/Guides`, por ejemplo, `Translations/Guides/de.po` para el alemán. Las guías traducidas de `Docs/de`, `Docs/es`, etc. se crean a partir de estos archivos, así que no cambies nada allí.

- Los enlaces como `[Settings](Settings.md)` conservan su dirección. Solo cambian las palabras entre corchetes.
- `**Send packages**` es un botón o una página del programa. Usa las palabras que el programa muestra en tu idioma.
- Todo lo que está entre acentos graves se queda como está, por ejemplo, `param.json`.

## Para desarrolladores

El código fuente contiene los textos en inglés. `T("Open folder")` traduce un texto, `T($"{name} is saved.")` un texto con valores y `T(count, $"{count} file", $"{count} files")` uno con un número. Las vistas usan `{lang:T 'Open folder'}`. Una explicación ayuda con las palabras que tienen varios significados: `T("Free", "space on a drive")`.

Las aplicaciones para Android e iOS usan los mismos archivos. En su código fuente, los textos tienen este aspecto: `t("Open folder")`, `t("{0} is saved.", name)` y `t(count, "{0} file", "{0} files", count)`. Los traductores solo trabajan una vez en un texto común a todos los programas, así que usa las mismas palabras. Los textos que muestra el propio iOS, por ejemplo, cuando pide un permiso, están en `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Después de hacer cambios, ejecuta:

```
dotnet run --project Build/Translations
```

El comando escribe los textos nuevos en todos los archivos, quita los antiguos y conserva las traducciones. También escribe las guías traducidas y los textos para el menú de aplicaciones de Linux y para macOS. Con `-- check` solo reporta lo que falta. El script de publicación ejecuta esta verificación y se detiene si falta una traducción.

### Agregar un idioma

1. Agrégalo a la lista de `PSMultiTools.Core/Languages/Language.cs`, con su regla para los números. Las aplicaciones tienen la misma lista en `Language.kt` y `Language.swift`. Android también lo necesita en `res/xml/languages.xml` e iOS, en `Info.plist`.
2. Ejecuta el comando anterior. Crea los archivos nuevos en `Translations` y `Translations/Guides`.
3. Tradúcelos.
4. Los idiomas con otros alfabetos pueden necesitar una fuente en `PSMultiTools/Languages/AppLanguage.cs`.
5. Ejecuta `dotnet run --project Build/Website` y agrega los textos del sitio web (consulta `www/README.md`).
6. Agrega el idioma a la lista de `README.md`.
