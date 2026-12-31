# iPhone and iPad

PS Multi Tools runs on iPhone, iPhone Duo and iPad with iOS 17 or iPadOS 17 and newer. It offers most tools of the desktop program, all downloads and guides and the same 18 languages. The app is not in the App Store. PS Multi Tools on your computer installs it with your own Apple Account, and [Installation](Installation.md#iphone-and-ipad) shows every step.

![Start page, tools and downloads on an iPhone](images/ios-phone.png)

## First steps

- **Home** has the most common actions, the button for files, your library and the consoles.
- **Tools** lists everything by purpose, **Downloads** has homebrew, payloads and firmware, **Activity** shows running and finished jobs.
- The page of a console has its address, tools, downloads and guides.
- The search finds tools, downloads and consoles, for example "webman", "iso" or "kstuff".
- Hold the app icon on the home screen to open **Send packages**, **Send payloads**, **Console files** or **Share games** at once.

The main pages are at the bottom of the screen, and on the iPhone Duo at its side. From iPadOS 18 on, an iPad shows them at the top or in a side bar. Wide screens, such as an iPad or the inner display of the iPhone Duo, use two columns: your input on the left, progress and results on the right. Everything you typed stays when you fold the device, turn it or open another page.

![Start page and downloads on the inner display of the iPhone Duo](images/ios-duo.png)

## Allow the local network

When you connect to a console for the first time, iOS asks whether the app may find devices in your local network. Allow it. Without this permission the app cannot reach any console.

You can change your answer later in the settings of iOS: **Settings > Privacy & Security > Local Network > PS Multi Tools**.

## Send packages

The [PKG sender](PS5.md#pkg-sender) installs games, updates and add-ons on a PS4 or PS5. The device and the console need the same network.

1. Start an installer on the console, for example the Remote Package Installer on the PS4 or etaHEN on the PS5. The [table](PS5.md#pkg-sender) lists all of them.
2. Open **Send packages** and enter the address of the console once. The button with the dish finds it.
3. Press **Add files** and choose packages from the device, a USB drive or the cloud. You can also share packages from the Files app to PS Multi Tools.
4. Press **Send**.

The console loads the packages from the device. Stay in the network and keep the app open until the page shows **Sent**, because iOS can pause the transfer in the background.

## Open a file

| From | How |
| --- | --- |
| PS Multi Tools | **Open file** or **Open folder** on the start page |
| The Files app or another app | **Share** or **Open in**, then **PS Multi Tools** |
| A second window on the screen | Drag the files into the window of PS Multi Tools |

The app looks at the content of the file and opens the matching tool. When several tools fit, you choose one.

iOS only gives the app the files that you choose, not the ones next to them. Choose the whole folder when a tool needs several files or changes their names. A CUE sheet, for example, needs its BIN files: choose all of them together, or open their folder.

## Where files go

- New files go to the Files app: **On My iPhone > PS Multi Tools**, on an iPad **On My iPad > PS Multi Tools**. **Settings > Files** changes the folder, for example to a USB drive, a network share or iCloud Drive.
- Every result has buttons to open the folder, to share the file and to open it with another tool.
- The app only sees files and folders that you choose. It remembers the folders of the library and of the network server until you remove them.
- Before a tool replaces a file, it asks.
- iOS deletes the folder **PS Multi Tools** together with the app. Move the files you want to keep before you delete the app. A new version does not need that: [install it over the old one](Installation.md#renew-or-update-the-app).

## Library

The library shows the games, packages and disc images of all consoles in one place, with covers, IDs, versions and sizes. Press **Add folder** and choose a folder on the device, a USB drive or a network share. The app also reads its subfolders.

- The buttons at the top filter by console and group, the field filters by title or ID.
- Tap a cover for details and for the tools that fit, for example the PKG sender.
- **Open with** in the details gives a PS1, PS2 or PSP game to another app, for example an emulator.
- PS1 and PS2 games get their titles from the files `ps1ids.txt` and `ps2ids.txt`. When **Settings > Lists of titles** shows no number of games for them, add your own files there. The complete desktop program has them in its folder `Tools`.

## Jobs

Transfers, downloads and conversions run on when you leave the page. When you open another app, it depends on the version of iOS:

| Version | What happens |
| --- | --- |
| iOS 26 and newer | The job goes on. iOS shows its progress and lets you stop it |
| iOS 17 and 18 | iOS pauses the app after about half a minute. The job goes on when you open the app again |

The app keeps the screen on while a job runs, because iOS pauses the app soon after the screen goes off. iOS can also pause a job to save power. A message tells you about it, and the job goes on when you open the app. When a console or server has closed the connection by then, press **Try again**: downloads continue where they stopped.

The app writes every error into a log file. **Settings > About PS Multi Tools > Log files** shares it for a [report](Troubleshooting.md#report-a-problem).

## Tools

The links lead to the description of each tool. The steps are the same as on a computer. WebM videos, for example the ones that the PS5 records, need iOS 17.4 or newer.

### Console connection

| Tool | Consoles | Function |
| --- | --- | --- |
| [Find consoles](Tools-for-all-consoles.md#find-consoles) | PS3, PS4, PS5 | Searches the network and saves the addresses for all tools |
| [PKG sender](PS5.md#pkg-sender) | PS4, PS5 | Installs packages over the network |
| [Payload sender](PS5.md#payload-sender) | PS4, PS5 | Sends payloads, and PS2 games to the mast1c0re loader |
| [FTP browser](Tools-for-all-consoles.md#ftp-browser) | PS3, PS4, PS5 | Copies, renames and deletes files on the console |
| [Screenshots and videos](Tools-for-all-consoles.md#screenshots-and-videos) | PS4, PS5 | Copies them to the device or into your photo library and saves HDR pictures as JPG |
| [Share with the PS3](PS3.md#share-with-the-ps3) | PS3 | Lets the PS3 play backups from the device while the app is open |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Starts and ejects games, installs packages, opens the web interface |
| [Console info and quick actions](PS5.md#tools-for-the-console) | PS5 | Reads versions and temperatures, turns kstuff off and on |
| [Port check](PS5.md#tools-for-the-console) | PS5 | Shows which services answer |
| [Kernel log](PS5.md#tools-for-the-console) | PS5 | Shows the log live, with filters |
| [FTP dump](PS5.md#tools-for-the-console) | PS5 | Copies the running game, a disc, any folder or system libraries |
| [Homebrew manager](PS5.md#homebrew-manager) | PS5 | Installs and edits the homebrew of the payload websrv |
| [Notification manager](PS5.md#functions-that-change-databases) | PS5 | Adds shortcuts to the notifications |
| [etaHEN settings](PS5.md#tools-for-the-console) | PS5 | Changes the settings of etaHEN |
| [Block app updates](PS5.md#functions-that-change-databases) | PS5 | Stops the PS5 from asking for the update of an app |
| [YouTube toolbox](PS5.md#tools-for-the-console) | PS5 | Data file, USB update, installation and payloads for Y2JB |
| [Web browser installer](PS5.md#functions-that-change-databases) | PS5 | Puts the web browser on the home screen |
| [SELF decrypter](PS5.md#self-decrypter) | PS5 | Sends a decrypter payload and shows its messages |
| [Payload builder](PS5.md#payload-builder) | PS5 | Builds two payloads with your settings on GitHub |

### Packages

| Tool | Consoles | Function |
| --- | --- | --- |
| [Package info](Tools-for-all-consoles.md#package-info) | All | Shows title, versions, pictures, files and trophies |
| [Merge split packages](PS5.md#merge-split-packages) | PS4, PS5 | Joins the parts of a game or update |
| [Build PS5 package](PS5.md#build-ps5-package) | PS5 | Packs the folder of an app into a fake-signed package |
| [Home screen shortcut](PS5.md#home-screen-shortcut) | PS5 | Creates a package that opens a web page or an app |
| [PS5 package viewer](PS5.md#ps5-package-viewer) | PS5 | Shows the content of a package and saves parts of it |
| [Extract PS5 package](PS5.md#extract-ps5-package) | PS5 | Extracts fake-signed packages, others with their passcode |
| [Check PS5 package](PS5.md#check-ps5-package) | PS5 | Shows whether kstuff accepts a package |
| [Check PS5 app](PS5.md#check-ps5-app) | PS5 | Shows what keeps an app from starting |
| [PS5 disc backup](PS5.md#ps5-disc-backup) | PS5 | Joins the parts of a disc into one package |
| [Game updates](PS5.md#game-updates) | PS5 | Finds, downloads and merges official updates |
| [PS4 package extractor](PS4.md#ps4-package-extractor) | PS4 | Extracts fake packages, others with their passcode |
| [Store details](PS4.md#store-details) | PS4 | Shows the store page of a package |
| [PS3 and PSP package extractor](PS3.md#ps3-and-psp-package-extractor) | PS3, PSP | Extracts all files |
| [PS Vita package extractor](PS-Vita.md#ps-vita-package-extractor) | PS Vita | Extracts games, updates, add-ons and themes |
| [PBP packer](PSP.md#pbp-packer) | PSP | Takes a PBP file apart and builds a new one |
| [PAK archives and STAR packages](PS2.md#pak-archives-and-star-packages) | PS2, PSX | Shows, extracts and creates them |

### Disc images and editors

| Tool | Consoles | Function |
| --- | --- | --- |
| [BIN/CUE converter](PS1.md#bincue-converter) | PS1, PS2 | Converts to ISO and WAV, joins and splits tracks |
| [POPS converter](PS1.md#pops-converter) | PS1, PS2 | Converts PS1 images to VCD files, and back |
| [CSO converter](PSP.md#cso-converter) | PSP | Compresses images to CSO or ZSO, and back |
| [ESR patcher](PS2.md#esr-patcher) | PS2 | Prepares DVD images for ESR |
| [PS3 ISO tools](PS3.md#ps3-iso-tools) | PS3 | Creates, extracts, patches, splits, joins and decrypts images |
| [PARAM.SFO editor](Tools-for-all-consoles.md#paramsfo-editor) | PS3, PS4, PSP, PS Vita | Creates and edits PARAM.SFO files |
| [param.json editor and manifest.json editor](PS5.md#paramjson-editor-and-manifestjson-editor) | PS5 | Creates and edits both files |
| [Cheat converter](PS2.md#cheat-converter) | PS2 | Converts PNACH cheats to RAW codes, and back |

### Files and system files

| Tool | Consoles | Function |
| --- | --- | --- |
| [Rename backups](Tools-for-all-consoles.md#rename-backups) | All | Renames folders, packages and images by a pattern |
| [Game assets](PS5.md#game-assets) | PS5 | Shows and plays the videos, sounds, pictures and fonts of a game |
| [AT9 sounds](PS5.md#at9-converter) | PS4, PS5 | Plays AT9 files and saves them as WAV |
| [Resource files (RCO)](PS5.md#resource-files-rco) | PS4, PS5, PS Vita | Shows and saves pictures, sounds and texts |
| [Memory cards](PS2.md#memory-cards) | PS2 | Opens, creates and changes images of memory cards |
| [Backport](PS5.md#backport) | PS5 | Lowers the SDK version, so a game starts on older firmware |
| [Fake sign programs](PS5.md#fake-sign-programs) | PS5 | Signs decrypted programs for homebrew enablers |
| [Library patcher](PS5.md#library-patcher) | PS5 | Applies and creates BPS patches |
| [PUP unpacker](PS4.md#pup-unpacker) | PS4, PS5 | Splits a decrypted update into its parts |
| [PS3 firmware unpacker, TAR fixer and SELF reader](PS3.md#more-tools) | PS3 | Extracts updates, corrects TAR archives, shows the header of programs |

## What only the desktop program can do

| Function | Reason |
| --- | --- |
| USB drive writer | It writes to the drive itself. iOS only lets apps work with the files on a USB drive. The [Android app](Android.md) has this tool |
| Disc burner | iOS has no functions for disc drives |
| Hard disk and menu of the PSX | They need direct access to the hard disk. iOS does not give it to apps |
| PPPwn | It sends Ethernet frames. iOS does not let apps do that |
| Emulators | PS Multi Tools starts emulators for computers. In the library of the app, **Open with** gives a PS1, PS2 or PSP game to an emulator app |
| Package project editor | A GP5 project describes folders of a computer |
| PS Classics packages | They need emulator files that only the complete desktop release has |
| KELF wrapper, CoreOS tools, resource files of the PS3, PFS content of the PS Vita, PBP and ISO converter | These tools start other programs. iOS does not let apps do that |
| Creating AT9 sounds | The encoder is a program for Windows. The app plays AT9 files and converts them to WAV |
| Memory card adaptor of the PS3 | iOS does not let the app talk to USB devices. The app works with images of memory cards |
| Extracting RAR archives | The license of the RAR code does not fit the license of the app |
| Music, backgrounds and export of the list in the library, backups on the console | The library of the app shows the files on your device and stays simple for small screens |
