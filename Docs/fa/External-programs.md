<!-- This guide comes from Translations/Guides/fa.po. Change its texts there, see Docs/Translations.md. -->

<div dir="rtl">

# برنامه‌های خارجی

بیشتر قابلیت‌های PS Multi Tools با کد خود برنامه کار می‌کنند. برای بعضی از قابلیت‌ها، PS Multi Tools برنامه‌های توسعه‌دهندگان دیگر را اجرا می‌کند. این برنامه‌ها در پوشهٔ `Tools` کنار برنامه هستند.

## برنامه‌های همراه

| برنامه | سازنده | کاربرد | سیستم‌عامل‌ها | لایسنس |
| --- | --- | --- | --- | --- |
| ‏[dokanctl](https://github.com/dokan-dev/dokany) | پروژهٔ Dokany | بستن پارتیشن‌های PSX که به‌صورت درایو باز هستند | ‏Windows | ‏LGPL-3.0، MIT |
| ‏[fwpkg](https://github.com/UseAfterMe/fwtool) | ‏fail0verflow، evilsperm | ‏CoreOS کنسول PS3 | همه | ‏GPL-3.0 |
| ‏[hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ‏ps2homebrew | بازی‌های روی درایو PSX | همه | ‏GPL-2.0 |
| ‏IsoPbpConverter | ‏LMAN | تبدیل بین ISO و PBP | ‏Windows | ذکر نشده |
| ‏make_fself برای PS5 | ‏flatz، LightningMods | امضای فایل‌های اجرایی PS5 | همه | ذکر نشده |
| ‏[pfsshell، pfsfuse](https://github.com/ps2homebrew/pfsshell) | ‏ps2homebrew | پارتیشن‌ها و فایل‌های درایو PSX | همه | ‏GPL-2.0 |
| ‏[pkg2zip](https://github.com/lusid1/pkg2zip) | ‏mmozeiko، lusid1 | پکیج‌های PS Vita | همه | ‏Unlicense |
| ‏[PPPwn](https://github.com/xfangfang/PPPwn_cpp) | ‏TheOfficialFloW، xfangfang | ‏PPPwn برای PS4 | همه | ‏GPL-3.0 |
| ‏[ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | ‏paolo-caroni | خواندن کارت‌های حافظهٔ PS1 | همه | ‏GPL-3.0 |
| ‏ps3mca-tool | ‏jimmikaelkael | کارت‌های حافظهٔ PS2 | همه | ‏GPL-3.0 |
| ‏[ps3netsrv](https://github.com/aldostools/webMAN-MOD) | تیم Cobra، aldostools | اشتراک‌گذاری بکاپ‌ها با PS3 | همه | ‏GPL-3.0 |
| ‏[pspdecrypt](https://github.com/John-K/pspdecrypt) | ‏John-K | بازی‌های PSP در پکیج‌های PS Classics | همه | ‏GPL-3.0 |
| ‏[psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | ‏motoharu-gosuto | رمزگشایی محتوای PS Vita | ‏Windows، Linux | ذکر نشده |
| ‏[RCOMage](https://github.com/kakaroto/RCOMage) | ‏ZiNgA BuRgA، kakaroto | فایل‌های منابع PS3 و PSP | همه | ‏LGPL-2.1 |
| ‏[readself](https://github.com/daryl317/fail0verflow-PS3-tools) | ‏fail0verflow | جزئیات بیشتر دربارهٔ فایل‌های اجرایی امضاشدهٔ PS3 | همه | ذکر نشده |
| ‏[SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | ‏krHACKen | تبدیل برنامه‌ها به KELF برای PS2 و PSX | همه | ذکر نشده |
| ‏[wnbd-client](https://github.com/cloudbase/wnbd) | ‏Cloudbase Solutions | درایو PSX از طریق شبکه | ‏Windows | ‏LGPL-2.1 |

دو برنامهٔ دیگر روی کنسول اجرا می‌شوند. برنامه‌های Android و iOS هم آن‌ها را دارند. این دو برنامه داخل PS Multi Tools هستند و اگر نصب به یکی از آن‌ها نیاز داشته باشد، **ارسال PKG** آن را به کنسول می‌فرستد:

| برنامه | سازنده | کاربرد | کنسول | لایسنس |
| --- | --- | --- | --- | --- |
| ‏[DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | ‏marcussacana | نصب پکیج‌ها از طریق GoldHEN | ‏PS4 | ‏GPL-3.0 |
| ‏[pkg-sender](https://github.com/Loopayeh/pkg-sender) | ‏Loopayeh | نصب پکیج‌ها وقتی نصب‌کنندهٔ دیگری در حال اجرا نیست | ‏PS5 | ‏MIT |

بعضی از این فایل‌ها با فایل‌های نسخه‌های قبلی تفاوت دارند:

| برنامه | تغییر |
| --- | --- |
| `fwpkg` | یک بخش اصلاح شده است. نسخهٔ اصلی هنگام رمزگذاری یک پکیج، انتهای داده‌های فشردهٔ آن را کنار می‌گذارد. نسخهٔ macOS از نو برای هر دو پردازنده ساخته شده است و از کتابخانهٔ رمزنگاری macOS استفاده می‌کند |
| ‏`pfsfuse` (Windows) | بیلد رسمی pfsshell از دسامبر 2026. پیش از این، برنامه و کتابخانهٔ آن با هم سازگار نبودند |
| `ps3netsrv` | بیلد رسمی 20261110. برای کامپیوترهای Mac با پردازندهٔ Intel فقط بیلدی از سال 2019 وجود دارد |
| ‏`pppwn` (Linux) | بیلد رسمی نسخهٔ 1.1.0 که به بستهٔ دیگری نیاز ندارد |
| ‏`pkg2zip`، `pspdecrypt`، `rcomage`، `hdl_dump` (Linux) | ساخته‌شده از کد منبع رسمی و بدون تغییر، تا در توزیع‌های قدیمی‌تر هم اجرا شوند |
| ‏`pkg2zip`، `rcomage` (macOS) | ساخته‌شده از کد منبع رسمی برای هر دو پردازنده. `rcomage` یک اصلاح کوچک دارد که بدون آن ساخته نمی‌شود |

تغییرات و اسکریپت ساخت برنامه‌های macOS در پوشهٔ [Build/macOS/Tools](../../Build/macOS/Tools) هستند.

## برنامه‌های مربوط به اتصال گوشی و تبلت

صفحهٔ [برنامهٔ گوشی و تبلت](Tools-for-all-consoles.md#برنامهٔ-گوشی-و-تبلت) از این برنامه‌ها استفاده می‌کند. آن‌ها بخشی از PS Multi Tools نیستند:

| برنامه | سازنده | کاربرد | محل دریافت |
| --- | --- | --- | --- |
| ‏[adb](https://developer.android.com/tools/releases/platform-tools) | ‏Google | دستگاه‌های Android با کابل | صفحهٔ ابزار پس از موافقت شما آن را از Google دانلود می‌کند یا از نسخهٔ موجود روی کامپیوتر شما استفاده می‌کند |
| ‏[Apple Devices](https://apps.microsoft.com/detail/9np83lwlpz9k) | ‏Apple | ‏iPhone و iPad در Windows | ‏Microsoft Store |
| ‏[usbmuxd](https://github.com/libimobiledevice/usbmuxd) | ‏libimobiledevice | ‏iPhone و iPad در Linux | بستهٔ موجود در توزیع شما |

## برنامه‌هایی که خودتان اضافه می‌کنید

این فایل‌ها متعلق به Sony هستند یا کلیدهایی در خود دارند. آن‌ها بخشی از PS Multi Tools نیستند. صفحه‌های مربوط، این فایل‌ها را از شما می‌خواهند. اگر نسخهٔ کامل 16.2 را دارید، بیشتر آن‌ها را در پوشهٔ `Tools` آن پیدا می‌کنید.

| برنامه یا فایل | کاربرد | محل |
| --- | --- | --- |
| `at9tool.exe` | تبدیل صداها به AT9. پخش AT9 و تبدیل آن به WAV بدون این برنامه هم کار می‌کند | هر پوشه‌ای، یا `Tools/PS5` |
| `prospero-pub-cmd.exe` | اختیاری: ساخت پکیج‌های PS5 با ابزارهای انتشار | هر پوشه‌ای، یا `Tools/PS5` |
| `orbis-pub-cmd.exe` | اختیاری: ساخت پکیج‌های PS Classics با ابزارهای انتشار | هر پوشه‌ای |
| شبیه‌سازهای PS Classics | پکیج‌های PS Classics | `Tools/PS4/emus` |
| `lua_include` | پکیج‌های PS Classics که اسکریپت Lua آن‌ها اسکریپت‌های دیگری را بارگذاری می‌کند | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | مبدل KELF، پروژه‌های PSX | `Tools` |
| `POPSTARTER.KELF` | پروژه‌های PSX با بازی‌های PS1 | `Tools` |
| `dkeydb.html` | پیدا کردن کلیدهای دیسک برای ایمیج‌های PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | نصب مرورگر وب برای PS5 | `Tools` |

در Linux و macOS برنامه‌های Windows با Wine اجرا می‌شوند.

## فایل‌های نسخهٔ کامل

نسخهٔ کامل فایل‌های بیشتری از یک به‌روزرسانی دارد. به‌روزرسانی فایل‌هایی را که از قبل دارید نگه می‌دارد. اگر چنین فایلی وجود نداشته باشد، فقط قابلیتی که به آن نیاز دارد در دسترس نیست. نام فایل و پوشه در صفحهٔ آن قابلیت نمایش داده می‌شود.

| فایل در `Tools` | کاربرد | پروژه |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | عنوان بازی‌های PS1 و PS2 | منتقل‌شده از نسخهٔ 16 |
| `libcrypt.txt` | پکیج‌های PS Classics با بازی‌های اروپایی PS1 | منتقل‌شده از نسخهٔ 16 |
| `OPL-Launcher.elf` | پروژه‌های PSX با بازی‌های PS2 | ‏[OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | نصب FreeMcBoot روی کارت حافظه | ‏[FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | تنظیمات بازی‌های PS2 در پکیج‌های PS Classics | منتقل‌شده از نسخهٔ 16 |
| `PS4/stage1`, `PS4/stage2` | ‏PPPwn برای PS4 | ‏[TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn)، [SiSTR0](https://github.com/SiSTR0/PPPwn)، MIT |
| `PS4/goldhen.bin` | ‏GoldHEN برای درایو USB پس از PPPwn | ‏[GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | نصب دیسک‌هایی که فریمور جدیدتری می‌خواهند | ‏[ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## برنامه‌های سیستم‌عامل

| سیستم‌عامل | برنامه‌ها | کاربرد |
| --- | --- | --- |
| ‏Linux | `xorriso` | رایت دیسک |
| ‏Linux | `nbd-client`, `fusermount` | درایو PSX |
| ‏Linux | `udisksctl` | ایمیج‌های دیسک به‌صورت درایو |
| ‏Linux | `pkexec` | درخواست دسترسی مدیر سیستم |
| ‏FreeBSD | `geom`, `sockstat` | درایوهای USB، اتصال‌های PS3 |
| ‏FreeBSD | ‏`ffmpeg` یا `mpv`، `xorriso`، `pkexec` | صدا، رایت دیسک، دسترسی مدیر سیستم |
| ‏macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | دیسک‌ها، درایوها، دسترسی مدیر سیستم |
| ‏macOS | `codesign` | امضای دوباره پس از به‌روزرسانی |
| ‏Windows | ‏PowerShell | ایمیج‌های دیسک به‌صورت درایو |

## برنامه‌هایی که دیگر همراه PS Multi Tools نیستند

نسخهٔ 17 این برنامه‌ها را با کد خود برنامه جایگزین کرده است: bchunk، 7-Zip، binmerge، cos، cue2pops، cue2toc، dd، discore، ESR patcher، ffplay، fix_tar، hexdump، makeps3iso و ابزارهای ISO دیگر برای PS3، maxcso، mCiso، orbis-pub-cmd برای استخراج، PAKerUtility، pbppack، pbpunpack، pkg_merge، PS2 pnach converter، ps3dec (از نسخهٔ 17.1)، ps5_pkg، PSN_get_pkg_info، pup_unpacker، pupunpack، sfo، sngre، stargazer، strings و zPBPTool.

برنامه‌هایی که هیچ قابلیتی از آن‌ها استفاده نمی‌کرد هم حذف شده‌اند، برای مثال scetool، psxpackager، psxtract، elf2pbp، unar و klicencebruteforce.

</div>
