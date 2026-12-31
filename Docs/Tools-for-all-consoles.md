# Tools for all consoles

## App for phone and tablet

Installs PS Multi Tools on your [iPhone or iPad](iOS.md) or your [Android device](Android.md). The start page opens it with **Install the app**, and the search finds it.

![Installing the app on a phone](images/install-app.png)

| Device | What you need |
| --- | --- |
| iPhone and iPad | A cable and an Apple Account, a free one is enough. [Installation](Installation.md#install-with-ps-multi-tools) shows every step |
| Android with a cable | USB debugging: open **Settings > About phone** and tap the build number seven times. Samsung devices show it under **Software information**. Then turn on **USB debugging** in the developer options, connect the device and allow this computer on it |
| Android without a cable | The camera: scan the QR code on the page. The browser of the device loads the app from GitHub |

For Android devices with a cable, PS Multi Tools uses the program `adb` of Google. When your computer does not have it, the page loads it from Google after you agree.

The page always installs the newest version. **Choose a file** installs an `.ipa` or `.apk` file from your computer. Your settings stay when you install a new version over the old one.

An iPhone or iPad only starts signed apps. PS Multi Tools signs the app with a certificate that Apple makes for your account. These servers take part in that:

| Server | Gets |
| --- | --- |
| Apple | Your account, a proof that you know the password, and the identifier and name of your device. Apple creates one certificate and one app ID in your account |
| A server run by volunteers, for example ani.iloader.app or ani.sidestore.io | A random number for this computer. The server calculates the codes that a Mac would send with the sign-in. It gets neither your account nor your password |

The sign-in stays on your computer, so the next installation needs no password. **Sign out** removes it. When you want, it also deletes the certificate and the app ID from your account. The app on your devices does not start any more then.

## Package info

Opens packages of PS3, PS4, PS5, PSP and PS Vita, `EBOOT.PBP`, `PARAM.SFO` and folders with games.

| Tab | Content |
| --- | --- |
| Details | Title, IDs, versions, required firmware, type, region, size, languages. Every value can be copied |
| Files | All files of the package with size. Single files or all files can be saved |
| PARAM.SFO or param.json | All parameters. They can be saved or opened in the editor |
| Pictures | Icon and backgrounds, saved as PNG |
| Trophies | Trophies with their pictures, when the package has them |
| Changes | Text about the changes of an update (PS4) |
| Checksums | CRC-32, MD5, SHA-1 and SHA-256, and a field to compare them with a known value |

**Open with** hands the file over to the other tools for this console.

Some content stays closed: files of PS Vita packages need the license of the game, and names of PS4 trophies are encrypted.

## PARAM.SFO editor

Creates and edits PARAM.SFO files of PS3, PS4, PSP and PS Vita.

1. Open a file or choose a type under **New**.
2. **Form** shows the known parameters with their meaning. A cross removes a parameter from the file, typing a value adds it.
3. **All parameters** lists everything in the file as a table, with type and field size.
4. **Save** replaces the file, **Save as** creates a new one.

A number behind a field shows how many bytes of it are used. The editor warns about values the console would not accept. Parameters it does not know stay in the file unchanged.

## FTP browser

Shows the files of this computer and of the console side by side.

1. Choose PS3, PS4 or PS5, check the address and press **Connect**.
2. Select files or folders and press **Upload** or **Download**. Dragging files from the desktop also works.
3. The buttons above the lists create folders, rename and delete. Deleting asks with the names of the files.

When a folder exists already, you choose between merging, replacing and cancelling.

The menu at the right has more commands. **Make system folders writable** is needed on the PS4 and PS5 before files in system folders can be changed. Wrong changes there can make the console unusable, so keep a copy of every file you replace.

## Find consoles

Searches your network for a PS3, PS4 or PS5 and saves its address for all tools. Every field for an address has the same search behind the button with the dish.

- PS4 and PS5 answer with their name and system software, also in rest mode.
- The search recognizes a PS3 by the web interface or the FTP server of webMAN MOD.
- A device that only has open ports appears as unknown. You then choose which console it is.

## Screenshots and videos

Copies the screenshots and videos of a PS4 or PS5 to this computer. The console needs an FTP server, for example GoldHEN, etaHEN or ftpsrv. The files on the console stay as they are.

1. Choose the console and press **Read the list**.
2. Choose a game, or the files you want.
3. Press **Copy**.

Every game gets its own folder in `Captures`. The tool skips files that are there already, so you can repeat the copy after every session.

The PS5 saves HDR screenshots as JPEG XR (`.jxr`). PS Multi Tools shows them and saves them as JPG. Turn off **Save HDR screenshots as JPG** to keep the original files.

## Rename backups

Gives backups names that follow one pattern, for example `Title [BLES01234]`.

1. Choose a folder. Folders, packages and disc images are found, on request also in all subfolders.
2. Choose a pattern or write your own. The buttons insert the fields:

| Field | Content |
| --- | --- |
| `{Title}` | Title of the game |
| `{Id}` | Title ID |
| `{Region}` | Europe, USA, Japan, Asia, Korea or China |
| `{Version}` | Version of the game |
| `{Type}` | Game, Update or Add-on |
| `{Console}` | PS3, PS4 and so on |
| `{ContentId}` | Content ID of a package |
| `{Firmware}` | Lowest firmware |
| `{Redump}` | Name of the disc in the Redump database, for PS3 images |
| `{Name}` | The present name |

3. The list shows every new name before anything changes. Names that exist already are marked and left out.
4. Press **Rename**.

With **Rename covers and keys too** the files with the same name get the new name as well. CUE sheets are changed so that they still find their BIN files. **Undo last run** gives all entries their old names again, also after a restart of the program.

## Disc burner

Burns ISO images to CD, DVD and Blu-ray discs.

1. Insert an empty or rewritable disc and choose the drive.
2. Choose the image. The page shows whether it fits on the disc.
3. Press **Burn disc**.

| Option | Meaning |
| --- | --- |
| Check the disc afterwards | Reads the disc again and compares it with the image. This takes about as long as burning |
| Close the disc | Nothing can be added later. More players and consoles read closed discs |
| Speed | Slower speeds help when discs are read badly |

Rewritable discs with content are erased after a question. **Erase disc** does only that.

Windows and macOS burn with their own functions. Linux and FreeBSD need the package `xorriso`.

## PS Classics packages

Builds a package for the PS4 or PS5 from an own PS1, PS2 or PSP game. The package contains an emulator, which is not part of the source code. The page names the folder where it belongs: `Tools/PS4/emus`.

1. Choose the console of the game and add the discs in their order.
2. Title and title ID come from the disc. Change them when needed. Two packages with the same title ID replace each other on the console.
3. Choose icon and background, or keep the pictures of the emulator.
4. Change the settings of the emulator only when the game needs it. For many PS2 games the page offers settings from a database.
5. Choose an output folder and press **Create package**.

The console has to accept fake packages, for example with GoldHEN on the PS4.

| Option | Use it for |
| --- | --- |
| Compress the package | A smaller package. Turn it off when the game does not start |
| LibCrypt value (PS1) | European PS1 games with this copy protection. Known values are filled in |
| Memory card (PS2) | Your own save games on the memory cards of the game |
| Widescreen patch (PS2) | 16:9 pictures for games that have a patch in the database |
| Decrypt EBOOT.BIN (PSP) | Most PSP games. The emulator only starts programs that are not encrypted |

## Emulators

Shows the emulators for each console and the program that is used for it. PS Multi Tools finds installed emulators by itself, and the ones from the [archive with emulators](Installation.md#emulators). **Choose program** sets another one.

Some emulators need files of your own console before they start games. **Add BIOS file** copies a PS1 or PS2 BIOS to the right folder. The firmware of the PS3 and PS Vita is installed the first time you start a game.
