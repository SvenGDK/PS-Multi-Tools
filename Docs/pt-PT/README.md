<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Gestor de backups e conjunto de ferramentas para PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP e PS Vita. Funciona no Windows, no Linux, no macOS e no FreeBSD e também como aplicação para Android, iPhone e iPad.

- Lista os seus backups com capas, detalhes e música
- Converte, extrai, cria e edita os ficheiros de todas estas consolas
- Liga-se à sua consola: pacotes, payloads, FTP, capturas de ecrã, registos, notificações, webMAN MOD
- Transfere homebrew, payloads e firmware das páginas oficiais
- Não exige a instalação do .NET, de codecs nem de programas de linha de comandos
- Está disponível em 18 idiomas

Site: [psmulti.tools](https://psmulti.tools)

![Página inicial](../images/home.png)

## Transferir

Transfira a versão mais recente na [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| Sistema | Requisitos |
| --- | --- |
| Windows | Windows 10 ou 11 de 64 bits |
| Linux | PC de 64 bits, distribuição de 2019 ou mais recente |
| macOS | macOS 14 ou mais recente, Apple Silicon ou Intel |
| FreeBSD | FreeBSD 14 ou mais recente com a camada de compatibilidade Linux |
| Android | Telemóvel, dobrável ou tablet com Android 8 ou mais recente |
| iPhone e iPad | iOS 17, iPadOS 17 ou mais recente, uma conta Apple e um computador para a primeira instalação |

Extraia o ficheiro comprimido e inicie `PSMultiTools`. No Linux e no FreeBSD, execute primeiro o script do seu sistema, que está na pasta `Installers`. No macOS, permita o programa uma vez nas Definições do Sistema. No Android, abra o ficheiro `.apk` e permita a instalação. Os detalhes estão em [Instalação](Installation.md).

A aplicação para iPhone e iPad não está na App Store e o respetivo ficheiro `.ipa` não tem assinatura. É preciso instalá-la por sideloading com a sua própria conta Apple. O PS Multi Tools no seu computador faz isso por si: prima **Instalar a aplicação** na página inicial do programa. O Sideloadly, o AltStore e o SideStore também funcionam. Com uma conta gratuita, tem de renovar a aplicação de 7 em 7 dias. [Instalação no iPhone e no iPad](Installation.md#iphone-e-ipad) mostra todos os passos.

Para jogar backups no computador, também pode transferir o ficheiro comprimido com emuladores para o seu sistema. Veja [Emuladores](Installation.md#emuladores).

A versão 16 atualiza-se sozinha para a versão 17 e mantém as suas definições.

## Documentação

Os guias estão disponíveis nestes idiomas:

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Página | Conteúdo |
| --- | --- |
| [Instalação](Installation.md) | Requisitos, drivers, atualização, remoção |
| [Primeiros passos](First-steps.md) | A janela, como abrir ficheiros, bibliotecas, tarefas |
| [Ligação a uma consola](Connect-a-console.md) | Serviços, portas e o que verificar quando nada responde |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Biblioteca e ferramentas de cada consola |
| [Ferramentas para todas as consolas](Tools-for-all-consoles.md) | Pacotes, PARAM.SFO, FTP, procurar consolas, capturas de ecrã, renomear backups, gravar discos |
| [Android](Android.md) | A aplicação para telemóveis, dobráveis e tablets |
| [iPhone e iPad](iOS.md) | A aplicação para iPhone, iPhone Duo e iPad |
| [Transferências](Downloads.md) | De onde vêm os ficheiros |
| [Definições](Settings.md) | Todas as opções |
| [Programas externos](External-programs.md) | Programas que o PS Multi Tools inicia e ficheiros que pode adicionar |
| [Resolução de problemas](Troubleshooting.md) | Ajuda quando algo não funciona |
| [Novidades da versão 17](Changes-in-17.md) | O que é novo e o que foi removido |
| [Traduções](Translations.md) | Idiomas e como corrigir uma tradução |
| [Compilação](Building.md) | Compilar e publicar a partir do código-fonte |

## Capturas de ecrã

| | |
| --- | --- |
| ![Biblioteca da PS5](../images/ps5-library.png) | ![Ferramentas da PS3](../images/ps3-tools.png) |
| ![Informações do pacote](../images/package-information.png) | ![Transferências](../images/downloads.png) |
| ![Aplicação para Android no ecrã externo de um dobrável](../images/android-phone.png) | ![Aplicação para Android no ecrã interno de um dobrável](../images/android-foldable.png) |
| ![Aplicação num iPhone](../images/ios-phone.png) | ![Aplicação no ecrã interno do iPhone Duo](../images/ios-duo.png) |

## Créditos

<!-- credits -->
O PS Multi Tools baseia-se no trabalho de muitas pessoas. Obrigado.

### Programas incluídos

| Programa | Autoria |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), o programa para a PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Projeto Dokany |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself para PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), o recetor para a PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Equipa Cobra, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Bibliotecas de software

| Biblioteca de software | Autoria |
| --- | --- |
| [AndroidX, Jetpack Compose](https://developer.android.com/jetpack/androidx) | The Android Open Source Project |
| [Apache Commons Compress](https://commons.apache.org/proper/commons-compress/) | The Apache Software Foundation |
| [Avalonia, AvaloniaEdit](https://github.com/AvaloniaUI/Avalonia) | AvaloniaUI |
| [BCnEncoder.NET](https://github.com/Nominom/BCnEncoder.NET) | Nominom |
| [CommunityToolkit.Mvvm](https://github.com/CommunityToolkit/dotnet) | .NET Foundation |
| [DiscUtils](https://github.com/LTRData/DiscUtils) | LTRData |
| [FluentFTP](https://github.com/robinrodricks/FluentFTP) | Robin Rodricks |
| [HtmlAgilityPack](https://github.com/zzzprojects/html-agility-pack) | ZZZ Projects |
| [Kotlin](https://kotlinlang.org) | JetBrains |
| [LibAtrac9](https://github.com/Thealexbarney/LibAtrac9) | Alex Barney |
| [LibOrbisPkg](https://github.com/OpenOrbis/LibOrbisPkg) | maxton, OpenOrbis |
| [LibProsperoPKG](https://github.com/SvenGDK/LibProsperoPKG) | SvenGDK |
| [LibVLCSharp, VLC](https://code.videolan.org/videolan/LibVLCSharp) | VideoLAN |
| [Ícones Lucide](https://lucide.dev) | Colaboradores do Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin e colaboradores |

### Modelos para funções próprias

As versões anteriores usavam a maioria destes programas. O trabalho e a documentação dos autores tornaram possíveis as funções próprias.

| Projeto | Autoria | Função |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | Aplicação para telemóvel e tablet |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | Conversor de BIN/CUE |
| [binmerge](https://github.com/putnam/binmerge) | putnam | Conversor de BIN/CUE |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | Conversor de BIN/CUE, pacotes PS Classics |
| [Patch ESR](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | Patch ESR |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | Envio de PKG |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | Aplicação para telemóvel e tablet |
| [Ferramentas de ISO para PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | Ferramentas de ISO da PS3 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | Capturas HDR da PS5 |
| [Utilitários de PS3 de KaKaRoTo e cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | Corretor de TAR, desempacotador de firmware da PS3, ferramentas CoreOS |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | Conversor de CSO |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Unir pacotes divididos |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | Ferramentas de ISO da PS3 |
| ps3mca-tool | jimmikaelkael | Sistema de ficheiros dos cartões de memória de PS2 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Informações do pacote |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | Desempacotador de PUP |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Informações do pacote, troféus |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Capturas de ecrã e vídeos |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | Envio de PKG |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Patch de bibliotecas |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | Editor de PARAM.SFO |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Ficheiros de recursos (RCO) |

As capas dos jogos de PS1, PS2 e PS Vita estão no repositório [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). Os dados dos jogos de PS1 e PS2 vêm de [psxdatacenter.com](https://psxdatacenter.com). Os ícones e os nomes das consolas pertencem à Sony Interactive Entertainment. Este projeto não tem qualquer ligação à Sony.
<!-- end of credits -->

## Restrições a scraping, treino e clonagem por IA

Este repositório contém mais de uma década de código-fonte próprio e específico relacionado com a PlayStation. Todos os direitos relativos à utilização de inteligência artificial são estritamente reservados ao(s) responsável(eis) pelo repositório.

- **Proibido o treino não autorizado:** NÃO é concedida permissão a terceiros para usar este software como dados de treino de modelos de aprendizagem automática, de grandes modelos de linguagem (LLM) ou de ferramentas automatizadas de síntese de código. Este direito é reservado exclusivamente ao(s) responsável(eis) oficial(ais) pelo repositório.
- **Proibida a clonagem não autorizada por agentes:** É estritamente proibido que agentes de IA de terceiros, scrapers automatizados e bots autónomos de geração de código extraiam dados deste repositório, o indexem ou o clonem. O acesso automatizado para scraping e clonagem está limitado a ferramentas expressamente autorizadas ou operadas pelo(s) responsável(eis) pelo repositório.
- **Aplicação e conformidade com a AGPLv3:** Qualquer ferramenta comercial de IA ou serviço de LLM de terceiros que forneça, gere ou sugira excertos de código derivados deste repositório ou resultantes de treino com ele será considerado em violação da cláusula de obras derivadas da AGPLv3. O incumprimento será tratado como distribuição não licenciada de software AGPLv3 modificado.

## História

- Final de 2010: início como “PS3 Multi Tools”, sem código-fonte público e só para a PS3
- 2011 a 2013: suporte para PS2 e PSP
- 2013 a 2015: suporte para PS Vita
- Final de 2016: desenvolvimento interrompido
- Início de 2023: recomeço com suporte para PS4 e PS5. A versão 13 foi a primeira com código-fonte
- Final de 2025 a início de 2026: mudança para C# e Avalonia, primeiras versões para macOS, Linux e FreeBSD
- Versão 17: nova interface, a maioria dos programas externos substituída por código próprio
- Versão 17.1: aplicações para Android, iPhone e iPad

As versões anteriores à 15 têm links que deixaram de funcionar e já não devem ser usadas.

## Licença

O PS Multi Tools é software livre sob a [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation e os nomes das consolas são marcas comerciais da Sony Interactive Entertainment. Este projeto não tem qualquer ligação à Sony.
Use-o apenas com software que lhe pertence.
