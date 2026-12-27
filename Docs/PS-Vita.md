# PS Vita

## Library

Add a folder with application folders (for example `PCSB00360`) or packages. Covers come from the cover repository, background and music from the backup.

The large button plays the game with the emulator Vita3K. The page **Emulators** changes the program.

## Tools

### PS Vita package extractor

Unpacks a package with the program pkg2zip. A Vita game needs its zRIF key to be usable. You enter it yourself, PS Multi Tools does not look up keys. Packages with PSP games, PS1 games and themes need no key.

### Decrypt PFS content

Decrypts the protected files of a game folder with the program psvpfsparser. The folder has to contain `sce_pfs`. Enter the zRIF key of the game, also for dumps made with NoNpDrm. Only folders with a key file of their own (`sealedkey`) work without it.

psvpfsparser asks the service `cma.henkaku.xyz` for a key that depends on the files. The service belongs to other people and can be offline. The program runs on Windows and Linux.

### Resource files (RCO)

Shows and saves the pictures, sounds and texts of RCO files, see [PS5](PS5.md#resource-files-rco).
