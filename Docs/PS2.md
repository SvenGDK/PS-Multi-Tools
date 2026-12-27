# PS2

## Library

Add a folder with disc images: ISO, CSO, ZSO or BIN with CUE. Titles come from the title ID on the disc, covers and game data from psxdatacenter.com.

- The large button plays the game with PCSX2.
- **Send to PS4 or PS5** opens the payload sender with the game. The console starts it with mast1c0re and its network game loader, see [PS5](PS5.md#payload-sender).
- **Create PSX project** prepares the game for the hard disk of the PSX DVR.
- **More actions** compresses, converts and copies the game.

## Tools

### ESR patcher

ESR starts burned games on a PS2 without modification chip. The patch makes the console read the disc as a video DVD.

1. Choose the ISO of a DVD game. CD games do not work with ESR.
2. Press **Add patch**. Turn on **Keep the original and change a copy** when the file itself has to stay as it is.
3. Burn the image to a DVD-R and start it with ESR on the PS2.

**Remove the patch** restores the image exactly.

### KELF wrapper

Puts a PS2 program (`.elf`) into the container that the hard disk of the PS2 and the menu of the PSX start. Choose the console the file is for. The PSX and the PS2 look for the name `EXECUTE.KELF`.

### PAK archives and STAR packages

Both pages work in the same way. **Open archive** lists the files and extracts one, several or all of them. **Create archive** builds a new one:

- A PAK archive needs a manifest, a text file with one line per file. **Save manifest** writes it for an archive that exists already.
- A STAR package needs `metadata.xml` and `install.txt` in the chosen folder.

### Cheat converter

Converts PNACH cheats of PCSX2 to the RAW codes of Open PS2 Loader, and back. Paste the text or open a file, the result appears at once.

**Get name from game** reads the ID and the checksum from a disc image. PCSX2 and Open PS2 Loader find a cheat file by this name.

### Memory cards

Reads and writes PS2 memory cards. Two kinds are possible:

| Card | How it works |
| --- | --- |
| Image files of PCSX2 (`.ps2`), PS3 (`.vm2`) and Open PS2 Loader (`.bin`) | Open them, or create an empty card with **New image** |
| Real cards | Need the memory card adaptor of the PS3 (CECHZM1) and an original PS2 card with 8 MB |

With an open card you add files and folders, extract them, create folders, delete and format. **Card > Save card as image** keeps a backup of a real card. Do this before you change a card.

**Install FreeMcBoot** copies FreeMcBoot 1.94 to the card. It takes 4 to 5 minutes. Do not disconnect the adaptor during this time.

The adaptor needs a driver on Windows. The page offers it when it is missing. Linux needs a rule that allows the use of the adaptor, the page shows the line to copy.

A PS1 card in the adaptor can be saved as an image. Writing PS1 cards is not possible.

### More tools

- **BIN/CUE converter** and **POPS converter**: see [PS1](PS1.md#tools).
- **CSO converter**: see [PSP](PSP.md#cso-converter). Open PS2 Loader reads ZSO files, but no CSO files.
- **Disc burner**: see [Tools for all consoles](Tools-for-all-consoles.md#disc-burner).
