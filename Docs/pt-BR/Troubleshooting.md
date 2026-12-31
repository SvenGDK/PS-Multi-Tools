<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Solução de problemas

## O programa não inicia

| Sistema | O que fazer |
| --- | --- |
| Windows | Primeiro extraia todo o arquivo compactado. Não inicie o programa de dentro dele. |
| Linux | Execute o instalador da sua distribuição, veja [Instalação](Installation.md). Inicie o programa em um terminal para ver a mensagem. `Couldn't find a valid ICU package` significa que falta o pacote `libicu`. |
| macOS | “PSMultiTools.app Não Foi Aberto”: pressione **OK** e depois **Abrir Mesmo Assim** em **Ajustes do Sistema > Privacidade e Segurança**. “PSMultiTools.app está danificado” aparece quando arquivos foram adicionados ao programa antes da primeira inicialização. Remova a marca de download com `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Verifique com `kldstat` se o módulo `linux64.ko` está carregado. `service linux start` carrega o módulo. |
| Android | O aplicativo precisa do Android 8 ou mais recente. “Como o pacote tem um conflito com um pacote já existente, o app não foi instalado” significa que o dispositivo tem uma versão com outra assinatura, por exemplo a sua própria compilação. Primeiro desinstale essa versão. |
| iPhone e iPad | “Desenvolvedor Não Confiável”: confie na sua Conta Apple em **Ajustes > Geral > Gestão de VPN e Dispositivo**. “Modo de Desenvolvimento Exigido”: ative-o em **Ajustes > Privacidade e Segurança**. “Não foi Possível Verificar o App”: conecte o dispositivo à internet e tente novamente. “PS Multi Tools” Não Está Mais Disponível: os 7 dias da sua assinatura terminaram, [renove o aplicativo](Installation.md#renovar-ou-atualizar-o-aplicativo). |

## Não é possível instalar o aplicativo em um iPhone ou iPad

| Problema | O que fazer |
| --- | --- |
| O computador não encontra o dispositivo | Desbloqueie o dispositivo e toque em **Confiar**. Experimente outro cabo. No Windows, o PS Multi Tools precisa do aplicativo Dispositivos Apple (Apple Devices) da Microsoft Store. Abra-o uma vez. Já o Sideloadly precisa do iTunes e do iCloud baixados do site da Apple. |
| “This device has reached the maximum number of installed apps using a free developer profile” | Uma Conta Apple gratuita permite três aplicativos instalados por sideloading em um dispositivo. Exclua um dos outros. |
| “Your maximum App ID limit has been reached” | Uma Conta Apple gratuita pode assinar dez aplicativos diferentes em 7 dias. Espere alguns dias ou use outra Conta Apple. |
| “Could not find AltServer” | Inicie o AltServer no computador. O dispositivo precisa estar na mesma rede Wi-Fi ou conectado com um cabo. |
| O início de sessão com a sua Conta Apple falha | Verifique a senha em [account.apple.com](https://account.apple.com). Depois, atualize o PS Multi Tools ou o outro programa. De vez em quando, a Apple muda o processo de início de sessão. |
| “A Apple bloqueou esta conta” | Desbloqueie-a em [iforgot.apple.com](https://iforgot.apple.com) ou use outra conta. A Apple bloqueia contas, por exemplo, depois de senhas incorretas ou de muito tempo sem iniciar a sessão. |
| “Nenhum dos servidores que identificam este computador para a Apple está disponível no momento” | Esses servidores são mantidos por voluntários. Tente novamente mais tarde ou use outro programa. |
| A sua conta tem certificados demais | O PS Multi Tools mostra os certificados da sua conta. Escolha um antigo que ele possa substituir. Os aplicativos instalados com esse certificado param de funcionar até serem instalados novamente. |

[Instalação](Installation.md#iphone-e-ipad) descreve todos os passos.

## Não é possível instalar o aplicativo por cabo em um dispositivo Android

| Problema | O que fazer |
| --- | --- |
| O computador não encontra o dispositivo | Ative **Depuração USB** nas opções do desenvolvedor e use um cabo que também transfira dados. Alguns fabricantes oferecem um driver para Windows no site deles. |
| “Permita a depuração USB no dispositivo” | Desbloqueie o dispositivo e confirme a pergunta. Se ela não aparecer, desconecte o cabo e conecte-o novamente. |
| “O seu usuário não tem permissão para usar este dispositivo” no Linux | Instale o pacote com as regras udev, por exemplo `android-sdk-platform-tools-common` no Debian e no Ubuntu ou `android-udev` no Arch. Depois, conecte o dispositivo novamente. |
| “O dispositivo não permitiu a instalação” | Confirme a pergunta no dispositivo. Em dispositivos da Xiaomi, ative **Instalar via USB** nas opções do desenvolvedor. |

## Uma ferramenta informa que falta um programa ou arquivo

A mensagem mostra o nome do arquivo e da pasta dele. Copie o arquivo para lá ou baixe a versão completa, que contém mais arquivos do que uma atualização.
Alguns programas pertencem à Sony e não fazem parte do PS Multi Tools. Veja [Programas externos](External-programs.md).

Um antivírus pode excluir alguns dos programas, porque eles alteram arquivos executáveis ou unidades. Restaure o arquivo e adicione uma exceção para a pasta do PS Multi Tools.

## Sem som ou vídeo no Linux e no FreeBSD

No Linux, instale o VLC, veja [Instalação](Installation.md). O PS Multi Tools usa as bibliotecas dele. Sem elas, os sons são reproduzidos com `mpv`, `ffplay` ou `cvlc`, se um deles estiver instalado.
No FreeBSD, instale `ffmpeg` ou `mpv`. Nele, não é possível reproduzir vídeos dentro do programa.

## O macOS informa que um programa precisa do Rosetta

O Wine e alguns emuladores são feitos para processadores Intel. Digite `softwareupdate --install-rosetta` no terminal uma vez.

## O macOS inicia o programa de uma pasta temporária

Isso acontece até você mover `PSMultiTools.app` com o Finder. Encerre o programa, mova-o para a pasta Aplicativos (`Applications`) e inicie-o de lá. Caso contrário, as atualizações e os arquivos em `Tools` não funcionam.

## Páginas dentro do programa ficam vazias

Essas páginas precisam do componente web do sistema: WebView2 no Windows (faz parte do Windows 11; para o Windows 10, baixe-o da [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)) e WebKitGTK no Linux. Sem ele, e sempre no FreeBSD, a página mostra um botão que abre o seu navegador.

## Um download falha

- “O arquivo não está mais disponível no servidor”: o projeto removeu o arquivo. Abra a página do projeto com o botão de seta.
- “Esta versão do programa não tem um endereço para o servidor de downloads”: digite um endereço em **Configurações > Downloads** ou use a versão oficial.
- “O checksum do arquivo baixado está incorreto”: a transferência foi danificada. Inicie-a novamente.

## Relatar um problema

1. Abra **Sobre > Arquivos de log**. O arquivo mais recente tem a data de hoje. No aplicativo para Android, você pode salvá-lo ou compartilhá-lo. No aplicativo para iPhone e iPad, você pode compartilhá-lo.
2. Abra **Sobre > Relatar um problema** e descreva os passos, o seu sistema e a versão.
3. Adicione o arquivo de log. Ele contém caminhos dos seus arquivos, por isso remova o que você não quer compartilhar.
