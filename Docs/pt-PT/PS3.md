<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Biblioteca

Adicione uma pasta com backups. A biblioteca encontra:

- imagens de disco (`.iso`), também divididas (`.iso.0`, `.iso.1`)
- pastas de jogos com `PS3_GAME`
- pacotes (`.pkg`)
- backups de PS1, PS2 e PSP nas pastas `PSXISO`, `PS2ISO` e `PSPISO`

Os detalhes mostram o ID, a versão, o firmware necessário e se uma imagem está encriptada.

### Backups na consola

**Carregar da consola** lê os backups da PS3: do disco rígido, das unidades USB e de todas as pastas de rede que o webMAN MOD usa. A PS3 tem de estar ligada, com o webMAN MOD em execução. Introduza primeiro o respetivo endereço na página **Consola**.

Se houver backups nos dois lugares, aparecem os filtros **Este computador** e **Na consola**.

### Ações

| Backup | Ações |
| --- | --- |
| Imagem ou pasta neste computador | Jogar com o RPCS3, criar ou extrair uma ISO, aplicar patch, dividir, desencriptar, copiar para a PS3 |
| Pacote | Extrair, mostrar detalhes, copiar para a PS3 |
| Backup na consola | Montar e jogar, montar, iniciar, instalar, copiar para este computador |

Uma imagem ISO é montada como unidade para o RPCS3, porque o RPCS3 lê pastas de jogos. O RPCS3 precisa do firmware da PS3, que escolhe uma única vez.

## Ferramentas

### Ferramentas de ISO da PS3

| Tarefa | O que faz | O que escolher |
| --- | --- | --- |
| Criar | Cria uma imagem a partir de uma pasta de jogo | A pasta que contém `PS3_GAME` |
| Extrair | Grava todos os ficheiros de uma imagem numa pasta | O ficheiro ISO |
| Aplicar patch | Reduz o firmware que o jogo exige | O ficheiro ISO e o firmware mínimo |
| Dividir | Divide uma imagem em partes para unidades FAT32 | O ficheiro ISO |
| Unir | Junta as partes novamente | A parte que termina em `.iso.0` ou `.66600` |
| Desencriptar | Desencripta uma imagem de disco | O ficheiro ISO encriptado e a chave do disco |

#### Desencriptar uma imagem

1. Escolha **Desencriptar** e o ficheiro ISO encriptado.
2. O PS Multi Tools procura a chave do disco em ficheiros `.dkey` e `.key` na pasta da imagem e na lista `Tools/dkeydb.html`, se esta existir. Se encontrar uma chave, preenche o campo.
3. Se não for encontrada nenhuma chave, introduza os 32 caracteres manualmente ou escolha o ficheiro da chave.
4. Prima **Desencriptar**. O ficheiro original é mantido, e a nova imagem recebe outro nome.

O programa testa a chave antes de gravar a imagem. Se os ficheiros do jogo continuarem ilegíveis, indica que a chave está errada e não grava nada.

### Extrator de pacotes de PS3 e PSP

Extrai todos os ficheiros de um pacote, também de pacotes de homebrew. Os ficheiros de jogos da loja continuam encriptados com a respetiva licença (EDAT, SDAT).

### Partilhar com a PS3

Inicia o `ps3netsrv`, para que a PS3 execute através da rede os backups deste computador.

1. Escolha uma pasta. A PS3 procura backups nas subpastas `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` e `PSPISO`. **Criar as subpastas** adiciona as que faltam.
2. Prima **Começar a partilhar**. O Windows pergunta uma vez se o programa pode usar a rede. Permita o acesso em redes privadas.
3. Abra a configuração do webMAN MOD na PS3, ative um servidor de rede (net0 a net4) e introduza o endereço e a porta que a página mostra.
4. Faça o webMAN MOD procurar jogos. Os backups aparecem no XMB.

Se os backups estiverem em várias unidades, use **Listas de pastas para ps3netsrv** e partilhe as listas em vez de uma pasta. Num Mac com processador Intel, só é possível partilhar uma pasta, porque para ele só existe um `ps3netsrv` mais antigo.

### webMAN MOD

Envia comandos para a PS3: iniciar, ejetar e desmontar discos, gravar vídeo, procurar jogos, abrir uma página web, instalar pacotes e temas, mostrar temperaturas, reiniciar e desligar. O separador **Interface web** mostra as páginas do webMAN MOD dentro do programa.

**Transferir um pacote** faz com que a própria PS3 transfira um pacote de um endereço. O webMAN MOD corta os endereços no carácter `&`, por isso os endereços com este carácter não funcionam.

### Ferramentas CoreOS

Trabalha com o CoreOS de um firmware da PS3: desencriptar, desempacotar, empacotar e encriptar. Os ficheiros de firmware alterados podem inutilizar uma consola. Depois de encriptar, o PS Multi Tools volta a desencriptar o novo pacote e compara-o. Um pacote danificado é eliminado com uma mensagem.

### Mais ferramentas

- O **Desempacotador de firmware da PS3** desempacota `PS3UPDAT.PUP` com todos os ficheiros comprimidos que contém.
- A página **Ficheiros de recursos de PS3 e PSP** divide ficheiros RCO em XML, imagens e sons e volta a criá-los.
- O **Corretor de TAR** corrige os dados de proprietário em ficheiros TAR para o atualizador da PS3.
- O **Leitor de SELF** mostra o cabeçalho de programas assinados.
- **Editor de PARAM.SFO**, **Informações do pacote** e **Navegador FTP**: veja [Ferramentas para todas as consolas](Tools-for-all-consoles.md).
