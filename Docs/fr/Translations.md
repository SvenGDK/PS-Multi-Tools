<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Traductions

PS Multi Tools est disponible en 18 langues : allemand, anglais, arabe, chinois (simplifié et traditionnel), coréen, espagnol (Espagne et Amérique latine), français, italien, japonais, néerlandais, persan, polonais, portugais (Brésil et Portugal), russe et turc.

Il démarre dans la langue de votre système, ou en anglais si le système en utilise une autre. Vous choisissez une langue dans les [Paramètres](Settings.md). Les guides et le site web [psmulti.tools](https://psmulti.tools) sont disponibles dans les mêmes langues.

## Corriger une traduction

Les textes se trouvent dans le dossier `Translations`, avec un fichier par langue, par exemple `de.po` pour l'allemand. Vous pouvez les modifier sur GitHub ou avec un programme pour ce type de fichiers, par exemple [Poedit](https://poedit.net).

```
#. {0} = name
#: PSMultiTools/Features/Files/RenameTool.cs
msgid "{0} is saved."
msgstr "{0} ist gespeichert."
```

| Ligne | Signification |
| --- | --- |
| `#.` | Explication du texte ou de ses valeurs |
| `#:` | Emplacement dans le code source. Pour un texte commun à plusieurs programmes, c'est l'emplacement dans le programme pour ordinateur |
| `msgctxt` | Indique quel sens d'un mot est visé |
| `msgid` | Le texte anglais. Ne le modifiez pas |
| `msgstr` | La traduction |

- `{0}`, `{1}`, etc. représentent des noms et des nombres. Chacun d'eux doit se trouver dans la traduction, dans n'importe quel ordre.
- `\n` est un retour à la ligne. Laissez-le à sa place.
- Les textes avec un nombre ont plusieurs formes, `msgstr[0]`, `msgstr[1]`, etc. Le début du fichier indique quelle forme correspond à quel nombre.
- Les noms de programmes, de fichiers et de formats restent inchangés.
- Les fichiers pour l'Amérique latine (`es-419.po`) et le Portugal (`pt-PT.po`) contiennent uniquement les textes qui diffèrent de ceux de l'Espagne et du Brésil.

Un `msgstr` vide affiche le texte anglais. Envoyez vos modifications sous forme de pull request, ou décrivez l'erreur dans une [issue](https://github.com/SvenGDK/PS-Multi-Tools/issues).

Les textes du site web se trouvent dans `www/src/texts`.

### Guides

Les textes des guides se trouvent dans le dossier `Translations/Guides`, par exemple `Translations/Guides/de.po` pour l'allemand. Les guides traduits dans `Docs/de`, `Docs/es`, etc. sont créés à partir de ces fichiers, ne modifiez donc rien à cet endroit.

- Les liens tels que `[Settings](Settings.md)` conservent leur adresse. Seuls les mots entre crochets changent.
- `**Send packages**` est un bouton ou une page du programme. Utilisez le mot que le programme affiche dans votre langue.
- Tout ce qui se trouve entre accents graves reste inchangé, par exemple `param.json`.

## Pour les développeurs

Le code source contient les textes anglais. `T("Open folder")` traduit un texte, `T($"{name} is saved.")` un texte avec des valeurs et `T(count, $"{count} file", $"{count} files")` un texte avec un nombre. Les vues utilisent `{lang:T 'Open folder'}`. Une explication est utile pour les mots qui ont plusieurs sens : `T("Free", "space on a drive")`.

Les applications pour Android et iOS utilisent les mêmes fichiers. Dans leur code source, les textes se présentent ainsi : `t("Open folder")`, `t("{0} is saved.", name)` et `t(count, "{0} file", "{0} files", count)`. Les traducteurs ne traduisent qu'une seule fois un texte commun à tous les programmes, utilisez donc les mêmes mots. Les textes qu'iOS affiche lui-même, par exemple lorsqu'il demande une autorisation, se trouvent dans `PSMultiTools.iOS/App/Shell/SystemTexts.swift`.

Après des modifications, exécutez :

```
dotnet run --project Build/Translations
```

Cette commande écrit les nouveaux textes dans tous les fichiers, supprime les anciens et conserve les traductions. Elle écrit aussi les guides traduits et les textes pour le menu des applications de Linux et pour macOS. Avec `-- check`, elle indique seulement ce qui manque. Le script de publication exécute cette vérification et s'arrête s'il manque une traduction.

### Ajouter une langue

1. Ajoutez-la à la liste dans `PSMultiTools.Core/Languages/Language.cs`, avec sa règle pour les nombres. Les applications ont la même liste dans `Language.kt` et `Language.swift`. Android en a aussi besoin dans `res/xml/languages.xml` et iOS dans `Info.plist`.
2. Exécutez la commande ci-dessus. Elle crée les nouveaux fichiers dans `Translations` et `Translations/Guides`.
3. Traduisez-les.
4. Les langues qui utilisent d'autres caractères peuvent avoir besoin d'une police dans `PSMultiTools/Languages/AppLanguage.cs`.
5. Exécutez `dotnet run --project Build/Website` et ajoutez les textes du site web, voir `www/README.md`.
6. Ajoutez la langue à la liste dans `README.md`.
