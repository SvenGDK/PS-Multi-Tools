# Downloads

The tab **Downloads** of a console lists homebrew, payloads, exploits, firmware and computer programs.

| Column | Meaning |
| --- | --- |
| Name | Name, author and a short note |
| Category | Also available as filter buttons |
| Version and source | GitHub, Sony, RetroArch or Mirror |
| Size | Size of the known version |
| Arrow | Opens the page of the project |

**Download** starts at once. The progress is on the page **Activity**. When an archive is finished, the message offers to extract it.

## Which version is loaded

- **GitHub**: the program asks for the newest release that has the file. If GitHub cannot be reached, it loads the version in the list.
- **Sony**: "Newest system software" reads the update list that the console uses itself and loads the file from Sony.
- **Mirror**: older firmware and files without an official page come from the server of the author.

Downloads continue after an interruption when the server supports it. Files from GitHub are checked with their SHA-256 value.

## Firmware

Firmware files have the same name on every server. The program saves them with their version, for example `PS4UPDATE 9.00 recovery.PUP`. Rename the file before you copy it to a USB drive:

| Console | Folder on the drive | File name |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Installing a newer firmware can remove the possibility to run homebrew. Check which firmware your exploit supports before you update.

## Own server

If you run an own mirror with the same folders, enter its address in the settings under **Downloads**.
