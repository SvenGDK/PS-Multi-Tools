<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Programmes externes

La plupart des fonctions de PS Multi Tools reposent sur son propre code. Pour certaines, il lance des programmes d'autres développeurs. Ils se trouvent dans le dossier `Tools`, à côté du programme.

## Programmes inclus

| Programme | Auteur | Utilisation | Systèmes | Licence |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Projet Dokany | Fermeture des partitions de la PSX ouvertes comme lecteur | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS de la PS3 | Tous | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Jeux sur le disque dur de la PSX | Tous | GPL-2.0 |
| IsoPbpConverter | LMAN | Conversion entre ISO et PBP | Windows | Non précisée |
| make_fself pour PS5 | flatz, LightningMods | Signature de programmes de la PS5 | Tous | Non précisée |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partitions et fichiers du disque dur de la PSX | Tous | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Packages de la PS Vita | Tous | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn pour la PS4 | Tous | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Lecture de cartes mémoire PS1 | Tous | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | Cartes mémoire PS2 | Tous | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team, aldostools | Partage de backups avec la PS3 | Tous | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | Jeux PSP dans les packages PS Classics | Tous | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Déchiffrement de contenu de la PS Vita | Windows, Linux | Non précisée |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Fichiers de ressources PS3 et PSP | Tous | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Plus de détails sur les programmes PS3 signés | Tous | Non précisée |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Encapsulation de programmes pour PS2 et PSX | Tous | Non précisée |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Disque dur de la PSX par le réseau | Windows | LGPL-2.1 |

Deux autres programmes s'exécutent sur la console. Les applications pour Android et iOS les contiennent aussi. Ils sont intégrés à PS Multi Tools, et **Envoi de PKG** transmet l'un d'eux à la console lorsque l'installation en a besoin :

| Programme | Auteur | Utilisation | Console | Licence |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Installation de packages via GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Installation de packages lorsqu'aucun autre installateur n'est actif | PS5 | MIT |

Certains de ces fichiers diffèrent de ceux des versions précédentes :

| Programme | Modification |
| --- | --- |
| `fwpkg` | Corrigé en un point : l'original omet la fin de ses données compressées lorsqu'il chiffre un package. La version pour macOS a été recompilée pour les deux types de processeurs et utilise la bibliothèque de chiffrement de macOS |
| `pfsfuse` (Windows) | Build officiel de pfsshell de décembre 2026. Auparavant, le programme et sa bibliothèque n'étaient pas compatibles |
| `ps3netsrv` | Build officiel 20261110. Pour les Mac avec processeur Intel, il n'existe qu'un build de 2019 |
| `pppwn` (Linux) | Build officiel de la version 1.1.0, qui n'a besoin d'aucun autre paquet |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Compilés à partir du code source officiel non modifié, afin de démarrer aussi sur des distributions plus anciennes |
| `pkg2zip`, `rcomage` (macOS) | Compilés à partir du code source officiel pour les deux types de processeurs. `rcomage` comporte une petite correction sans laquelle il ne peut pas être compilé |

Les modifications et le script de compilation des programmes macOS se trouvent dans le dossier [Build/macOS/Tools](../../Build/macOS/Tools).

## Programmes pour la connexion aux téléphones et aux tablettes

La page [Application pour téléphone et tablette](Tools-for-all-consoles.md#application-pour-téléphone-et-tablette) utilise ces programmes. Ils ne font pas partie de PS Multi Tools :

| Programme | Auteur | Utilisation | Provenance |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Appareils Android branchés avec un câble | La page le télécharge depuis Google avec votre accord, ou utilise celui qui se trouve déjà sur votre ordinateur |
| [Appareils Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone et iPad sous Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone et iPad sous Linux | Paquet de votre distribution |

## Programmes à ajouter vous-même

Ces fichiers appartiennent à Sony ou contiennent des clés. Ils ne font pas partie de PS Multi Tools. Les pages vous les demandent. Si vous avez la version complète 16.2, vous trouverez la plupart d'entre eux dans son dossier `Tools`.

| Programme ou fichier | Utilisation | Emplacement |
| --- | --- | --- |
| `at9tool.exe` | Conversion de sons en AT9. La lecture de fichiers AT9 et leur conversion en WAV fonctionnent sans ce programme | N'importe quel dossier, ou `Tools/PS5` |
| `prospero-pub-cmd.exe` | Facultatif : création de packages PS5 avec les outils de publication | N'importe quel dossier, ou `Tools/PS5` |
| `orbis-pub-cmd.exe` | Facultatif : création de packages PS Classics avec les outils de publication | N'importe quel dossier |
| Émulateurs pour PS Classics | Packages PS Classics | `Tools/PS4/emus` |
| `lua_include` | Packages PS Classics dont le script Lua charge d'autres scripts | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Créateur de KELF, projets pour la PSX | `Tools` |
| `POPSTARTER.KELF` | Projets avec des jeux PS1 pour la PSX | `Tools` |
| `dkeydb.html` | Recherche des clés de disque des images PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | Installation du navigateur web pour la PS5 | `Tools` |

Sous Linux et macOS, les programmes Windows s'exécutent avec Wine.

## Fichiers de la version complète

La version complète contient plus de fichiers qu'une mise à jour. Une mise à jour conserve les fichiers que vous avez déjà. Sans un tel fichier, seule la fonction qui en a besoin n'est pas disponible. Sa page indique le fichier et le dossier.

| Fichier dans `Tools` | Utilisation | Projet |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titres des jeux PS1 et PS2 | Repris de la version 16 |
| `libcrypt.txt` | Packages PS Classics avec des jeux PS1 européens | Repris de la version 16 |
| `OPL-Launcher.elf` | Projets avec des jeux PS2 pour la PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Installation de FreeMcBoot sur une carte mémoire | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Paramètres pour les jeux PS2 dans les packages PS Classics | Repris de la version 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn pour la PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN pour la clé USB après PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Installation de disques qui demandent un firmware plus récent | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programmes du système

| Système | Programmes | Utilisation |
| --- | --- | --- |
| Linux | `xorriso` | Gravure de disques |
| Linux | `nbd-client`, `fusermount` | Disque dur de la PSX |
| Linux | `udisksctl` | Images disque comme lecteurs |
| Linux | `pkexec` | Demande des droits d'administrateur |
| FreeBSD | `geom`, `sockstat` | Clés USB, connexions de la PS3 |
| FreeBSD | `ffmpeg` ou `mpv`, `xorriso`, `pkexec` | Son, gravure de disques, droits d'administrateur |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Disques, lecteurs, droits d'administrateur |
| macOS | `codesign` | Renouvellement de la signature après une mise à jour |
| Windows | PowerShell | Images disque comme lecteurs |

## Programmes qui ne sont plus inclus

La version 17 remplace ces programmes par son propre code : 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso et les autres outils ISO PS3, maxcso, mCiso, orbis-pub-cmd pour l'extraction, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (depuis la version 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings et zPBPTool.

Les programmes qu'aucune fonction n'utilisait ont aussi été supprimés, par exemple scetool, psxpackager, psxtract, elf2pbp, unar et klicencebruteforce.
