# Building

## Requirements

- [.NET 10 SDK](https://dotnet.microsoft.com/download) or later
- PowerShell 7.4 or later for the release script
- Visual Studio with the workload "Desktop development with C++", only for `PSMT-Update.exe`
- The Android SDK, only for the Android app. [Android Studio](https://developer.android.com/studio) installs it. The build loads the platform and the build tools that it needs. It also finds or loads the right version of Java
- A Mac with Xcode 26 or later, only for the app for iPhone and iPad

## Projects

| Folder | Content |
| --- | --- |
| `PSMultiTools` | The program: window, themes, pages |
| `PSMultiTools.Core` | File formats, console connections, library scanners, downloads, settings. It does not use the user interface |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, which updates versions before 17 on Windows |
| `PSMultiTools.Android` | The app for Android, see [Android app](#android-app) |
| `PSMultiTools.iOS` | The app for iPhone and iPad, see [iOS app](#ios-app) |
| `Libraries/Managed` | LibOrbisPkg and LibProsperoPkg, built from their public sources |
| `Tools`, `Libraries`, `Drivers` | External programs with their libraries and drivers, one folder per system. `Tools/Common` is for all systems |
| `Translations` | The texts of the program and of the guides in all languages, see [Translations](Translations.md) |
| `www` | The website [psmulti.tools](https://psmulti.tools), see `www/README.md` |
| `Build` | Release scripts and files for macOS and Linux |
| `Build/MacSignature` | Signs the release for macOS. It needs no Mac |
| `Build/Translations` | Writes the texts of the program, the apps and the guides into the files for the translators, checks them and creates the translated guides |
| `Build/Website` | Writes names and descriptions of the tools into the website |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Pack emulators for the release |
| `Build/macOS/Tools` | Script and changes for `fwpkg`, `pkg2zip` and `rcomage` for macOS |
| `Installers` | Scripts that install the needed packages on Linux and FreeBSD |
| `.github/workflows` | Publish the website and offer a new release to installed programs, see [Publish a version](#publish-a-version) |

Every console has its own folder in `PSMultiTools/Features`. A module class there registers the library, the tools and their pages.
All colors come from `PSMultiTools/Theme/Palettes.axaml`.

## Build and start

```
dotnet build
dotnet run --project PSMultiTools
```

The build copies the external programs of your system into the output folder. `-p:CopyTools=false` skips this.

## Android app

The app uses Kotlin and Jetpack Compose. Open the folder `PSMultiTools.Android` in Android Studio, or build it on the command line and start it on a connected device:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Folder | Content |
| --- | --- |
| `core` | File formats, console connections, downloads and settings of the tools. It does not use Android, so its tests run on the computer |
| `app` | The pages, storage, notifications and everything else that needs Android |
| `buildSrc` | Takes texts, icons, colors, pictures, licenses and the download catalog from the files of the desktop program |

The app and the desktop program share these files. You add a new translation, icon or download only once. The app also takes its version number from `Directory.Build.props`.

| Command | Effect |
| --- | --- |
| `./gradlew :core:test` | runs the tests of the file formats and connections |
| `./gradlew :app:connectedDebugAndroidTest` | runs the tests of storage, databases, pictures and pages on a connected device. Gradle removes the debug version from it afterwards |
| `./gradlew :app:lintRelease` | checks the app for mistakes |
| `./gradlew :app:assembleRelease -PtestSigning` | builds the release version with a test key for your own devices |

The debug version has the name `com.psmultitools.debug`, so a device can hold it next to the release version `com.psmultitools`.

### Signing key

Android installs an update only when it has the same signature as the installed version. Create one key for all versions and keep a copy of it in a safe place. Without this key you cannot update the app anymore.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Put the file into `PSMultiTools.Android` and create `keystore.properties` next to it. git ignores both files:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS app

The app for iPhone and iPad uses Swift and SwiftUI and no packages of other developers. Open `PSMultiTools.iOS/PSMultiTools.xcodeproj` in Xcode, choose a simulator next to the scheme `PSMultiTools` and press **Run**.

On your own device the app needs your signature. A free Apple Account is enough:

1. Sign in with your Apple Account in the settings of Xcode.
2. Select the project, then the target `PSMultiTools` and **Signing & Capabilities**. Choose your team and enter a bundle identifier of your own, for example `com.example.psmultitools`.
3. Connect the device, choose it next to the scheme and press **Run**.
4. Trust your account on the device and turn on Developer Mode, see [First start](Installation.md#first-start).

| Folder | Content |
| --- | --- |
| `Core` | File formats, console connections, library and downloads. It does not use the user interface, so its tests in `CoreTests` run on the Mac |
| `App` | The pages, settings, storage, background work and everything else that needs iOS |
| `UITests` | Tests that use the app like a person |
| `Scripts` | `prepare.sh` takes texts, icons, colors, pictures, licenses and data from the files of the desktop program. Xcode runs it before every build |

The app shares these files with the desktop program and the Android app. It also takes its version number from `Directory.Build.props`.

| Command | Effect |
| --- | --- |
| `swift test` in `PSMultiTools.iOS` | runs the tests of the file formats and connections on the Mac. Only this command needs `Package.swift` |
| **Product > Test** in Xcode | runs the UI tests on the chosen simulator or device. The scheme is `PSMultiTools` |
| `./Build/iOS.sh` | runs the tests of `Core` and creates the release file `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

The release file has no signature. Users sign it with their own Apple Account when they [install it](Installation.md#iphone-and-ipad).

| Option of `Build/iOS.sh` | Effect |
| --- | --- |
| `--lists <folder>` | adds `ps1ids.txt`, `ps2ids.txt` and `dkeydb.html` from this folder to the app |
| `--output <folder>` | writes the release file into another folder |
| `--no-tests` | does not run the tests |

## Release

```
./Build/Publish.ps1
```

The script creates in the folder `artifacts`:

- one folder per system with the program, ready to start
- `packages` with the update packages, the apps `AndroidUpdate.apk` and `iOSUpdate.ipa`, their SHA-256 values in `LatestBuild.json`, and `PSMT-Update.exe`

It checks the translations first and stops when one is missing. For the Android app it needs the [signing key](#signing-key). Only a Mac can build the iOS app: run `./Build/iOS.sh` there and name its file with `-IosPackage`.

The release for macOS gets a signature without a certificate. It covers all files, so macOS asks the user instead of calling the program damaged. Only programs may be in `Contents/MacOS` for this. Everything else is in `Contents/Resources`, and links keep it at its usual place. With a developer certificate of Apple you can sign `PSMultiTools.app` again and have it checked by Apple. Then the question does not appear at all.

| Option | Effect |
| --- | --- |
| `-Targets win-x64` | builds only the named systems. `android` and `ios` are the apps |
| `-IosPackage <file>` | the `.ipa` file that `Build/iOS.sh` has made on a Mac. When you run the script on a Mac, it builds the app itself |
| `-DataFolder <folder>` | adds files that are not part of the repository and creates complete releases in `artifacts/release`, on macOS as `PSMultiTools.app`. The apps are `PS-Multi-Tools-<version>-android.apk` and `PS-Multi-Tools-<version>-ios.ipa` in the same folder |
| `-PackageAddress <address>` | the folder on the internet from which installed programs load the packages. Without it they come from the repository. See [Publish a version](#publish-a-version) |
| `-UpdateRepository` | copies the packages into the root of the repository, for versions that are not in a GitHub release |
| `-Notes "..."` | a short text about the version |

The version number is in `Directory.Build.props`.

### Publish a version

The packages of version 17.1.0 and later are in the GitHub release and not in the repository, because more than 400 MB per version would stay in its history.

1. Set the version number in `Directory.Build.props` and run `dotnet run --project Build/Website`.
2. Run `./Build/iOS.sh --lists <folder>` on a Mac.
3. Run the release script with the address of the new release:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Create a release on GitHub as a **draft**, with the tag `v17.1.0`. Upload the files from `artifacts/release` and `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` and `PSMT-Update.exe` are only for versions before 17 and do not belong to it.
5. Publish the release when all files are there.

Publishing makes the update live. Installed programs look into `LatestBuild.json` on the branch `main`. The workflow **Update** takes this file from the published release, checks that all packages are there with the right size and writes it into `main`. From then on, every version 17 offers the new one. A draft or a pre-release changes nothing. The workflow **Website** starts as well, so the download page shows the new files.

Versions before 17 load `PSMT-Update.exe` or `PSMTUpdate.sh` from the repository. Both install the version that `LatestBuild.json` names. An older copy of these two files takes the packages in the repository instead. They stay at version 17.0.0, which then finds the newest one.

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

The apps take `ps1ids.txt`, `ps2ids.txt` and `dkeydb.html` from the subfolder `Common`. For the iOS app, name this subfolder with the option `--lists` of `Build/iOS.sh`. In an app without these files, users add their own ones in the settings.

### Emulators

The emulators are not part of the program. These scripts load the newest ones from the pages of their projects, check them and create one archive per system in `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

The first one makes the archives for Windows and Linux, the second one the archives for macOS and needs a Mac. Upload the archives together with the release. The website offers them when their names contain `Emulators` and end like the files of the program, for example `Emulators-win-x64.zip`.

## Address of the download server

Some older files have no official page. The program loads them from the server of the author. Its address is not part of the source code. The release build of the program and of the apps reads it from `PSMultiTools.Core/Data/mirror.txt`, a file with one line that git ignores. Without this file they all work, and you can enter an address in the settings.
