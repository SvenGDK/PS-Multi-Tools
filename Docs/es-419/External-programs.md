<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Programas externos

La mayoría de las funciones de PS Multi Tools son código propio. Para algunas, inicia programas de otros desarrolladores. Están en la carpeta `Tools`, junto al programa.

## Programas incluidos

| Programa | Autores | Uso | Sistemas | Licencia |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Proyecto Dokany | Cerrar particiones de la PSX abiertas como unidad | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS de la PS3 | Todos | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Juegos en la unidad de la PSX | Todos | GPL-2.0 |
| IsoPbpConverter | LMAN | Convertir entre ISO y PBP | Windows | No indicada |
| make_fself para PS5 | flatz, LightningMods | Firmar programas de la PS5 | Todos | No indicada |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Particiones y archivos de la unidad de la PSX | Todos | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Paquetes de la PS Vita | Todos | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn para la PS4 | Todos | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Leer tarjetas de memoria de PS1 | Todos | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | Tarjetas de memoria de PS2 | Todos | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Equipo Cobra, aldostools | Compartir backups con la PS3 | Todos | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | Juegos de PSP en paquetes de PS Classics | Todos | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Descifrar contenido de la PS Vita | Windows, Linux | No indicada |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Archivos de recursos de PS3 y PSP | Todos | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Más detalles sobre programas firmados de PS3 | Todos | No indicada |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Empaquetar programas para PS2 y PSX | Todos | No indicada |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Unidad de la PSX por la red | Windows | LGPL-2.1 |

Otros dos programas se ejecutan en la consola. Las aplicaciones para Android e iOS también los tienen. Están dentro de PS Multi Tools, y **Enviar PKG** envía uno de ellos a la consola cuando la instalación lo necesita:

| Programa | Autores | Uso | Consola | Licencia |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Instalar paquetes a través de GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Instalar paquetes cuando no hay ningún otro instalador en ejecución | PS5 | MIT |

Algunos de estos archivos son distintos de los de versiones anteriores:

| Programa | Cambio |
| --- | --- |
| `fwpkg` | Se corrigió un punto. El original omite el final de sus datos comprimidos cuando cifra un paquete. La versión para macOS se volvió a compilar para ambos procesadores y usa la biblioteca de cifrado de macOS |
| `pfsfuse` (Windows) | Compilación oficial de pfsshell de diciembre de 2026. Antes, el programa y su biblioteca no eran compatibles entre sí |
| `ps3netsrv` | Compilación oficial 20261110. Para las Mac con procesador Intel solo hay una compilación de 2019 |
| `pppwn` (Linux) | Compilación oficial de la versión 1.1.0, que no necesita otros paquetes |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Compilados a partir del código fuente oficial sin cambios, para que también se inicien en distribuciones más antiguas |
| `pkg2zip`, `rcomage` (macOS) | Compilados a partir del código fuente oficial para ambos procesadores. `rcomage` tiene una pequeña corrección, sin la cual no se puede compilar |

Los cambios y el script de compilación de los programas para macOS están en la carpeta [Build/macOS/Tools](../../Build/macOS/Tools).

## Programas para la conexión con teléfonos y tablets

La página [Aplicación para teléfono y tablet](Tools-for-all-consoles.md#aplicación-para-teléfono-y-tablet) usa estos programas, que no forman parte de PS Multi Tools:

| Programa | Autores | Uso | Procedencia |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Dispositivos Android con cable | La página lo descarga de Google cuando lo autorizas, o usa el que ya está en tu computadora |
| [Dispositivos Apple (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone y iPad en Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone y iPad en Linux | Paquete de tu distribución |

## Programas que agregas tú

Estos archivos pertenecen a Sony o contienen claves. No forman parte de PS Multi Tools. Las páginas los piden. Si tienes la versión completa 16.2, la mayoría están en su carpeta `Tools`.

| Programa o archivo | Uso | Ubicación |
| --- | --- | --- |
| `at9tool.exe` | Convertir sonidos a AT9. Para reproducir AT9 y convertirlo a WAV no hace falta | Cualquier carpeta o `Tools/PS5` |
| `prospero-pub-cmd.exe` | Opcional: crear paquetes de PS5 con las herramientas de publicación | Cualquier carpeta o `Tools/PS5` |
| `orbis-pub-cmd.exe` | Opcional: crear paquetes de PS Classics con las herramientas de publicación | Cualquier carpeta |
| Emuladores para PS Classics | Paquetes de PS Classics | `Tools/PS4/emus` |
| `lua_include` | Paquetes de PS Classics cuyo script de Lua carga otros scripts | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Creador de KELF, proyectos para la PSX | `Tools` |
| `POPSTARTER.KELF` | Proyectos con juegos de PS1 para la PSX | `Tools` |
| `dkeydb.html` | Buscar claves de disco de imágenes de PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | Instalador del navegador web para la PS5 | `Tools` |

En Linux y macOS, los programas de Windows se ejecutan con Wine.

## Archivos de la versión completa

La versión completa contiene más archivos que una actualización. Las actualizaciones conservan los archivos que ya tienes. Si falta uno de estos archivos, solo deja de estar disponible la función que lo necesita. Su página indica el archivo y la carpeta.

| Archivo en `Tools` | Uso | Proyecto |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Títulos de juegos de PS1 y PS2 | Procede de la versión 16 |
| `libcrypt.txt` | Paquetes de PS Classics con juegos europeos de PS1 | Procede de la versión 16 |
| `OPL-Launcher.elf` | Proyectos con juegos de PS2 para la PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Instalar FreeMcBoot en una tarjeta de memoria | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Configuraciones para juegos de PS2 en paquetes de PS Classics | Procede de la versión 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn para la PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN para la unidad USB después de PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Instalar discos que piden un firmware más reciente | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programas del sistema

| Sistema | Programas | Uso |
| --- | --- | --- |
| Linux | `xorriso` | Grabar discos |
| Linux | `nbd-client`, `fusermount` | Unidad de la PSX |
| Linux | `udisksctl` | Imágenes de disco como unidades |
| Linux | `pkexec` | Pedir permisos de administrador |
| FreeBSD | `geom`, `sockstat` | Unidades USB, conexiones de la PS3 |
| FreeBSD | `ffmpeg` o `mpv`, `xorriso`, `pkexec` | Sonido, grabar discos, permisos de administrador |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Discos, unidades, permisos de administrador |
| macOS | `codesign` | Renovar la firma después de una actualización |
| Windows | PowerShell | Imágenes de disco como unidades |

## Ya no se incluyen

La versión 17 sustituye estos programas por código propio: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso y las demás herramientas ISO de PS3, maxcso, mCiso, orbis-pub-cmd para extraer, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (desde la versión 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings y zPBPTool.

También se quitaron los programas que no usaba ninguna función, por ejemplo, scetool, psxpackager, psxtract, elf2pbp, unar y klicencebruteforce.
