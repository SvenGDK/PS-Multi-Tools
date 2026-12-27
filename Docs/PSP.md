# PSP

## Library

Add a folder with disc images (`.iso`, `.cso`, `.zso`), extracted discs, homebrew (`EBOOT.PBP`) or packages. The library shows icon, background, music, version and the needed firmware.

The large button plays the game with an emulator. The first time you choose the program, usually PPSSPP. The page **Emulators** changes it later.

## Tools

### CSO converter

Compresses disc images and unpacks them again.

| Option | Meaning |
| --- | --- |
| CSO | Works with every custom firmware and emulator |
| ZSO | Loads faster, needs a newer custom firmware or PPSSPP |
| Compression level | 1 is fast, 9 gives the smallest file |
| Block size | 2 KB works everywhere. Larger blocks give smaller files, but not every program reads them |

Unpacking reads CSO, ZSO and DAX.

### PBP packer

- **Unpack a PBP** saves the parts of an `EBOOT.PBP`: PARAM.SFO, icon, background, sound and program data.
- **Build a PBP** creates a PBP file from single files. Only PARAM.SFO is needed, empty fields are left out.

### PBP and ISO converter

Packs a disc image into a signed `EBOOT.PBP` and gets the image back out of such a file. The conversion uses the program IsoPbpConverter and works on Windows only.
