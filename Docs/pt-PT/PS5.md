<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PS5

Muitas funções precisam de um serviço na consola, por exemplo um servidor FTP ou um loader de ELF. [Ligação a uma consola](Connect-a-console.md) explica que payload fornece cada serviço.

## Biblioteca

Adicione uma pasta com backups. A biblioteca encontra jogos e aplicações extraídos, pacotes (com assinatura fake, de debug, oficiais, de metadados e divididos) e títulos de PS4. Os filtros separam jogos, aplicações, atualizações, expansões e homebrew.

**Carregar da consola** lê por FTP os títulos na PS5: da unidade interna, do SSD M.2 e de unidades USB.

| Backup | Ações |
| --- | --- |
| Pasta neste computador | Enviar para a consola, editar `param.json`, alterar título, versões, ícone, imagem de fundo e música, alterar o tipo, criar um pacote, assinar programas, fazer backport |
| Pacote | Enviar para a consola, extrair, mostrar os detalhes, unir partes, procurar atualizações |
| Título na consola | Iniciar, copiar para este computador, mover para outra unidade, editar, calcular o tamanho, eliminar |

Os envios e as cópias que foram interrompidos continuam onde pararam. Antes de eliminar algo na consola, o programa pergunta e mostra o nome da pasta. Ao mover entre unidades da consola, os ficheiros passam por este computador, porque o FTP não consegue copiar entre unidades.

**Iniciar na consola** precisa do payload `websrv` e do programa `dump_runner.elf`. O PS Multi Tools pede o ficheiro quando falta na consola.

## Editores

### Editor de param.json e editor de manifest.json

1. Abra um ficheiro deste computador, da consola ou de um pacote, ou comece um novo.
2. **Valores** mostra todos os valores conhecidos com o respetivo significado, organizados em grupos. **Adicionar** coloca no ficheiro um valor em falta, e o X remove um valor.
3. **Texto** mostra o ficheiro tal como está escrito.
4. **Guardar** verifica o ficheiro e volta a gravá-lo. Os valores que o editor não conhece permanecem inalterados.

Os ficheiros que pertencem a um pacote só podem ser lidos.

## Enviar ficheiros

### Envio de payloads

Envia payloads (ELF, BIN, JAR, JS, LUA) para uma PS4 ou PS5. Os ficheiros de uma lista são enviados um após o outro, com uma pausa entre eles, se definir uma. A lista fica guardada para a próxima vez. Na PS4, o GoldHEN desativa o BinLoader depois de cada payload. Nesse caso, a página espera até o ativar novamente.

O separador **Jogo de PS2** envia uma imagem de disco para o Network Game Loader do mast1c0re. A consola carrega primeiro o loader, depois a imagem e, se existir, um ficheiro de configuração.

### Envio de PKG

Instala pacotes numa PS4 ou PS5 através da rede. A consola transfere os pacotes a partir de um pequeno servidor web no PS Multi Tools ou diretamente de um endereço web.

1. Escolha a consola e verifique o respetivo endereço.
2. Inicie na consola um dos instaladores da tabela.
3. Adicione os pacotes: com **Adicionar ficheiros**, largando ficheiros e pastas na página ou, para um ficheiro na internet, com **Adicionar endereço**.
4. Prima **Enviar**.

| Instalador | Consola | O que fazer na consola |
| --- | --- | --- |
| Remote Package Installer | PS4 | Abra a aplicação e deixe-a aberta. É o único instalador que comunica o progresso e pode ser colocado em pausa |
| GoldHEN (BinLoader Server) | PS4 | Ative “BinLoader Server” nas definições do GoldHEN. O PS Multi Tools envia-lhe um pequeno instalador |
| etaHEN | PS5 | Na toolbox do etaHEN, ative o Direct Package Installer (V1 ou V2) em **Services** |
| Recetor do pkg-sender | PS5 | Nada, se houver um loader de ELF em execução. O PS Multi Tools pede confirmação e inicia nele o recetor. O recetor fica ativo até a PS5 ser reiniciada |
| ezRemote | PS5 | Inicie o respetivo instalador de pacotes |

**Verificar o instalador** pergunta à consola quais deles respondem e não envia nada.

- O PS Multi Tools coloca na ordem certa os pacotes de um jogo: primeiro o jogo, depois a atualização e depois as expansões.
- Adicione de uma só vez todas as partes de um pacote dividido (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`). A consola recebe-as como um único ficheiro, por isso não é necessário uni-las antes.
- Um pacote que falha não interrompe os outros. O botão **Tentar novamente** envia esse pacote mais uma vez.
- Permaneça na rede até um pacote mostrar **Enviado**. As notificações da consola mostram quando a instalação termina.
- Quando a firewall bloqueia a consola, o menu **Firewall** pede confirmação e adiciona uma regra. Também pode remover essa regra.
- Em **Opções**, encontra o endereço deste computador, a porta do servidor web e uma opção para consolas sem acesso à internet: com ela, é o próprio PS Multi Tools que transfere os pacotes de endereços web e os envia para a consola.

### Gestor de homebrew

Instala homebrew para o payload `websrv`, edita o respetivo `homebrew.js` e inicia-o.

## Ferramentas para a consola

| Ferramenta | O que faz |
| --- | --- |
| Informações da consola e ações rápidas | Lê modelo, versões, temperaturas e dados do disco, ativa e desativa o kstuff, limpa o histórico de erros |
| Verificação de portas | Mostra que serviços respondem |
| Registo do kernel | Mostra o registo em tempo real, com filtros e palavras coloridas |
| Dump por FTP | Copia o jogo em execução com os metadados, um disco, qualquer pasta, programas desencriptados ou bibliotecas do sistema |
| Navegador FTP | Veja [Ferramentas para todas as consolas](Tools-for-all-consoles.md#navegador-ftp) |
| Gestor de notificações | Adiciona atalhos às notificações, por exemplo para as definições de debug |
| Definições do etaHEN | Altera as definições do etaHEN |
| Bloquear atualizações de aplicações | Impede que a consola peça a atualização de uma aplicação |
| Ferramentas do YouTube | Ficheiro de dados, atualização por USB e instalação para o Y2JB |
| Instalador do browser | Coloca o browser oculto no ecrã principal |
| Atalho no ecrã principal | Cria um pacote que abre uma página web ou uma aplicação |

### Funções que alteram bases de dados

**Gestor de notificações**, **Bloquear atualizações de aplicações** e **Instalador do browser** alteram bases de dados do sistema da PS5. Estes ficheiros estão em uso enquanto a consola está ligada. Uma base de dados danificada pode levar a consola a eliminar pacotes instalados e dados guardados.

O PS Multi Tools reduz o risco: primeiro, guarda o original neste computador, verifica o novo ficheiro, volta a lê-lo depois do envio e restaura o original se os dois forem diferentes. Mesmo assim, siga estas regras:

1. Faça uma cópia de segurança dos seus dados guardados antes da primeira alteração.
2. Feche todos os jogos e espere que as instalações em curso terminem.
3. Abra as definições da PS5 e permaneça nelas até a função terminar.
4. Reinicie a consola quando a página o pedir.

**Restaurar uma cópia de segurança** repõe todos os originais guardados. As cópias de segurança estão na pasta `Backups`, ao lado das definições do programa. **Definições > Abrir pasta de definições** mostra essa pasta.

## Atualizações de jogos

A página **Atualizações de jogos** encontra em prosperopatches.com as atualizações oficiais de um jogo pelo ID do título. Todas as partes numeradas e o ficheiro `SC` pertencem a uma atualização. As partes são reunidas na lista **Transferências**. Quando estiverem todas lá, **Unir** junta-as num único pacote.

## Pacotes

### Criar pacote de PS5

Transforma uma aplicação extraída ou um projeto GP5 num pacote com assinatura fake (`fPKG`). A consola precisa de um ativador de homebrew com `kstuff` para o instalar e iniciar.

1. Escolha a pasta da aplicação. Tem de conter `eboot.bin` e `sce_sys/param.json`.
2. Escolha onde guardar o pacote.
3. Prima **Criar pacote**.

Todos os programas são assinados ao entrar no pacote. Os ficheiros na pasta permanecem como estão. Os programas encriptados não podem ser iniciados. Os dumps têm muitas vezes cópias legíveis deles na pasta `decrypted`, e o pacote recebe essas cópias no lugar deles. O registo indica quais são.

| Opção | Significado |
| --- | --- |
| Código de acesso | Encripta os ficheiros de rede e a licença no pacote. O mais comum é usar 32 zeros |
| Criar com | **PS Multi Tools** não precisa de nenhum outro programa. **Ferramentas de publicação** usa o seu próprio `prospero-pub-cmd.exe`. Os respetivos pacotes estão encriptados e só servem para consolas para programadores. O `kstuff` recusa-os |
| Comprimir ficheiros | Um pacote mais pequeno, da mesma forma que as ferramentas de publicação. A criação demora mais tempo |

O PS Multi Tools coloca todos os ficheiros num único chunk. Os projetos com vários chunks precisam das ferramentas de publicação.

Antes de começar a criação, a página indica que programas não podem ser iniciados.

### Verificar pacote de PS5

Mostra se o `kstuff` aceita um pacote, se a respetiva aplicação pode ser iniciada e se o ficheiro está danificado. A resposta fica no topo, com os resultados individuais por baixo. O registo tem todos os detalhes.

| Resposta | O que fazer |
| --- | --- |
| O kstuff aceita este pacote | Instale-o |
| O kstuff aceita este pacote, mas a aplicação nele contida não pode ser iniciada | As linhas abaixo mostram quais são os programas. Crie o pacote novamente com programas legíveis |
| O kstuff recusa este pacote | Crie-o novamente com o PS Multi Tools. Os pacotes das ferramentas de publicação só funcionam em consolas para programadores |
| O pacote vem da loja | Só uma consola com uma licença para ele o pode usar |
| O pacote está danificado | Transfira-o ou copie-o novamente |
| Esta é uma parte de um pacote dividido | Primeiro una as partes |

**Procurar danos** lê o ficheiro completo e compara-o com os respetivos checksums. Os ficheiros de jogo dos pacotes da loja estão encriptados, por isso só uma consola os pode verificar.

**ID do conteúdo esperado** serve para atualizações. Estas precisam do ID do conteúdo do jogo instalado.

### Verificar aplicação de PS5

Mostra o que impede o arranque da aplicação ou do jogo de uma pasta, antes de criar um pacote ou copiar a pasta para a consola. Os ficheiros são apenas lidos.

| Linha | Significado |
| --- | --- |
| Encriptado | Estes programas vêm de um disco ou da loja. São necessárias cópias legíveis deles, veja [Programas e bibliotecas](#programas-e-bibliotecas). Se um dump tiver essas cópias na pasta `decrypted`, um pacote recebe-as |
| Não assinado | Num pacote, estes programas são assinados. Para iniciar a partir da pasta, use [Aplicar assinatura fake](#aplicar-assinatura-fake) |
| eboot.bin | Falta o programa da aplicação, ou o ficheiro é outra coisa |
| param.json, param.sfo | A consola precisa de `param.json`. Não inicia aplicações com um `param.sfo` |

A verificação não tem como conhecer a sua consola. Compare o software do sistema da consola com o firmware que a página mostra para a aplicação. Uma consola com firmware mais antigo precisa de um [backport](#backport).

### Backup de disco de PS5

O jogo num disco de PS5 é um pacote em várias partes. A pasta `app/PPSA00000` tem `app_0.pkg` e `app_sc.pkg`, a lista `app.json` e os checksums `app.crc`. Esta página une as partes num único pacote e, durante o processo, compara tudo com os checksums.

1. Escolha a unidade com o disco ou uma cópia dele. O **Dump por FTP** pode copiar um disco da consola.
2. Escolha onde guardar o pacote.
3. Prima **Unir**.

**Apenas verificar** não grava nenhum pacote e indica todos os ficheiros danificados. Copie esses ficheiros novamente do disco.

Muitas unidades de Blu-ray de computadores não conseguem ler discos de PS5. Os jogos num disco estão encriptados como os da loja: é possível extrair imagens e detalhes, mas só uma consola com uma licença pode usar o pacote.

### Extrair pacote de PS5

Desempacota pacotes com assinatura fake. Estes só precisam do código de acesso para ficheiros de rede e licenças. Os pacotes das ferramentas de publicação precisam dele para todos os ficheiros. Dos pacotes da loja, só é possível guardar imagens e detalhes, porque os ficheiros do jogo estão encriptados com uma chave que só uma consola tem.

### Visualizador de pacotes de PS5

Mostra título, imagens, `param.json`, tabelas e ficheiros de um pacote e guarda partes individuais.

### Editor de projetos de pacote

Cria e altera projetos GP5. Adicione ficheiros e pastas ou use a pasta completa de uma aplicação, defina o código de acesso e o chunk de cada ficheiro e depois crie o pacote. Uma expansão pode ter uma chave que o respetivo jogo exige. Para todas as outras expansões, zeros são o valor certo.

### Atalho no ecrã principal

Cria uma pequena aplicação para o ecrã principal. Esta abre uma página web, um homebrew do `websrv`, uma página do sistema, como as definições de debug, ou qualquer endereço. Escolha título, ícone, imagem de fundo e música. A imagem à esquerda mostra o resultado. Cada atalho na consola precisa do seu próprio ID do conteúdo.

### Unir pacotes divididos

Os jogos e as atualizações da loja vêm em partes: `name_0.pkg`, `name_1.pkg` e `name_sc.pkg`. Algumas atualizações só têm dois ficheiros, `name.pkg` e `name_sc.pkg`. Escolha a pasta com todas as partes e prima **Unir**.

## Programas e bibliotecas

Estas funções trabalham com programas desencriptados. Os payloads para desencriptar estão no separador **Transferências**.

### Desencriptador de SELF

Envia um payload de desencriptação para a consola e mostra as respetivas mensagens. O payload guarda os ficheiros desencriptados na consola ou numa unidade USB.

### Backport

Reduz a versão do SDK em programas desencriptados, para que um jogo inicie num firmware mais antigo. Escolha a pasta do jogo e o firmware da sua consola. A opção **Aplicar patch às bibliotecas do sistema e guardá-las com assinatura fake em fakelib** também usa as bibliotecas de que esses jogos precisam, altera-as com os patches em `Tools/PS5/patches` e coloca-as na pasta `fakelib`.

### Aplicar assinatura fake

Assina todos os programas desencriptados de uma pasta para consolas com um ativador de homebrew, para jogos que são iniciados a partir de uma pasta. Os pacotes não precisam disto, porque os respetivos programas são sempre assinados. Os originais são mantidos com a extensão `.esbak`. **Restaurar os originais** repõe esses ficheiros.

### Patch de bibliotecas

Aplica e cria patches BPS. A página mostra os checksums da biblioteca e também a consola e a versão para as quais o patch foi feito.

### Compilador de payloads

Compila o desencriptador de SELF e o payload **Títulos das aplicações** com as suas próprias definições. A compilação é feita no GitHub, no seu próprio repositório, que tem de conter o código-fonte e o workflow destes payloads. A página precisa de um token de acesso com permissão para os conteúdos (Contents) e as Actions deste repositório. O token só é enviado para o GitHub e é esquecido quando o programa é fechado.

## Sons, imagens e recursos

### Multimédia dos jogos

Mostra e reproduz os vídeos, sons, imagens e tipos de letra de um jogo extraído e guarda-os em formatos comuns.

### Conversor de AT9

Reproduz sons AT9 e guarda-os como WAV. Para criar ficheiros AT9, por exemplo para a música de um atalho, precisa do seu próprio `at9tool.exe`.

### Ficheiros de recursos (RCO)

Abre os ficheiros de recursos das aplicações do sistema da PS Vita, PS4 e PS5, também diretamente de uma PS5. É possível ver e guardar imagens, sons e textos.
