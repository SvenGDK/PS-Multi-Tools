<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# iPhone e iPad

O PS Multi Tools funciona no iPhone, no iPhone Duo e no iPad com iOS 17, iPadOS 17 ou mais recente. Oferece a maioria das ferramentas do programa para computador, todas as transferências, todos os guias e os mesmos 18 idiomas. A aplicação não está na App Store. O PS Multi Tools no seu computador instala-a com a sua própria conta Apple, e [Instalação](Installation.md#iphone-e-ipad) mostra todos os passos.

![Página inicial, ferramentas e transferências num iPhone](../images/ios-phone.png)

## Primeiros passos

- **Início** tem as ações mais comuns, o botão para ficheiros, a sua biblioteca e as consolas.
- **Ferramentas** lista tudo por finalidade, **Transferências** tem homebrew, payloads e firmware, e **Atividade** mostra as tarefas em execução e as concluídas.
- A página de uma consola tem o respetivo endereço, ferramentas, transferências e guias.
- A pesquisa encontra ferramentas, transferências e consolas, por exemplo “webman”, “iso” ou “kstuff”.
- Mantenha premido o ícone da aplicação no ecrã principal para abrir diretamente **Enviar pacotes**, **Enviar payloads**, **Ficheiros da consola** ou **Partilhar jogos**.

As páginas principais estão na parte de baixo do ecrã e, no iPhone Duo, de lado. A partir do iPadOS 18, um iPad mostra-as em cima ou numa barra lateral. Os ecrãs largos, como o de um iPad ou o ecrã interno do iPhone Duo, usam duas colunas: à esquerda, os campos que preenche; à direita, o progresso e os resultados. Tudo o que introduziu mantém-se quando dobra ou roda o dispositivo ou abre outra página.

![Página inicial e transferências no ecrã interno do iPhone Duo](../images/ios-duo.png)

## Permitir a rede local

Quando se liga a uma consola pela primeira vez, o iOS pergunta se a aplicação pode encontrar dispositivos na sua rede local. Permita. Sem esta permissão, a aplicação não consegue aceder a nenhuma consola.

Pode alterar a sua resposta mais tarde nas definições do iOS: **Definições > Privacidade e segurança > Rede local > PS Multi Tools**.

## Enviar pacotes

O [Envio de PKG](PS5.md#envio-de-pkg) instala jogos, atualizações e expansões numa PS4 ou PS5. O dispositivo e a consola têm de estar na mesma rede.

1. Inicie um instalador na consola, por exemplo o Remote Package Installer na PS4 ou o etaHEN na PS5. A [tabela](PS5.md#envio-de-pkg) mostra todos.
2. Abra **Enviar pacotes** e introduza uma vez o endereço da consola. O botão com a antena parabólica encontra-o.
3. Prima **Adicionar ficheiros** e escolha pacotes do dispositivo, de uma unidade USB ou da nuvem. Também pode partilhar pacotes com o PS Multi Tools a partir da aplicação Ficheiros.
4. Prima **Enviar**.

A consola transfere os pacotes a partir do dispositivo. Permaneça na rede e deixe a aplicação aberta até a página mostrar **Enviado**, porque o iOS pode interromper temporariamente a transferência em segundo plano.

## Abrir um ficheiro

| De onde | Como |
| --- | --- |
| PS Multi Tools | **Abrir ficheiro** ou **Abrir pasta** na página inicial |
| A aplicação Ficheiros ou outra aplicação | **Partilhar** ou **Abrir em** e depois **PS Multi Tools** |
| Uma segunda janela no ecrã | Arraste os ficheiros para a janela do PS Multi Tools |

A aplicação analisa o conteúdo do ficheiro e abre a ferramenta certa. Se houver várias, escolha uma.

O iOS só dá à aplicação os ficheiros que escolher, não os que estão ao lado deles. Escolha a pasta inteira quando uma ferramenta precisa de vários ficheiros ou altera os respetivos nomes. Um ficheiro CUE, por exemplo, precisa dos respetivos ficheiros BIN: escolha-os todos em conjunto ou abra a pasta que os contém.

## Para onde vão os ficheiros

- Os novos ficheiros vão para a aplicação Ficheiros: **No meu iPhone > PS Multi Tools** e, num iPad, **No meu iPad > PS Multi Tools**. Em **Definições > Ficheiros**, pode mudar a pasta, por exemplo para uma unidade USB, uma pasta de rede ou o iCloud Drive.
- Cada resultado tem botões para abrir a pasta, partilhar o ficheiro e abri-lo com outra ferramenta.
- A aplicação só tem acesso aos ficheiros e às pastas que escolher. As pastas da biblioteca e do servidor de rede ficam memorizadas até as remover.
- Antes de substituir um ficheiro, a ferramenta pede confirmação.
- O iOS elimina a pasta **PS Multi Tools** juntamente com a aplicação. Antes de eliminar a aplicação, mova os ficheiros que quer manter. Para uma nova versão, isso não é necessário: [instale-a por cima da antiga](Installation.md#renovar-ou-atualizar-a-aplicação).

## Biblioteca

A biblioteca mostra num só lugar os jogos, pacotes e imagens de disco de todas as consolas, com capas, IDs, versões e tamanhos. Prima **Adicionar pasta** e escolha uma pasta no dispositivo, numa unidade USB ou na rede. A aplicação também lê as subpastas.

- Os botões em cima filtram por consola e grupo, e o campo filtra por título ou ID.
- Toque numa capa para ver os detalhes e as ferramentas adequadas, por exemplo o Envio de PKG.
- Nos detalhes, **Abrir com** passa um jogo de PS1, PS2 ou PSP para outra aplicação, por exemplo um emulador.
- Os títulos dos jogos de PS1 e PS2 vêm dos ficheiros `ps1ids.txt` e `ps2ids.txt`. Se **Definições > Listas de títulos** não mostrar nenhum número de jogos para eles, adicione aí os seus próprios ficheiros. O programa completo para computador tem estes ficheiros na pasta `Tools`.

## Tarefas

Os envios, as transferências e as conversões continuam quando sai da página. Quando abre outra aplicação, isso depende da versão do iOS:

| Versão | O que acontece |
| --- | --- |
| iOS 26 ou mais recente | A tarefa continua. O iOS mostra o progresso dela e permite interrompê-la |
| iOS 17 e 18 | O iOS coloca a aplicação em pausa ao fim de cerca de meio minuto. A tarefa continua quando abre novamente a aplicação |

A aplicação mantém o ecrã ligado enquanto uma tarefa está em execução, porque o iOS coloca a aplicação em pausa pouco depois de o ecrã se desligar. O iOS também pode colocar uma tarefa em pausa para poupar energia. Uma mensagem avisa sobre isso, e a tarefa continua quando abre a aplicação. Se, entretanto, uma consola ou um servidor tiver encerrado a ligação, prima **Tentar novamente**: as transferências continuam onde pararam.

A aplicação grava todos os erros num ficheiro de registo. Em **Definições > Acerca do PS Multi Tools > Ficheiros de registo**, pode partilhá-lo para [comunicar um problema](Troubleshooting.md#comunicar-um-problema).

## Ferramentas

Os links levam à descrição de cada ferramenta. Os passos são os mesmos do computador. Os vídeos WebM, por exemplo os que a PS5 grava, precisam do iOS 17.4 ou mais recente.

### Ligação à consola

| Ferramenta | Consolas | Função |
| --- | --- | --- |
| [Procurar consolas](Tools-for-all-consoles.md#procurar-consolas) | PS3, PS4, PS5 | Procura na rede e guarda os endereços para todas as ferramentas |
| [Envio de PKG](PS5.md#envio-de-pkg) | PS4, PS5 | Instala pacotes através da rede |
| [Envio de payloads](PS5.md#envio-de-payloads) | PS4, PS5 | Envia payloads, e jogos de PS2 para o loader do mast1c0re |
| [Navegador FTP](Tools-for-all-consoles.md#navegador-ftp) | PS3, PS4, PS5 | Copia, renomeia e elimina ficheiros na consola |
| [Capturas de ecrã e vídeos](Tools-for-all-consoles.md#capturas-de-ecrã-e-vídeos) | PS4, PS5 | Copia as capturas e os vídeos para o dispositivo ou para a sua fototeca e guarda as imagens HDR como JPG |
| [Partilhar com a PS3](PS3.md#partilhar-com-a-ps3) | PS3 | Permite jogar na PS3 os backups do dispositivo enquanto a aplicação está aberta |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Inicia e ejeta jogos, instala pacotes, abre a interface web |
| [Informações da consola e ações rápidas](PS5.md#ferramentas-para-a-consola) | PS5 | Lê versões e temperaturas, desativa e ativa o kstuff |
| [Verificação de portas](PS5.md#ferramentas-para-a-consola) | PS5 | Mostra que serviços respondem |
| [Registo do kernel](PS5.md#ferramentas-para-a-consola) | PS5 | Mostra o registo em tempo real, com filtros |
| [Dump por FTP](PS5.md#ferramentas-para-a-consola) | PS5 | Copia o jogo em execução, um disco, qualquer pasta ou bibliotecas do sistema |
| [Gestor de homebrew](PS5.md#gestor-de-homebrew) | PS5 | Instala e edita o homebrew do payload websrv |
| [Gestor de notificações](PS5.md#funções-que-alteram-bases-de-dados) | PS5 | Adiciona atalhos às notificações |
| [Definições do etaHEN](PS5.md#ferramentas-para-a-consola) | PS5 | Altera as definições do etaHEN |
| [Bloquear atualizações de aplicações](PS5.md#funções-que-alteram-bases-de-dados) | PS5 | Impede que a PS5 peça a atualização de uma aplicação |
| [Ferramentas do YouTube](PS5.md#ferramentas-para-a-consola) | PS5 | Ficheiro de dados, atualização por USB, instalação e payloads para o Y2JB |
| [Instalador do browser](PS5.md#funções-que-alteram-bases-de-dados) | PS5 | Coloca o browser no ecrã principal |
| [Desencriptador de SELF](PS5.md#desencriptador-de-self) | PS5 | Envia um payload de desencriptação e mostra as respetivas mensagens |
| [Compilador de payloads](PS5.md#compilador-de-payloads) | PS5 | Compila no GitHub dois payloads com as suas definições |

### Pacotes

| Ferramenta | Consolas | Função |
| --- | --- | --- |
| [Informações do pacote](Tools-for-all-consoles.md#informações-do-pacote) | Todas | Mostra título, versões, imagens, ficheiros e troféus |
| [Unir pacotes divididos](PS5.md#unir-pacotes-divididos) | PS4, PS5 | Une as partes de um jogo ou de uma atualização |
| [Criar pacote de PS5](PS5.md#criar-pacote-de-ps5) | PS5 | Transforma a pasta de uma aplicação num pacote com assinatura fake |
| [Atalho no ecrã principal](PS5.md#atalho-no-ecrã-principal) | PS5 | Cria um pacote que abre uma página web ou uma aplicação |
| [Visualizador de pacotes de PS5](PS5.md#visualizador-de-pacotes-de-ps5) | PS5 | Mostra o conteúdo de um pacote e guarda partes dele |
| [Extrair pacote de PS5](PS5.md#extrair-pacote-de-ps5) | PS5 | Extrai pacotes com assinatura fake, outros pacotes com o código de acesso |
| [Verificar pacote de PS5](PS5.md#verificar-pacote-de-ps5) | PS5 | Mostra se o kstuff aceita um pacote |
| [Verificar aplicação de PS5](PS5.md#verificar-aplicação-de-ps5) | PS5 | Mostra o que impede o arranque de uma aplicação |
| [Backup de disco de PS5](PS5.md#backup-de-disco-de-ps5) | PS5 | Une as partes de um disco num único pacote |
| [Atualizações de jogos](PS5.md#atualizações-de-jogos) | PS5 | Encontra, transfere e une atualizações oficiais |
| [Extrator de pacotes de PS4](PS4.md#extrator-de-pacotes-de-ps4) | PS4 | Extrai pacotes fake, outros pacotes com o código de acesso |
| [Detalhes na loja](PS4.md#detalhes-na-loja) | PS4 | Mostra a página da loja de um pacote |
| [Extrator de pacotes de PS3 e PSP](PS3.md#extrator-de-pacotes-de-ps3-e-psp) | PS3, PSP | Extrai todos os ficheiros |
| [Extrator de pacotes de PS Vita](PS-Vita.md#extrator-de-pacotes-de-ps-vita) | PS Vita | Extrai jogos, atualizações, expansões e temas |
| [Empacotador de PBP](PSP.md#empacotador-de-pbp) | PSP | Divide um ficheiro PBP nas suas partes e cria um novo |
| [Ficheiros PAK e pacotes STAR](PS2.md#ficheiros-pak-e-pacotes-star) | PS2, PSX | Mostra, extrai e cria estes ficheiros |

### Imagens de disco e editores

| Ferramenta | Consolas | Função |
| --- | --- | --- |
| [Conversor de BIN/CUE](PS1.md#conversor-de-bincue) | PS1, PS2 | Converte para ISO e WAV, une e divide faixas |
| [Conversor para POPS](PS1.md#conversor-para-pops) | PS1, PS2 | Converte imagens de PS1 em ficheiros VCD e vice-versa |
| [Conversor de CSO](PSP.md#conversor-de-cso) | PSP | Comprime imagens para CSO ou ZSO e descomprime-as |
| [Patch ESR](PS2.md#patch-esr) | PS2 | Prepara imagens de DVD para o ESR |
| [Ferramentas de ISO da PS3](PS3.md#ferramentas-de-iso-da-ps3) | PS3 | Cria, extrai, divide, une e desencripta imagens e aplica-lhes patches |
| [Editor de PARAM.SFO](Tools-for-all-consoles.md#editor-de-paramsfo) | PS3, PS4, PSP, PS Vita | Cria e edita ficheiros PARAM.SFO |
| [Editor de param.json e editor de manifest.json](PS5.md#editor-de-paramjson-e-editor-de-manifestjson) | PS5 | Cria e edita os dois ficheiros |
| [Conversor de cheats](PS2.md#conversor-de-cheats) | PS2 | Converte cheats PNACH em códigos RAW e vice-versa |

### Ficheiros e ficheiros do sistema

| Ferramenta | Consolas | Função |
| --- | --- | --- |
| [Renomear backups](Tools-for-all-consoles.md#renomear-backups) | Todas | Renomeia pastas, pacotes e imagens com um modelo |
| [Multimédia dos jogos](PS5.md#multimédia-dos-jogos) | PS5 | Mostra e reproduz os vídeos, sons, imagens e tipos de letra de um jogo |
| [Sons AT9](PS5.md#conversor-de-at9) | PS4, PS5 | Reproduz ficheiros AT9 e guarda-os como WAV |
| [Ficheiros de recursos (RCO)](PS5.md#ficheiros-de-recursos-rco) | PS4, PS5, PS Vita | Mostra e guarda imagens, sons e textos |
| [Cartões de memória](PS2.md#cartões-de-memória) | PS2 | Abre, cria e altera imagens de cartões de memória |
| [Backport](PS5.md#backport) | PS5 | Reduz a versão do SDK para que um jogo inicie num firmware mais antigo |
| [Aplicar assinatura fake](PS5.md#aplicar-assinatura-fake) | PS5 | Assina programas desencriptados para ativadores de homebrew |
| [Patch de bibliotecas](PS5.md#patch-de-bibliotecas) | PS5 | Aplica e cria patches BPS |
| [Desempacotador de PUP](PS4.md#desempacotador-de-pup) | PS4, PS5 | Divide uma atualização desencriptada nas suas partes |
| [Desempacotador de firmware da PS3, corretor de TAR e leitor de SELF](PS3.md#mais-ferramentas) | PS3 | Extrai atualizações, corrige ficheiros TAR, mostra o cabeçalho de programas |

## O que só o programa para computador faz

| Função | Motivo |
| --- | --- |
| Gravador de unidades USB | Grava diretamente na unidade. O iOS só permite que as aplicações trabalhem com os ficheiros de uma unidade USB. A [aplicação para Android](Android.md) tem esta ferramenta |
| Gravador de discos | O iOS não tem funções para unidades de disco |
| Disco rígido e menu da PSX | Precisam de acesso direto ao disco rígido. O iOS não dá esse acesso às aplicações |
| PPPwn | Envia tramas Ethernet. O iOS não permite que as aplicações o façam |
| Emuladores | O PS Multi Tools inicia emuladores para computador. Na biblioteca da aplicação, **Abrir com** passa um jogo de PS1, PS2 ou PSP para uma aplicação de emulação |
| Editor de projetos de pacote | Um projeto GP5 descreve pastas de um computador |
| Pacotes PS Classics | Precisam de ficheiros de emulador que só a versão completa para computador tem |
| Empacotador KELF, ferramentas CoreOS, ficheiros de recursos da PS3, conteúdo PFS da PS Vita, conversor de PBP e ISO | Estas ferramentas iniciam outros programas. O iOS não permite que as aplicações o façam |
| Criar sons AT9 | O codificador é um programa para Windows. A aplicação reproduz ficheiros AT9 e converte-os para WAV |
| Adaptador de cartão de memória da PS3 | O iOS não permite que a aplicação comunique com dispositivos USB. A aplicação trabalha com imagens de cartões de memória |
| Extrair ficheiros RAR | A licença do código RAR não é compatível com a licença da aplicação |
| Música, imagens de fundo e exportação da lista na biblioteca, backups na consola | A biblioteca da aplicação mostra os ficheiros do seu dispositivo e mantém-se simples por causa dos ecrãs pequenos |
