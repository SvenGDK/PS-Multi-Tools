# PSX DVR

The PSX (DESR) is the PS2 with a hard disk recorder. PS Multi Tools installs games and homebrew on its hard disk and changes files of its menu.

Your PSX has to be able to start unsigned programs, for example with a FreeMcBoot memory card.

## Connect the hard disk

There are two ways:

| Way | What you need |
| --- | --- |
| Over the network | An NBD server on the PSX. Open PS2 Loader contains one. Windows also needs the NBD driver, the page **Projects** installs it. Linux needs `nbd-client`. macOS has no driver for this |
| Directly | The hard disk of the PSX connected to the computer with a SATA or IDE adapter |

1. Open **PSX DVR > Projects**.
2. For the network enter the IP address of the PSX and press **Connect**. For a hard disk press **Find drives**.
3. The system asks for administrator rights, because programs cannot open drives without them. Only a small part of PS Multi Tools gets these rights.
4. Choose the drive. The question names model and size.

PS Multi Tools accepts only drives that were formatted by a PS2 or PSX. Drives with partitions of a computer and the drive of the running system are never offered. Before every change the program checks again that it is still the same drive. There is no function that formats a drive.

Make a copy of the hard disk before the first change. Recordings and games on it cannot be restored otherwise.

## Projects

A project is a folder with a game or program, its texts and its pictures for the menu of the PSX.

1. Press **New project** and choose **PS2 game**, **PS1 game** or **Homebrew**.
2. Choose the disc image or program. PS2 games are ISO files or CUE sheets, PS1 games have to be VCD files. The [POPS converter](PS1.md#pops-converter) creates them.
3. **Load data** fetches title, texts and pictures from psxdatacenter.com. You can change everything.
4. Save the project and press **Prepare**. This wraps the start program and builds the files for the menu.
5. Open **Install project**, connect the drive and press **Install**.

Installed projects can be updated and removed on the same page. A project that was installed only in part is marked.

### Files you have to provide

These files belong to other developers and are not part of the source code. The page names a missing file and its folder.

| File | Used for |
| --- | --- |
| `KRYPTO.KHN` | Wrapping programs for the PSX |
| `EXECUTE.KELF` or `OPL-Launcher.elf` | Starting PS2 games. The page offers the download |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Starting PS1 games |

## Drive partitions

Lists all partitions, the installed games and the files inside the partitions.

- Copy files in both directions, create folders, rename and delete.
- Create, rename and delete partitions. Partitions of the system are protected.
- **Edit game** sets title, compatibility modes and transfer mode of a PS2 game.
- **Open as drive** shows a partition in the file manager. Windows needs [Dokan](https://github.com/dokan-dev/dokany/releases) for this. Other changes to the drive wait until the partition is closed.
- The tab **Files for POPS and OPL** checks whether POPS and Open PS2 Loader have everything they need.

## Files of the menu

These pages work with a copy of the menu. Copy the folder `xosd` or `_system` from the drive with **Drive partitions** first, keep one untouched copy, and copy the changed files back at the end.

| Page | What it does |
| --- | --- |
| Menu files | Shows pictures, videos, sounds, fonts and texts and replaces them. **Restore** brings the original back |
| Menu texts | Edits XML and DIC files and translates them with a LibreTranslate server. Enter the address of a server you may use |
| Picture colors | Replaces one color or shifts all colors of a picture |
