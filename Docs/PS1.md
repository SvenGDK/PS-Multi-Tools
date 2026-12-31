# PS1

## Library

Add a folder with disc images: BIN with CUE, ISO and VCD files for POPS. A game with several BIN files is one entry.

- Title and region come from the title ID on the disc. The cover and the game data come from psxdatacenter.com and are kept for later.
- The large button plays the game with an emulator. The first time you choose the program, for example DuckStation. The page **Emulators** changes it later.
- **More actions** converts the game, shows its web page, copies the files and creates a project for the PSX DVR.
- When a disc has no title ID at the usual place, **Search the whole file for the ID** reads the complete image.

## Tools

### BIN/CUE converter

| Task | Result |
| --- | --- |
| Tracks to ISO and WAV | Every track as its own file, data as ISO and sound as WAV |
| Merge into one BIN | One BIN file with all tracks and a new CUE sheet |
| Split into tracks | One BIN file per track and a new CUE sheet |
| Create TOC | The TOC file that PS1 packages for the PS4 need for games with music tracks |

Choose the CUE sheets, the BIN files are found through them. A BIN file without CUE sheet counts as one data track. New files are written next to the source when no folder is chosen.

### POPS converter

Creates VCD files, the format of the PS1 emulator POPS on the PS2 and the PSX, and turns them back into BIN and CUE.

| Option | Use it for |
| --- | --- |
| Start of the tracks | Games that play music too early or too late |
| Change the video mode to NTSC and move the picture (vmode) | PAL games with a shifted or black picture |
| Enable cheats (trainer) | The hidden test menu in three known releases |

POPS on a hard disk needs the file name `IMAGE0.VCD`. POPStarter accepts any name.

### More tools

- **Memory cards** saves a PS1 card in the PS3 memory card adaptor as an image, see [PS2](PS2.md#memory-cards).
- **PS Classics packages** builds a package for the PS4 or PS5, see [Tools for all consoles](Tools-for-all-consoles.md#ps-classics-packages).
- **Disc burner** writes an image to a CD-R, see [Tools for all consoles](Tools-for-all-consoles.md#disc-burner).
