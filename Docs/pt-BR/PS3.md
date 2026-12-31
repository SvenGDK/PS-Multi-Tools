<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Biblioteca

Adicione uma pasta com backups. A biblioteca encontra:

- imagens de disco (`.iso`), também divididas (`.iso.0`, `.iso.1`)
- pastas de jogos com `PS3_GAME`
- pacotes (`.pkg`)
- backups de PS1, PS2 e PSP nas pastas `PSXISO`, `PS2ISO` e `PSPISO`

Os detalhes mostram o ID, a versão, o firmware necessário e se uma imagem está criptografada.

### Backups no console

**Carregar do console** lê os backups do PS3: do disco rígido, das unidades USB e de todas as pastas de rede que o webMAN MOD usa. O PS3 precisa estar ligado, com o webMAN MOD em execução. Primeiro digite o endereço dele na página **Console**.

Se há backups nos dois lugares, aparecem os filtros **Este computador** e **No console**.

### Ações

| Backup | Ações |
| --- | --- |
| Imagem ou pasta neste computador | Jogar com o RPCS3, criar ou extrair um ISO, aplicar patch, dividir, descriptografar, copiar para o PS3 |
| Pacote | Extrair, mostrar detalhes, copiar para o PS3 |
| Backup no console | Montar e jogar, montar, iniciar, instalar, copiar para este computador |

Uma imagem ISO é montada como unidade para o RPCS3, porque o RPCS3 lê pastas de jogos. O RPCS3 precisa do firmware do PS3, que você escolhe uma vez.

## Ferramentas

### Ferramentas de ISO do PS3

| Tarefa | O que faz | O que você escolhe |
| --- | --- | --- |
| Criar | Cria uma imagem a partir de uma pasta de jogo | A pasta que contém `PS3_GAME` |
| Extrair | Grava todos os arquivos de uma imagem em uma pasta | O arquivo ISO |
| Aplicar patch | Reduz o firmware que o jogo exige | O arquivo ISO e o firmware mínimo |
| Dividir | Divide uma imagem em partes para unidades FAT32 | O arquivo ISO |
| Unir | Junta as partes novamente | A parte que termina em `.iso.0` ou `.66600` |
| Descriptografar | Descriptografa uma imagem de disco | O arquivo ISO criptografado e a chave do disco |

#### Descriptografar uma imagem

1. Escolha **Descriptografar** e o arquivo ISO criptografado.
2. O PS Multi Tools procura a chave do disco em arquivos `.dkey` e `.key` na pasta da imagem e na lista `Tools/dkeydb.html`, se ela existir. Se encontrar uma chave, ele a preenche.
3. Se nenhuma chave for encontrada, digite você mesmo os 32 caracteres ou escolha o arquivo da chave.
4. Pressione **Descriptografar**. O arquivo original é mantido, e a nova imagem recebe outro nome.

O programa testa a chave antes de gravar a imagem. Se os arquivos do jogo continuarem ilegíveis, ele informa que a chave está errada e não grava nada.

### Extrator de pacotes de PS3 e PSP

Extrai todos os arquivos de um pacote, também de pacotes de homebrew. Arquivos de jogos da loja continuam criptografados com a licença deles (EDAT, SDAT).

### Compartilhar com o PS3

Inicia o `ps3netsrv`, para que o PS3 execute pela rede os backups deste computador.

1. Escolha uma pasta. O PS3 procura backups nas subpastas `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` e `PSPISO`. **Criar as subpastas** adiciona as que faltam.
2. Pressione **Começar a compartilhar**. O Windows pergunta uma vez se o programa pode usar a rede. Permita para redes privadas.
3. Abra a configuração do webMAN MOD no PS3, ative um servidor de rede (net0 a net4) e digite o endereço e a porta que a página mostra.
4. Faça o webMAN MOD procurar jogos. Os backups aparecem no XMB.

Se os backups estão em várias unidades, use **Listas de pastas para ps3netsrv** e compartilhe as listas em vez de uma pasta. Em um Mac com processador Intel, só é possível compartilhar uma pasta, porque para ele só existe um `ps3netsrv` mais antigo.

### webMAN MOD

Envia comandos ao PS3: iniciar, ejetar e desmontar discos, gravar vídeo, procurar jogos, abrir uma página da web, instalar pacotes e temas, mostrar temperaturas, reiniciar e desligar. A aba **Interface web** mostra as páginas do webMAN MOD dentro do programa.

**Baixar um pacote** faz o próprio PS3 baixar um pacote de um endereço. O webMAN MOD corta os endereços no caractere `&`, por isso endereços com ele não funcionam.

### Ferramentas CoreOS

Trabalha com o CoreOS de um firmware do PS3: descriptografar, desempacotar, empacotar e criptografar. Arquivos de firmware alterados podem inutilizar um console. Depois de criptografar, o PS Multi Tools descriptografa o novo pacote novamente e o compara. Um pacote danificado é excluído com uma mensagem.

### Mais ferramentas

- O **Desempacotador de firmware do PS3** desempacota `PS3UPDAT.PUP` com todos os arquivos compactados contidos nele.
- A página **Arquivos de recursos de PS3 e PSP** desmonta arquivos RCO em XML, imagens e sons e os monta novamente.
- O **Corretor de TAR** corrige os dados de proprietário em arquivos TAR para o atualizador do PS3.
- O **Leitor de SELF** mostra o cabeçalho de programas assinados.
- **Editor de PARAM.SFO**, **Informações do pacote** e **Navegador FTP**: veja [Ferramentas para todos os consoles](Tools-for-all-consoles.md).
