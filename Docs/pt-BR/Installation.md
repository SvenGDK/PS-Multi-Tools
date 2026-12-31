<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Instalação

O PS Multi Tools funciona em Windows, Linux, macOS e FreeBSD e também como aplicativo para Android, iPhone e iPad. O runtime do .NET faz parte do programa, por isso você não precisa instalá-lo.

| Sistema | Requisitos |
| --- | --- |
| Windows | Windows 10 ou 11 de 64 bits |
| Linux | PC de 64 bits (x86-64) com interface gráfica, distribuição de 2019 ou mais recente (glibc 2.28) |
| macOS | macOS 14 ou mais recente, Apple Silicon ou Intel |
| FreeBSD | FreeBSD 14 ou mais recente com a camada de compatibilidade Linux |
| Android | Celular, dobrável ou tablet com Android 8 ou mais recente |
| iPhone e iPad | iOS 17, iPadOS 17 ou mais recente, uma Conta Apple e um computador para a primeira instalação |

## Windows

1. Baixe a versão mais recente para Windows na [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Extraia o arquivo compactado em uma pasta onde você possa gravar arquivos, por exemplo `C:\PS Multi Tools`. Não use `C:\Program Files`, porque as atualizações precisam de permissão de gravação.
3. Inicie `PSMultiTools.exe`.

Algumas ferramentas precisam de um driver. A página da ferramenta avisa quando ele falta:

| Driver | Necessário para |
| --- | --- |
| Adaptador de cartão de memória (a página **Cartões de memória** instala o driver) | Cartões de memória de PS2 reais |
| [Npcap](https://npcap.com/#download) | PPPwn |
| Driver NBD (a página **Projetos** do PSX instala o driver) | Disco rígido do PSX pela rede |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Mostrar uma partição do PSX como unidade |

Alguns programas externos precisam de um runtime do C++ da Microsoft. A maioria dos computadores já tem o primeiro:

| Runtime | Necessário para |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Disco rígido do PSX pela rede |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Descriptografar conteúdo do PS Vita |

## Linux

1. Baixe a versão mais recente para Linux e extraia o arquivo compactado, por exemplo em `~/PS Multi Tools`.
2. Execute uma vez o instalador da sua distribuição. Ele instala os pacotes de que o programa precisa e adiciona um item ao menu de aplicativos:

| Distribuição | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Inicie `./PSMultiTools` ou use o item no menu de aplicativos.

Os scripts têm duas opções. `--minimal` instala só o que o programa precisa para iniciar. `--dry-run` mostra os comandos e não altera nada.
Se o seu sistema não tem `sudo`, torne-se root com `su` e execute o script. O programa continua pertencendo ao usuário dono da pasta dele.

Se você prefere instalar os pacotes por conta própria, estes são os grupos:

| Finalidade | Debian e Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Iniciar o programa | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Som e vídeo | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Páginas da web dentro do programa | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Gravar discos | xorriso | xorriso | libisoburn |
| Adaptador de cartão de memória do PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Descriptografar conteúdo do PS Vita | libcurl4 | libcurl | curl |
| Unidade do PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Imagens de disco como unidades | udisks2 | udisks2 | udisks2 |
| Emuladores do arquivo compactado da versão | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Caracteres japoneses, coreanos e chineses | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Programas do Windows | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Tudo é opcional, exceto a primeira linha. Sem um pacote, falta só a função indicada.

O programa em si inicia em distribuições a partir de 2019. Dois programas externos precisam de uma mais nova:

| Função | Distribuições mais antigas compatíveis |
| --- | --- |
| Instalar jogos na unidade do PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Assinar programas do PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

Se você usa programas do Windows, como `at9tool`, com o Wine, execute `./Installers/WineVCRuntimes.sh` uma vez, sem sudo. O script instala os runtimes do C++ de que esses programas precisam.

## macOS

1. Baixe a versão para o seu Mac: `osx-arm64` para Apple Silicon, `osx-x64` para Intel.
2. Extraia o arquivo compactado e mova `PSMultiTools.app` para a pasta Aplicativos (`Applications`). Atualizações e arquivos próprios só funcionam lá.
3. Inicie o programa. Ele não tem um certificado pago da Apple, por isso o macOS diz que não conseguiu verificá-lo. Pressione **OK**.
4. Abra **Ajustes do Sistema > Privacidade e Segurança**, role para baixo e pressione **Abrir Mesmo Assim**. Isso só é necessário uma vez.
5. O macOS pergunta se o programa pode encontrar dispositivos na rede local. Permita. Caso contrário, não é possível acessar nenhum console.

Em vez dos passos 3 e 4, você pode remover a marca de download no terminal:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Algumas funções usam pacotes do [Homebrew](https://brew.sh):

| Pacote do Homebrew | Necessário para |
| --- | --- |
| `brew install libusb libusb-compat` | Adaptador de cartão de memória do PS3 |
| `brew install openssl@3` | Descriptografar programas do PSP |
| `brew install --cask macfuse` | Mostrar uma partição do PSX como pasta |
| `brew install --cask wine-stable` | Programas do Windows como `at9tool` |

Todos os programas incluídos funcionam em processadores Apple e Intel. Em processadores Apple, o Wine e alguns emuladores precisam do Rosetta, que você instala com `softwareupdate --install-rosetta`.

## FreeBSD

O PS Multi Tools para FreeBSD é o programa para Linux. Ele funciona na camada de compatibilidade Linux.

1. Baixe a versão para Linux e extraia o arquivo compactado.
2. Torne-se root com `su`, ou use `sudo` ou `doas`, e execute `./Installers/FreeBSD_Installer.sh`. O script ativa a camada de compatibilidade Linux e instala os pacotes necessários. Os pacotes que você já tem não são alterados.
3. Inicie `./PSMultiTools` com o seu usuário normal ou use o item no menu de aplicativos.

Para caracteres japoneses, coreanos ou chineses, instale `noto-jp`, `noto-kr`, `noto-sc` ou `noto-tc`.

Se o `pkg` perguntar sobre uma versão mais nova do FreeBSD, responda `n` e primeiro atualize o sistema com `freebsd-update`. Os pacotes da versão mais nova podem não iniciar na sua.

Estas funções não estão disponíveis no FreeBSD, porque a camada Linux dele não tem acesso ao hardware ou não tem uma biblioteca necessária. As páginas informam isso:

- Unidade do PSX
- Adaptador de cartão de memória do PS3. Arquivos de imagem de cartões de memória funcionam
- PPPwn
- Assinar programas do PS5
- Páginas da web e vídeos dentro do programa. As páginas da web são abertas no seu navegador

## Android

1. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no seu dispositivo e baixe o arquivo com o nome terminado em `android.apk`.
2. Abra o arquivo. O Android pergunta se o navegador pode instalar aplicativos. Permita.
3. Inicie o **PS Multi Tools**.

O PS Multi Tools no seu computador também pode [instalar o aplicativo](Tools-for-all-consoles.md#aplicativo-para-celular-e-tablet) com um cabo. Sem cabo, ele mostra um código QR que você pode escanear em vez do passo 1.

O aplicativo pede uma permissão quando uma ferramenta precisa dela pela primeira vez:

| Permissão | Necessário para |
| --- | --- |
| Dispositivos por perto, a partir do Android 17 | Tudo o que se conecta a um console na sua rede |
| Notificações, a partir do Android 13 | Progresso de transferências e downloads enquanto você usa outro aplicativo |
| Arquivos, só do Android 8 ao 10 | Salvar arquivos na pasta `Download/PS Multi Tools` |
| Acesso a uma unidade USB, para cada unidade | O Gravador de unidades USB |

[Android](Android.md) descreve o aplicativo e lista as ferramentas dele.

## iPhone e iPad

O aplicativo não está na App Store, e o arquivo dele não tem assinatura. O iOS só inicia aplicativos assinados, por isso você mesmo assina o aplicativo: um programa no seu computador faz isso com a sua Conta Apple e instala o aplicativo. Isso se chama sideloading. Uma Conta Apple gratuita é suficiente.

### Instalar com o PS Multi Tools

O próprio PS Multi Tools para Windows, macOS e Linux assina e instala o aplicativo. Você precisa de um cabo USB.

1. No Windows, instale o aplicativo gratuito [Dispositivos Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) (Apple Devices) pela Microsoft Store e abra-o uma vez. No Linux, instale o pacote `usbmuxd`. No Mac, não é preciso instalar nada.
2. Inicie o PS Multi Tools e pressione **Instalar o aplicativo** na página inicial.
3. Conecte o dispositivo com o cabo e desbloqueie-o. Ele aparece na lista.
4. Pressione **Instalar**. Quando o dispositivo perguntar se pode confiar no computador, toque em **Confiar** e digite o código do dispositivo.
5. Digite a sua Conta Apple e a senha dela. Depois, digite o código que a Apple envia para os seus outros dispositivos ou por mensagem de texto.
6. Continue com a [primeira inicialização](#primeira-inicialização). A página também mostra esses passos depois da instalação.

O programa baixa a versão mais recente do GitHub e verifica o valor SHA-256 dela. Ele obtém da Apple um certificado, um ID de aplicativo e um perfil, assina o aplicativo com eles e o copia para o dispositivo. Da próxima vez, basta pressionar **Instalar novamente**.

Só a Apple verifica a sua senha, e o programa nunca a salva. Se você não quiser usar a sua própria conta para isso, crie uma segunda. Ela não precisa ser a conta do dispositivo. [Aplicativo para celular e tablet](Tools-for-all-consoles.md#aplicativo-para-celular-e-tablet) mostra quem recebe quais dados.

### Instalar com outro programa

Estes programas também instalam o aplicativo. O AltStore e o SideStore podem renová-lo sem o cabo:

| Programa | Computador | Como o aplicativo continua válido |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Você instala o aplicativo novamente a cada 7 dias. O Sideloadly pode fazer isso por você quando o dispositivo está conectado ou na mesma rede Wi-Fi |
| [AltStore Classic](https://altstore.io) | Windows, macOS | O AltStore no dispositivo renova o aplicativo. O seu computador precisa estar ligado e na mesma rede Wi-Fi |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | O SideStore no dispositivo renova o aplicativo. Você só precisa do computador para a primeira instalação |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Para desenvolvedores. Compila o aplicativo a partir do código-fonte, veja [Compilação](Building.md#aplicativo-para-ios) |

Esses programas são de outros desenvolvedores, por isso baixe-os só das páginas indicadas nos links. Eles também pedem a sua Conta Apple e a senha dela.

### Instalar com o Sideloadly

1. No Windows, instale o iTunes e o iCloud baixados do site da Apple. As versões da Microsoft Store não funcionam. A página de download do Sideloadly tem os links para as versões certas.
2. Instale o [Sideloadly](https://sideloadly.io) e inicie-o.
3. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no computador e baixe o arquivo com o nome terminado em `ios.ipa`.
4. Conecte o dispositivo com o cabo, desbloqueie-o e toque em **Confiar**.
5. Arraste o arquivo para a janela do Sideloadly, digite a sua Conta Apple e pressione **Start**. Digite o código que a Apple enviar para você.
6. Continue com a [primeira inicialização](#primeira-inicialização).

### Instalar com o AltStore

1. Instale o AltServer no computador e o AltStore no dispositivo. O site do AltStore mostra todos os passos para [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) e [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Use o AltStore Classic. O AltStore PAL só instala aplicativos que a Apple verificou.
2. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no dispositivo e baixe o arquivo com o nome terminado em `ios.ipa`.
3. Abra o AltStore, vá para **My Apps**, pressione **+** e escolha o arquivo. O AltServer precisa estar em execução no computador.
4. Continue com a [primeira inicialização](#primeira-inicialização).

O AltStore precisa do iOS 17.4 ou mais recente.

### Instalar com o SideStore

1. Instale o SideStore com o programa iloader no computador. O site do SideStore mostra [todos os passos](https://docs.sidestore.io/docs/installation/prerequisites) para Windows, macOS e Linux.
2. Abra a [página de versões](https://github.com/SvenGDK/PS-Multi-Tools/releases) no dispositivo e baixe o arquivo com o nome terminado em `ios.ipa`.
3. Ative a VPN da configuração do SideStore. Ela só leva de volta ao seu próprio dispositivo e não usa nenhum servidor.
4. Abra o SideStore, vá para **My Apps**, pressione **+** e escolha o arquivo.
5. Continue com a [primeira inicialização](#primeira-inicialização).

O SideStore ainda é uma versão beta. No Linux, o [iloader](https://iloader.app) também pode instalar o arquivo diretamente. Nesse caso, você repete isso a cada 7 dias.

### Primeira inicialização

1. No dispositivo, abra **Ajustes > Geral > Gestão de VPN e Dispositivo**, toque na sua Conta Apple e depois em **Confiar**. A partir do iOS 18, o dispositivo é reiniciado para isso: confirme com **Permitir e Reiniciar**.
2. Abra **Ajustes > Privacidade e Segurança > Modo de Desenvolvimento**, ative-o e reinicie o dispositivo. Depois da reinicialização, confirme a pergunta e digite o código do dispositivo. O iOS informa que isso reduz a segurança do dispositivo. Sem o Modo de Desenvolvimento, ele não inicia nenhum aplicativo instalado por sideloading.
3. Inicie o **PS Multi Tools**. Quando você se conecta a um console pela primeira vez, o iOS pergunta se o aplicativo pode encontrar dispositivos na sua rede local. Permita. Caso contrário, não é possível acessar nenhum console.

Os passos 1 e 2 só são necessários uma vez. O AltStore e o SideStore os pedem durante a própria instalação.

| Permissão | Necessário para |
| --- | --- |
| Rede local | Tudo o que se conecta a um console |
| Notificações | Mensagens sobre as suas tarefas enquanto você usa outro aplicativo |
| Fotos, só para adicionar | Salvar as capturas de tela e os vídeos de um console na sua fototeca |

### Renovar ou atualizar o aplicativo

- Depois de 7 dias, o iOS não inicia mais o aplicativo e diz que ele não está mais disponível. Instale o arquivo novamente com o mesmo programa e a mesma Conta Apple.
- O AltStore e o SideStore renovam o aplicativo em segundo plano. Se isso não funcionar, abra-os e pressione **Refresh All**.
- O aplicativo avisa quando há uma nova versão. Pressione **Baixar** na página **Sobre** e instale o novo arquivo da mesma forma que o primeiro.

Não exclua o aplicativo antes de renová-lo ou atualizá-lo. Assim, as suas configurações e os seus arquivos são mantidos.

### Limites de uma Conta Apple gratuita

[A Apple define estes limites](https://developer.apple.com/help/account/basics/about-your-developer-account) para o conjunto dos aplicativos instalados por sideloading:

| Limite | Significado |
| --- | --- |
| 7 dias | O aplicativo funciona por 7 dias. Depois, você o renova |
| 3 aplicativos em um dispositivo | O AltStore e o SideStore também contam |
| 10 IDs de aplicativo em 7 dias | Cada aplicativo instalado por sideloading precisa de pelo menos um. O PS Multi Tools precisa de um |
| 3 dispositivos em 7 dias | Você pode instalar aplicativos em até três dispositivos |

Com uma inscrição paga no [Apple Developer Program](https://developer.apple.com/programs/), o aplicativo funciona por até um ano.

[iPhone e iPad](iOS.md) descreve o aplicativo e lista as ferramentas dele.

## Emuladores

A versão também inclui um arquivo compactado com emuladores para o seu sistema, por exemplo `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Você só precisa dele para jogar backups no computador.

| Sistema | Emuladores | O que fazer |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Extraia o arquivo compactado na pasta do PS Multi Tools. A pasta `Emulators` fica então ao lado de `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Extraia o arquivo compactado na pasta do PS Multi Tools. A pasta `Emulators` fica então ao lado de `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Mova os emuladores para a pasta Aplicativos (`Applications`) |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Mova os emuladores para a pasta Aplicativos (`Applications`) |

Para jogos de PS1 no Linux e no macOS, instale você mesmo o [DuckStation](https://www.duckstation.org). A licença dele não permite que outros o distribuam. A página **Emuladores** mostra quais emuladores foram encontrados. Ela também usa emuladores que você mesmo instalou. No FreeBSD, instale-os com `pkg`.

## Atualização

O programa procura uma nova versão ao iniciar. Você pode desativar isso nas configurações.

1. Abra **Sobre** e pressione **Procurar atualizações**.
2. Pressione **Instalar e reiniciar**. O programa baixa o pacote, verifica o valor SHA-256, substitui os próprios arquivos e inicia novamente. As suas configurações e os seus próprios arquivos em `Tools` são mantidos.

Se não for possível substituir um arquivo, a versão antiga permanece completa e informa o motivo depois de reiniciar.

As versões anteriores à 17 usam a própria função de atualização. Ela baixa a versão 17 e, na primeira inicialização, remove cerca de 300 arquivos da versão antiga.

O aplicativo para Android também avisa quando há uma nova versão. Pressione **Baixar** na página **Sobre** e abra o arquivo baixado. As suas configurações são mantidas.

O aplicativo para iPhone e iPad também avisa quando há uma nova versão. Você a [instala por cima da antiga](#renovar-ou-atualizar-o-aplicativo).

## Onde o programa guarda os arquivos

| | Windows | Linux e FreeBSD | macOS |
| --- | --- | --- | --- |
| Configurações e logs | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Capas e arquivos temporários | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

As configurações da versão 16 (`psmt-config.ini`) são transferidas na primeira inicialização.

Depois de uma instalação em um iPhone ou iPad, a pasta com as configurações também contém o arquivo `apple.dat`. Nele estão os dados da sua sessão e a chave da assinatura, mas não a sua senha. Só o seu próprio usuário pode lê-lo. **Finalizar sessão** na página **Aplicativo para celular e tablet** remove os dados da sessão.

No Android, as configurações, as capas e os arquivos temporários ficam dentro do aplicativo. Os arquivos que as ferramentas criam ficam em `Download/PS Multi Tools`. Você pode escolher outra pasta nas configurações.

No iPhone e no iPad, as configurações, as capas e os arquivos temporários também ficam dentro do aplicativo. Os arquivos que as ferramentas criam ficam no aplicativo Arquivos, em **No Meu iPhone > PS Multi Tools** ou **No Meu iPad > PS Multi Tools**. Você pode escolher outra pasta nas configurações.

## Remover o programa

Exclua a pasta do programa e as duas pastas da tabela acima. No Linux, exclua também `~/.local/share/applications/ps-multi-tools.desktop`.
Se você abria arquivos `.pkg` com o PS Multi Tools, primeiro desative isso nas configurações.

No Android, desinstale o aplicativo como qualquer outro. Os arquivos em `Download/PS Multi Tools` são mantidos.

No iPhone e no iPad, exclua o aplicativo como qualquer outro. O iOS também exclui a pasta dele no aplicativo Arquivos. Por isso, primeiro mova para outro lugar os arquivos que você quer manter.
