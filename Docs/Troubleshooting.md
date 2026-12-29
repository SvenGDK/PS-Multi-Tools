# Troubleshooting

## The program does not start

| System | What to do |
| --- | --- |
| Windows | Extract the complete archive first. Do not start the program inside of the archive. |
| Linux | Run the installer for your distribution, see [Installation](Installation.md). Start the program in a terminal to see the message. `Couldn't find a valid ICU package` means that the package `libicu` is missing. |
| macOS | "PSMultiTools.app Not Opened": press **Done**, then **Open Anyway** under **System Settings > Privacy & Security**. "PSMultiTools.app is damaged" appears when files were added to the program before its first start. Remove the download mark with `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Check with `kldstat` that the module `linux64.ko` is loaded. `service linux start` loads it. |
| Android | The app needs Android 8 or newer. "App not installed as package conflicts with an existing package" means that the device has a version with another signature, for example your own build. Uninstall that version first. |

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
- "This build has no address of the download server": enter an address under **Settings > Downloads**, or use the official release.
- "The checksum of the downloaded file is wrong": the transfer was damaged. Start it again.

## Report a problem

1. Open **About > Log files**. The newest file has the date of today. The app for Android lets you save or share it.
2. Open **About > Report a problem** and describe the steps, your system and the version.
3. Add the log file. It contains paths of your files, so remove what you do not want to share.
