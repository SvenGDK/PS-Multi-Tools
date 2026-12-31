# Installation

PS Multi Tools runs on Windows, Linux, macOS and FreeBSD, and as an app on Android, iPhone and iPad. The .NET runtime is part of the program, so you do not have to install it.

| System | Requirement |
| --- | --- |
| Windows | Windows 10 or 11, 64-bit |
| Linux | 64-bit PC (x86-64) with a desktop, a distribution from 2019 or later (glibc 2.28) |
| macOS | macOS 14 or later, Apple Silicon or Intel |
| FreeBSD | FreeBSD 14 or later with the Linux compatibility layer |
| Android | Phone, foldable or tablet with Android 8 or later |
| iPhone and iPad | iOS 17 or iPadOS 17 or later, an Apple Account and a computer for the first installation |

## Windows

1. Download the newest release for Windows from the [releases page](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Extract the archive into a folder where you may write, for example `C:\PS Multi Tools`. Do not use `C:\Program Files`, because updates need write access.
3. Start `PSMultiTools.exe`.

Some tools need a driver. The page of the tool tells you when it is missing:

| Driver | Needed for |
| --- | --- |
| Memory card adaptor (the page **Memory cards** installs it) | Real PS2 memory cards |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD driver (the page **Projects** of the PSX installs it) | PSX hard disk over the network |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Showing a partition of the PSX as a drive |

A few external programs need a C++ runtime of Microsoft. Most computers have the first one already:

| Runtime | Needed for |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | PSX hard disk over the network |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Decrypting content of the PS Vita |

## Linux

1. Download the newest release for Linux and extract it, for example into `~/PS Multi Tools`.
2. Run the installer for your distribution once. It installs the packages the program needs and adds an entry to the program menu:

| Distribution | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Start `./PSMultiTools` or use the entry in the program menu.

The scripts know two options. `--minimal` installs only what the program needs to start. `--dry-run` shows the commands and changes nothing.
Without `sudo` on your system, become root with `su` and run the script. The program still belongs to the user who owns its folder.

If you prefer to install the packages yourself, these are the groups:

| Purpose | Debian and Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Start of the program | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Sound and video | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Web pages inside of the program | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Burning discs | xorriso | xorriso | libisoburn |
| Memory card adaptor of the PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Decrypting content of the PS Vita | libcurl4 | libcurl | curl |
| Drive of the PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Disc images as drives | udisks2 | udisks2 | udisks2 |
| Emulators from the archive of the release | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Japanese, Korean and Chinese letters | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows programs | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Everything except the first row is optional. Without a package only the named function is missing.

The program itself starts on distributions from 2019 on. Two external programs need a newer one:

| Function | Oldest distributions |
| --- | --- |
| Installing games on the drive of the PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Signing programs of the PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

If you use Windows programs such as `at9tool` through Wine, run `./Installers/WineVCRuntimes.sh` once without sudo. It installs the C++ runtimes these programs need.

## macOS

1. Download the release for your Mac: `osx-arm64` for Apple Silicon, `osx-x64` for Intel.
2. Extract it and move `PSMultiTools.app` into the folder `Applications`. Updates and own files only work there.
3. Start it. The program has no paid certificate of Apple, so macOS says that it could not verify it. Press **Done**.
4. Open **System Settings > Privacy & Security**, scroll down and press **Open Anyway**. This is only needed once.
5. macOS asks whether the program may find devices in the local network. Allow it, otherwise no console can be reached.

Instead of step 3 and 4 you can remove the download mark in the terminal:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Some functions use packages of [Homebrew](https://brew.sh):

| Homebrew package | Needed for |
| --- | --- |
| `brew install libusb libusb-compat` | Memory card adaptor of the PS3 |
| `brew install openssl@3` | Decrypting programs of the PSP |
| `brew install --cask macfuse` | Showing a partition of the PSX as a folder |
| `brew install --cask wine-stable` | Windows programs such as `at9tool` |

All included programs run on Apple and Intel processors. Wine and some emulators need Rosetta on Apple processors, which you install with `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools for FreeBSD is the Linux program. It runs in the Linux compatibility layer.

1. Download the release for Linux and extract it.
2. Become root with `su`, or use `sudo` or `doas`, and run `./Installers/FreeBSD_Installer.sh`. The script turns on the Linux compatibility layer and installs the needed packages. Packages that you have already are not changed.
3. Start `./PSMultiTools` as your normal user or use the entry in the program menu.

For Japanese, Korean or Chinese letters install `noto-jp`, `noto-kr`, `noto-sc` or `noto-tc`.

If `pkg` asks about a newer version of FreeBSD, answer `n` and update the system with `freebsd-update` first. Its packages may not start on your version.

These functions do not work on FreeBSD, because its Linux layer has no access to the hardware or misses a library. The pages say so:

- Drive of the PSX
- Memory card adaptor of the PS3. Image files of memory cards work
- PPPwn
- Signing programs of the PS5
- Web pages and videos inside of the program. Web pages open in your browser

## Android

1. Open the [releases page](https://github.com/SvenGDK/PS-Multi-Tools/releases) on your device and load the file whose name ends with `android.apk`.
2. Open the file. Android asks whether your browser may install apps. Allow it.
3. Start **PS Multi Tools**.

PS Multi Tools on your computer can also [install the app](Tools-for-all-consoles.md#app-for-phone-and-tablet) with a cable. Without a cable, it shows a QR code that you can scan instead of step 1.

The app asks for a permission when a tool needs it for the first time:

| Permission | Needed for |
| --- | --- |
| Nearby devices, from Android 17 on | Everything that connects to a console in your network |
| Notifications, from Android 13 on | Progress of transfers and downloads while you use another app |
| Files, only Android 8 to 10 | Saving files in the folder `Download/PS Multi Tools` |
| Access to a USB drive, for each drive | The USB drive writer |

[Android](Android.md) describes the app and lists its tools.

## iPhone and iPad

The app is not in the App Store, and its file has no signature. iOS only starts signed apps, so you sign the app yourself: a program on your computer does this with your Apple Account and installs the app. This is called sideloading. A free Apple Account is enough.

### Install with PS Multi Tools

PS Multi Tools for Windows, macOS and Linux signs and installs the app itself. You need a USB cable.

1. On Windows, install the free app [Apple Devices](https://apps.microsoft.com/detail/9np83lwlpz9k) from the Microsoft Store and open it once. On Linux, install the package `usbmuxd`. A Mac needs nothing.
2. Start PS Multi Tools and press **Install the app** on the start page.
3. Connect the device with the cable and unlock it. It appears in the list.
4. Press **Install**. When the device asks whether it can trust the computer, tap **Trust** and enter its code.
5. Enter your Apple Account and its password. Then enter the code that Apple sends to your other devices or as a text message.
6. Continue with the [first start](#first-start). The page also shows these steps after the installation.

The program loads the newest version from GitHub and checks its SHA-256 value. It gets a certificate, an app ID and a profile from Apple, signs the app with them and copies it to the device. The next time, you only press **Install again**.

Your password is only checked by Apple, and the program never saves it. If you do not want to use your own account for this, create a second one. It does not have to be the account of the device. [App for phone and tablet](Tools-for-all-consoles.md#app-for-phone-and-tablet) shows who gets which data.

### Install with another program

These programs also install the app. AltStore and SideStore can renew it without the cable:

| Program | Computer | How the app stays valid |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | You install the app again every 7 days. Sideloadly can do that for you when the device is connected or in the same Wi-Fi network |
| [AltStore Classic](https://altstore.io) | Windows, macOS | AltStore on the device renews the app. Your computer has to be on and in the same Wi-Fi network |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | SideStore on the device renews the app. You only need the computer for the first installation |
| [Xcode](https://developer.apple.com/xcode/) | macOS | For developers. It builds the app from the source code, see [Building](Building.md#ios-app) |

These programs belong to other developers, so load them only from the linked pages. They ask for your Apple Account and its password, too.

### Install with Sideloadly

1. On Windows, install iTunes and iCloud from the web page of Apple. The versions from the Microsoft Store do not work. The download page of Sideloadly links the right ones.
2. Install [Sideloadly](https://sideloadly.io) and start it.
3. Open the [releases page](https://github.com/SvenGDK/PS-Multi-Tools/releases) on the computer and load the file whose name ends with `ios.ipa`.
4. Connect the device with the cable, unlock it and tap **Trust**.
5. Drag the file into the window of Sideloadly, enter your Apple Account and press **Start**. Enter the code that Apple sends you.
6. Continue with the [first start](#first-start).

### Install with AltStore

1. Install AltServer on the computer and AltStore on the device. AltStore shows every step for [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) and [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Use AltStore Classic. AltStore PAL only installs apps that Apple has checked.
2. Open the [releases page](https://github.com/SvenGDK/PS-Multi-Tools/releases) on the device and load the file whose name ends with `ios.ipa`.
3. Open AltStore, go to **My Apps**, press **+** and choose the file. AltServer has to run on the computer.
4. Continue with the [first start](#first-start).

AltStore needs iOS 17.4 or later.

### Install with SideStore

1. Install SideStore with the program iloader on the computer. SideStore shows [every step](https://docs.sidestore.io/docs/installation/prerequisites) for Windows, macOS and Linux.
2. Open the [releases page](https://github.com/SvenGDK/PS-Multi-Tools/releases) on the device and load the file whose name ends with `ios.ipa`.
3. Turn on the VPN from the setup of SideStore. It only leads back to your own device and uses no server.
4. Open SideStore, go to **My Apps**, press **+** and choose the file.
5. Continue with the [first start](#first-start).

SideStore is still a beta version. On Linux, [iloader](https://iloader.app) can also install the file directly. Then you repeat this every 7 days.

### First start

1. Open **Settings > General > VPN & Device Management** on the device, tap your Apple Account and then **Trust**. From iOS 18 on, the device restarts for this: confirm with **Allow & Restart**.
2. Open **Settings > Privacy & Security > Developer Mode**, turn it on and restart the device. After the restart, confirm the question and enter your passcode. iOS tells you that this lowers the security of the device. Without Developer Mode it does not start any sideloaded app.
3. Start **PS Multi Tools**. When you connect to a console for the first time, iOS asks whether the app may find devices in your local network. Allow it, otherwise no console can be reached.

Steps 1 and 2 are only needed once. AltStore and SideStore ask for them during their own installation.

| Permission | Needed for |
| --- | --- |
| Local network | Everything that connects to a console |
| Notifications | Messages about your jobs while you use another app |
| Photos, only to add | Saving screenshots and videos of a console in your photo library |

### Renew or update the app

- After 7 days iOS does not start the app any more and says that it is no longer available. Install the file again with the same program and the same Apple Account.
- AltStore and SideStore renew the app in the background. If that did not work, open them and press **Refresh All**.
- The app tells you about a new version. Press **Download** on the page **About** and install the new file in the same way as the first one.

Do not delete the app before you renew or update it. Then your settings and files stay.

### Limits of a free Apple Account

[Apple sets these limits](https://developer.apple.com/help/account/basics/about-your-developer-account) for all sideloaded apps together:

| Limit | Meaning |
| --- | --- |
| 7 days | The app starts for 7 days. Then you renew it |
| 3 apps on a device | AltStore and SideStore count, too |
| 10 app IDs in 7 days | Every sideloaded app needs at least one. PS Multi Tools needs one |
| 3 devices in 7 days | You can install apps on up to three devices |

With a paid membership in the [Apple Developer Program](https://developer.apple.com/programs/) the app runs for up to a year.

[iPhone and iPad](iOS.md) describes the app and lists its tools.

## Emulators

The release also has an archive with emulators for your system, for example `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. You only need it to play backups on your computer.

| System | Emulators | What to do |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Extract the archive into the folder of PS Multi Tools. The folder `Emulators` then stands next to `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Extract the archive into the folder of PS Multi Tools. The folder `Emulators` then stands next to `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Move the emulators into the folder `Applications` |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Move the emulators into the folder `Applications` |

For PS1 games on Linux and macOS, install [DuckStation](https://www.duckstation.org) yourself. Its license does not allow others to pass it on. The page **Emulators** shows which emulators were found. It also uses emulators that you have installed yourself. On FreeBSD, install them with `pkg`.

## Update

The program looks for a new version at the start. You can turn this off in the settings.

1. Open **About** and press **Check for updates**.
2. Press **Install and restart**. The program loads the package, checks its SHA-256 value, replaces its files and starts again. Your settings and your own files in `Tools` stay.

If a file cannot be replaced, the old version stays complete and tells you the reason after the restart.

Versions before 17 update with their own function. It loads version 17 and removes about 300 files of the old version at the first start.

The app for Android also tells you about a new version. Press **Download** on the page **About** and open the loaded file. Your settings stay.

The app for iPhone and iPad tells you about a new version, too. You [install it over the old one](#renew-or-update-the-app).

## Where the program keeps its files

| | Windows | Linux and FreeBSD | macOS |
| --- | --- | --- | --- |
| Settings and logs | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Covers and temporary files | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Settings of version 16 (`psmt-config.ini`) are taken over at the first start.

After an installation on an iPhone or iPad, the folder with the settings also has the file `apple.dat`. It contains your sign-in and the key for the signature, but not your password. Only your own user can read it. **Sign out** on the page **App for phone and tablet** removes the sign-in.

On Android, settings, covers and temporary files are inside of the app. Files that the tools create are in `Download/PS Multi Tools`. You can choose another folder in the settings.

On iPhone and iPad, settings, covers and temporary files are inside of the app, too. Files that the tools create are in the Files app under **On My iPhone > PS Multi Tools** or **On My iPad > PS Multi Tools**. You can choose another folder in the settings.

## Remove the program

Delete the folder of the program and the two folders from the table above. On Linux also delete `~/.local/share/applications/ps-multi-tools.desktop`.
If you opened `.pkg` files with PS Multi Tools, turn this off in the settings first.

On Android, uninstall the app like any other one. The files in `Download/PS Multi Tools` stay.

On iPhone and iPad, delete the app like any other one. iOS deletes its folder in the Files app as well, so move the files you want to keep to another place first.
