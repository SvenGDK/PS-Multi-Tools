<!-- This guide comes from Translations/Guides/ar.po. Change its texts there, see Docs/Translations.md. -->

<div dir="rtl">

# البرامج الخارجية

تعتمد معظم وظائف PS Multi Tools على شفرته الخاصة. لبعض الوظائف يشغّل البرنامج برامج من مطورين آخرين. توجد هذه البرامج في المجلد `Tools` بجانب البرنامج.

## البرامج المضمّنة

| البرنامج | المطوّر | الاستخدام | الأنظمة | الترخيص |
| --- | --- | --- | --- | --- |
| ‏[dokanctl](https://github.com/dokan-dev/dokany) | مشروع Dokany | إغلاق أقسام PSX المفتوحة كمحرك أقراص | ‏Windows | ‏LGPL-3.0 وMIT |
| ‏[fwpkg](https://github.com/UseAfterMe/fwtool) | ‏fail0verflow وevilsperm | ‏CoreOS الخاص بجهاز PS3 | الكل | ‏GPL-3.0 |
| ‏[hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ‏ps2homebrew | الألعاب على محرك أقراص PSX | الكل | ‏GPL-2.0 |
| ‏IsoPbpConverter | ‏LMAN | التحويل بين ISO وPBP | ‏Windows | غير مذكور |
| ‏make_fself لجهاز PS5 | ‏flatz وLightningMods | توقيع برامج PS5 | الكل | غير مذكور |
| ‏[pfsshell وpfsfuse](https://github.com/ps2homebrew/pfsshell) | ‏ps2homebrew | الأقسام والملفات على محرك أقراص PSX | الكل | ‏GPL-2.0 |
| ‏[pkg2zip](https://github.com/lusid1/pkg2zip) | ‏mmozeiko وlusid1 | حزم PS Vita | الكل | ‏Unlicense |
| ‏[PPPwn](https://github.com/xfangfang/PPPwn_cpp) | ‏TheOfficialFloW وxfangfang | ‏PPPwn لجهاز PS4 | الكل | ‏GPL-3.0 |
| ‏[ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | ‏paolo-caroni | قراءة بطاقات ذاكرة PS1 | الكل | ‏GPL-3.0 |
| ‏ps3mca-tool | ‏jimmikaelkael | بطاقات ذاكرة PS2 | الكل | ‏GPL-3.0 |
| ‏[ps3netsrv](https://github.com/aldostools/webMAN-MOD) | فريق Cobra وaldostools | مشاركة نسخ الألعاب مع PS3 | الكل | ‏GPL-3.0 |
| ‏[pspdecrypt](https://github.com/John-K/pspdecrypt) | ‏John-K | ألعاب PSP في حزم PS Classics | الكل | ‏GPL-3.0 |
| ‏[psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | ‏motoharu-gosuto | فك تشفير محتوى PS Vita | ‏Windows وLinux | غير مذكور |
| ‏[RCOMage](https://github.com/kakaroto/RCOMage) | ‏ZiNgA BuRgA وkakaroto | ملفات موارد PS3 وPSP | الكل | ‏LGPL-2.1 |
| ‏[readself](https://github.com/daryl317/fail0verflow-PS3-tools) | ‏fail0verflow | تفاصيل أكثر عن برامج PS3 الموقّعة | الكل | غير مذكور |
| ‏[SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | ‏krHACKen | تغليف البرامج لجهازي PS2 وPSX | الكل | غير مذكور |
| ‏[wnbd-client](https://github.com/cloudbase/wnbd) | ‏Cloudbase Solutions | محرك أقراص PSX عبر الشبكة | ‏Windows | ‏LGPL-2.1 |

يعمل برنامجان آخران على جهاز الألعاب، وهما موجودان أيضًا في تطبيقي Android وiOS. البرنامجان مدمجان في PS Multi Tools، ويرسل **مرسل PKG** أحدهما إلى جهاز الألعاب عندما يحتاج إليه التثبيت:

| البرنامج | المطوّر | الاستخدام | جهاز الألعاب | الترخيص |
| --- | --- | --- | --- | --- |
| ‏[DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | ‏marcussacana | تثبيت الحزم من خلال GoldHEN | ‏PS4 | ‏GPL-3.0 |
| ‏[pkg-sender](https://github.com/Loopayeh/pkg-sender) | ‏Loopayeh | تثبيت الحزم عندما لا يكون أي برنامج تثبيت آخر قيد التشغيل | ‏PS5 | ‏MIT |

تختلف بعض هذه الملفات عن ملفات الإصدارات السابقة:

| البرنامج | التغيير |
| --- | --- |
| `fwpkg` | تم تصحيح موضع واحد. يُسقط البرنامج الأصلي نهاية بياناته المضغوطة عند تشفير حزمة. أُعيد بناء إصدار macOS لكلا المعالجين، ويستخدم مكتبة التشفير الخاصة بنظام macOS |
| ‏`pfsfuse` (Windows) | النسخة الرسمية من pfsshell الصادرة في ديسمبر 2026. سابقًا لم يكن البرنامج ومكتبته متوافقين |
| `ps3netsrv` | النسخة الرسمية 20261110. لأجهزة Mac ذات معالجات Intel لا توجد سوى نسخة من عام 2019 |
| ‏`pppwn` (Linux) | النسخة الرسمية من الإصدار 1.1.0 التي لا تحتاج إلى حزم أخرى |
| ‏`pkg2zip` و`pspdecrypt` و`rcomage` و`hdl_dump` (Linux) | مبنية من الشفرة المصدرية الرسمية دون تغيير، كي تعمل أيضًا على التوزيعات الأقدم |
| ‏`pkg2zip` و`rcomage` (macOS) | مبنيان من الشفرة المصدرية الرسمية لكلا المعالجين. في `rcomage` تصحيح صغير واحد لا يمكن بناؤه من دونه |

توجد التعديلات والنص البرمجي لبناء برامج macOS في المجلد [Build/macOS/Tools](../../Build/macOS/Tools).

## برامج للاتصال بالهواتف والأجهزة اللوحية

تستخدم صفحة [تطبيق الهاتف والجهاز اللوحي](Tools-for-all-consoles.md#تطبيق-الهاتف-والجهاز-اللوحي) البرامج التالية. وهي ليست جزءًا من PS Multi Tools:

| البرنامج | المطوّر | الاستخدام | المصدر |
| --- | --- | --- | --- |
| ‏[adb](https://developer.android.com/tools/releases/platform-tools) | ‏Google | أجهزة Android الموصولة بكابل | تنزّله الصفحة من Google بعد موافقتك، أو تستخدم البرنامج الموجود على الكمبيوتر |
| [أجهزة Apple (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) | ‏Apple | ‏iPhone وiPad على Windows | ‏Microsoft Store |
| ‏[usbmuxd](https://github.com/libimobiledevice/usbmuxd) | ‏libimobiledevice | ‏iPhone وiPad على Linux | حزمة من توزيعة نظامك |

## البرامج التي تضيفها بنفسك

هذه الملفات ملك لشركة Sony أو تحتوي على مفاتيح. وهي ليست جزءًا من PS Multi Tools. تطلبها الصفحات عند الحاجة. إذا كان لديك الإصدار 16.2 الكامل، فستجد معظمها في مجلده `Tools`.

| البرنامج أو الملف | الاستخدام | المكان |
| --- | --- | --- |
| `at9tool.exe` | تحويل الأصوات إلى AT9. لا يحتاج تشغيل AT9 وتحويله إلى WAV إلى هذا البرنامج | أي مجلد، أو `Tools/PS5` |
| `prospero-pub-cmd.exe` | اختياري: بناء حزم PS5 باستخدام أدوات النشر | أي مجلد، أو `Tools/PS5` |
| `orbis-pub-cmd.exe` | اختياري: بناء حزم PS Classics باستخدام أدوات النشر | أي مجلد |
| محاكيات PS Classics | حزم PS Classics | `Tools/PS4/emus` |
| `lua_include` | حزم PS Classics التي يستدعي نص Lua البرمجي فيها نصوصًا برمجية أخرى | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | تغليف KELF، ومشاريع PSX | `Tools` |
| `POPSTARTER.KELF` | مشاريع ألعاب PS1 لجهاز PSX | `Tools` |
| `dkeydb.html` | العثور على مفاتيح الأقراص لصور PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | مثبّت متصفح الويب لجهاز PS5 | `Tools` |

على Linux وmacOS تعمل برامج Windows من خلال Wine.

## ملفات الإصدار الكامل

يحتوي الإصدار الكامل على ملفات أكثر من التحديث. يُبقي التحديث على الملفات الموجودة لديك. إذا كان ملف كهذا مفقودًا، فالوظيفة التي تحتاج إليه وحدها غير متاحة. تذكر صفحتها اسم الملف والمجلد.

| الملف في `Tools` | الاستخدام | المشروع |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | عناوين ألعاب PS1 وPS2 | منقول من الإصدار 16 |
| `libcrypt.txt` | حزم PS Classics مع ألعاب PS1 الأوروبية | منقول من الإصدار 16 |
| `OPL-Launcher.elf` | مشاريع ألعاب PS2 لجهاز PSX | ‏[OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | تثبيت FreeMcBoot على بطاقة ذاكرة | ‏[FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | إعدادات ألعاب PS2 في حزم PS Classics | منقول من الإصدار 16 |
| `PS4/stage1`, `PS4/stage2` | ‏PPPwn لجهاز PS4 | ‏[TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn) و[SiSTR0](https://github.com/SiSTR0/PPPwn)، بترخيص MIT |
| `PS4/goldhen.bin` | ‏GoldHEN لمحرك أقراص USB بعد PPPwn | ‏[GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | تثبيت الأقراص التي تتطلب إصدار نظام أحدث | ‏[ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## برامج النظام

| النظام | البرامج | الاستخدام |
| --- | --- | --- |
| ‏Linux | `xorriso` | حرق الأقراص |
| ‏Linux | `nbd-client`, `fusermount` | محرك أقراص PSX |
| ‏Linux | `udisksctl` | صور الأقراص كمحركات أقراص |
| ‏Linux | `pkexec` | طلب صلاحيات المسؤول |
| ‏FreeBSD | `geom`, `sockstat` | محركات أقراص USB واتصالات PS3 |
| ‏FreeBSD | ‏`ffmpeg` أو `mpv`، و`xorriso` و`pkexec` | الصوت وحرق الأقراص وصلاحيات المسؤول |
| ‏macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | الأقراص ومحركات الأقراص وصلاحيات المسؤول |
| ‏macOS | `codesign` | تجديد التوقيع بعد التحديث |
| ‏Windows | ‏PowerShell | صور الأقراص كمحركات أقراص |

## برامج لم تعد مضمّنة

يستبدل الإصدار 17 هذه البرامج بشفرته الخاصة: bchunk، 7-Zip وbinmerge وcos وcue2pops وcue2toc وdd وdiscore وESR patcher وffplay وfix_tar وhexdump وmakeps3iso وأدوات PS3 ISO الأخرى وmaxcso وmCiso وorbis-pub-cmd للاستخراج وPAKerUtility وpbppack وpbpunpack وpkg_merge وPS2 pnach converter وps3dec (منذ الإصدار 17.1) وps5_pkg وPSN_get_pkg_info وpup_unpacker وpupunpack وsfo وsngre وstargazer وstrings وzPBPTool.

أُزيلت أيضًا برامج لم تكن تستخدمها أي وظيفة، مثل scetool وpsxpackager وpsxtract وelf2pbp وunar وklicencebruteforce.

</div>
