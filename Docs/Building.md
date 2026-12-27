# Building

## Requirements

- [.NET 10 SDK](https://dotnet.microsoft.com/download) or later
- PowerShell 7.4 or later for the release script
- Visual Studio with the workload "Desktop development with C++", only for `PSMT-Update.exe`

## Projects

| Folder | Content |
| --- | --- |
| `PSMultiTools` | The program: window, themes, pages |
| `PSMultiTools.Core` | File formats, console connections, library scanners, downloads, settings. It does not use the user interface |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, which updates versions before 17 on Windows |
| `Libraries/Managed` | LibOrbisPkg and LibProsperoPkg, built from their public sources |
| `Tools`, `Libraries`, `Drivers` | External programs with their libraries and drivers, one folder per system. `Tools/Common` is for all systems |
| `Translations` | The texts in all languages, see [Translations](Translations.md) |
| `www` | The website [psmulti.tools](https://psmulti.tools), see `www/README.md` |
| `Build` | Release script and files for macOS and Linux |
| `Build/MacSignature` | Signs the release for macOS. It needs no Mac |
| `Build/Translations` | Writes the texts of the program into the files for the translators and checks them |
| `Build/Website` | Writes names and descriptions of the tools into the website |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Pack emulators for the release |
| `Build/macOS/Tools` | Script and changes for `fwpkg`, `pkg2zip` and `rcomage` for macOS |
| `Installers` | Scripts that install the needed packages on Linux and FreeBSD |

Every console has its own folder in `PSMultiTools/Features`. A module class there registers the library, the tools and their pages.
All colors come from `PSMultiTools/Theme/Palettes.axaml`.

## Build and start

```
dotnet build
dotnet run --project PSMultiTools
```

The build copies the external programs of your system into the output folder. `-p:CopyTools=false` skips this.

## Release

```
./Build/Publish.ps1
```

The script creates in the folder `artifacts`:

- one folder per system with the program, ready to start
- `packages` with the update packages, their SHA-256 values in `LatestBuild.json`, and `PSMT-Update.exe`

It checks the translations first and stops when one is missing.

The release for macOS gets a signature without a certificate. It covers all files, so macOS asks the user instead of calling the program damaged. Only programs may be in `Contents/MacOS` for this. Everything else is in `Contents/Resources`, and links keep it at its usual place. With a developer certificate of Apple you can sign `PSMultiTools.app` again and have it checked by Apple. Then the question does not appear at all.

| Option | Effect |
| --- | --- |
| `-Targets win-x64` | builds only the named systems |
| `-DataFolder <folder>` | adds files that are not part of the repository and creates complete releases in `artifacts/release`, on macOS as `PSMultiTools.app` |
| `-UpdateRepository` | copies the packages into the root of the repository, where installed programs look for updates |
| `-PackageAddress <address>` | the folder on the internet from which installed programs load the packages. Without it they come from the repository. See below |
| `-Notes "..."` | a short text about the version |

The version number is in `Directory.Build.props`.

The packages of one version have more than 400 MB, and they stay in the history of the repository. Versions before 17 only look there, so version 17 has to be in the repository. Later versions can come from a GitHub release instead: upload the files from `artifacts/packages` to the release, start the script with an address such as `-PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0`, and only commit `LatestBuild.json`.

### Files for complete releases

Some functions need files that are not part of the repository, because they belong to other developers or are very large. Put them into a data folder and start the script with `-DataFolder`. The subfolder `Common` is for all systems, `Windows`, `Linux` and `macOS` are for one of them. Inside, the files have the same place as in `Tools`:

| File or folder | Function |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titles of PS1 and PS2 games |
| `libcrypt.txt` | PS Classics packages for European PS1 games |
| `dkeydb.html` | Disc keys of PS3 images, names of the Redump database |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF wrapper, projects for the PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projects for the PSX |
| `PS2/FMCB` | Installing FreeMcBoot on a memory card |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classics packages |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Console info and quick actions |
| `NPXS40169`, `NPXS20102` | Web browser installer |

A missing file only affects its function. The page names the file and the folder.

### Emulators

The emulators are not part of the program. These scripts load the newest ones from the pages of their projects, check them and create one archive per system in `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

The first one makes the archives for Windows and Linux, the second one the archives for macOS and needs a Mac. Upload the archives together with the release. The website offers them when their names contain `Emulators` and end like the files of the program, for example `Emulators-win-x64.zip`.

## Address of the download server

Some older files have no official page and are loaded from the server of the author. Its address is not part of the source code. The release build reads it from `PSMultiTools.Core/Data/mirror.txt`, a file with one line that git ignores. Without this file the program works, and you can enter an address in the settings.
