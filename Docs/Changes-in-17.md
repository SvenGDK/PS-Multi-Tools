# Changes in version 17

## Version 17.1

### New

- An [app for iPhone and iPad](iOS.md) brings most tools, all downloads and all guides to iOS 17 and newer. It also fits the iPhone Duo. The app is not in the App Store, you [install it with your own Apple Account](Installation.md#iphone-and-ipad).
- An [app for Android](Android.md) brings them to phones, foldables and tablets with Android 8 and newer.
- PS Multi Tools [installs these apps](Tools-for-all-consoles.md#app-for-phone-and-tablet) on your device. It signs the app for the iPhone and iPad with your Apple Account, so you need no other program. Android devices only need a cable or a QR code.
- The [PKG sender](PS5.md#pkg-sender) also installs packages on a PS4. It works with the Remote Package Installer, GoldHEN, etaHEN, ezRemote and the receiver of pkg-sender. It sends several packages in a row and joins split packages on the way.
- [Find consoles](Tools-for-all-consoles.md#find-consoles) searches your network for a PS3, PS4 or PS5 and fills in its address.
- [Screenshots and videos](Tools-for-all-consoles.md#screenshots-and-videos) copies your captures from a PS4 or PS5 and turns HDR screenshots into JPG.
- PS Multi Tools shows JPEG XR pictures (`.jxr`).
- All guides are available in 18 languages, in this repository and on [psmulti.tools](https://psmulti.tools).
- The installation scripts for Linux and FreeBSD show their messages in the language of your system.

### Fixed problems

PS5 and PS4:

- The PS5 library opens **More actions** for game folders. The program ended there before. [moisesbueno](https://github.com/moisesbueno) found this problem and sent a fix.
- **Build PS5 package** packs all files of a folder. Files next to a program with a readable copy in the folder `decrypted` were missing in the package.
- **Extract PS5 package** reads one more form of compressed files, which packages of other tools can have.
- **Check PS5 package** also shows its report when the content ID of the package is damaged.
- **Merge split packages** finds all other packages of a folder when one of them is damaged, and it recognizes every incomplete last part.
- **Game updates** and **Merge split packages** also join updates that only have two files, for example the one of YouTube.
- The PS5 library and **Rename backups** keep the two files of such an update together.
- **Game updates** asks again when a server shows another certificate than the one you have accepted.
- **Homebrew manager** reads and saves paths such as `${window.workingDir}/media` in `homebrew.js`. It also shows the environment variables of scripts that call them `ENV`. ROMs and media files can be outside of the homebrew folder, for example in `/mnt/usb0/roms`. Comments in the arguments do not break the script any more when you save it.
- **param.json editor** and **manifest.json editor** tell you what to do when a file has a text in the place of a list. They ask before a new file takes the place of another one.
- **Kernel log** only filters by the text that you see. The hidden priority numbers do not count any more.
- **Payload builder** waits when GitHub has a short disturbance. Before, it reported an error although the build went on.
- **PUP unpacker** reports every part with a wrong checksum.
- **Resource files (RCO)** names damaged entries and leaves them out. Before, it saved their packed bytes without a message.

Other consoles:

- **PS3 ISO tools** name a missing part of a split file when you create an image or join its parts. Before, the new image was incomplete without a message.
- **PS3 ISO tools** decrypt images without the program ps3dec. On Windows it damaged single sectors outside of the encrypted areas. The page shows the progress now and finds a wrong key before it writes the image.
- **PS3 ISO tools** delete old parts or the old complete file when they extract a file with the same name. Before, old and new pieces got mixed. A new image no longer contains two files with the same name.
- **TAR fixer** writes the owner that Sony's own archives have. The user ID was wrong before.
- **webMAN MOD** never shows the temperatures of another console below a new address.
- **BIN/CUE converter** says when its options fit no track of a disc, and goes on with the next disc.
- **BIN/CUE converter** and **POPS converter** take a CUE sheet and the BIN files next to it as one disc when you add them together. Before, every file became a job of its own.
- **CSO converter** chooses the right direction when you drop a file on the page.
- **Memory cards** count and free the space of damaged cards correctly when two entries lead to the same folder. Names with a space at the start or end lead to the right file.
- **FTP browser** keeps spaces at the end of a name. Deleting `/data/a ` does not touch `/data/a` any more. Renaming a file never overwrites another one.
- Damaged DAX images, UDF discs, PAK archives and CUE sheets lead to a clear message.

All pages:

- A file that you drop on a list twice does not remove the other files from the list any more.
- A clear message appears when a folder already has the name of a new file.
- Fields for files and folders accept paths that end with a space, which matters on Linux and macOS.
- The libraries show covers as soon as you turn them on in the settings.
- The button **Test** next to the address of a console only shows the answer for the address that you see.

## New in version 17.0

- One window with a side bar instead of many separate windows. Every console has its library, tools, downloads, connection and guides on one page.
- 18 languages, also with writing from right to left. The program starts in the language of the system.
- Four themes: Midnight, Graphite, Deep blue and Light.
- Search over all tools, downloads and consoles with Ctrl+K, on macOS with Cmd+K.
- Files and folders can be dropped anywhere. The program recognizes them by their content.
- Every job shows progress, a log and a cancel button. The page Activity lists all jobs and downloads.
- Downloads follow the newest release on GitHub, continue after an interruption and are checked with SHA-256.
- Newest system software for PS3, PS4, PS5 and PS Vita directly from Sony.
- Libraries remember their folders, save covers next to the backups for webMAN MOD and save the list as a table.
- Links to files and folders work in all libraries and tools, for example to games on another drive.
- `.pkg` files can be opened with a double click.
- A separate archive with emulators for Windows, Linux and macOS.
- PS5 packages are built without the publishing tools. They are fake-signed for consoles with `kstuff`, with all programs in them.
- PS5 packages and app folders can be checked before they go to the console. The check names programs that cannot start and finds damaged files.
- The parts of a PS5 disc are joined into one package and checked with the checksums of the disc.
- The website [psmulti.tools](https://psmulti.tools) shows all tools and the documentation.
- The program updates itself on all systems. When something goes wrong, the old version stays complete.

## Technical changes in version 17.0

- .NET 10 with C# 14 and Avalonia 12.
- The .NET runtime is part of the program. Nothing has to be installed before the first start on Windows and macOS.
- Most external programs are replaced by own code, see [External programs](External-programs.md) for the remaining ones. This also makes the functions work the same on every system.
- The embedded Chromium browser is gone. Pages use the web view of the system.
- Settings are in the folder of the user and no longer next to the program. The old settings are taken over.

## Fixed problems in version 17.0

| Issue | Solution |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Covers and network folders on the PS3 | Libraries save covers as pictures next to the backups. The PS3 library reads the hard disk, USB drives and the network folders of ps3netsrv from the console. A new page renames backups |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) PS Classics builder crashes | The builder is rewritten and needs no `crc` program |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) macOS version does not start | The macOS version used parts for Linux. It is a complete Mac app now for Apple Silicon and Intel, with a signature, its own menu and the shortcuts of macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) PS5 packages in FIH format | Supported in the library, the viewer and the package information |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Unclear fields when decrypting a PS3 image | Every operation has its own page with named fields |

### Whole program

- The update check always said "Update found", and "up to date" without a connection.
- Files, folders and the settings file were only found when the program was started from its own folder.
- One unreadable folder or damaged file ended the program while a library was loading. Such entries are listed as skipped now, with the reason.
- Copying a backup always said "success", also after an error. On Linux and macOS the copy went to the wrong place.
- Loading libraries, searching packages and FTP transfers blocked the window for seconds or minutes.
- Music went on after a window was closed, and a missing player ended the program.
- Downloads ran on invisibly after closing their window, or replaced a file without asking.
- Changed settings were lost when the settings file did not exist yet.
- On Linux and macOS programs had no execute permission after an update.
- On FreeBSD the program had no sound, and its pages named packages that FreeBSD does not have. Sound, USB drives, burning, the net server for the PS3 and Windows programs work there now.

### PS1, PS2 and memory cards

- The extended search for title IDs never found one. Discs with other folder names or Japanese, Korean and Asian IDs stayed without a title.
- CSO images were listed without ID, title and cover.
- "Send to PS4 or PS5" put the game into the field for payloads.
- BIOS files were copied to the wrong place, so ePSXe asked again at every start.
- The POPS converter wrote wrong times for some discs and left random data in the silence it adds.

### PS3

- Decrypting images never worked on Linux.
- The firmware unpacker stopped in the middle of newer firmware files.
- The bundled `fwpkg` cut off the end of CoreOS packages when it encrypted them.
- The resource dumper missed its definition files and could not work.
- Folder lists for ps3netsrv only showed the first folder on the console.

### PS4

- Homebrew packages and packages of other consoles ended the library.
- "Stop PPPwn" started a second PPPwn. On Linux and macOS PPPwn could not work at all.
- On Linux and macOS the package extractor could not start.
- PS Classics builder: it did not work on Windows, took the wrong files for memory card and configuration, lost settings, packed distorted pictures and reported success or failure at random.

### PS5

- Renaming a game or changing its type removed all values the program did not know from `param.json`.
- Packages in FIH format were skipped, and the progress window stayed open.
- One damaged backup stopped the library from loading the rest.
- Block app updates, Notification manager and Web browser installer deleted the database on the console before the new one arrived. A lost connection could leave the console without it.
- "Check before install" of the web browser installer and the FTP dump could not connect.
- The shortcut and package builders reported "PKG created!" after a failure.
- A folder in a package project got the name of its parent folder.

### PSX DVR

- The PSX pages had no function in version 16. All functions of version 15 are back, now also for Linux.
- Version 15 took the first drive that looked right. Now you choose the drive, and it is checked again before every change.
- Installing went on after an error of an external program. Now it stops with the message.

### PSP and PS Vita

- Numbers in PARAM.SFO files were read wrongly, for example the region.
- `pspdecrypt`, which PSP packages for the PS4 need, did not start on current Linux distributions.
- `pkg2zip` for Linux only started on distributions from 2023 on.
- On Macs with an Apple processor `pkg2zip` and `rcomage` needed Rosetta.

## Removed in version 17.0

- NoPayStation browser with automatic licenses, and the online search for zRIF keys. The PS Vita package extractor takes a zRIF key that you enter.
- DNAS patcher for PS2 games.
- The page for PS Vita backup images (`.psvimg`), which only said "Not ready yet".
- Downloads that no longer exist anywhere.
- The bundled ffplay, npcap and Chromium. The program plays sounds itself, Npcap comes from its official page.
