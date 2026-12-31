<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Programas externos

A maioria das funções do PS Multi Tools é código próprio. Para algumas, ele inicia programas de outros desenvolvedores. Eles estão na pasta `Tools`, dentro da pasta do programa.

## Programas incluídos

| Programa | Autoria | Usado para | Sistemas | Licença |
| --- | --- | --- | --- | --- |
| [dokanctl](https://github.com/dokan-dev/dokany) | Projeto Dokany | Fechar partições do PSX abertas como unidade | Windows | LGPL-3.0, MIT |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm | CoreOS do PS3 | Todos | GPL-3.0 |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew | Jogos na unidade do PSX | Todos | GPL-2.0 |
| IsoPbpConverter | LMAN | Converter entre ISO e PBP | Windows | Não informada |
| make_fself para PS5 | flatz, LightningMods | Assinar programas do PS5 | Todos | Não informada |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew | Partições e arquivos na unidade do PSX | Todos | GPL-2.0 |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 | Pacotes do PS Vita | Todos | Unlicense |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang | PPPwn para o PS4 | Todos | GPL-3.0 |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni | Ler cartões de memória de PS1 | Todos | GPL-3.0 |
| ps3mca-tool | jimmikaelkael | Cartões de memória de PS2 | Todos | GPL-3.0 |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Equipe Cobra, aldostools | Compartilhar backups com o PS3 | Todos | GPL-3.0 |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K | Jogos de PSP em pacotes PS Classics | Todos | GPL-3.0 |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto | Descriptografar conteúdo do PS Vita | Windows, Linux | Não informada |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto | Arquivos de recursos de PS3 e PSP | Todos | LGPL-2.1 |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow | Mais detalhes sobre programas assinados do PS3 | Todos | Não informada |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen | Empacotar programas para PS2 e PSX | Todos | Não informada |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions | Unidade do PSX pela rede | Windows | LGPL-2.1 |

Outros dois programas são executados no console. Os aplicativos para Android e iOS também os incluem. Eles fazem parte do PS Multi Tools, e o **Envio de PKG** envia um deles ao console quando a instalação precisa dele:

| Programa | Autoria | Usado para | Console | Licença |
| --- | --- | --- | --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller) | marcussacana | Instalar pacotes pelo GoldHEN | PS4 | GPL-3.0 |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender) | Loopayeh | Instalar pacotes quando nenhum outro instalador está em execução | PS5 | MIT |

Alguns desses arquivos são diferentes dos das versões anteriores:

| Programa | Alteração |
| --- | --- |
| `fwpkg` | Um ponto foi corrigido. O original omite o final dos dados compactados ao criptografar um pacote. A versão para macOS foi recompilada para os dois processadores e usa a biblioteca de criptografia do macOS |
| `pfsfuse` (Windows) | Compilação oficial do pfsshell de dezembro de 2026. Antes, o programa e a biblioteca dele não eram compatíveis entre si |
| `ps3netsrv` | Compilação oficial 20261110. Para Macs com processador Intel, só existe uma compilação de 2019 |
| `pppwn` (Linux) | Compilação oficial da versão 1.1.0, que não precisa de outros pacotes |
| `pkg2zip`, `pspdecrypt`, `rcomage`, `hdl_dump` (Linux) | Compilados a partir do código-fonte oficial sem alterações, para que também iniciem em distribuições mais antigas |
| `pkg2zip`, `rcomage` (macOS) | Compilados a partir do código-fonte oficial para os dois processadores. O `rcomage` tem uma pequena correção, sem a qual não é possível compilá-lo |

As alterações e o script de compilação dos programas para macOS estão na pasta [Build/macOS/Tools](../../Build/macOS/Tools).

## Programas para a conexão com celulares e tablets

A página [Aplicativo para celular e tablet](Tools-for-all-consoles.md#aplicativo-para-celular-e-tablet) usa estes programas. Eles não fazem parte do PS Multi Tools:

| Programa | Autoria | Usado para | Origem |
| --- | --- | --- | --- |
| [adb](https://developer.android.com/tools/releases/platform-tools) | Google | Dispositivos Android conectados por cabo | A página usa o que já está no seu computador ou o baixa do Google depois que você concordar |
| [Dispositivos Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) (Apple Devices) | Apple | iPhone e iPad no Windows | Microsoft Store |
| [usbmuxd](https://github.com/libimobiledevice/usbmuxd) | libimobiledevice | iPhone e iPad no Linux | Pacote da sua distribuição |

## Programas que você mesmo adiciona

Esses arquivos pertencem à Sony ou contêm chaves. Eles não fazem parte do PS Multi Tools. As páginas pedem esses arquivos. Se você tem a versão completa 16.2, a maioria deles está na pasta `Tools` dela.

| Programa ou arquivo | Usado para | Local |
| --- | --- | --- |
| `at9tool.exe` | Converter sons em AT9. Reproduzir AT9 e converter para WAV funciona sem ele | Qualquer pasta ou `Tools/PS5` |
| `prospero-pub-cmd.exe` | Opcional: criar pacotes de PS5 com as ferramentas de publicação | Qualquer pasta ou `Tools/PS5` |
| `orbis-pub-cmd.exe` | Opcional: criar pacotes PS Classics com as ferramentas de publicação | Qualquer pasta |
| Emuladores para PS Classics | Pacotes PS Classics | `Tools/PS4/emus` |
| `lua_include` | Pacotes PS Classics com um script Lua que carrega outros scripts | `Tools/PS4/lua_include` |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Empacotador KELF, projetos para o PSX | `Tools` |
| `POPSTARTER.KELF` | Projetos com jogos de PS1 para o PSX | `Tools` |
| `dkeydb.html` | Encontrar chaves de disco de imagens de PS3 | `Tools` |
| `NPXS40169`, `NPXS20102` | Instalador do navegador da web para o PS5 | `Tools` |

No Linux e no macOS, os programas do Windows são executados com o Wine.

## Arquivos da versão completa

A versão completa contém mais arquivos do que uma atualização. Uma atualização mantém os arquivos que você já tem. Se um desses arquivos faltar, só a função que precisa dele fica indisponível. A página da função mostra o nome do arquivo e da pasta.

| Arquivo em `Tools` | Usado para | Projeto |
| --- | --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Títulos de jogos de PS1 e PS2 | Da versão 16 |
| `libcrypt.txt` | Pacotes PS Classics com jogos europeus de PS1 | Da versão 16 |
| `OPL-Launcher.elf` | Projetos com jogos de PS2 para o PSX | [OPL-Launcher](https://github.com/ps2homebrew/OPL-Launcher) |
| `PS2/FMCB` | Instalar o FreeMcBoot em um cartão de memória | [FreeMcBoot](https://github.com/israpps/FreeMcBoot-Installer) |
| `PS4/ps2-configs` | Configurações para jogos de PS2 em pacotes PS Classics | Da versão 16 |
| `PS4/stage1`, `PS4/stage2` | PPPwn para o PS4 | [TheOfficialFloW](https://github.com/TheOfficialFloW/PPPwn), [SiSTR0](https://github.com/SiSTR0/PPPwn), MIT |
| `PS4/goldhen.bin` | GoldHEN para a unidade USB depois do PPPwn | [GoldHEN](https://github.com/GoldHEN/GoldHEN) |
| `PS5/spoof.elf` | Instalar discos que exigem um firmware mais novo | [ps5Spoofer](https://github.com/MagicStuffCL/ps5Spoofer) |

## Programas do sistema

| Sistema | Programas | Usado para |
| --- | --- | --- |
| Linux | `xorriso` | Gravar discos |
| Linux | `nbd-client`, `fusermount` | Unidade do PSX |
| Linux | `udisksctl` | Imagens de disco como unidades |
| Linux | `pkexec` | Pedir permissão de administrador |
| FreeBSD | `geom`, `sockstat` | Unidades USB, conexões do PS3 |
| FreeBSD | `ffmpeg` ou `mpv`, `xorriso`, `pkexec` | Som, gravação de discos, permissão de administrador |
| macOS | `hdiutil`, `drutil`, `diskutil`, `osascript` | Discos, unidades, permissão de administrador |
| macOS | `codesign` | Renovar a assinatura após uma atualização |
| Windows | PowerShell | Imagens de disco como unidades |

## Programas removidos

A versão 17 substitui estes programas por código próprio: 7-Zip, bchunk, binmerge, cos, cue2pops, cue2toc, dd, discore, ESR patcher, ffplay, fix_tar, hexdump, makeps3iso e as outras ferramentas de ISO do PS3, maxcso, mCiso, orbis-pub-cmd para extração, PAKerUtility, pbppack, pbpunpack, pkg_merge, PS2 pnach converter, ps3dec (desde a versão 17.1), ps5_pkg, PSN_get_pkg_info, pup_unpacker, pupunpack, sfo, sngre, stargazer, strings e zPBPTool.

Os programas que nenhuma função usava também foram removidos, por exemplo scetool, psxpackager, psxtract, elf2pbp, unar e klicencebruteforce.
