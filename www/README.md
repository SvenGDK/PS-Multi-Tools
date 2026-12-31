# Website

The website [psmulti.tools](https://psmulti.tools) in 18 languages, made with [Astro](https://astro.build). A push to `main` builds and publishes it with GitHub Pages, see `.github/workflows/website.yml`. All addresses in the finished pages are relative, so the website also works at `svengdk.github.io/PS-Multi-Tools` when no domain is set.

## Change something

You need [Node.js](https://nodejs.org) 22 or later.

```
cd www
npm install
npm run dev
```

The last command shows the website at `http://localhost:4321` and updates it while you edit files. `npm run build` checks everything and writes the finished pages into `www/dist`.

| Folder or file | Content |
| --- | --- |
| `src/texts` | The texts of the website, one file per language. `en.json` is the original |
| `src/data` | Names and descriptions of the tools in all languages, taken from the program |
| `src/pages` | The pages. Files in `[...lang]` are made for every language |
| `src/components`, `src/layouts`, `src/styles` | Parts of the pages and their look |
| `src/drawings` | Front views of the consoles. One unit is one millimetre |
| `src/pictures` | Pictures of the program for every language, with a dark and a light theme |
| `public/assets` | Icons that the notes of older releases on GitHub show |
| `../Docs` | The documentation. The website shows the same files as GitHub |

## After a change of the program

New tools, names or translations of the program come into the website with this command in the main folder of the repository:

```
dotnet run --project Build/Website
```

`node scripts/pictures.mjs <folder>` makes small files of new pictures. Their names tell language and theme, for example `library.de.dark.png`.

The download page shows the files of the newest release on GitHub whose names end with `win-x64.zip`, `linux-x64.zip`, `osx-arm64.zip`, `osx-x64.zip`, `android.apk` and `ios.ipa`. Archives with `Emulators` in their names appear below them. A new release publishes the website again.

## Translate

Change the file of your language in `src/texts`. Keep the words in braces such as `{count}`. `npm run build` stops when a text is missing. The names of the tools and the texts of the documentation come from the folder `Translations`, see [Translations](../Docs/Translations.md).
