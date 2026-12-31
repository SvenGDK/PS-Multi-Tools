# Troubleshooting

## The program does not start

| System | What to do |
| --- | --- |
| Windows | Extract the complete archive first. Do not start the program inside of the archive. |
| Linux | Run the installer for your distribution, see [Installation](Installation.md). Start the program in a terminal to see the message. `Couldn't find a valid ICU package` means that the package `libicu` is missing. |
| macOS | "PSMultiTools.app Not Opened": press **Done**, then **Open Anyway** under **System Settings > Privacy & Security**. "PSMultiTools.app is damaged" appears when files were added to the program before its first start. Remove the download mark with `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Check with `kldstat` that the module `linux64.ko` is loaded. `service linux start` loads it. |
| Android | The app needs Android 8 or newer. "App not installed as package conflicts with an existing package" means that the device has a version with another signature, for example your own build. Uninstall that version first. |
| iPhone and iPad | "Untrusted Developer": trust your Apple Account under **Settings > General > VPN & Device Management**. "Developer Mode Required": turn it on under **Settings > Privacy & Security**. "Unable to Verify App": connect the device to the internet and try again. "PS Multi Tools" Is No Longer Available: the 7 days of your signature are over, [renew the app](Installation.md#renew-or-update-the-app). |

## The app cannot be installed on an iPhone or iPad

| Problem | What to do |
| --- | --- |
| The computer does not find the device | Unlock the device and tap **Trust**. Try another cable. On Windows, PS Multi Tools needs the app Apple Devices from the Microsoft Store. Open it once. Sideloadly needs iTunes and iCloud from the web page of Apple instead. |
| "This device has reached the maximum number of installed apps using a free developer profile" | A free Apple Account allows three sideloaded apps on a device. Delete one of the others. |
| "Your maximum App ID limit has been reached" | A free Apple Account can sign ten different apps in 7 days. Wait some days or use another Apple Account. |
| "Could not find AltServer" | Start AltServer on the computer. The device has to be in the same Wi-Fi network or connected with a cable. |
| The sign-in with your Apple Account fails | Check the password on [account.apple.com](https://account.apple.com). Then update PS Multi Tools or the other program. Apple changes its sign-in from time to time. |
| "Apple has locked this account" | Unlock it at [iforgot.apple.com](https://iforgot.apple.com), or use another account. Apple locks accounts after wrong passwords or after a long time without a sign-in, for example. |
| "None of the servers that identify this computer for Apple is available at the moment" | Volunteers run these servers. Try again later or use another program. |
| Your account has too many certificates | PS Multi Tools shows the certificates of your account. Choose an old one that it may replace. Apps that were installed with it stop working until they are installed again. |

[Installation](Installation.md#iphone-and-ipad) describes every step.

## The app cannot be installed on an Android device with a cable

| Problem | What to do |
| --- | --- |
| The computer does not find the device | Turn on **USB debugging** in the developer options and use a cable that also transfers data. Some manufacturers offer a driver for Windows on their page. |
| "Allow USB debugging on the device" | Unlock the device and confirm the question. If it does not appear, pull out the cable and connect it again. |
| "Your user has no rights for this device" on Linux | Install the package with the udev rules, for example `android-sdk-platform-tools-common` on Debian and Ubuntu or `android-udev` on Arch. Then connect the device again. |
| "The device has not allowed the installation" | Confirm the question on the device. On devices of Xiaomi, turn on **Install via USB** in the developer options. |

## A tool says that a program or file is missing

The message names the file and its folder. Copy the file there, or download the complete release, which contains more files than an update.
Some programs belong to Sony and are not part of PS Multi Tools. See [External programs](External-programs.md).

A virus scanner can delete some of the programs because they change executable files or drives. Restore the file and add an exception for the folder of PS Multi Tools.

## No sound or video on Linux and FreeBSD

On Linux install VLC, see [Installation](Installation.md). PS Multi Tools uses its libraries. Without them sounds are played with `mpv`, `ffplay` or `cvlc` when one of them is installed.
On FreeBSD install `ffmpeg` or `mpv`. Videos cannot be played inside of the program there.

## macOS says that a program needs Rosetta

Wine and some emulators are made for Intel processors. Enter `softwareupdate --install-rosetta` in the terminal once.

## macOS starts the program from a temporary folder

This happens until you have moved `PSMultiTools.app` with the Finder. Quit the program, move it into the folder `Applications` and start it there. Otherwise updates and files in `Tools` do not work.

## Pages inside of the program stay empty

These pages need the web view of the system: WebView2 on Windows (part of Windows 11, for Windows 10 from [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)), WebKitGTK on Linux. Without it, and always on FreeBSD, the page shows a button that opens your browser.

## A download fails

- "The file is no longer available on the server": the project has removed the file. Open the project page with the arrow button.
- "This build has no address for the download server": enter an address under **Settings > Downloads**, or use the official release.
- "The checksum of the downloaded file is wrong": the transfer was damaged. Start it again.

## Report a problem

1. Open **About > Log files**. The newest file has the date of today. The app for Android lets you save or share it, the one for iPhone and iPad lets you share it.
2. Open **About > Report a problem** and describe the steps, your system and the version.
3. Add the log file. It contains paths of your files, so remove what you do not want to share.
