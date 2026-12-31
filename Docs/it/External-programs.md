<!-- This guide comes from Translations/Guides/it.po. Change its texts there, see Docs/Translations.md. -->

# Programmi esterni

La maggior parte delle funzioni di PS Multi Tools usa codice proprio. Per alcune vengono avviati programmi di altri sviluppatori, che si trovano nella cartella `Tools` accanto al programma.

## Programmi inclusi

| Programma | Autore | Usato per | Sistemi | Licenza |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Progetto Dokany | Chiusura di partizioni della PSX aperte come unità | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS della PS3 | Tutti | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Giochi sull'unità della PSX | Tutti | GPL-2.0 |
| IsoPbpConverter | LMAN | Conversione tra ISO e PBP | Windows | Non indicata |
| make_fself per PS5 | flatz, LightningMods | Firma dei programmi PS5 | Tutti | Non indicata |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partizioni e file sull'unità della PSX | Tutti | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Pacchetti della PS Vita | Tutti | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn per la PS4 | Tutti | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Lettura di memory card PS1 | Tutti | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | Memory card PS2 | Tutti | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team, aldostools | Condivisione di backup con la PS3 | Tutti | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | Giochi PSP nei pacchetti PS Classics | Tutti | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Decriptazione dei contenuti della PS Vita | Windows, Linux | Non indicata |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | File di risorse di PS3 e PSP | Tutti | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Altri dettagli sui programmi PS3 firmati | Tutti | Non indicata |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Creazione di file KELF per PS2 e PSX | Tutti | Non indicata |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Unità della PSX tramite la rete | Windows | LGPL-2.1 |

Altri due programmi vengono eseguiti sulla console. Sono presenti anche nelle app per Android e iOS. Fanno parte di PS Multi Tools e **Invio PKG** ne invia uno alla console quando serve per l'installazione:

| Programma | Autore | Usato per | Console | Licenza |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Installazione di pacchetti tramite GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Installazione di pacchetti quando non è in esecuzione nessun altro programma di installazione | PS5 | MIT |

Alcuni di questi file sono diversi da quelli delle versioni precedenti:

| Programma | Modifica |
| --- | --- |
| `fwpkg` | Contiene una correzione: quando cripta un pacchetto, l'originale tralascia la fine dei dati compressi. La versione per macOS è stata compilata di nuovo per entrambi i processori e usa la libreria di crittografia di macOS |
| `pfsfuse` (Windows) | Build ufficiale di pfsshell di dicembre 2026. Prima il programma e la sua libreria non erano compatibili tra loro |
| `ps3netsrv` | Build ufficiale 20261110. Per i Mac con processore Intel esiste solo una build del 2019 |
| `pppwn` (Linux) | Build ufficiale della versione 1.1.0, che non richiede altri pacchetti |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Compilati dal codice sorgente ufficiale senza modifiche, così si avviano anche sulle distribuzioni meno recenti |
| `pkg2zip`, `rcomage` (macOS) | Compilati dal codice sorgente ufficiale per entrambi i processori. `rcomage` contiene una piccola correzione, senza la quale non è possibile compilarlo |

Le modifiche e lo script di compilazione per i programmi macOS si trovano nella cartella [Build/macOS/Tools](../../Build/macOS/Tools).

## Programmi per il collegamento a telefoni e tablet

La pagina [App per telefono e tablet](Tools-for-all-consoles.md#app-per-telefono-e-tablet) usa questi programmi. Non fanno parte di PS Multi Tools:

| Programma | Autore | Usato per | Provenienza |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Dispositivi Android collegati con un cavo | La pagina lo scarica da Google con il tuo consenso oppure usa quello già presente sul tuo computer |
| [Dispositivi Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone e iPad su Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone e iPad su Linux | Pacchetto della tua distribuzione |

## Programmi da aggiungere manualmente

Questi file appartengono a Sony o contengono chiavi. Non fanno parte di PS Multi Tools. Le pagine ti chiedono questi file. Se hai la versione completa 16.2, ne trovi la maggior parte nella sua cartella `Tools`.

| Programma o file | Usato per | Posizione |
| --- | --- | --- |
| `at9tool.exe` | Conversione di suoni in AT9. La riproduzione di file AT9 e la loro conversione in WAV funzionano anche senza questo programma | Qualsiasi cartella oppure `Tools/PS5` |
| `prospero-pub-cmd.exe` | Facoltativo: creazione di pacchetti PS5 con gli strumenti di pubblicazione | Qualsiasi cartella oppure `Tools/PS5` |
| `orbis-pub-cmd.exe` | Facoltativo: creazione di pacchetti PS Classics con gli strumenti di pubblicazione | Qualsiasi cartella |
| Emulatori per PS Classics | Pacchetti PS Classics | `Tools/PS4/emus` |
| `lua_include` | Pacchetti PS Classics il cui script Lua carica altri script | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Convertitore KELF, progetti per la PSX | `Tools` |
| `POPSTARTER.KELF` | Progetti con giochi PS1 per la PSX | `Tools` |
| `dkeydb.html` | Ricerca delle chiavi dei dischi per le immagini PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | Installa browser web per la PS5 | `Tools` |

Su Linux e macOS i programmi Windows vengono eseguiti con Wine.

## File della versione completa

La versione completa contiene più file di un aggiornamento. Un aggiornamento mantiene i file che hai già. Se manca uno di questi file, l'unica funzione non disponibile è quella che lo richiede. La sua pagina indica il file e la cartella.

| File in `Tools` | Usato per | Progetto |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titoli dei giochi PS1 e PS2 | Ripreso dalla versione 16 |
| `libcrypt.txt` | Pacchetti PS Classics con giochi PS1 europei | Ripreso dalla versione 16 |
| `OPL-Launcher.elf` | Progetti con giochi PS2 per la PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Installazione di FreeMcBoot su una memory card | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Impostazioni per i giochi PS2 nei pacchetti PS Classics | Ripreso dalla versione 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn per la PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN per l'unità USB dopo PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Installazione di dischi che richiedono un firmware più recente | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programmi di sistema

| Sistema | Programmi | Usato per |
| --- | --- | --- |
| Linux | `xorriso` | Masterizzazione di dischi |
| Linux | `nbd-client`, `fusermount` | Unità della PSX |
| Linux | `udisksctl` | Immagini disco come unità |
| Linux | `pkexec` | Richiesta dei diritti di amministratore |
| FreeBSD | `geom`, `sockstat` | Unità USB, connessioni della PS3 |
| FreeBSD | `ffmpeg` o `mpv`, `xorriso`, `pkexec` | Audio, masterizzazione di dischi, diritti di amministratore |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Dischi, unità, diritti di amministratore |
| macOS | `codesign` | Rinnovo della firma dopo un aggiornamento |
| Windows | PowerShell | Immagini disco come unità |

## Non più inclusi

La versione 17 sostituisce questi programmi con codice proprio: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso e gli altri strumenti ISO PS3, maxcso, mCiso, orbis-pub-cmd per l'estrazione, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (dalla versione 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings e zPBPTool.

Sono stati rimossi anche i programmi che nessuna funzione usava, per esempio scetool, psxpackager, psxtract, elf2pbp, unar e klicencebruteforce.
