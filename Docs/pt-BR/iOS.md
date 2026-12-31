<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# iPhone e iPad

O PS Multi Tools funciona no iPhone, no iPhone Duo e no iPad com iOS 17, iPadOS 17 ou mais recente. Ele oferece a maioria das ferramentas do programa para computador, todos os downloads e guias e os mesmos 18 idiomas. O aplicativo não está na App Store. O PS Multi Tools no seu computador o instala com a sua própria Conta Apple, e [Instalação](Installation.md#iphone-e-ipad) mostra todos os passos.

![Página inicial, ferramentas e downloads em um iPhone](../images/ios-phone.png)

## Primeiros passos

- **Início** tem as ações mais comuns, o botão para arquivos, sua biblioteca e os consoles.
- **Ferramentas** lista tudo por finalidade, **Downloads** tem homebrew, payloads e firmware, e **Atividade** mostra as tarefas em execução e as concluídas.
- A página de um console tem o endereço, as ferramentas, os downloads e os guias dele.
- A busca encontra ferramentas, downloads e consoles, por exemplo “webman”, “iso” ou “kstuff”.
- Mantenha pressionado o ícone do aplicativo na tela inicial para abrir diretamente **Enviar pacotes**, **Enviar payloads**, **Arquivos do console** ou **Compartilhar jogos**.

As páginas principais ficam na parte de baixo da tela e, no iPhone Duo, na lateral. A partir do iPadOS 18, um iPad as mostra na parte de cima ou em uma barra lateral. Telas largas, como a de um iPad ou a tela interna do iPhone Duo, usam duas colunas: o que você preenche fica à esquerda, e o progresso e os resultados, à direita. Tudo o que você digitou permanece quando você dobra o dispositivo, gira a tela ou abre outra página.

![Página inicial e downloads na tela interna do iPhone Duo](../images/ios-duo.png)

## Permitir a rede local

Quando você se conecta a um console pela primeira vez, o iOS pergunta se o aplicativo pode encontrar dispositivos na sua rede local. Permita. Sem essa permissão, o aplicativo não consegue acessar nenhum console.

Você pode mudar a sua resposta depois nos ajustes do iOS: **Ajustes > Privacidade e Segurança > Rede Local > PS Multi Tools**.

## Enviar pacotes

O [Envio de PKG](PS5.md#envio-de-pkg) instala jogos, atualizações e expansões em um PS4 ou PS5. O dispositivo e o console precisam estar na mesma rede.

1. Inicie um instalador no console, por exemplo o Remote Package Installer no PS4 ou o etaHEN no PS5. A [tabela](PS5.md#envio-de-pkg) lista todos eles.
2. Abra **Enviar pacotes** e digite o endereço do console uma vez. O botão com a antena parabólica encontra esse endereço.
3. Pressione **Adicionar arquivos** e escolha pacotes do dispositivo, de uma unidade USB ou da nuvem. Você também pode compartilhar pacotes do aplicativo Arquivos com o PS Multi Tools.
4. Pressione **Enviar**.

O console baixa os pacotes do dispositivo. Continue na rede e deixe o aplicativo aberto até a página mostrar **Enviado**, porque o iOS pode pausar a transferência em segundo plano.

## Abrir um arquivo

| De onde | Como |
| --- | --- |
| PS Multi Tools | **Abrir arquivo** ou **Abrir pasta** na página inicial |
| O aplicativo Arquivos ou outro aplicativo | **Compartilhar** ou **Abrir em** e depois **PS Multi Tools** |
| Uma segunda janela na tela | Arraste os arquivos para a janela do PS Multi Tools |

O aplicativo analisa o conteúdo do arquivo e abre a ferramenta adequada. Se houver várias, você escolhe uma.

O iOS só dá ao aplicativo os arquivos que você escolhe, não os que estão ao lado deles. Escolha a pasta inteira quando uma ferramenta precisa de vários arquivos ou muda os nomes deles. Um arquivo CUE, por exemplo, precisa dos arquivos BIN dele: escolha todos juntos ou abra a pasta deles.

## Onde os arquivos ficam

- Os novos arquivos vão para o aplicativo Arquivos: **No Meu iPhone > PS Multi Tools** e, em um iPad, **No Meu iPad > PS Multi Tools**. Em **Configurações > Arquivos**, você pode mudar a pasta, por exemplo para uma unidade USB, uma pasta de rede ou o iCloud Drive.
- Cada resultado tem botões para abrir a pasta, compartilhar o arquivo e abri-lo com outra ferramenta.
- O aplicativo só tem acesso aos arquivos e às pastas que você escolhe. Ele guarda as pastas da biblioteca e do servidor de rede até você removê-las.
- Antes de substituir um arquivo, a ferramenta pede confirmação.
- O iOS exclui a pasta **PS Multi Tools** junto com o aplicativo. Antes de excluir o aplicativo, mova os arquivos que você quer manter. Para uma nova versão, isso não é necessário: [instale-a por cima da antiga](Installation.md#renovar-ou-atualizar-o-aplicativo).

## Biblioteca

A biblioteca mostra em um só lugar os jogos, pacotes e imagens de disco de todos os consoles, com capas, IDs, versões e tamanhos. Pressione **Adicionar pasta** e escolha uma pasta no dispositivo, em uma unidade USB ou na rede. O aplicativo também lê as subpastas.

- Os botões na parte de cima filtram por console e grupo, e o campo filtra por título ou ID.
- Toque em uma capa para ver os detalhes e as ferramentas adequadas, por exemplo o Envio de PKG.
- Nos detalhes, **Abrir com** passa um jogo de PS1, PS2 ou PSP para outro aplicativo, por exemplo um emulador.
- Os títulos dos jogos de PS1 e PS2 vêm dos arquivos `ps1ids.txt` e `ps2ids.txt`. Se **Configurações > Listas de títulos** não mostrar nenhum número de jogos para eles, adicione ali os seus próprios arquivos. O programa completo para computador tem esses arquivos na pasta `Tools`.

## Tarefas

Transferências, downloads e conversões continuam quando você sai da página. Quando você abre outro aplicativo, isso depende da versão do iOS:

| Versão | O que acontece |
| --- | --- |
| iOS 26 ou mais recente | A tarefa continua. O iOS mostra o progresso dela e permite interrompê-la |
| iOS 17 e 18 | O iOS pausa o aplicativo depois de cerca de meio minuto. A tarefa continua quando você abre o aplicativo novamente |

O aplicativo mantém a tela ligada enquanto uma tarefa está em execução, porque o iOS pausa o aplicativo logo depois que a tela é desligada. O iOS também pode pausar uma tarefa para economizar energia. Uma mensagem avisa sobre isso, e a tarefa continua quando você abre o aplicativo. Se um console ou servidor já tiver encerrado a conexão, pressione **Tentar novamente**: os downloads continuam de onde pararam.

O aplicativo grava todos os erros em um arquivo de log. Em **Configurações > Sobre o PS Multi Tools > Arquivos de log**, você pode compartilhá-lo para [relatar um problema](Troubleshooting.md#relatar-um-problema).

## Ferramentas

Os links levam à descrição de cada ferramenta. Os passos são os mesmos do computador. Vídeos WebM, por exemplo os que o PS5 grava, precisam do iOS 17.4 ou mais recente.

### Conexão com o console

| Ferramenta | Consoles | Função |
| --- | --- | --- |
| [Procurar consoles](Tools-for-all-consoles.md#procurar-consoles) | PS3, PS4, PS5 | Procura na rede e salva os endereços para todas as ferramentas |
| [Envio de PKG](PS5.md#envio-de-pkg) | PS4, PS5 | Instala pacotes pela rede |
| [Envio de payloads](PS5.md#envio-de-payloads) | PS4, PS5 | Envia payloads, e jogos de PS2 para o loader do mast1c0re |
| [Navegador FTP](Tools-for-all-consoles.md#navegador-ftp) | PS3, PS4, PS5 | Copia, renomeia e exclui arquivos no console |
| [Capturas de tela e vídeos](Tools-for-all-consoles.md#capturas-de-tela-e-vídeos) | PS4, PS5 | Copia as capturas e os vídeos para o dispositivo ou para a sua fototeca e salva as imagens HDR como JPG |
| [Compartilhar com o PS3](PS3.md#compartilhar-com-o-ps3) | PS3 | Permite jogar no PS3 os backups do dispositivo enquanto o aplicativo está aberto |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Inicia e ejeta jogos, instala pacotes, abre a interface web |
| [Informações do console e ações rápidas](PS5.md#ferramentas-para-o-console) | PS5 | Lê versões e temperaturas, desativa e ativa o kstuff |
| [Verificação de portas](PS5.md#ferramentas-para-o-console) | PS5 | Mostra quais serviços respondem |
| [Log do kernel](PS5.md#ferramentas-para-o-console) | PS5 | Mostra o log em tempo real, com filtros |
| [Dump por FTP](PS5.md#ferramentas-para-o-console) | PS5 | Copia o jogo em execução, um disco, qualquer pasta ou bibliotecas do sistema |
| [Gerenciador de homebrew](PS5.md#gerenciador-de-homebrew) | PS5 | Instala e edita o homebrew do payload websrv |
| [Gerenciador de notificações](PS5.md#funções-que-alteram-bancos-de-dados) | PS5 | Adiciona atalhos às notificações |
| [Configurações do etaHEN](PS5.md#ferramentas-para-o-console) | PS5 | Altera as configurações do etaHEN |
| [Bloquear atualizações de aplicativos](PS5.md#funções-que-alteram-bancos-de-dados) | PS5 | Impede que o PS5 peça a atualização de um aplicativo |
| [Ferramentas do YouTube](PS5.md#ferramentas-para-o-console) | PS5 | Arquivo de dados, atualização por USB, instalação e payloads para o Y2JB |
| [Instalador do navegador da web](PS5.md#funções-que-alteram-bancos-de-dados) | PS5 | Coloca o navegador da web na tela inicial |
| [Descriptografador de SELF](PS5.md#descriptografador-de-self) | PS5 | Envia um payload de descriptografia e mostra as mensagens dele |
| [Compilador de payloads](PS5.md#compilador-de-payloads) | PS5 | Compila no GitHub dois payloads com as suas configurações |

### Pacotes

| Ferramenta | Consoles | Função |
| --- | --- | --- |
| [Informações do pacote](Tools-for-all-consoles.md#informações-do-pacote) | Todos | Mostra título, versões, imagens, arquivos e troféus |
| [Unir pacotes divididos](PS5.md#unir-pacotes-divididos) | PS4, PS5 | Une as partes de um jogo ou de uma atualização |
| [Criar pacote de PS5](PS5.md#criar-pacote-de-ps5) | PS5 | Transforma a pasta de um aplicativo em um pacote com assinatura fake |
| [Atalho na tela inicial](PS5.md#atalho-na-tela-inicial) | PS5 | Cria um pacote que abre uma página da web ou um aplicativo |
| [Visualizador de pacotes de PS5](PS5.md#visualizador-de-pacotes-de-ps5) | PS5 | Mostra o conteúdo de um pacote e salva partes dele |
| [Extrair pacote de PS5](PS5.md#extrair-pacote-de-ps5) | PS5 | Extrai pacotes com assinatura fake, outros pacotes com o código de acesso |
| [Verificar pacote de PS5](PS5.md#verificar-pacote-de-ps5) | PS5 | Mostra se o kstuff aceita um pacote |
| [Verificar aplicativo de PS5](PS5.md#verificar-aplicativo-de-ps5) | PS5 | Mostra o que impede um aplicativo de iniciar |
| [Backup de disco de PS5](PS5.md#backup-de-disco-de-ps5) | PS5 | Une as partes de um disco em um único pacote |
| [Atualizações de jogos](PS5.md#atualizações-de-jogos) | PS5 | Encontra, baixa e une atualizações oficiais |
| [Extrator de pacotes de PS4](PS4.md#extrator-de-pacotes-de-ps4) | PS4 | Extrai pacotes fake, outros pacotes com o código de acesso |
| [Detalhes na loja](PS4.md#detalhes-na-loja) | PS4 | Mostra a página da loja de um pacote |
| [Extrator de pacotes de PS3 e PSP](PS3.md#extrator-de-pacotes-de-ps3-e-psp) | PS3, PSP | Extrai todos os arquivos |
| [Extrator de pacotes de PS Vita](PS-Vita.md#extrator-de-pacotes-de-ps-vita) | PS Vita | Extrai jogos, atualizações, expansões e temas |
| [Empacotador de PBP](PSP.md#empacotador-de-pbp) | PSP | Desmonta um arquivo PBP e cria um novo |
| [Arquivos PAK e pacotes STAR](PS2.md#arquivos-pak-e-pacotes-star) | PS2, PSX | Mostra, extrai e cria esses arquivos |

### Imagens de disco e editores

| Ferramenta | Consoles | Função |
| --- | --- | --- |
| [Conversor de BIN/CUE](PS1.md#conversor-de-bincue) | PS1, PS2 | Converte para ISO e WAV, une e divide faixas |
| [Conversor para POPS](PS1.md#conversor-para-pops) | PS1, PS2 | Converte imagens de PS1 em arquivos VCD e vice-versa |
| [Conversor de CSO](PSP.md#conversor-de-cso) | PSP | Compacta imagens em CSO ou ZSO e as descompacta |
| [Patch ESR](PS2.md#patch-esr) | PS2 | Prepara imagens de DVD para o ESR |
| [Ferramentas de ISO do PS3](PS3.md#ferramentas-de-iso-do-ps3) | PS3 | Cria, extrai, divide, une e descriptografa imagens e aplica patches a elas |
| [Editor de PARAM.SFO](Tools-for-all-consoles.md#editor-de-paramsfo) | PS3, PS4, PSP, PS Vita | Cria e edita arquivos PARAM.SFO |
| [Editor de param.json e editor de manifest.json](PS5.md#editor-de-paramjson-e-editor-de-manifestjson) | PS5 | Cria e edita os dois arquivos |
| [Conversor de cheats](PS2.md#conversor-de-cheats) | PS2 | Converte cheats PNACH em códigos RAW e vice-versa |

### Arquivos e arquivos do sistema

| Ferramenta | Consoles | Função |
| --- | --- | --- |
| [Renomear backups](Tools-for-all-consoles.md#renomear-backups) | Todos | Renomeia pastas, pacotes e imagens conforme um padrão |
| [Mídia dos jogos](PS5.md#mídia-dos-jogos) | PS5 | Mostra e reproduz os vídeos, sons, imagens e fontes de um jogo |
| [Sons AT9](PS5.md#conversor-de-at9) | PS4, PS5 | Reproduz arquivos AT9 e os salva como WAV |
| [Arquivos de recursos (RCO)](PS5.md#arquivos-de-recursos-rco) | PS4, PS5, PS Vita | Mostra e salva imagens, sons e textos |
| [Cartões de memória](PS2.md#cartões-de-memória) | PS2 | Abre, cria e altera imagens de cartões de memória |
| [Backport](PS5.md#backport) | PS5 | Reduz a versão do SDK para que um jogo inicie em um firmware mais antigo |
| [Aplicar assinatura fake](PS5.md#aplicar-assinatura-fake) | PS5 | Assina programas descriptografados para habilitadores de homebrew |
| [Patch de bibliotecas](PS5.md#patch-de-bibliotecas) | PS5 | Aplica e cria patches BPS |
| [Desempacotador de PUP](PS4.md#desempacotador-de-pup) | PS4, PS5 | Divide uma atualização descriptografada em suas partes |
| [Desempacotador de firmware do PS3, corretor de TAR e leitor de SELF](PS3.md#mais-ferramentas) | PS3 | Extrai atualizações, corrige arquivos TAR, mostra o cabeçalho de programas |

## O que só o programa para computador faz

| Função | Motivo |
| --- | --- |
| Gravador de unidades USB | Ele grava diretamente na unidade. O iOS só permite que aplicativos trabalhem com os arquivos de uma unidade USB. O [aplicativo para Android](Android.md) tem esta ferramenta |
| Gravador de discos | O iOS não tem funções para unidades de disco |
| Disco rígido e menu do PSX | Eles precisam de acesso direto ao disco rígido. O iOS não dá esse acesso a aplicativos |
| PPPwn | Ele envia quadros Ethernet. O iOS não permite que aplicativos façam isso |
| Emuladores | O PS Multi Tools inicia emuladores para computador. Na biblioteca do aplicativo, **Abrir com** passa um jogo de PS1, PS2 ou PSP para um aplicativo emulador |
| Editor de projetos de pacote | Um projeto GP5 descreve pastas de um computador |
| Pacotes PS Classics | Eles precisam de arquivos de emulador que só a versão completa para computador tem |
| Empacotador KELF, ferramentas CoreOS, arquivos de recursos do PS3, conteúdo PFS do PS Vita, conversor de PBP e ISO | Estas ferramentas iniciam outros programas. O iOS não permite que aplicativos façam isso |
| Criar sons AT9 | O codificador é um programa para Windows. O aplicativo reproduz arquivos AT9 e os converte em WAV |
| Adaptador de cartão de memória do PS3 | O iOS não permite que o aplicativo se comunique com dispositivos USB. O aplicativo trabalha com imagens de cartões de memória |
| Extrair arquivos RAR | A licença do código RAR não é compatível com a licença do aplicativo |
| Música, planos de fundo e exportação da lista na biblioteca, backups no console | A biblioteca do aplicativo mostra os arquivos do seu dispositivo e é mantida simples por causa das telas pequenas |
