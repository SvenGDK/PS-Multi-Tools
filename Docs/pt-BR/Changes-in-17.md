<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Novidades da versão 17

## Versão 17.1

### Novidades

- Um [aplicativo para iPhone e iPad](iOS.md) leva a maioria das ferramentas, todos os downloads e todos os guias para o iOS 17 e versões mais recentes. Ele também se adapta ao iPhone Duo. O aplicativo não está na App Store. Você o [instala com a sua própria Conta Apple](Installation.md#iphone-e-ipad).
- Um [aplicativo para Android](Android.md) leva tudo isso para celulares, dobráveis e tablets com Android 8 ou mais recente.
- O PS Multi Tools [instala esses aplicativos](Tools-for-all-consoles.md#aplicativo-para-celular-e-tablet) no seu dispositivo. Ele assina o aplicativo para iPhone e iPad com a sua Conta Apple, por isso você não precisa de nenhum outro programa. Dispositivos Android só precisam de um cabo ou de um código QR.
- O [Envio de PKG](PS5.md#envio-de-pkg) também instala pacotes em um PS4. Ele funciona com o Remote Package Installer, o GoldHEN, o etaHEN, o ezRemote e o receptor do pkg-sender. Ele envia vários pacotes em sequência e une pacotes divididos durante o envio.
- [Procurar consoles](Tools-for-all-consoles.md#procurar-consoles) encontra um PS3, PS4 ou PS5 na sua rede e preenche o endereço dele.
- [Capturas de tela e vídeos](Tools-for-all-consoles.md#capturas-de-tela-e-vídeos) copia suas capturas de um PS4 ou PS5 e converte as capturas HDR em JPG.
- O PS Multi Tools mostra imagens JPEG XR (`.jxr`).
- Todos os guias estão disponíveis em 18 idiomas, neste repositório e em [psmulti.tools](https://psmulti.tools).
- Os scripts de instalação para Linux e FreeBSD mostram as mensagens no idioma do seu sistema.

### Problemas corrigidos

PS5 e PS4:

- A biblioteca do PS5 abre **Mais ações** para pastas de jogos. Antes, o programa fechava nesse momento. [moisesbueno](https://github.com/moisesbueno) encontrou este problema e enviou uma correção.
- **Criar pacote de PS5** inclui todos os arquivos de uma pasta. Antes, faltavam no pacote os arquivos ao lado de um programa com uma cópia legível na pasta `decrypted`.
- **Extrair pacote de PS5** lê mais uma forma de arquivos compactados, que pode aparecer em pacotes de outras ferramentas.
- **Verificar pacote de PS5** também mostra o relatório quando o ID do conteúdo do pacote está danificado.
- **Unir pacotes divididos** encontra todos os outros pacotes de uma pasta quando um deles está danificado e sempre reconhece quando a última parte está incompleta.
- **Atualizações de jogos** e **Unir pacotes divididos** também unem atualizações que só têm dois arquivos, por exemplo a do YouTube.
- A biblioteca do PS5 e **Renomear backups** mantêm juntos os dois arquivos de uma atualização desse tipo.
- A página **Atualizações de jogos** pergunta novamente quando um servidor mostra um certificado diferente do que você aceitou.
- O **Gerenciador de homebrew** lê e salva caminhos como `${window.workingDir}/media` em `homebrew.js`. Ele também mostra as variáveis de ambiente de scripts que as chamam de `ENV`. ROMs e arquivos de mídia podem ficar fora da pasta do homebrew, por exemplo em `/mnt/usb0/roms`. Comentários nos argumentos não quebram mais o script quando você o salva.
- O **Editor de param.json** e o **Editor de manifest.json** dizem o que fazer quando um arquivo tem um texto no lugar de uma lista. Eles perguntam antes que um novo arquivo substitua outro.
- O **Log do kernel** só filtra pelo texto que você vê. Os números de prioridade ocultos não contam mais.
- O **Compilador de payloads** espera quando o GitHub tem uma falha breve. Antes, ele informava um erro, embora a compilação continuasse.
- O **Desempacotador de PUP** informa todas as partes com checksum incorreto.
- A página **Arquivos de recursos (RCO)** mostra quais itens estão danificados e os deixa de fora. Antes, os bytes compactados deles eram salvos sem nenhum aviso.

Outros consoles:

- As **Ferramentas de ISO do PS3** informam qual parte de um arquivo dividido falta quando você cria uma imagem ou une as partes. Antes, a nova imagem ficava incompleta sem nenhum aviso.
- As **Ferramentas de ISO do PS3** descriptografam imagens sem o programa ps3dec. No Windows, ele danificava setores isolados fora das áreas criptografadas. Agora a página mostra o progresso e detecta uma chave errada antes de gravar a imagem.
- As **Ferramentas de ISO do PS3** excluem as partes antigas ou o arquivo completo antigo quando extraem um arquivo com o mesmo nome. Antes, partes antigas e novas se misturavam. Uma nova imagem não contém mais dois arquivos com o mesmo nome.
- O **Corretor de TAR** grava o mesmo proprietário dos arquivos TAR da própria Sony. Antes, o ID do usuário estava errado.
- A página **webMAN MOD** nunca mostra as temperaturas de outro console abaixo de um novo endereço.
- O **Conversor de BIN/CUE** avisa quando as opções não servem para nenhuma faixa de um disco e continua com o próximo disco.
- O **Conversor de BIN/CUE** e o **Conversor para POPS** tratam um arquivo CUE e os arquivos BIN da mesma pasta como um único disco quando você os adiciona juntos. Antes, cada arquivo virava uma tarefa separada.
- O **Conversor de CSO** escolhe a direção certa quando você solta um arquivo na página.
- A página **Cartões de memória** calcula e libera corretamente o espaço de cartões danificados quando dois itens levam à mesma pasta. Nomes com um espaço no início ou no fim levam ao arquivo certo.
- O **Navegador FTP** mantém os espaços no fim de um nome. Excluir `/data/a ` não afeta mais `/data/a`. Renomear um arquivo nunca substitui outro.
- Imagens DAX, discos UDF, arquivos PAK e arquivos CUE danificados geram uma mensagem clara.

Todas as páginas:

- Um arquivo que você solta duas vezes em uma lista não remove mais os outros arquivos da lista.
- Uma mensagem clara aparece quando já existe uma pasta com o nome de um novo arquivo.
- Os campos para arquivos e pastas aceitam caminhos que terminam com um espaço, o que é importante no Linux e no macOS.
- As bibliotecas mostram as capas assim que você as ativa nas configurações.
- O botão **Testar** ao lado do endereço de um console só mostra a resposta para o endereço que você vê.

## Novidades da versão 17.0

- Uma única janela com barra lateral em vez de muitas janelas separadas. Cada console tem a biblioteca, as ferramentas, os downloads, a conexão e os guias em uma só página.
- 18 idiomas, inclusive com escrita da direita para a esquerda. O programa inicia no idioma do sistema.
- Quatro temas: Meia-noite, Grafite, Azul profundo e Claro.
- Busca em todas as ferramentas, downloads e consoles com Ctrl+K (no macOS, Cmd+K).
- Arquivos e pastas podem ser soltos em qualquer lugar. O programa os reconhece pelo conteúdo.
- Cada tarefa mostra o progresso, um log e um botão para cancelar. A página Atividade lista todas as tarefas e todos os downloads.
- Os downloads acompanham a versão mais recente no GitHub, continuam após uma interrupção e são verificados com SHA-256.
- Software do sistema mais recente para PS3, PS4, PS5 e PS Vita, direto da Sony.
- As bibliotecas guardam suas pastas, salvam as capas na pasta dos backups para o webMAN MOD e salvam a lista como tabela.
- Links para arquivos e pastas funcionam em todas as bibliotecas e ferramentas, por exemplo para jogos em outra unidade.
- Arquivos `.pkg` podem ser abertos com um clique duplo.
- Um arquivo compactado separado com emuladores para Windows, Linux e macOS.
- Os pacotes de PS5 são criados sem as ferramentas de publicação. O pacote e todos os programas dele recebem a assinatura fake para consoles com `kstuff`.
- Pacotes e pastas de aplicativos de PS5 podem ser verificados antes de ir para o console. A verificação mostra quais programas não podem ser iniciados e encontra arquivos danificados.
- As partes de um disco de PS5 são unidas em um único pacote e verificadas com os checksums do disco.
- O site [psmulti.tools](https://psmulti.tools) mostra todas as ferramentas e a documentação.
- O programa se atualiza sozinho em todos os sistemas. Se algo der errado, a versão antiga permanece completa.

## Mudanças técnicas na versão 17.0

- .NET 10 com C# 14 e Avalonia 12.
- O runtime do .NET faz parte do programa. No Windows e no macOS, nada precisa ser instalado antes da primeira inicialização.
- A maioria dos programas externos foi substituída por código próprio. Os restantes estão em [Programas externos](External-programs.md). Assim, as funções também trabalham da mesma forma em todos os sistemas.
- O navegador Chromium incorporado foi removido. As páginas usam o componente web do sistema.
- As configurações ficam na pasta do usuário, e não mais na pasta do programa. As configurações antigas são transferidas.

## Problemas corrigidos na versão 17.0

| Problema | Solução |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Capas e pastas de rede no PS3 | As bibliotecas salvam as capas como imagens na pasta dos backups. A biblioteca do PS3 lê do console o disco rígido, as unidades USB e as pastas de rede do ps3netsrv. Uma nova página renomeia backups |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) O criador de pacotes PS Classics trava | O criador foi reescrito e não precisa de nenhum programa `crc` |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) A versão para macOS não inicia | A versão para macOS usava partes feitas para Linux. Agora ela é um aplicativo completo de Mac para Apple Silicon e Intel, com assinatura, menu próprio e os atalhos do macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) Pacotes de PS5 no formato FIH | A biblioteca, o visualizador e as informações do pacote aceitam esse formato |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Campos pouco claros ao descriptografar uma imagem de PS3 | Cada operação tem sua própria página, com campos identificados |

### Programa inteiro

- A procura por atualizações sempre dizia “Atualização encontrada” e, sem conexão, “atualizado”.
- Arquivos, pastas e o arquivo de configurações só eram encontrados quando o programa era iniciado a partir da própria pasta.
- Uma única pasta ilegível ou um único arquivo danificado fazia o programa fechar enquanto uma biblioteca era carregada. Agora esses itens aparecem como pulados, com o motivo.
- A cópia de um backup sempre informava “sucesso”, mesmo depois de um erro. No Linux e no macOS, a cópia ia para o lugar errado.
- Carregar bibliotecas, procurar pacotes e transferir por FTP travava a janela por segundos ou minutos.
- A música continuava depois que uma janela era fechada, e a falta de um reprodutor fazia o programa fechar.
- Os downloads continuavam de forma invisível depois que a janela deles era fechada ou substituíam um arquivo sem perguntar.
- As configurações alteradas se perdiam quando o arquivo de configurações ainda não existia.
- No Linux e no macOS, os programas ficavam sem permissão de execução após uma atualização.
- No FreeBSD, o programa não tinha som, e as páginas citavam pacotes que o FreeBSD não tem. Agora o som, as unidades USB, a gravação de discos, o servidor de rede para o PS3 e os programas do Windows funcionam nele.

### PS1, PS2 e cartões de memória

- A busca ampliada por IDs de título nunca encontrava nenhum. Discos com outros nomes de pasta ou com IDs japoneses, coreanos e asiáticos ficavam sem título.
- As imagens CSO apareciam sem ID, título e capa.
- “Enviar para PS4 ou PS5” colocava o jogo no campo para payloads.
- Os arquivos de BIOS eram copiados para o lugar errado, por isso o ePSXe pedia o arquivo novamente a cada inicialização.
- O conversor para POPS gravava tempos errados para alguns discos e deixava dados aleatórios no silêncio que adiciona.

### PS3

- A descriptografia de imagens nunca funcionava no Linux.
- O desempacotador de firmware parava no meio de arquivos de firmware mais novos.
- O `fwpkg` incluído cortava o final dos pacotes CoreOS ao criptografá-los.
- Faltavam os arquivos de definição do extrator de recursos, por isso ele não podia funcionar.
- As listas de pastas para ps3netsrv só mostravam a primeira pasta no console.

### PS4

- Pacotes de homebrew e pacotes de outros consoles faziam a biblioteca fechar.
- “Parar PPPwn” iniciava um segundo PPPwn. No Linux e no macOS, o PPPwn não funcionava de forma alguma.
- No Linux e no macOS, o extrator de pacotes não iniciava.
- Criador de pacotes PS Classics: não funcionava no Windows, usava os arquivos errados para o cartão de memória e a configuração, perdia configurações, incluía imagens distorcidas e informava sucesso ou falha ao acaso.

### PS5

- Renomear um jogo ou mudar o tipo dele removia do `param.json` todos os valores que o programa não conhecia.
- Os pacotes no formato FIH eram pulados, e a janela de progresso continuava aberta.
- Um único backup danificado impedia a biblioteca de carregar o resto.
- Bloquear atualizações de aplicativos, Gerenciador de notificações e Instalador do navegador da web excluíam o banco de dados no console antes de o novo chegar. Se a conexão caísse, o console podia ficar sem ele.
- “Verificar antes de instalar” do instalador do navegador da web e o dump por FTP não conseguiam se conectar.
- Os criadores de atalhos e de pacotes informavam “PKG criado!” depois de uma falha.
- Uma pasta em um projeto de pacote recebia o nome da pasta superior.

### PSX DVR

- As páginas do PSX não tinham nenhuma função na versão 16. Todas as funções da versão 15 estão de volta, agora também para Linux.
- A versão 15 usava a primeira unidade que parecia certa. Agora você escolhe a unidade, e ela é verificada novamente antes de cada alteração.
- A instalação continuava depois de um erro de um programa externo. Agora ela para e mostra a mensagem.

### PSP e PS Vita

- Números em arquivos PARAM.SFO eram lidos incorretamente, por exemplo a região.
- O `pspdecrypt`, de que os pacotes de PSP para o PS4 precisam, não iniciava em distribuições Linux atuais.
- O `pkg2zip` para Linux só iniciava em distribuições a partir de 2023.
- Em Macs com processador Apple, `pkg2zip` e `rcomage` precisavam do Rosetta.

## Removido na versão 17.0

- O navegador do NoPayStation com licenças automáticas e a busca online de chaves zRIF. O Extrator de pacotes de PS Vita usa uma chave zRIF que você digita.
- O patch DNAS para jogos de PS2.
- A página para imagens de backup do PS Vita (`.psvimg`), que só dizia “Ainda não disponível”.
- Downloads que não existem mais em lugar nenhum.
- O ffplay, o npcap e o Chromium que vinham incluídos. O próprio programa reproduz os sons, e o Npcap vem da página oficial.
