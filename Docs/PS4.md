# PS4

## Library

Add a folder with packages (`.pkg`) or extracted applications. The filters separate games, updates and add-ons.

- The large button extracts the package, or plays an extracted game with an emulator.
- **Store details** shows the PlayStation Store entry.
- **More actions** has the package information, the PARAM.SFO editor, copying, renaming and the other functions for the entry.
- The title music of the selected game plays when it has one.

## Tools

### PS4 package extractor

Extracts the files of fake packages. A retail package needs the 32 characters of the passcode it was built with. Without a target folder the files go into a folder next to the package.

| Folder layout | Result |
| --- | --- |
| One application folder | The files as the PS4 uses them, with `sce_sys` inside. Emulators and the library read it |
| Image0 and Sc0 | Program files and system files in separate folders, as Sony's tool writes them |

### PS Classics packages

Builds a package from an own PS1, PS2 or PSP game. See [Tools for all consoles](Tools-for-all-consoles.md#ps-classics-packages).

### PPPwn

Starts the network exploit PPPwn for firmware 7.50 to 11.00.

1. Connect the PS4 with a network cable to this computer, directly or through a switch.
2. Choose the Ethernet adapter and the firmware of the PS4.
3. Press **Start PPPwn**.
4. On the PS4 open Settings > Network > Set Up Internet Connection > Use a LAN Cable > Custom > PPPoE. Enter any user name and password and test the connection.

Windows needs the driver [Npcap](https://npcap.com/#download). The page opens the download when it is missing. On Linux and macOS start PS Multi Tools with administrator rights for this function. It does not work on FreeBSD.

Turn on **Retry until it works** when the first attempts fail. GoldHEN has to be on a USB drive for the first start. The buttons at the end of the page copy or load it.

### USB drive writer

Writes an image such as `exfathax.img` to a USB drive and compares the result with the image.

- Only removable USB drives are listed. Hard disks, SSDs and the drive of the running system never appear.
- Everything on the drive is erased. The question names the drive with its size.
- Administrator rights are requested when the writing starts.

### PUP unpacker

Splits a decrypted update file (`.PUP.dec` or `.PUP`) of the PS4 or PS5 into its parts. The file has to be decrypted on a console first.

### Store details

Shows title, description, price and picture of a product by its content ID. Choose the store of the region the product belongs to.

## Console

The tab **Console** has the [PKG sender](PS5.md#pkg-sender), the [payload sender](PS5.md#payload-sender), the [FTP browser](Tools-for-all-consoles.md#ftp-browser) and [Screenshots and videos](Tools-for-all-consoles.md#screenshots-and-videos). GoldHEN provides the services for all of them, see [Connect a console](Connect-a-console.md).
