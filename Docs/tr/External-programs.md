<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Harici programlar

PS Multi Tools'un işlevlerinin çoğu kendi kodumuzla çalışır. Bazı işlevler için program, başka geliştiricilerin programlarını başlatır. Bunlar, programın yanındaki `Tools` klasöründedir.

## Birlikte gelen programlar

| Program | Geliştirici | Kullanım amacı | Sistemler | Lisans |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Dokany projesi | Sürücü olarak açık olan PSX bölümlerini kapatma | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | PS3'ün CoreOS'u | Tümü | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | PSX'in sürücüsündeki oyunlar | Tümü | GPL-2.0 |
| IsoPbpConverter | LMAN | ISO ile PBP arasında dönüştürme | Windows | Belirtilmemiş |
| PS5 için make_fself | flatz, LightningMods | PS5 programlarını imzalama | Tümü | Belirtilmemiş |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | PSX'in sürücüsündeki bölümler ve dosyalar | Tümü | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | PS Vita paketleri | Tümü | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PS4 için PPPwn | Tümü | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | PS1 hafıza kartlarını okuma | Tümü | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | PS2 hafıza kartları | Tümü | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra ekibi, aldostools | Yedekleri PS3 ile paylaşma | Tümü | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | PS Classics paketlerindeki PSP oyunları | Tümü | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | PS Vita içeriğinin şifresini çözme | Windows, Linux | Belirtilmemiş |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | PS3 ve PSP kaynak dosyaları | Tümü | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | İmzalı PS3 programları hakkında daha fazla ayrıntı | Tümü | Belirtilmemiş |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | PS2 ve PSX programlarını paketleme | Tümü | Belirtilmemiş |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Ağ üzerinden PSX sürücüsü | Windows | LGPL-2.1 |

İki program daha konsolda çalışır. Bunlar Android ve iOS uygulamalarında da vardır. PS Multi Tools'un içinde bulunurlar ve kurulum gerektirdiğinde **PKG gönderici** bunlardan birini konsola gönderir:

| Program | Geliştirici | Kullanım amacı | Konsol | Lisans |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Paketleri GoldHEN üzerinden kurma | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Başka bir kurulum hizmeti çalışmıyorken paket kurma | PS5 | MIT |

Bu dosyaların bazıları önceki sürümlerdekilerden farklıdır:

| Program | Değişiklik |
| --- | --- |
| `fwpkg` | Bir yerinde düzeltme yapıldı. Özgün program, bir paketi şifrelerken sıkıştırılmış verilerinin sonunu atlar. macOS sürümü iki işlemci için de yeniden derlendi ve macOS'in şifreleme kütüphanesini kullanır |
| `pfsfuse` (Windows) | pfsshell'in Aralık 2026 tarihli resmî derlemesi. Program ve kütüphanesi daha önce birbirine uymuyordu |
| `ps3netsrv` | Resmî derleme 20261110. Intel işlemcili Mac'ler için yalnızca 2019 tarihli bir derleme var |
| `pppwn` (Linux) | 1.1.0 sürümünün resmî derlemesi. Başka paket gerektirmez |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Eski dağıtımlarda da başlamaları için değiştirilmemiş resmî kaynak koddan derlendi |
| `pkg2zip`, `rcomage` (macOS) | İki işlemci için de resmî kaynak koddan derlendi. `rcomage` küçük bir düzeltme içerir, bu düzeltme olmadan derlenemez |

macOS programlarıyla ilgili değişiklikler ve derleme betiği [Build/macOS/Tools](../../Build/macOS/Tools) klasöründedir.

## Telefon ve tablet bağlantısı için programlar

[Telefon ve tablet uygulaması](Tools-for-all-consoles.md#telefon-ve-tablet-uygulaması) sayfası bu programları kullanır. Programlar PS Multi Tools ile birlikte gelmez:

| Program | Geliştirici | Kullanım amacı | Nereden gelir |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Kabloyla bağlanan Android cihazlar | Onayladığınızda sayfa programı Google'dan indirir veya bilgisayarınızda kurulu olanı kullanır |
| [Apple Aygıtları (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | Windows'ta iPhone ve iPad | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | Linux'ta iPhone ve iPad | Dağıtımınızın paketi |

## Kendi ekleyeceğiniz programlar

Bu dosyalar Sony'ye aittir veya anahtar içerir. PS Multi Tools ile birlikte gelmezler. Gerektiğinde sayfalar bunları sizden ister. Elinizde 16.2'nin tam sürümü varsa çoğunu `Tools` klasöründe bulursunuz.

| Program veya dosya | Kullanım amacı | Yeri |
| --- | --- | --- |
| `at9tool.exe` | Sesleri AT9'a dönüştürme. AT9 çalmak ve WAV'a dönüştürmek için gerekmez | Herhangi bir klasör veya `Tools/PS5` |
| `prospero-pub-cmd.exe` | İsteğe bağlı: yayınlama araçlarıyla PS5 paketi oluşturma | Herhangi bir klasör veya `Tools/PS5` |
| `orbis-pub-cmd.exe` | İsteğe bağlı: yayınlama araçlarıyla PS Classics paketi oluşturma | Herhangi bir klasör |
| PS Classics emülatörleri | PS Classics paketleri | `Tools/PS4/emus` |
| `lua_include` | Lua betiği başka betikler yükleyen PS Classics paketleri | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF paketleyici, PSX projeleri | `Tools` |
| `POPSTARTER.KELF` | PS1 oyunları içeren PSX projeleri | `Tools` |
| `dkeydb.html` | PS3 görüntülerinin disk anahtarlarını bulma | `Tools` |
| `NPXS40169`, `NPXS20102` | PS5 için web tarayıcısı kurulumu | `Tools` |

Linux ve macOS'te Windows programları Wine ile çalışır.

## Tam sürümün dosyaları

Tam sürüm, bir güncellemeden daha fazla dosya içerir. Güncelleme, sizde zaten olan dosyaları korur. Böyle bir dosya yoksa yalnızca ona ihtiyaç duyan işlev kullanılamaz. İşlevin sayfasında dosyanın ve klasörün adı yazar.

| `Tools` içindeki dosya | Kullanım amacı | Proje |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 ve PS2 oyunlarının başlıkları | Sürüm 16'dan alındı |
| `libcrypt.txt` | Avrupa PS1 oyunları içeren PS Classics paketleri | Sürüm 16'dan alındı |
| `OPL-Launcher.elf` | PS2 oyunları içeren PSX projeleri | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | FreeMcBoot'u hafıza kartına kurma | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | PS Classics paketlerindeki PS2 oyunlarının ayarları | Sürüm 16'dan alındı |
| `PS4/stage1`, `PS4/stage2` | PS4 için PPPwn | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | PPPwn'den sonra USB sürücüsü için GoldHEN | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Daha yeni firmware isteyen diskleri kurma | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Sistemin programları

| Sistem | Programlar | Kullanım amacı |
| --- | --- | --- |
| Linux | `xorriso` | Diske yazma |
| Linux | `nbd-client`, `fusermount` | PSX'in sürücüsü |
| Linux | `udisksctl` | Disk görüntülerini sürücü olarak bağlama |
| Linux | `pkexec` | Yönetici yetkisi isteme |
| FreeBSD | `geom`, `sockstat` | USB sürücüleri, PS3'ün bağlantıları |
| FreeBSD | `ffmpeg` veya `mpv`, `xorriso`, `pkexec` | Ses, diske yazma, yönetici yetkisi |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Diskler, sürücüler, yönetici yetkisi |
| macOS | `codesign` | Güncellemeden sonra imzayı yenileme |
| Windows | PowerShell | Disk görüntülerini sürücü olarak bağlama |

## Artık birlikte gelmeyen programlar

Sürüm 17, şu programların yerine kendi kodumuzu kullanır: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso ve diğer PS3 ISO araçları, maxcso, mCiso, ayıklama için orbis-pub-cmd, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (sürüm 17.1'den beri), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings ve zPBPTool.

Hiçbir işlevin kullanmadığı programlar da kaldırıldı, örneğin scetool, psxpackager, psxtract, elf2pbp, unar ve klicencebruteforce.
