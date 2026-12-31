<!-- This guide comes from Translations/Guides/ru.po. Change its texts there, see Docs/Translations.md. -->

# Внешние программы

Большинство функций PS Multi Tools — это собственный код. Для некоторых запускаются программы других разработчиков. Они находятся в папке `Tools` рядом с программой.

## Программы в комплекте

| Программа | Авторы | Назначение | Системы | Лицензия |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Проект Dokany | Закрытие разделов PSX, открытых как диск | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS для PS3 | Все | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Игры на накопителе PSX | Все | GPL-2.0 |
| IsoPbpConverter | LMAN | Преобразование между ISO и PBP | Windows | Не указана |
| make_fself для PS5 | flatz, LightningMods | Подписание программ PS5 | Все | Не указана |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Разделы и файлы на накопителе PSX | Все | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Пакеты PS Vita | Все | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn для PS4 | Все | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Чтение карт памяти PS1 | Все | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | Карты памяти PS2 | Все | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Команда Cobra, aldostools | Общий доступ к бэкапам для PS3 | Все | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | Игры PSP в пакетах PS Classics | Все | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Расшифровка содержимого PS Vita | Windows, Linux | Не указана |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Файлы ресурсов PS3 и PSP | Все | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Дополнительные сведения о подписанных программах PS3 | Все | Не указана |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Упаковка программ для PS2 и PSX | Все | Не указана |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Накопитель PSX по сети | Windows | LGPL-2.1 |

Еще две программы работают на консоли. Они есть и в приложениях для Android и iOS. Эти программы встроены в PS Multi Tools, и инструмент **Отправка PKG** передает одну из них на консоль, если она нужна для установки:

| Программа | Авторы | Назначение | Консоль | Лицензия |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Установка пакетов через GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Установка пакетов, когда не работает другой установщик | PS5 | MIT |

Некоторые из этих файлов отличаются от файлов прежних версий:

| Программа | Изменение |
| --- | --- |
| `fwpkg` | Исправлено одно место. Оригинал при шифровании пакета пропускает конец сжатых данных. Версия для macOS собрана заново для обоих процессоров и использует библиотеку шифрования macOS |
| `pfsfuse` (Windows) | Официальная сборка pfsshell от декабря 2026 года. Раньше программа и ее библиотека не подходили друг к другу |
| `ps3netsrv` | Официальная сборка 20261110. Для Mac с процессором Intel есть только сборка 2019 года |
| `pppwn` (Linux) | Официальная сборка версии 1.1.0, которой не нужны другие пакеты |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Собраны из неизмененного официального исходного кода, чтобы они запускались и в более старых дистрибутивах |
| `pkg2zip`, `rcomage` (macOS) | Собраны из официального исходного кода для обоих процессоров. В `rcomage` есть одно небольшое исправление, без которого программу нельзя собрать |

Изменения и скрипт сборки программ для macOS находятся в папке [Build/macOS/Tools](../../Build/macOS/Tools).

## Программы для подключения телефонов и планшетов

Страница [Приложение для телефона и планшета](Tools-for-all-consoles.md#приложение-для-телефона-и-планшета) использует эти программы. Они не входят в PS Multi Tools:

| Программа | Авторы | Назначение | Откуда берется |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Устройства Android, подключенные кабелем | Страница скачивает ее с сервера Google с вашего согласия или использует ту, которая уже есть на вашем компьютере |
| [Устройства Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) | Apple | iPhone и iPad в Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone и iPad в Linux | Пакет вашего дистрибутива |

## Программы, которые вы добавляете сами

Эти файлы принадлежат Sony или содержат ключи. Они не входят в PS Multi Tools. Страницы запрашивают их у вас. Если у вас есть полная версия 16.2, большинство этих файлов вы найдете в ее папке `Tools`.

| Программа или файл | Назначение | Место |
| --- | --- | --- |
| `at9tool.exe` | Преобразование звуков в AT9. Воспроизводить AT9 и преобразовывать его в WAV можно и без этой программы | Любая папка или `Tools/PS5` |
| `prospero-pub-cmd.exe` | Необязательно: сборка пакетов PS5 инструментами публикации | Любая папка или `Tools/PS5` |
| `orbis-pub-cmd.exe` | Необязательно: сборка пакетов PS Classics инструментами публикации | Любая папка |
| Эмуляторы для PS Classics | Пакеты PS Classics | `Tools/PS4/emus` |
| `lua_include` | Пакеты PS Classics, у которых скрипт Lua загружает другие скрипты | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Упаковка в KELF, проекты для PSX | `Tools` |
| `POPSTARTER.KELF` | Проекты с играми PS1 для PSX | `Tools` |
| `dkeydb.html` | Поиск ключей дисков для образов PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | Установка веб-браузера на PS5 | `Tools` |

В Linux и macOS программы Windows запускаются через Wine.

## Файлы полного выпуска

В полном выпуске больше файлов, чем в обновлении. При обновлении файлы, которые у вас уже есть, сохраняются. Без такого файла недоступна только та функция, которой он нужен. На ее странице указаны файл и папка.

| Файл в `Tools` | Назначение | Проект |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Названия игр для PS1 и PS2 | Перенесено из версии 16 |
| `libcrypt.txt` | Пакеты PS Classics с европейскими играми PS1 | Перенесено из версии 16 |
| `OPL-Launcher.elf` | Проекты с играми PS2 для PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Установка FreeMcBoot на карту памяти | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Настройки для игр PS2 в пакетах PS Classics | Перенесено из версии 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn для PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN для USB-накопителя после PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Установка дисков, которым нужна более новая прошивка | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Программы системы

| Система | Программы | Назначение |
| --- | --- | --- |
| Linux | `xorriso` | Запись дисков |
| Linux | `nbd-client`, `fusermount` | Накопитель PSX |
| Linux | `udisksctl` | Образы дисков в виде дисководов |
| Linux | `pkexec` | Запрос прав администратора |
| FreeBSD | `geom`, `sockstat` | USB-накопители, подключения PS3 |
| FreeBSD | `ffmpeg` или `mpv`, `xorriso`, `pkexec` | Звук, запись дисков, права администратора |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Диски, накопители, права администратора |
| macOS | `codesign` | Повторное подписание после обновления |
| Windows | PowerShell | Образы дисков в виде дисководов |

## Больше не входят в комплект

Версия 17 заменяет эти программы собственным кодом: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso и другие инструменты ISO для PS3, maxcso, mCiso, orbis-pub-cmd для извлечения, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (начиная с версии 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings и zPBPTool.

Программы, которые не использовала ни одна функция, тоже удалены, например scetool, psxpackager, psxtract, elf2pbp, unar и klicencebruteforce.
