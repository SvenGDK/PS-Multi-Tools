<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Muitas funções precisam de um serviço no console, por exemplo um servidor FTP ou um loader de ELF. [Conectar um console](Connect-a-console.md) explica qual payload fornece qual serviço.

## Biblioteca

Adicione uma pasta com backups. A biblioteca encontra jogos e aplicativos extraídos, pacotes (com assinatura fake, de debug, oficiais, de metadados e divididos) e títulos de PS4. Os filtros separam jogos, aplicativos, atualizações, expansões e homebrew.

**Carregar do console** lê por FTP os títulos no PS5: da unidade interna, do SSD M.2 e de unidades USB.

| Backup | Ações |
| --- | --- |
| Pasta neste computador | Enviar para o console, editar `param.json`, alterar título, versões, ícone, plano de fundo e música, alterar o tipo, criar um pacote, assinar programas, fazer backport |
| Pacote | Enviar para o console, extrair, mostrar os detalhes, unir partes, procurar atualizações |
| Título no console | Iniciar, copiar para este computador, mover para outra unidade, editar, calcular o tamanho, excluir |

Um envio ou uma cópia que foi interrompida continua de onde parou. Antes de excluir algo no console, o programa pergunta e mostra o nome da pasta. Ao mover entre unidades do console, os arquivos passam por este computador, porque o FTP não consegue copiar entre unidades.

**Iniciar no console** precisa do payload `websrv` e do programa `dump_runner.elf`. O PS Multi Tools pede o arquivo quando ele falta no console.

## Editores

### Editor de param.json e editor de manifest.json

1. Abra um arquivo deste computador, do console ou de um pacote, ou comece um novo.
2. Em **Valores**, você vê todos os valores conhecidos com o significado deles, organizados em grupos. **Adicionar** coloca no arquivo um valor que falta, e o X remove um valor.
3. Em **Texto**, você vê o arquivo como ele está escrito.
4. **Salvar** verifica o arquivo e o grava de volta. Os valores que o editor não conhece permanecem inalterados.

Os arquivos que pertencem a um pacote só podem ser lidos.

## Enviar arquivos

### Envio de payloads

Envia payloads (ELF, BIN, JAR, JS, LUA) para um PS4 ou PS5. Os arquivos de uma lista são enviados um após o outro, com uma pausa entre eles, se você definir uma. A lista fica guardada para a próxima vez. No PS4, o GoldHEN desativa o BinLoader depois de cada payload. A página então espera até você ativá-lo novamente.

A aba **Jogo de PS2** envia uma imagem de disco para o Network Game Loader do mast1c0re. O console carrega primeiro o loader, depois a imagem e, se você tiver um, um arquivo de configuração.

### Envio de PKG

Instala pacotes em um PS4 ou PS5 pela rede. O console baixa os pacotes de um pequeno servidor web no PS Multi Tools ou diretamente de um endereço da web.

1. Escolha o console e verifique o endereço dele.
2. Inicie no console um dos instaladores da tabela.
3. Adicione os pacotes: com **Adicionar arquivos**, soltando arquivos e pastas na página ou, para um arquivo na internet, com **Adicionar endereço**.
4. Pressione **Enviar**.

| Instalador | Console | O que você faz no console |
| --- | --- | --- |
| Remote Package Installer | PS4 | Abra o aplicativo e deixe-o aberto. É o único instalador que informa o progresso e pode ser pausado |
| GoldHEN (BinLoader Server) | PS4 | Ative “BinLoader Server” nas configurações do GoldHEN. O PS Multi Tools envia um pequeno instalador para ele |
| etaHEN | PS5 | Na toolbox do etaHEN, ative o Direct Package Installer (V1 ou V2) em **Services** |
| Receptor do pkg-sender | PS5 | Nada, se um loader de ELF estiver em execução. O PS Multi Tools pede confirmação e inicia o receptor nele. O receptor fica ativo até você reiniciar o PS5 |
| ezRemote | PS5 | Inicie o instalador de pacotes dele |

**Verificar o instalador** pergunta ao console quais deles respondem e não envia nada.

- O PS Multi Tools coloca na ordem certa os pacotes de um jogo: primeiro o jogo, depois a atualização e depois as expansões.
- Adicione de uma só vez todas as partes de um pacote dividido (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`). O console as recebe como um único arquivo, e você não precisa uni-las antes.
- Um pacote que falha não interrompe os outros. O botão **Tentar novamente** envia esse pacote mais uma vez.
- Continue na rede até um pacote mostrar **Enviado**. As notificações do console mostram quando a instalação termina.
- Quando o firewall bloqueia o console, o menu **Firewall** pede confirmação e adiciona uma regra. Ele também pode remover essa regra.
- Em **Opções**, você encontra o endereço deste computador, a porta do servidor web e uma configuração para consoles sem acesso à internet: com ela, o próprio PS Multi Tools baixa os pacotes de endereços da web e os repassa ao console.

### Gerenciador de homebrew

Instala homebrew para o payload `websrv`, edita o `homebrew.js` dele e o inicia.

## Ferramentas para o console

| Ferramenta | O que faz |
| --- | --- |
| Informações do console e ações rápidas | Lê modelo, versões, temperaturas e dados do disco, ativa e desativa o kstuff, limpa o histórico de erros |
| Verificação de portas | Mostra quais serviços respondem |
| Log do kernel | Mostra o log em tempo real, com filtros e palavras coloridas |
| Dump por FTP | Copia o jogo em execução com os metadados, um disco, qualquer pasta, programas descriptografados ou bibliotecas do sistema |
| Navegador FTP | Veja [Ferramentas para todos os consoles](Tools-for-all-consoles.md#navegador-ftp) |
| Gerenciador de notificações | Adiciona atalhos às notificações, por exemplo para as configurações de debug |
| Configurações do etaHEN | Altera as configurações do etaHEN |
| Bloquear atualizações de aplicativos | Impede que o console peça a atualização de um aplicativo |
| Ferramentas do YouTube | Arquivo de dados, atualização por USB e instalação para o Y2JB |
| Instalador do navegador da web | Coloca o navegador da web oculto na tela inicial |
| Atalho na tela inicial | Cria um pacote que abre uma página da web ou um aplicativo |

### Funções que alteram bancos de dados

**Gerenciador de notificações**, **Bloquear atualizações de aplicativos** e **Instalador do navegador da web** alteram bancos de dados do sistema do PS5. Esses arquivos ficam em uso enquanto o console está ligado. Um banco de dados danificado pode fazer o console excluir pacotes instalados e dados salvos.

O PS Multi Tools reduz o risco: primeiro ele salva o original neste computador, verifica o novo arquivo, lê o arquivo de volta depois do envio e restaura o original se os dois forem diferentes. Mesmo assim, siga estas regras:

1. Faça uma cópia de segurança dos seus dados salvos antes da primeira alteração.
2. Feche todos os jogos e espere as instalações em andamento terminarem.
3. Abra as configurações do PS5 e fique nelas até a função terminar.
4. Reinicie o console quando a página pedir.

**Restaurar uma cópia de segurança** traz de volta todos os originais salvos. As cópias de segurança ficam na pasta `Backups`, junto das configurações do programa. **Configurações > Abrir pasta de configurações** mostra essa pasta.

## Atualizações de jogos

A página **Atualizações de jogos** encontra em prosperopatches.com as atualizações oficiais de um jogo pelo ID do título. Todas as partes numeradas e o arquivo `SC` pertencem a uma atualização. As partes são reunidas na lista **Downloads**. Quando todas estiverem lá, **Unir** as junta em um único pacote.

## Pacotes

### Criar pacote de PS5

Transforma um aplicativo extraído ou um projeto GP5 em um pacote com assinatura fake (`fPKG`). O console precisa de um habilitador de homebrew com `kstuff` para instalá-lo e iniciá-lo.

1. Escolha a pasta do aplicativo. Ela precisa conter `eboot.bin` e `sce_sys/param.json`.
2. Escolha onde salvar o pacote.
3. Pressione **Criar pacote**.

Todos os programas são assinados ao entrar no pacote. Os arquivos na pasta permanecem como estão. Programas criptografados não podem ser iniciados. Os dumps costumam ter cópias legíveis deles na pasta `decrypted`, e o pacote recebe essas cópias no lugar deles. O log mostra quais são.

| Opção | Significado |
| --- | --- |
| Código de acesso | Criptografa os arquivos de rede e a licença no pacote. Normalmente são usados 32 zeros |
| Criar com | **PS Multi Tools** não precisa de nenhum outro programa. **Ferramentas de publicação** usa o seu próprio `prospero-pub-cmd.exe`. Os pacotes dele são criptografados e só servem para consoles de desenvolvedores. O `kstuff` os recusa |
| Compactar arquivos | Um pacote menor, da mesma forma que as ferramentas de publicação. A criação demora mais |

O PS Multi Tools coloca todos os arquivos em um único chunk. Projetos com vários chunks precisam das ferramentas de publicação.

Antes de você começar a criação, a página mostra quais programas não podem ser iniciados.

### Verificar pacote de PS5

Mostra se o `kstuff` aceita um pacote, se o aplicativo contido nele pode ser iniciado e se o arquivo está danificado. A resposta fica no topo, com os resultados individuais abaixo dela. O log tem todos os detalhes.

| Resposta | O que fazer |
| --- | --- |
| O kstuff aceita este pacote | Instale-o |
| O kstuff aceita este pacote, mas o aplicativo contido nele não pode ser iniciado | As linhas abaixo mostram quais são os programas. Crie o pacote novamente com programas legíveis |
| O kstuff recusa este pacote | Crie-o novamente com o PS Multi Tools. Os pacotes das ferramentas de publicação só funcionam em consoles para desenvolvedores |
| O pacote vem da loja | Só um console com uma licença para ele pode usá-lo |
| O pacote está danificado | Baixe-o ou copie-o novamente |
| Esta é uma parte de um pacote dividido | Primeiro una as partes |

**Procurar danos** lê o arquivo completo e o compara com os checksums dele. Os arquivos de jogo dos pacotes da loja são criptografados, por isso só um console pode verificá-los.

**ID do conteúdo esperado** serve para atualizações. Elas precisam do ID do conteúdo do jogo instalado.

### Verificar aplicativo de PS5

Mostra o que impede que o aplicativo ou jogo de uma pasta inicie, antes que você crie um pacote ou copie a pasta para o console. Os arquivos são apenas lidos.

| Linha | Significado |
| --- | --- |
| Criptografado | Esses programas vêm de um disco ou da loja. São necessárias cópias legíveis deles, veja [Programas e bibliotecas](#programas-e-bibliotecas). Se um dump tem essas cópias na pasta `decrypted`, um pacote as recebe |
| Não assinado | Em um pacote, esses programas são assinados. Para iniciar a partir da pasta, use [Aplicar assinatura fake](#aplicar-assinatura-fake) |
| eboot.bin | Falta o programa do aplicativo, ou o arquivo é outra coisa |
| param.json, param.sfo | O console precisa de `param.json`. Ele não inicia aplicativos com um `param.sfo` |

A verificação não tem como conhecer o seu console. Compare o software do sistema dele com o firmware que a página mostra para o aplicativo. Um console com firmware mais antigo precisa de um [backport](#backport).

### Backup de disco de PS5

O jogo em um disco de PS5 é um pacote em várias partes. A pasta `app/PPSA00000` tem `app_0.pkg` e `app_sc.pkg`, a lista `app.json` e os checksums `app.crc`. Esta página une as partes em um único pacote e, durante o processo, compara tudo com os checksums.

1. Escolha a unidade com o disco ou uma cópia dele. O **Dump por FTP** pode copiar um disco do console.
2. Escolha onde salvar o pacote.
3. Pressione **Unir**.

**Apenas verificar** não grava nenhum pacote e mostra todos os arquivos danificados. Copie esses arquivos do disco novamente.

Muitas unidades de Blu-ray de computadores não conseguem ler discos de PS5. Os jogos em um disco são criptografados como os da loja: é possível extrair imagens e detalhes, mas só um console com uma licença pode usar o pacote.

### Extrair pacote de PS5

Desempacota pacotes com assinatura fake. Eles só precisam do código de acesso para arquivos de rede e licenças. Os pacotes das ferramentas de publicação precisam dele para todos os arquivos. De pacotes da loja, só é possível salvar imagens e detalhes, porque os arquivos do jogo são criptografados com uma chave que só um console tem.

### Visualizador de pacotes de PS5

Mostra título, imagens, `param.json`, tabelas e arquivos de um pacote e salva partes individuais.

### Editor de projetos de pacote

Cria e altera projetos GP5. Adicione arquivos e pastas ou use uma pasta de aplicativo completa, defina o código de acesso e o chunk de cada arquivo e depois crie o pacote. Uma expansão pode ter uma chave que o jogo dela exige. Para todas as outras expansões, zeros são o valor certo.

### Atalho na tela inicial

Cria um pequeno aplicativo para a tela inicial. Ele abre uma página da web, um homebrew do `websrv`, uma página do sistema, como as configurações de debug, ou qualquer endereço. Escolha título, ícone, plano de fundo e música. A imagem à esquerda mostra o resultado. Cada atalho no console precisa do seu próprio ID do conteúdo.

### Unir pacotes divididos

Jogos e atualizações da loja vêm em partes: `name_0.pkg`, `name_1.pkg` e `name_sc.pkg`. Algumas atualizações só têm dois arquivos, `name.pkg` e `name_sc.pkg`. Escolha a pasta com todas as partes e pressione **Unir**.

## Programas e bibliotecas

Estas funções trabalham com programas descriptografados. Os payloads para descriptografar estão na aba **Downloads**.

### Descriptografador de SELF

Envia um payload de descriptografia para o console e mostra as mensagens dele. O payload salva os arquivos descriptografados no console ou em uma unidade USB.

### Backport

Reduz a versão do SDK em programas descriptografados, para que um jogo inicie em um firmware mais antigo. Escolha a pasta do jogo e o firmware do seu console. A opção **Aplicar patch às bibliotecas do sistema e salvá-las com assinatura fake em fakelib** também usa as bibliotecas de que esses jogos precisam, altera-as com os patches em `Tools/PS5/patches` e as coloca na pasta `fakelib`.

### Aplicar assinatura fake

Assina todos os programas descriptografados de uma pasta para consoles com um habilitador de homebrew, para jogos que são iniciados a partir de uma pasta. Pacotes não precisam disso, porque os programas deles sempre são assinados. Os originais são mantidos com a extensão `.esbak`. **Restaurar os originais** os traz de volta.

### Patch de bibliotecas

Aplica e cria patches BPS. A página mostra os checksums da biblioteca e também o console e a versão para os quais o patch foi feito.

### Compilador de payloads

Compila o descriptografador de SELF e o payload **Títulos dos aplicativos** com as suas próprias configurações. A compilação é feita no GitHub, no seu próprio repositório, que precisa conter o código-fonte e o workflow desses payloads. A página precisa de um token de acesso com permissão para os conteúdos (Contents) e as Actions desse repositório. O token é enviado somente ao GitHub e esquecido quando o programa é fechado.

## Sons, imagens e recursos

### Mídia dos jogos

Mostra e reproduz os vídeos, sons, imagens e fontes de um jogo extraído e os salva em formatos comuns.

### Conversor de AT9

Reproduz sons AT9 e os salva como WAV. Para criar arquivos AT9, por exemplo para a música de um atalho, você precisa do seu próprio `at9tool.exe`.

### Arquivos de recursos (RCO)

Abre os arquivos de recursos dos aplicativos do sistema do PS Vita, PS4 e PS5, também diretamente de um PS5. É possível ver e salvar imagens, sons e textos.
