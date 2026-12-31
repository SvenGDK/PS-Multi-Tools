<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Resolução de problemas

## O programa não inicia

| Sistema | O que fazer |
| --- | --- |
| Windows | Extraia primeiro todo o ficheiro comprimido. Não inicie o programa a partir de dentro dele. |
| Linux | Execute o instalador da sua distribuição, veja [Instalação](Installation.md). Inicie o programa num terminal para ver a mensagem. `Couldn't find a valid ICU package` significa que falta o pacote `libicu`. |
| macOS | “Ficheiro ‘PSMultiTools.app’ não aberto”: prima **OK** e depois **Abrir** em **Definições do Sistema > Privacidade e segurança**. “PSMultiTools.app está danificado” aparece quando foram adicionados ficheiros ao programa antes do primeiro arranque. Remova a marca de transferência com `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Verifique com `kldstat` se o módulo `linux64.ko` está carregado. `service linux start` carrega o módulo. |
| Android | A aplicação precisa do Android 8 ou mais recente. “A app não foi instalada porque o pacote entra em conflito com um pacote existente” significa que o dispositivo tem uma versão com outra assinatura, por exemplo a sua própria compilação. Desinstale primeiro essa versão. |
| iPhone e iPad | “Programador não fidedigno”: confie na sua conta Apple em **Definições > Geral > Gestão de dispositivos e VPN**. “Requer modo de programação”: ative-o em **Definições > Privacidade e segurança**. “Não foi possível confirmar a aplicação”: ligue o dispositivo à internet e tente novamente. “PS Multi Tools” já não está disponível: os 7 dias da sua assinatura terminaram, [renove a aplicação](Installation.md#renovar-ou-atualizar-a-aplicação). |

## Não é possível instalar a aplicação num iPhone ou iPad

| Problema | O que fazer |
| --- | --- |
| O computador não encontra o dispositivo | Desbloqueie o dispositivo e toque em **Confiar**. Experimente outro cabo. No Windows, o PS Multi Tools precisa da aplicação Dispositivos Apple (Apple Devices) da Microsoft Store. Abra-a uma vez. Já o Sideloadly precisa do iTunes e do iCloud transferidos do site da Apple. |
| “This device has reached the maximum number of installed apps using a free developer profile” | Uma conta Apple gratuita permite três aplicações instaladas por sideloading num dispositivo. Elimine uma das outras. |
| “Your maximum App ID limit has been reached” | Uma conta Apple gratuita pode assinar dez aplicações diferentes em 7 dias. Espere alguns dias ou use outra conta Apple. |
| “Could not find AltServer” | Inicie o AltServer no computador. O dispositivo tem de estar na mesma rede Wi-Fi ou ligado com um cabo. |
| O início de sessão com a sua conta Apple falha | Verifique a palavra-passe em [account.apple.com](https://account.apple.com). Depois, atualize o PS Multi Tools ou o outro programa. De vez em quando, a Apple altera o processo de início de sessão. |
| “A Apple bloqueou esta conta” | Desbloqueie-a em [iforgot.apple.com](https://iforgot.apple.com) ou use outra conta. A Apple bloqueia contas, por exemplo, depois de palavras-passe incorretas ou de muito tempo sem iniciar sessão. |
| “De momento, nenhum dos servidores que identificam este computador perante a Apple está disponível” | Estes servidores são mantidos por voluntários. Tente novamente mais tarde ou use outro programa. |
| A sua conta tem demasiados certificados | O PS Multi Tools mostra os certificados da sua conta. Escolha um antigo que possa ser substituído. As aplicações instaladas com esse certificado deixam de funcionar até serem instaladas novamente. |

[Instalação](Installation.md#iphone-e-ipad) descreve todos os passos.

## Não é possível instalar a aplicação por cabo num dispositivo Android

| Problema | O que fazer |
| --- | --- |
| O computador não encontra o dispositivo | Ative **Depuração USB** nas opções de programador e use um cabo que também transfira dados. Alguns fabricantes disponibilizam um driver para Windows no respetivo site. |
| “Permita a depuração USB no dispositivo” | Desbloqueie o dispositivo e confirme a pergunta. Se não aparecer, desligue o cabo e volte a ligá-lo. |
| “O seu utilizador não tem permissão para usar este dispositivo” no Linux | Instale o pacote com as regras udev, por exemplo `android-sdk-platform-tools-common` no Debian e no Ubuntu ou `android-udev` no Arch. Depois, ligue novamente o dispositivo. |
| “O dispositivo não permitiu a instalação” | Confirme a pergunta no dispositivo. Em dispositivos da Xiaomi, ative **Instalar via USB** nas opções de programador. |

## Uma ferramenta indica que falta um programa ou ficheiro

A mensagem indica o nome do ficheiro e da respetiva pasta. Copie o ficheiro para lá ou transfira a versão completa, que contém mais ficheiros do que uma atualização.
Alguns programas pertencem à Sony e não fazem parte do PS Multi Tools. Veja [Programas externos](External-programs.md).

Um antivírus pode eliminar alguns dos programas, porque estes alteram ficheiros executáveis ou unidades. Restaure o ficheiro e adicione uma exceção para a pasta do PS Multi Tools.

## Sem som ou vídeo no Linux e no FreeBSD

No Linux, instale o VLC, veja [Instalação](Installation.md). O PS Multi Tools usa as bibliotecas dele. Sem elas, os sons são reproduzidos com `mpv`, `ffplay` ou `cvlc`, se um deles estiver instalado.
No FreeBSD, instale `ffmpeg` ou `mpv`. Neste sistema, não é possível reproduzir vídeos dentro do programa.

## O macOS indica que um programa precisa do Rosetta

O Wine e alguns emuladores são feitos para processadores Intel. Introduza uma vez `softwareupdate --install-rosetta` no terminal.

## O macOS inicia o programa a partir de uma pasta temporária

Isto acontece até mover `PSMultiTools.app` com o Finder. Saia do programa, mova-o para a pasta Aplicações (`Applications`) e inicie-o a partir daí. Caso contrário, as atualizações e os ficheiros em `Tools` não funcionam.

## As páginas dentro do programa ficam vazias

Estas páginas precisam do componente web do sistema: WebView2 no Windows (faz parte do Windows 11; para o Windows 10, transfira-o da [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)) e WebKitGTK no Linux. Sem ele, e sempre no FreeBSD, a página mostra um botão que abre o seu browser.

## Uma transferência falha

- “O ficheiro já não está disponível no servidor”: o projeto removeu o ficheiro. Abra a página do projeto com o botão de seta.
- “Esta versão do programa não tem um endereço para o servidor de transferências”: introduza um endereço em **Definições > Transferências** ou use a versão oficial.
- “O checksum do ficheiro transferido está incorreto”: a transferência ficou danificada. Inicie-a novamente.

## Comunicar um problema

1. Abra **Acerca de > Ficheiros de registo**. O ficheiro mais recente tem a data de hoje. Na aplicação para Android, pode guardá-lo ou partilhá-lo. Na aplicação para iPhone e iPad, pode partilhá-lo.
2. Abra **Acerca de > Comunicar um problema** e descreva os passos, o seu sistema e a versão.
3. Adicione o ficheiro de registo. Este contém caminhos dos seus ficheiros, por isso remova o que não quiser partilhar.
