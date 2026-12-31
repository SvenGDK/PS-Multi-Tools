<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Configurações

As alterações são aplicadas e salvas imediatamente.

## Aparência e sistema

| Configuração | Efeito |
| --- | --- |
| Idioma | 18 idiomas. “Idioma do sistema” segue o idioma do seu computador. A alteração é aplicada imediatamente, e as tarefas em execução continuam |
| Tema | Meia-noite, Grafite, Azul profundo ou Claro |
| Usar o tema claro quando o sistema estiver no modo claro | Segue o modo claro e o modo escuro do sistema |
| Abrir arquivos .pkg com o PS Multi Tools | Um clique duplo em um pacote mostra o conteúdo dele. Só no Windows e no Linux, para o usuário atual |

## Endereços dos consoles

Todas as ferramentas que se conectam a um console usam esses endereços. Você encontra o endereço IP nas configurações de rede do console.

| Campo | Padrão |
| --- | --- |
| Porta FTP | 21 para o PS3, 2121 para PS4 e PS5 |
| Porta de payloads | 9090 para o PS4, 9021 para o PS5 |
| Usuário e senha FTP | `anonymous` |

[Conectar um console](Connect-a-console.md) mostra os serviços de que o console precisa.

## Downloads

| Configuração | Efeito |
| --- | --- |
| Pasta de downloads | Onde os arquivos são salvos. “Redefinir” volta para a pasta Downloads do sistema |
| Servidor de downloads | Endereço próprio do servidor para firmwares antigos e arquivos sem página oficial. Deixe vazio para usar o servidor desta versão do programa |
| Procurar novas versões do PS Multi Tools ao iniciar | Mostra uma mensagem quando há uma nova versão disponível. Nada é instalado sem a sua confirmação |

## Bibliotecas

| Configuração | Efeito |
| --- | --- |
| Reproduzir a música do jogo selecionado | Inicia a música do jogo quando você seleciona um item |
| Baixar da internet as capas que faltam | As capas vêm do [repositório de capas](https://github.com/SvenGDK/PSMT-Covers) e ficam guardadas no cache |
| Volume | Para a música dos jogos e arquivos de som |
| Carregar ícones, carregar planos de fundo | Desative essas opções quando uma biblioteca de PS5 estiver em uma unidade ou conexão lenta. Há um par para os backups neste computador e um para o console |
| Verificar quais arquivos um backup contém | Marca backups de PS5 em que faltam arquivos |
| Pastas lidas ao mesmo tempo | Um número maior é mais rápido em um SSD e mais lento em um disco rígido |
| Procurar em usb2 a usb7, ext0, ext1 | Lugares no console onde a biblioteca procura backups |

## Espaço de armazenamento

“Excluir arquivos temporários” remove as capas e outros dados que o programa pode baixar novamente. “Abrir pasta de configurações” abre a pasta com `settings.json` e os logs.
