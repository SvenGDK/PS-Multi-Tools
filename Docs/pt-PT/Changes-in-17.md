<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Novidades da versão 17

## Versão 17.1

### Novidades

- Uma [aplicação para iPhone e iPad](iOS.md) leva a maioria das ferramentas, todas as transferências e todos os guias para o iOS 17 e versões mais recentes. Também se adapta ao iPhone Duo. A aplicação não está na App Store. [Instale-a com a sua própria conta Apple](Installation.md#iphone-e-ipad).
- Uma [aplicação para Android](Android.md) leva tudo isto para telemóveis, dobráveis e tablets com Android 8 ou mais recente.
- O PS Multi Tools [instala estas aplicações](Tools-for-all-consoles.md#aplicação-para-telemóvel-e-tablet) no seu dispositivo. Assina a aplicação para iPhone e iPad com a sua conta Apple, por isso não precisa de mais nenhum programa. Os dispositivos Android só precisam de um cabo ou de um código QR.
- O [Envio de PKG](PS5.md#envio-de-pkg) também instala pacotes numa PS4. Funciona com o Remote Package Installer, o GoldHEN, o etaHEN, o ezRemote e o recetor do pkg-sender. Envia vários pacotes seguidos e une pacotes divididos durante o envio.
- [Procurar consolas](Tools-for-all-consoles.md#procurar-consolas) encontra uma PS3, PS4 ou PS5 na sua rede e preenche o respetivo endereço.
- [Capturas de ecrã e vídeos](Tools-for-all-consoles.md#capturas-de-ecrã-e-vídeos) copia as suas capturas de uma PS4 ou PS5 e converte as capturas HDR em JPG.
- O PS Multi Tools mostra imagens JPEG XR (`.jxr`).
- Todos os guias estão disponíveis em 18 idiomas, neste repositório e em [psmulti.tools](https://psmulti.tools).
- Os scripts de instalação para Linux e FreeBSD mostram as mensagens no idioma do seu sistema.

### Problemas corrigidos

PS5 e PS4:

- A biblioteca da PS5 abre **Mais ações** para pastas de jogos. Antes, o programa encerrava nesse momento. [moisesbueno](https://github.com/moisesbueno) encontrou este problema e enviou uma correção.
- **Criar pacote de PS5** inclui todos os ficheiros de uma pasta. Antes, faltavam no pacote os ficheiros ao lado de um programa com uma cópia legível na pasta `decrypted`.
- **Extrair pacote de PS5** lê mais uma forma de ficheiros comprimidos, que pode aparecer em pacotes de outras ferramentas.
- **Verificar pacote de PS5** também mostra o relatório quando o ID do conteúdo do pacote está danificado.
- **Unir pacotes divididos** encontra todos os outros pacotes de uma pasta quando um deles está danificado e reconhece sempre quando a última parte está incompleta.
- **Atualizações de jogos** e **Unir pacotes divididos** também unem atualizações que só têm dois ficheiros, por exemplo a do YouTube.
- A biblioteca da PS5 e **Renomear backups** mantêm juntos os dois ficheiros de uma atualização deste tipo.
- A página **Atualizações de jogos** volta a perguntar quando um servidor apresenta um certificado diferente daquele que aceitou.
- O **Gestor de homebrew** lê e guarda caminhos como `${window.workingDir}/media` em `homebrew.js`. Também mostra as variáveis de ambiente dos scripts que lhes chamam `ENV`. As ROMs e os ficheiros multimédia podem ficar fora da pasta do homebrew, por exemplo em `/mnt/usb0/roms`. Os comentários nos argumentos já não estragam o script quando o guarda.
- O **Editor de param.json** e o **Editor de manifest.json** indicam o que fazer quando um ficheiro tem um texto no lugar de uma lista. Pedem confirmação antes de um novo ficheiro substituir outro.
- O **Registo do kernel** só filtra pelo texto que vê. Os números de prioridade ocultos já não contam.
- O **Compilador de payloads** espera quando o GitHub tem uma falha breve. Antes, comunicava um erro, embora a compilação continuasse.
- O **Desempacotador de PUP** indica todas as partes com um checksum incorreto.
- A página **Ficheiros de recursos (RCO)** indica os itens danificados e deixa-os de fora. Antes, guardava os respetivos bytes comprimidos sem qualquer aviso.

Outras consolas:

- As **Ferramentas de ISO da PS3** indicam que parte de um ficheiro dividido falta quando cria uma imagem ou une as partes. Antes, a nova imagem ficava incompleta sem qualquer aviso.
- As **Ferramentas de ISO da PS3** desencriptam imagens sem o programa ps3dec. No Windows, este danificava setores isolados fora das áreas encriptadas. Agora, a página mostra o progresso e deteta uma chave errada antes de gravar a imagem.
- As **Ferramentas de ISO da PS3** eliminam as partes antigas ou o ficheiro completo antigo quando extraem um ficheiro com o mesmo nome. Antes, as partes antigas e as novas misturavam-se. Uma nova imagem já não contém dois ficheiros com o mesmo nome.
- O **Corretor de TAR** grava o mesmo proprietário que os ficheiros TAR da própria Sony têm. Antes, o ID do utilizador estava errado.
- A página **webMAN MOD** nunca mostra as temperaturas de outra consola por baixo de um novo endereço.
- O **Conversor de BIN/CUE** avisa quando as opções não servem para nenhuma faixa de um disco e continua com o próximo disco.
- O **Conversor de BIN/CUE** e o **Conversor para POPS** tratam um ficheiro CUE e os ficheiros BIN da mesma pasta como um único disco quando os adiciona em conjunto. Antes, cada ficheiro tornava-se uma tarefa separada.
- O **Conversor de CSO** escolhe a direção certa quando larga um ficheiro na página.
- A página **Cartões de memória** calcula e liberta corretamente o espaço de cartões danificados quando dois itens levam à mesma pasta. Os nomes com um espaço no início ou no fim levam ao ficheiro certo.
- O **Navegador FTP** mantém os espaços no fim de um nome. Eliminar `/data/a ` já não afeta `/data/a`. Renomear um ficheiro nunca substitui outro.
- As imagens DAX, os discos UDF, os ficheiros PAK e os ficheiros CUE danificados geram uma mensagem clara.

Todas as páginas:

- Um ficheiro que largue duas vezes numa lista já não remove os outros ficheiros da lista.
- Aparece uma mensagem clara quando já existe uma pasta com o nome de um novo ficheiro.
- Os campos para ficheiros e pastas aceitam caminhos que terminam com um espaço, o que é importante no Linux e no macOS.
- As bibliotecas mostram as capas assim que as ativa nas definições.
- O botão **Testar** ao lado do endereço de uma consola só mostra a resposta para o endereço que vê.

## Novidades da versão 17.0

- Uma única janela com barra lateral em vez de muitas janelas separadas. Cada consola tem a biblioteca, as ferramentas, as transferências, a ligação e os guias numa só página.
- 18 idiomas, também com escrita da direita para a esquerda. O programa inicia no idioma do sistema.
- Quatro temas: Meia-noite, Grafite, Azul profundo e Claro.
- Pesquisa em todas as ferramentas, transferências e consolas com Ctrl+K (no macOS, Cmd+K).
- Pode largar ficheiros e pastas em qualquer lugar. O programa reconhece-os pelo conteúdo.
- Cada tarefa mostra o progresso, um registo e um botão para cancelar. A página Atividade lista todas as tarefas e transferências.
- As transferências acompanham a versão mais recente no GitHub, continuam após uma interrupção e são verificadas com SHA-256.
- Software do sistema mais recente para PS3, PS4, PS5 e PS Vita, diretamente da Sony.
- As bibliotecas memorizam as suas pastas, guardam as capas ao lado dos backups para o webMAN MOD e guardam a lista como tabela.
- Os links para ficheiros e pastas funcionam em todas as bibliotecas e ferramentas, por exemplo para jogos noutra unidade.
- Os ficheiros `.pkg` podem ser abertos com um duplo clique.
- Um ficheiro comprimido separado com emuladores para Windows, Linux e macOS.
- Os pacotes de PS5 são criados sem as ferramentas de publicação. O pacote e todos os seus programas recebem a assinatura fake para consolas com `kstuff`.
- Os pacotes e as pastas de aplicações de PS5 podem ser verificados antes de irem para a consola. A verificação indica que programas não podem ser iniciados e encontra ficheiros danificados.
- As partes de um disco de PS5 são unidas num único pacote e verificadas com os checksums do disco.
- O site [psmulti.tools](https://psmulti.tools) mostra todas as ferramentas e a documentação.
- O programa atualiza-se sozinho em todos os sistemas. Se algo correr mal, a versão antiga permanece completa.

## Alterações técnicas na versão 17.0

- .NET 10 com C# 14 e Avalonia 12.
- O runtime do .NET faz parte do programa. No Windows e no macOS, não é preciso instalar nada antes do primeiro arranque.
- A maioria dos programas externos foi substituída por código próprio. Os restantes estão em [Programas externos](External-programs.md). Assim, as funções também trabalham da mesma forma em todos os sistemas.
- O browser Chromium incorporado foi removido. As páginas usam o componente web do sistema.
- As definições estão na pasta do utilizador e já não ao lado do programa. As definições antigas são importadas.

## Problemas corrigidos na versão 17.0

| Problema | Solução |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Capas e pastas de rede na PS3 | As bibliotecas guardam as capas como imagens ao lado dos backups. A biblioteca da PS3 lê a partir da consola o disco rígido, as unidades USB e as pastas de rede do ps3netsrv. Uma nova página renomeia backups |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) O criador de pacotes PS Classics termina inesperadamente | O criador foi reescrito e não precisa de nenhum programa `crc` |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) A versão para macOS não inicia | A versão para macOS usava partes feitas para Linux. Agora, é uma aplicação completa de Mac para Apple Silicon e Intel, com assinatura, menu próprio e os atalhos do macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) Pacotes de PS5 no formato FIH | A biblioteca, o visualizador e as informações do pacote aceitam esse formato |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Campos pouco claros ao desencriptar uma imagem de PS3 | Cada operação tem a sua própria página, com campos identificados |

### Programa inteiro

- A procura de atualizações indicava sempre “Atualização encontrada” e, sem ligação, “atualizado”.
- Os ficheiros, as pastas e o ficheiro de definições só eram encontrados quando o programa era iniciado a partir da sua própria pasta.
- Uma única pasta ilegível ou um único ficheiro danificado fazia o programa encerrar durante o carregamento de uma biblioteca. Agora, estes itens aparecem como ignorados, com o motivo.
- A cópia de um backup indicava sempre “sucesso”, mesmo depois de um erro. No Linux e no macOS, a cópia ia para o lugar errado.
- Carregar bibliotecas, procurar pacotes e transferir por FTP bloqueava a janela durante segundos ou minutos.
- A música continuava depois de uma janela ser fechada, e a falta de um leitor fazia o programa encerrar.
- As transferências continuavam de forma invisível depois de a respetiva janela ser fechada ou substituíam um ficheiro sem perguntar.
- As definições alteradas perdiam-se quando o ficheiro de definições ainda não existia.
- No Linux e no macOS, os programas ficavam sem permissão de execução após uma atualização.
- No FreeBSD, o programa não tinha som e as páginas indicavam pacotes que o FreeBSD não tem. Agora, o som, as unidades USB, a gravação de discos, o servidor de rede para a PS3 e os programas do Windows funcionam neste sistema.

### PS1, PS2 e cartões de memória

- A pesquisa alargada de IDs de título nunca encontrava nenhum. Os discos com outros nomes de pasta ou com IDs japoneses, coreanos e asiáticos ficavam sem título.
- As imagens CSO apareciam sem ID, título e capa.
- “Enviar para PS4 ou PS5” colocava o jogo no campo para payloads.
- Os ficheiros de BIOS eram copiados para o lugar errado, por isso o ePSXe voltava a pedir o ficheiro em cada arranque.
- O conversor para POPS gravava tempos errados para alguns discos e deixava dados aleatórios no silêncio que adiciona.

### PS3

- A desencriptação de imagens nunca funcionou no Linux.
- O desempacotador de firmware parava a meio de ficheiros de firmware mais recentes.
- O `fwpkg` incluído cortava o fim dos pacotes CoreOS ao encriptá-los.
- O extrator de recursos não podia funcionar, porque faltavam os respetivos ficheiros de definição.
- As listas de pastas para ps3netsrv só mostravam a primeira pasta na consola.

### PS4

- Os pacotes de homebrew e os pacotes de outras consolas faziam a biblioteca encerrar.
- “Parar PPPwn” iniciava um segundo PPPwn. No Linux e no macOS, o PPPwn não funcionava de forma alguma.
- No Linux e no macOS, o extrator de pacotes não iniciava.
- Criador de pacotes PS Classics: não funcionava no Windows, usava os ficheiros errados para o cartão de memória e a configuração, perdia definições, incluía imagens distorcidas e indicava sucesso ou falha ao acaso.

### PS5

- Renomear um jogo ou mudar o tipo dele removia do `param.json` todos os valores que o programa não conhecia.
- Os pacotes no formato FIH eram ignorados, e a janela de progresso continuava aberta.
- Um único backup danificado impedia a biblioteca de carregar o resto.
- Bloquear atualizações de aplicações, Gestor de notificações e Instalador do browser eliminavam a base de dados na consola antes de a nova chegar. Se a ligação falhasse, a consola podia ficar sem ela.
- “Verificar antes de instalar” do instalador do browser e o dump por FTP não conseguiam estabelecer ligação.
- Os criadores de atalhos e de pacotes indicavam “PKG criado!” depois de uma falha.
- Uma pasta num projeto de pacote recebia o nome da pasta superior.

### PSX DVR

- As páginas da PSX não tinham nenhuma função na versão 16. Todas as funções da versão 15 estão de volta, agora também para Linux.
- A versão 15 usava a primeira unidade que parecia certa. Agora, é o utilizador que escolhe a unidade, e esta é verificada novamente antes de cada alteração.
- A instalação continuava depois de um erro de um programa externo. Agora, é interrompida e mostra a mensagem.

### PSP e PS Vita

- Os números em ficheiros PARAM.SFO eram lidos incorretamente, por exemplo a região.
- O `pspdecrypt`, de que os pacotes de PSP para a PS4 precisam, não iniciava em distribuições Linux atuais.
- O `pkg2zip` para Linux só iniciava em distribuições a partir de 2023.
- Em Macs com processador Apple, `pkg2zip` e `rcomage` precisavam do Rosetta.

## Removido na versão 17.0

- O navegador do NoPayStation com licenças automáticas e a pesquisa online de chaves zRIF. O Extrator de pacotes de PS Vita usa a chave zRIF que introduzir.
- O patch DNAS para jogos de PS2.
- A página para imagens de backup da PS Vita (`.psvimg`), que só dizia “Ainda não disponível”.
- Transferências que já não existem em lado nenhum.
- O ffplay, o npcap e o Chromium que vinham incluídos. O próprio programa reproduz os sons, e o Npcap vem da página oficial.
