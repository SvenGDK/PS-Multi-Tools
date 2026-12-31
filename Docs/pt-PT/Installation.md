<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Instalação

O PS Multi Tools funciona no Windows, no Linux, no macOS e no FreeBSD e também como aplicação para Android, iPhone e iPad. O runtime do .NET faz parte do programa, por isso não precisa de o instalar.

| Sistema | Requisitos |
| --- | --- |
| Windows | Windows 10 ou 11 de 64 bits |
| Linux | PC de 64 bits (x86-64) com interface gráfica, distribuição de 2019 ou mais recente (glibc 2.28) |
| macOS | macOS 14 ou mais recente, Apple Silicon ou Intel |
| FreeBSD | FreeBSD 14 ou mais recente com a camada de compatibilidade Linux |
| Android | Telemóvel, dobrável ou tablet com Android 8 ou mais recente |
| iPhone e iPad | iOS 17, iPadOS 17 ou mais recente, uma conta Apple e um computador para a primeira instalação |

## Windows

1. Transfira a versão mais recente para Windows na [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Extraia o ficheiro comprimido para uma pasta onde tenha permissão de escrita, por exemplo `C:\PS Multi Tools`. Não use `C:\Program Files`, porque as atualizações precisam dessa permissão.
3. Inicie `PSMultiTools.exe`.

Algumas ferramentas precisam de um driver. A página da ferramenta avisa quando falta:

| Driver | Necessário para |
| --- | --- |
| Adaptador de cartão de memória (a página **Cartões de memória** instala o driver) | Cartões de memória físicos de PS2 |
| [Npcap](https://npcap.com/#download) | PPPwn |
| Driver NBD (a página **Projetos** da PSX instala o driver) | Disco rígido da PSX através da rede |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Mostrar uma partição da PSX como unidade |

Alguns programas externos precisam de um runtime do C++ da Microsoft. A maioria dos computadores já tem o primeiro:

| Runtime | Necessário para |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Disco rígido da PSX através da rede |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Desencriptar conteúdo da PS Vita |

## Linux

1. Transfira a versão mais recente para Linux e extraia o ficheiro comprimido, por exemplo para `~/PS Multi Tools`.
2. Execute uma vez o instalador da sua distribuição. Este instala os pacotes de que o programa precisa e adiciona uma entrada ao menu de aplicações:

| Distribuição | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Inicie `./PSMultiTools` ou use a entrada no menu de aplicações.

Os scripts têm duas opções. `--minimal` instala só aquilo de que o programa precisa para iniciar. `--dry-run` mostra os comandos e não altera nada.
Se o seu sistema não tem `sudo`, torne-se root com `su` e execute o script. O programa continua a pertencer ao utilizador proprietário da respetiva pasta.

Se preferir instalar os pacotes manualmente, estes são os grupos:

| Finalidade | Debian e Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Iniciar o programa | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Som e vídeo | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Páginas web dentro do programa | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Gravar discos | xorriso | xorriso | libisoburn |
| Adaptador de cartão de memória da PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Desencriptar conteúdo da PS Vita | libcurl4 | libcurl | curl |
| Unidade da PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Imagens de disco como unidades | udisks2 | udisks2 | udisks2 |
| Emuladores do ficheiro comprimido da versão | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Caracteres japoneses, coreanos e chineses | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Programas do Windows | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Tudo é opcional, exceto a primeira linha. Sem um pacote, falta só a função indicada.

O programa em si inicia em distribuições a partir de 2019. Dois programas externos precisam de uma mais recente:

| Função | Distribuições mais antigas compatíveis |
| --- | --- |
| Instalar jogos na unidade da PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Assinar programas da PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

Se usa programas do Windows, como o `at9tool`, com o Wine, execute `./Installers/WineVCRuntimes.sh` uma vez, sem sudo. O script instala os runtimes do C++ de que estes programas precisam.

## macOS

1. Transfira a versão para o seu Mac: `osx-arm64` para Apple Silicon, `osx-x64` para Intel.
2. Extraia o ficheiro comprimido e mova `PSMultiTools.app` para a pasta Aplicações (`Applications`). As atualizações e os ficheiros próprios só funcionam aí.
3. Inicie o programa. Este não tem um certificado pago da Apple, por isso o macOS avisa que não conseguiu verificá-lo. Prima **OK**.
4. Abra **Definições do Sistema > Privacidade e segurança**, desloque-se para baixo e prima **Abrir**, junto ao aviso sobre o programa. Isto só é necessário uma vez.
5. O macOS pergunta se o programa pode encontrar dispositivos na rede local. Permita. Caso contrário, não é possível aceder a nenhuma consola.

Em vez dos passos 3 e 4, pode remover a marca de transferência no terminal:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Algumas funções usam pacotes do [Homebrew](https://brew.sh):

| Pacote do Homebrew | Necessário para |
| --- | --- |
| `brew install libusb libusb-compat` | Adaptador de cartão de memória da PS3 |
| `brew install openssl@3` | Desencriptar programas da PSP |
| `brew install --cask macfuse` | Mostrar uma partição da PSX como pasta |
| `brew install --cask wine-stable` | Programas do Windows como `at9tool` |

Todos os programas incluídos funcionam em processadores Apple e Intel. Em processadores Apple, o Wine e alguns emuladores precisam do Rosetta, que se instala com `softwareupdate --install-rosetta`.

## FreeBSD

O PS Multi Tools para FreeBSD é o programa para Linux. Funciona na camada de compatibilidade Linux.

1. Transfira a versão para Linux e extraia o ficheiro comprimido.
2. Torne-se root com `su`, ou use `sudo` ou `doas`, e execute `./Installers/FreeBSD_Installer.sh`. O script ativa a camada de compatibilidade Linux e instala os pacotes necessários. Os pacotes que já tem não são alterados.
3. Inicie `./PSMultiTools` com o seu utilizador normal ou use a entrada no menu de aplicações.

Para caracteres japoneses, coreanos ou chineses, instale `noto-jp`, `noto-kr`, `noto-sc` ou `noto-tc`.

Se o `pkg` perguntar por uma versão mais recente do FreeBSD, responda `n` e atualize primeiro o sistema com `freebsd-update`. Os pacotes da versão mais recente podem não iniciar na sua.

Estas funções não estão disponíveis no FreeBSD, porque a respetiva camada Linux não tem acesso ao hardware ou não tem uma biblioteca necessária. As páginas indicam isso:

- Unidade da PSX
- Adaptador de cartão de memória da PS3. Os ficheiros de imagem de cartões de memória funcionam
- PPPwn
- Assinar programas da PS5
- Páginas web e vídeos dentro do programa. As páginas web abrem no seu browser

## Android

1. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no seu dispositivo e transfira o ficheiro cujo nome termina em `android.apk`.
2. Abra o ficheiro. O Android pergunta se o browser pode instalar aplicações. Permita.
3. Inicie o **PS Multi Tools**.

O PS Multi Tools no seu computador também pode [instalar a aplicação](Tools-for-all-consoles.md#aplicação-para-telemóvel-e-tablet) com um cabo. Sem cabo, mostra um código QR que pode digitalizar em vez do passo 1.

A aplicação pede uma permissão quando uma ferramenta precisa dela pela primeira vez:

| Permissão | Necessário para |
| --- | --- |
| Dispositivos próximos, a partir do Android 17 | Tudo o que se liga a uma consola na sua rede |
| Notificações, a partir do Android 13 | Progresso de envios e transferências enquanto usa outra aplicação |
| Ficheiros, só do Android 8 ao 10 | Guardar ficheiros na pasta `Download/PS Multi Tools` |
| Acesso a uma unidade USB, para cada unidade | O Gravador de unidades USB |

[Android](Android.md) descreve a aplicação e lista as respetivas ferramentas.

## iPhone e iPad

A aplicação não está na App Store e o respetivo ficheiro não tem assinatura. O iOS só inicia aplicações assinadas, por isso tem de ser o utilizador a assinar a aplicação: um programa no seu computador faz isso com a sua conta Apple e instala a aplicação. Chama-se a isto sideloading. Basta uma conta Apple gratuita.

### Instalar com o PS Multi Tools

O próprio PS Multi Tools para Windows, macOS e Linux assina e instala a aplicação. Precisa de um cabo USB.

1. No Windows, instale a aplicação gratuita [Dispositivos Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) (Apple Devices) através da Microsoft Store e abra-a uma vez. No Linux, instale o pacote `usbmuxd`. No Mac, não é preciso instalar nada.
2. Inicie o PS Multi Tools e prima **Instalar a aplicação** na página inicial.
3. Ligue o dispositivo com o cabo e desbloqueie-o. O dispositivo aparece na lista.
4. Prima **Instalar**. Quando o dispositivo perguntar se pode confiar no computador, toque em **Confiar** e introduza o código do dispositivo.
5. Introduza a sua conta Apple e a respetiva palavra-passe. Depois, introduza o código que a Apple envia para os seus outros dispositivos ou por mensagem de texto.
6. Continue com o [primeiro arranque](#primeiro-arranque). A página também mostra estes passos depois da instalação.

O programa transfere a versão mais recente do GitHub e verifica o respetivo valor SHA-256. Obtém da Apple um certificado, um ID de aplicação e um perfil, assina a aplicação com eles e copia-a para o dispositivo. Da próxima vez, basta premir **Instalar novamente**.

Só a Apple verifica a sua palavra-passe, e o programa nunca a guarda. Se não quiser usar a sua própria conta para isto, crie uma segunda. Não tem de ser a conta do dispositivo. [Aplicação para telemóvel e tablet](Tools-for-all-consoles.md#aplicação-para-telemóvel-e-tablet) mostra quem recebe que dados.

### Instalar com outro programa

Estes programas também instalam a aplicação. O AltStore e o SideStore podem renová-la sem o cabo:

| Programa | Computador | Como a aplicação se mantém válida |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Tem de instalar a aplicação novamente de 7 em 7 dias. O Sideloadly pode fazê-lo por si quando o dispositivo está ligado ou na mesma rede Wi-Fi |
| [AltStore Classic](https://altstore.io) | Windows, macOS | O AltStore no dispositivo renova a aplicação. O seu computador tem de estar ligado e na mesma rede Wi-Fi |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | O SideStore no dispositivo renova a aplicação. Só precisa do computador para a primeira instalação |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Para programadores. Compila a aplicação a partir do código-fonte, veja [Compilação](Building.md#aplicação-para-ios) |

Estes programas são de outros programadores, por isso transfira-os apenas das páginas indicadas nos links. Também pedem a sua conta Apple e a respetiva palavra-passe.

### Instalar com o Sideloadly

1. No Windows, instale o iTunes e o iCloud a partir do site da Apple. As versões da Microsoft Store não funcionam. A página de transferência do Sideloadly tem os links para as versões certas.
2. Instale o [Sideloadly](https://sideloadly.io) e inicie-o.
3. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no computador e transfira o ficheiro cujo nome termina em `ios.ipa`.
4. Ligue o dispositivo com o cabo, desbloqueie-o e toque em **Confiar**.
5. Arraste o ficheiro para a janela do Sideloadly, introduza a sua conta Apple e prima **Start**. Introduza o código que a Apple lhe enviar.
6. Continue com o [primeiro arranque](#primeiro-arranque).

### Instalar com o AltStore

1. Instale o AltServer no computador e o AltStore no dispositivo. O site do AltStore mostra todos os passos para [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) e [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Use o AltStore Classic. O AltStore PAL só instala aplicações que a Apple verificou.
2. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no dispositivo e transfira o ficheiro cujo nome termina em `ios.ipa`.
3. Abra o AltStore, vá a **My Apps**, prima **+** e escolha o ficheiro. O AltServer tem de estar em execução no computador.
4. Continue com o [primeiro arranque](#primeiro-arranque).

O AltStore precisa do iOS 17.4 ou mais recente.

### Instalar com o SideStore

1. Instale o SideStore com o programa iloader no computador. O site do SideStore mostra [todos os passos](https://docs.sidestore.io/docs/installation/prerequisites) para Windows, macOS e Linux.
2. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no dispositivo e transfira o ficheiro cujo nome termina em `ios.ipa`.
3. Ative a VPN da configuração do SideStore. Esta só leva de volta ao seu próprio dispositivo e não usa nenhum servidor.
4. Abra o SideStore, vá a **My Apps**, prima **+** e escolha o ficheiro.
5. Continue com o [primeiro arranque](#primeiro-arranque).

O SideStore ainda é uma versão beta. No Linux, o [iloader](https://iloader.app) também pode instalar o ficheiro diretamente. Nesse caso, tem de repetir este passo de 7 em 7 dias.

### Primeiro arranque

1. No dispositivo, abra **Definições > Geral > Gestão de dispositivos e VPN**, toque na sua conta Apple e depois em **Confiar**. A partir do iOS 18, o dispositivo reinicia para este efeito: confirme com **Permitir e reiniciar**.
2. Abra **Definições > Privacidade e segurança > Modo de programação**, ative-o e reinicie o dispositivo. Depois do reinício, confirme a pergunta e introduza o código do dispositivo. O iOS avisa que isto reduz a segurança do dispositivo. Sem o modo de programação, não inicia nenhuma aplicação instalada por sideloading.
3. Inicie o **PS Multi Tools**. Quando se liga a uma consola pela primeira vez, o iOS pergunta se a aplicação pode encontrar dispositivos na sua rede local. Permita. Caso contrário, não é possível aceder a nenhuma consola.

Os passos 1 e 2 só são necessários uma vez. O AltStore e o SideStore pedem esses passos durante a sua própria instalação.

| Permissão | Necessário para |
| --- | --- |
| Rede local | Tudo o que se liga a uma consola |
| Notificações | Mensagens sobre as suas tarefas enquanto usa outra aplicação |
| Fotografias, só para adicionar | Guardar as capturas de ecrã e os vídeos de uma consola na sua fototeca |

### Renovar ou atualizar a aplicação

- Depois de 7 dias, o iOS deixa de iniciar a aplicação e indica que já não está disponível. Instale o ficheiro novamente com o mesmo programa e a mesma conta Apple.
- O AltStore e o SideStore renovam a aplicação em segundo plano. Se isso não funcionar, abra-os e prima **Refresh All**.
- A aplicação avisa quando há uma nova versão. Prima **Transferir** na página **Acerca de** e instale o novo ficheiro da mesma forma que o primeiro.

Não elimine a aplicação antes de a renovar ou atualizar. Assim, as suas definições e os seus ficheiros são mantidos.

### Limites de uma conta Apple gratuita

[A Apple define estes limites](https://developer.apple.com/help/account/basics/about-your-developer-account) para o conjunto das aplicações instaladas por sideloading:

| Limite | Significado |
| --- | --- |
| 7 dias | A aplicação funciona durante 7 dias. Depois, tem de a renovar |
| 3 aplicações num dispositivo | O AltStore e o SideStore também contam |
| 10 IDs de aplicação em 7 dias | Cada aplicação instalada por sideloading precisa de pelo menos um. O PS Multi Tools precisa de um |
| 3 dispositivos em 7 dias | Pode instalar aplicações num máximo de três dispositivos |

Com uma inscrição paga no [Apple Developer Program](https://developer.apple.com/programs/), a aplicação funciona durante um ano, no máximo.

[iPhone e iPad](iOS.md) descreve a aplicação e lista as respetivas ferramentas.

## Emuladores

A versão também inclui um ficheiro comprimido com emuladores para o seu sistema, por exemplo `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Só precisa dele para jogar backups no computador.

| Sistema | Emuladores | O que fazer |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Extraia o ficheiro comprimido para a pasta do PS Multi Tools. A pasta `Emulators` fica então ao lado de `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Extraia o ficheiro comprimido para a pasta do PS Multi Tools. A pasta `Emulators` fica então ao lado de `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Mova os emuladores para a pasta Aplicações (`Applications`) |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Mova os emuladores para a pasta Aplicações (`Applications`) |

Para jogos de PS1 no Linux e no macOS, tem de instalar o [DuckStation](https://www.duckstation.org) manualmente. A respetiva licença não permite que outros o distribuam. A página **Emuladores** mostra que emuladores foram encontrados. Também usa emuladores que já tenha instalado. No FreeBSD, instale-os com `pkg`.

## Atualização

O programa procura uma nova versão no arranque. Pode desativar esta procura nas definições.

1. Abra **Acerca de** e prima **Procurar atualizações**.
2. Prima **Instalar e reiniciar**. O programa transfere o pacote, verifica o valor SHA-256, substitui os ficheiros do programa e inicia novamente. As suas definições e os seus próprios ficheiros em `Tools` são mantidos.

Se não for possível substituir um ficheiro, a versão antiga permanece completa e indica o motivo depois do reinício.

As versões anteriores à 17 usam a sua própria função de atualização. Esta transfere a versão 17 e, no primeiro arranque, remove cerca de 300 ficheiros da versão antiga.

A aplicação para Android também avisa quando há uma nova versão. Prima **Transferir** na página **Acerca de** e abra o ficheiro transferido. As suas definições são mantidas.

A aplicação para iPhone e iPad também avisa quando há uma nova versão. [Instale-a por cima da antiga](#renovar-ou-atualizar-a-aplicação).

## Onde o programa guarda os ficheiros

| | Windows | Linux e FreeBSD | macOS |
| --- | --- | --- | --- |
| Definições e registos | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Capas e ficheiros temporários | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

As definições da versão 16 (`psmt-config.ini`) são importadas no primeiro arranque.

Depois de uma instalação num iPhone ou iPad, a pasta com as definições também tem o ficheiro `apple.dat`. Este contém os dados da sua sessão e a chave da assinatura, mas não a sua palavra-passe. Só o seu próprio utilizador o pode ler. **Terminar sessão** na página **Aplicação para telemóvel e tablet** remove os dados da sessão.

No Android, as definições, as capas e os ficheiros temporários ficam dentro da aplicação. Os ficheiros que as ferramentas criam ficam em `Download/PS Multi Tools`. Pode escolher outra pasta nas definições.

No iPhone e no iPad, as definições, as capas e os ficheiros temporários também ficam dentro da aplicação. Os ficheiros que as ferramentas criam ficam na aplicação Ficheiros, em **No meu iPhone > PS Multi Tools** ou **No meu iPad > PS Multi Tools**. Pode escolher outra pasta nas definições.

## Remover o programa

Elimine a pasta do programa e as duas pastas da tabela acima. No Linux, elimine também `~/.local/share/applications/ps-multi-tools.desktop`.
Se abria ficheiros `.pkg` com o PS Multi Tools, desative primeiro essa opção nas definições.

No Android, desinstale a aplicação como qualquer outra. Os ficheiros em `Download/PS Multi Tools` são mantidos.

No iPhone e no iPad, elimine a aplicação como qualquer outra. O iOS também elimina a respetiva pasta na aplicação Ficheiros, por isso mova primeiro para outro lugar os ficheiros que quer manter.
