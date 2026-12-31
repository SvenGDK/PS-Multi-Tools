# PS5

Many functions need a service on the console, for example an FTP server or an ELF loader. [Connect a console](Connect-a-console.md) explains which payload provides which service.

## Library

Add a folder with backups. The library finds extracted games and applications, packages (fake-signed, debug, retail, metadata and split packages) and PS4 titles. The filters separate games, applications, updates, add-ons and homebrew.

**Load from console** reads the titles on the PS5 over FTP: from the internal drive, the M.2 drive and USB drives.

| Backup | Actions |
| --- | --- |
| Folder on this computer | Upload to the console, edit `param.json`, change title, versions, icon, background and music, change the type, pack as package, sign programs, backport |
| Package | Send to the console, extract, show the details, merge parts, check for updates |
| Title on the console | Start, copy to this computer, move to another drive, edit, calculate the size, delete |

An interrupted upload or copy continues where it stopped. Deleting on the console asks with the name of the folder. Moving between drives of the console goes through this computer, because FTP cannot copy between drives.

**Start on the console** needs the payload `websrv` and the program `dump_runner.elf`. PS Multi Tools asks for the file when it is missing on the console.

## Editors

### param.json editor and manifest.json editor

1. Open a file from this computer, from the console or from a package, or start a new one.
2. **Values** shows every known value with its meaning, sorted into groups. **Add** puts a missing value into the file, the cross removes one.
3. **Text** shows the file as it is written.
4. **Save** checks the file and writes it back. Values that the editor does not know stay unchanged.

Files that belong to a package can only be read.

## Sending files

### Payload sender

Sends payloads (ELF, BIN, JAR, JS, LUA) to a PS4 or PS5. A list with several files is sent one after the other, with a pause between them when you set one. The list is kept for the next time. GoldHEN on the PS4 turns its BinLoader off after every payload. The page then waits until you have turned it on again.

The tab **PS2 game** sends a disc image to the network game loader of mast1c0re. The console loads the loader first, then the image and, when you have one, a configuration file.

### PKG sender

Installs packages on a PS4 or PS5 over the network. The console loads them from a small web server in PS Multi Tools, or directly from a web address.

1. Choose the console and check its address.
2. Start one of the installers from the table on the console.
3. Add the packages: with **Add files**, by dropping files and folders on the page, or with **Add address** for a file on the internet.
4. Press **Send**.

| Installer | Console | What you do on the console |
| --- | --- | --- |
| Remote Package Installer | PS4 | Open the app and keep it open. It is the only installer that reports its progress and can pause |
| GoldHEN (BinLoader Server) | PS4 | Turn on "BinLoader Server" in the settings of GoldHEN. PS Multi Tools sends a small installer to it |
| etaHEN | PS5 | Turn on the Direct Package Installer (V1 or V2) in the etaHEN toolbox under **Services** |
| pkg-sender receiver | PS5 | Nothing, when an ELF loader runs. PS Multi Tools starts the receiver there after a question. It runs until you restart the PS5 |
| ezRemote | PS5 | Start its package installer |

**Check the installer** asks the console which of them answer and sends nothing.

- PS Multi Tools sorts the packages of one game: first the game, then the update, then the add-ons.
- Add all parts of a split package (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`) at once. The console gets them as one file, and you do not have to merge them first.
- A package that fails does not stop the others. The button **Try again** sends it once more.
- Stay in the network until a package shows **Sent**. The notifications of the console show the end of the installation.
- When the firewall blocks the console, the menu **Firewall** adds a rule after a question and removes it again.
- **Options** has the address of this computer, the port of the web server and a switch for consoles without access to the internet: with it, PS Multi Tools downloads packages from web addresses itself and passes them on.

### Homebrew manager

Installs homebrew for the payload `websrv`, edits its `homebrew.js` and starts it.

## Tools for the console

| Tool | What it does |
| --- | --- |
| Console info and quick actions | Reads model, versions, temperatures and disc data, turns kstuff on and off, clears the error history |
| Port check | Shows which services answer |
| Kernel log | Shows the log live, with filters and colored words |
| FTP dump | Copies the running game with its metadata, a disc, any folder, decrypted programs or system libraries |
| FTP browser | See [Tools for all consoles](Tools-for-all-consoles.md#ftp-browser) |
| Notification manager | Adds shortcuts to the notifications, for example to the debug settings |
| etaHEN settings | Changes the settings of etaHEN |
| Block app updates | Stops the console from asking for the update of an app |
| YouTube toolbox | Data file, USB update and installation for Y2JB |
| Web browser installer | Puts the hidden web browser on the home screen |
| Home screen shortcut | Creates a package that opens a web page or an app |

### Functions that change databases

**Notification manager**, **Block app updates** and **Web browser installer** change databases of the PS5 system. These files are in use while the console runs. A damaged database can make the console delete installed packages and saved games.

PS Multi Tools reduces the danger: it saves the original on this computer first, checks the new file, reads it back after the upload and restores the original when they differ. Still follow these rules:

1. Back up your saved games before the first change.
2. Close all games and wait for running installations.
3. Open the settings of the PS5 and stay there until the function is finished.
4. Restart the console when the page asks for it.

**Restore a backup** brings every saved original back. The backups are in the folder `Backups`, next to the settings of the program. **Settings > Open settings folder** shows it.

## Game updates

**Game updates** finds the official updates of a game by its title ID on prosperopatches.com. Every numbered part and the file `SC` belong to one update. The parts are collected in the list **Downloads**. When all are there, **Merge** joins them to one package.

## Packages

### Build PS5 package

Packs an extracted app or a GP5 project into a fake-signed package (`fPKG`). The console needs a homebrew enabler with `kstuff` to install and start it.

1. Choose the folder of the app. It has to contain `eboot.bin` and `sce_sys/param.json`.
2. Choose where to save the package.
3. Press **Build package**.

All programs get their signature on the way into the package. The files in the folder stay as they are. Encrypted programs cannot start. Dumps often have readable copies of them in the folder `decrypted`, and the package gets these copies instead. The log names them.

| Option | Meaning |
| --- | --- |
| Passcode | Encrypts the network files and the license in the package. 32 zeros are usual |
| Build with | **PS Multi Tools** needs no other program. **Publishing tools** uses your own `prospero-pub-cmd.exe`. Its packages are encrypted and only for consoles of developers, `kstuff` refuses them |
| Compress files | A smaller package, in the same way as the publishing tools. The build takes longer |

PS Multi Tools puts all files into one chunk. Projects with several chunks need the publishing tools.

The page names programs that cannot start before you begin the build.

### Check PS5 package

Tells whether `kstuff` accepts a package, whether the app in it can start, and whether the file is damaged. The answer is at the top, with the single results below it. The log has all details.

| Answer | What to do |
| --- | --- |
| kstuff accepts this package | Install it |
| kstuff accepts this package, but the app in it cannot start | The lines below name the programs. Build the package again with readable programs |
| kstuff refuses this package | Build it again with PS Multi Tools. Packages of the publishing tools only work on consoles for developers |
| The package comes from the store | Only a console with a license for it can use it |
| The package is damaged | Download or copy it again |
| This is a part of a split package | Merge the parts first |

**Look for damage** reads the complete file and compares it with its checksums. The game files of store packages are encrypted, so only a console can check them.

**Expected content ID** is for updates. They need the content ID of the installed game.

### Check PS5 app

Tells what keeps the app or game in a folder from starting, before you build a package or copy the folder to the console. The files are only read.

| Line | Meaning |
| --- | --- |
| Encrypted | These programs come from a disc or from the store. They need readable copies, see [Programs and libraries](#programs-and-libraries). When a dump has them in the folder `decrypted`, a package gets them |
| Not signed | A package gets these programs signed. For a start from the folder use [Fake sign programs](#fake-sign-programs) |
| eboot.bin | The program of the app is missing, or the file is something else |
| param.json, param.sfo | The console needs `param.json`. It does not start apps with a `param.sfo` |

The check cannot know your console. Compare its system software with the firmware that the page shows for the app. A console with older system software needs a [backport](#backport).

### PS5 disc backup

The game on a PS5 disc is a package in several parts. The folder `app/PPSA00000` has `app_0.pkg` and `app_sc.pkg`, the list `app.json` and the checksums `app.crc`. This page joins the parts into one package and compares everything with the checksums on the way.

1. Choose the drive with the disc or a copy of it. **FTP dump** can copy a disc from the console.
2. Choose where to save the package.
3. Press **Join**.

**Only check** writes no package and names every damaged file. Copy such a file from the disc again.

Many Blu-ray drives of computers cannot read PS5 discs. The games on a disc are encrypted like the ones of the store: pictures and details can be extracted, and only a console with a license can use the package.

### Extract PS5 package

Unpacks fake-signed packages. They need their passcode only for network files and licenses. Packages of the publishing tools need it for all files. From store packages only pictures and details can be saved, because the game files are encrypted with a key that only a console has.

### PS5 package viewer

Shows title, pictures, `param.json`, tables and files of a package, and saves single parts.

### Package project editor

Creates and changes GP5 projects. Add files and folders or take over a complete app folder, set the passcode and the chunk of each file, then build the package. An add-on can have a key that its game asks for. Zeros are right for all other add-ons.

### Home screen shortcut

Creates a small app for the home screen. It opens a web page, a homebrew app of `websrv`, a page of the system such as the debug settings, or any address. Choose title, icon, background and music. The picture on the left shows the result. Every shortcut on the console needs its own content ID.

### Merge split packages

Games and updates of the store come in parts: `name_0.pkg`, `name_1.pkg` and `name_sc.pkg`. Some updates only have two files, `name.pkg` and `name_sc.pkg`. Choose the folder with all parts and press **Merge**.

## Programs and libraries

These functions work with decrypted programs. The payloads for decrypting are in the tab **Downloads**.

### SELF decrypter

Sends a decrypter payload to the console and shows its messages. The payload saves the decrypted files on the console or on a USB drive.

### Backport

Lowers the SDK version in decrypted programs, so that a game starts on an older firmware. Choose the folder of the game and the firmware of your console. The option **Patch system libraries and save them fake-signed in fakelib** also takes the libraries that such games need, changes them with the patches in `Tools/PS5/patches` and puts them into the folder `fakelib`.

### Fake sign programs

Signs all decrypted programs of a folder for consoles with a homebrew enabler, for games that start from a folder. Packages do not need it, because their programs are always signed. The originals stay with the ending `.esbak`. **Restore the originals** brings them back.

### Library patcher

Applies and creates BPS patches. The page shows the checksums of the library, and the console and version the patch was made for.

### Payload builder

Builds the SELF decrypter and the payload **App titles** with your own settings. The build runs on GitHub in your own repository, which has to contain the source code and the workflow of these payloads. The page needs an access token with the rights for contents and actions of this repository. It is only sent to GitHub and forgotten when the program closes.

## Sounds, pictures and resources

### Game assets

Shows and plays the videos, sounds, pictures and fonts of an extracted game and saves them in common formats.

### AT9 converter

Plays AT9 sounds and saves them as WAV. Creating AT9 files, for example for the music of a shortcut, needs your own `at9tool.exe`.

### Resource files (RCO)

Opens the resource files of PS Vita, PS4 and PS5 system apps, also directly from a PS5. Pictures, sounds and texts can be viewed and saved.
