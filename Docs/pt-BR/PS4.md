<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Biblioteca

Adicione uma pasta com pacotes (`.pkg`) ou aplicativos extraídos. Os filtros separam jogos, atualizações e expansões.

- O botão grande extrai o pacote ou inicia um jogo extraído com um emulador.
- A página **Detalhes na loja** mostra os dados da PlayStation Store.
- Em **Mais ações**, você encontra as informações do pacote, o Editor de PARAM.SFO, as opções para copiar e renomear e as outras funções para o item.
- A música do jogo selecionado é reproduzida, se ele tiver uma.

## Ferramentas

### Extrator de pacotes de PS4

Extrai os arquivos de pacotes fake. Um pacote oficial precisa dos 32 caracteres do código de acesso usado na criação dele. Sem uma pasta de destino, os arquivos vão para uma pasta ao lado do pacote.

| Estrutura de pastas | Resultado |
| --- | --- |
| Uma pasta | Os arquivos como o PS4 os usa, com `sce_sys` dentro. Os emuladores e a biblioteca leem essa pasta |
| Image0 e Sc0 | Arquivos do programa e arquivos do sistema em pastas separadas, como a ferramenta da Sony os grava |

### Pacotes PS Classics

Cria um pacote a partir de um jogo seu de PS1, PS2 ou PSP. Veja [Ferramentas para todos os consoles](Tools-for-all-consoles.md#pacotes-ps-classics).

### PPPwn

Inicia o exploit de rede PPPwn para firmware 7.50 a 11.00.

1. Conecte o PS4 a este computador com um cabo de rede, diretamente ou por um switch.
2. Escolha o adaptador Ethernet e o firmware do PS4.
3. Pressione **Iniciar PPPwn**.
4. No PS4, abra Configurações > Rede > Configurar conexão à Internet > Usar cabo de rede (LAN) > Personalizar > PPPoE. Digite qualquer nome de usuário e qualquer senha e teste a conexão.

O Windows precisa do driver [Npcap](https://npcap.com/#download). A página abre o download quando ele falta. No Linux e no macOS, inicie o PS Multi Tools com permissão de administrador para usar esta função. Ela não funciona no FreeBSD.

Ative **Tentar até funcionar** se as primeiras tentativas falharem. Na primeira vez, o GoldHEN precisa estar em uma unidade USB. Os botões no final da página copiam ou baixam o GoldHEN.

### Gravador de unidades USB

Grava uma imagem como `exfathax.img` em uma unidade USB e compara o resultado com a imagem.

- Só unidades USB removíveis são listadas. Discos rígidos, SSDs e a unidade do sistema em uso nunca aparecem.
- Tudo na unidade é apagado. A pergunta mostra o nome e o tamanho da unidade.
- A permissão de administrador é pedida quando a gravação começa.

### Desempacotador de PUP

Divide em suas partes um arquivo de atualização descriptografado (`.PUP.dec` ou `.PUP`) do PS4 ou PS5. Antes disso, o arquivo precisa ser descriptografado em um console.

### Detalhes na loja

Mostra título, descrição, preço e imagem de um produto pelo ID do conteúdo. Escolha a loja da região a que o produto pertence.

## Console

A aba **Console** tem o [Envio de PKG](PS5.md#envio-de-pkg), o [Envio de payloads](PS5.md#envio-de-payloads), o [Navegador FTP](Tools-for-all-consoles.md#navegador-ftp) e [Capturas de tela e vídeos](Tools-for-all-consoles.md#capturas-de-tela-e-vídeos). O GoldHEN fornece os serviços para todos eles, veja [Conectar um console](Connect-a-console.md).
