<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Biblioteca

Adicione uma pasta com pacotes (`.pkg`) ou aplicações extraídas. Os filtros separam jogos, atualizações e expansões.

- O botão grande extrai o pacote ou inicia um jogo extraído com um emulador.
- A página **Detalhes na loja** mostra os dados da PlayStation Store.
- Em **Mais ações**, encontra as informações do pacote, o Editor de PARAM.SFO, as opções para copiar e renomear e as outras funções para o item.
- A música do jogo selecionado é reproduzida, se existir.

## Ferramentas

### Extrator de pacotes de PS4

Extrai os ficheiros de pacotes fake. Um pacote oficial precisa dos 32 caracteres do código de acesso com que foi criado. Sem uma pasta de destino, os ficheiros vão para uma pasta ao lado do pacote.

| Estrutura de pastas | Resultado |
| --- | --- |
| Uma pasta | Os ficheiros como a PS4 os usa, com `sce_sys` dentro. Os emuladores e a biblioteca leem esta pasta |
| Image0 e Sc0 | Ficheiros do programa e ficheiros do sistema em pastas separadas, como a ferramenta da Sony os grava |

### Pacotes PS Classics

Cria um pacote a partir de um jogo seu de PS1, PS2 ou PSP. Veja [Ferramentas para todas as consolas](Tools-for-all-consoles.md#pacotes-ps-classics).

### PPPwn

Inicia o exploit de rede PPPwn para firmware 7.50 a 11.00.

1. Ligue a PS4 a este computador com um cabo de rede, diretamente ou através de um switch.
2. Escolha o adaptador Ethernet e o firmware da PS4.
3. Prima **Iniciar PPPwn**.
4. Na PS4, abra Definições > Rede > Configurar ligação à internet > Utilizar um cabo de rede (LAN) > Personalizado > PPPoE. Introduza qualquer nome de utilizador e qualquer palavra-passe e teste a ligação.

O Windows precisa do driver [Npcap](https://npcap.com/#download). Se faltar, a página abre a transferência. No Linux e no macOS, inicie o PS Multi Tools com permissões de administrador para usar esta função. Não funciona no FreeBSD.

Ative **Tentar até funcionar** se as primeiras tentativas falharem. Na primeira vez, o GoldHEN tem de estar numa unidade USB. Os botões no fim da página copiam ou transferem o GoldHEN.

### Gravador de unidades USB

Grava uma imagem como `exfathax.img` numa unidade USB e compara o resultado com a imagem.

- Só são listadas unidades USB amovíveis. Os discos rígidos, os SSD e a unidade do sistema em uso nunca aparecem.
- Tudo na unidade é apagado. A pergunta mostra o nome e o tamanho da unidade.
- As permissões de administrador são pedidas quando a gravação começa.

### Desempacotador de PUP

Divide nas suas partes um ficheiro de atualização desencriptado (`.PUP.dec` ou `.PUP`) da PS4 ou PS5. Antes disso, o ficheiro tem de ser desencriptado numa consola.

### Detalhes na loja

Mostra título, descrição, preço e imagem de um produto pelo ID do conteúdo. Escolha a loja da região a que o produto pertence.

## Consola

O separador **Consola** tem o [Envio de PKG](PS5.md#envio-de-pkg), o [Envio de payloads](PS5.md#envio-de-payloads), o [Navegador FTP](Tools-for-all-consoles.md#navegador-ftp) e [Capturas de ecrã e vídeos](Tools-for-all-consoles.md#capturas-de-ecrã-e-vídeos). O GoldHEN fornece os serviços para todos eles, veja [Ligação a uma consola](Connect-a-console.md).
