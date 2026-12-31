# First steps

## The window

- **Side bar**: Home, Activity, one entry per console, Settings and About.
- **Console page**: every console has the same tabs.
  - **Library** lists your backups. The PSX has **Projects** instead.
  - **Tools** lists all tools for this console, sorted by purpose.
  - **Downloads** lists homebrew, payloads, firmware and more.
  - **Console** has the address of the console and the tools that talk to it.
  - **Guides** has links to exploits, web hosts and DNS servers.
- **Back**: the button at the top left of a tool, or Alt+Left. A tool keeps its values until you close the program.

This page describes the program for computers. The apps have their own pages: [Android](Android.md), [iPhone and iPad](iOS.md).

## Open a file

Drop a file or folder anywhere on the window, or choose it on the Home page. The program recognizes it by its content and opens the matching tool. With several matching tools you choose one.

| File | Opens |
| --- | --- |
| PKG | Package information, extractor, merger |
| ISO, BIN/CUE, CSO | Disc image tools |
| PARAM.SFO | PARAM.SFO editor |
| param.json, manifest.json | PS5 editors |
| PBP | PBP tools |
| RCO | RCO extractor |
| ELF, BIN, JAR, JS | Payload sender |
| PUP | Firmware extractor |
| BPS | BPS patcher |
| Folder of a game | The tools for this console |

You can also drop a file on the program icon or start the program with a path as argument.

## Search

Ctrl+K, on macOS Cmd+K, opens the search. It finds tools, downloads and consoles by name, for example "webman", "iso" or "kstuff". Arrow keys choose, Enter opens, Esc closes.

## Libraries

1. Open a console and press **Add folder**. The program searches all subfolders and remembers the folder for the next start.
2. Select an entry to see its details. The large button is the most common action, the others are in **More actions** and in the context menu.
3. The filter buttons show games, updates and other groups. The field at the top right filters by title or ID.
4. The button next to "Add folder" lists the folders of the library. There you can read them again, remove them, save all covers as pictures or save the list as a table.

Nothing in your folders is changed until you choose an action that says so. Removing a folder from the library does not delete files.

Covers next to a backup with the same name, for example `Game.iso` and `Game.jpg`, are shown by webMAN MOD on the PS3. "Save covers" creates them.

## Jobs

Every tool shows its progress, a log and a cancel button on its page. **Activity** lists all jobs and downloads of the session. You can leave a page while its job runs. A message tells you when it is finished.

A file only gets its final name when it is complete. Canceled jobs leave no partial files behind.

## Keyboard

| Windows, Linux, FreeBSD | macOS | Action |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Search |
| Alt+Left | Cmd+[ | Back |
| Ctrl+Enter | Cmd+Enter | Start the tool |
| Ctrl+S | Cmd+S | Save, in the editors |
| Delete | Cmd+Backspace | Delete the selected files on the console or memory card |
| | Cmd+, | Settings |
| Esc | Esc | Close a dialog or the search |
