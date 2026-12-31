# PS3

## Library

Add a folder with backups. The library finds:

- disc images (`.iso`), also split ones (`.iso.0`, `.iso.1`)
- game folders with `PS3_GAME`
- packages (`.pkg`)
- PS1, PS2 and PSP backups in the folders `PSXISO`, `PS2ISO` and `PSPISO`

The details show the ID, version, needed firmware and whether an image is encrypted.

### Backups on the console

**Load from console** reads the backups of the PS3: from the hard disk, from USB drives and from all network folders that webMAN MOD uses. The PS3 has to be on with webMAN MOD running. Enter its address on the page **Console** first.

With backups from both places, the filters **This computer** and **On the console** appear.

### Actions

| Backup | Actions |
| --- | --- |
| Image or folder on this computer | Play with RPCS3, create or extract an ISO, patch, split, decrypt, copy to the PS3 |
| Package | Extract, show details, copy to the PS3 |
| Backup on the console | Mount and play, mount, start, install, copy to this computer |

An ISO image is mounted as a drive for RPCS3, because RPCS3 reads game folders. RPCS3 needs the PS3 firmware, which you choose once.

## Tools

### PS3 ISO tools

| Task | What it does | What you choose |
| --- | --- | --- |
| Create | Builds an image from a game folder | The folder that contains `PS3_GAME` |
| Extract | Writes all files of an image into a folder | The ISO file |
| Patch | Lowers the firmware that the game asks for | The ISO file and the lowest firmware |
| Split | Cuts an image into parts for FAT32 drives | The ISO file |
| Join | Puts the parts together again | The part that ends with `.iso.0` or `.66600` |
| Decrypt | Decrypts a disc image | The encrypted ISO file and its disc key |

#### Decrypt an image

1. Choose **Decrypt** and the encrypted ISO file.
2. PS Multi Tools looks for the disc key: in `.dkey` and `.key` files next to the image and in the list `Tools/dkeydb.html`, when it exists. A key that is found is filled in.
3. If no key is found, enter the 32 characters yourself or choose the key file.
4. Press **Decrypt**. The original file stays, the new image gets another name.

The program tries the key before it writes the image. When the game files stay unreadable, it reports the wrong key and writes nothing.

### PS3 and PSP package extractor

Extracts all files of a package, also homebrew packages. Files of games from the store stay encrypted with their license (EDAT, SDAT).

### Share with the PS3

Starts `ps3netsrv`, so the PS3 plays backups from this computer over the network.

1. Choose a folder. The PS3 looks for backups in its subfolders `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` and `PSPISO`. **Create the subfolders** adds the missing ones.
2. Press **Start sharing**. Windows asks once whether the program may use the network. Allow it for private networks.
3. Open the setup of webMAN MOD on the PS3, turn on a network server (net0 to net4) and enter the address and port that the page shows.
4. Let webMAN MOD scan for games. The backups appear in the XMB.

When the backups are on several drives, use **Folder lists for ps3netsrv** and share the lists instead of one folder. On a Mac with an Intel processor only one folder can be shared, because there is only an older `ps3netsrv` for it.

### webMAN MOD

Sends commands to the PS3: start, eject and unmount discs, record video, scan for games, open a web page, install packages and themes, show temperatures, restart and shut down. The tab **Web interface** shows the pages of webMAN MOD inside the program.

**Download a package** lets the PS3 load a package from an address by itself. webMAN MOD cuts addresses at the sign `&`, such addresses do not work.

### CoreOS tools

Works with the CoreOS of a PS3 firmware: decrypt, unpack, pack and encrypt. Changed firmware files can make a console unusable. After encrypting, PS Multi Tools decrypts the new package again and compares it. A damaged package is deleted with a message.

### More tools

- **PS3 firmware unpacker** unpacks `PS3UPDAT.PUP` with all archives inside.
- **PS3 and PSP resource files** takes RCO files apart into XML, pictures and sounds, and builds them again.
- **TAR fixer** corrects the owner data in TAR archives for the PS3 updater.
- **SELF reader** shows the header of signed programs.
- **PARAM.SFO editor**, **Package info** and **FTP browser**: see [Tools for all consoles](Tools-for-all-consoles.md).
