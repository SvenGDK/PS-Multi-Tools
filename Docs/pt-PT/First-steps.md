<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Primeiros passos

## A janela

- **Barra lateral**: Início, Atividade, um item por consola, Definições e Acerca de.
- **Página da consola**: todas as consolas têm os mesmos separadores.
  - **Biblioteca** lista os seus backups. Na PSX, há **Projetos** em vez dela.
  - **Ferramentas** lista todas as ferramentas para esta consola, organizadas por finalidade.
  - **Transferências** lista homebrew, payloads, firmware e mais.
  - **Consola** tem o endereço da consola e as ferramentas que comunicam com ela.
  - **Guias** tem links para exploits, hosts na web e servidores DNS.
- **Voltar**: o botão no canto superior esquerdo de uma ferramenta ou Alt+Seta para a esquerda. Uma ferramenta mantém os valores até fechar o programa.

Esta página descreve o programa para computador. As aplicações têm as suas próprias páginas: [Android](Android.md), [iPhone e iPad](iOS.md).

## Abrir um ficheiro

Largue um ficheiro ou uma pasta em qualquer lugar da janela ou escolha o item na página Início. O programa reconhece-o pelo conteúdo e abre a ferramenta certa. Se houver várias, escolha uma.

| Ficheiro | Abre |
| --- | --- |
| PKG | Informações do pacote, extrator, união de pacotes |
| ISO, BIN/CUE, CSO | Ferramentas para imagens de disco |
| PARAM.SFO | Editor de PARAM.SFO |
| param.json, manifest.json | Editores de PS5 |
| PBP | Ferramentas de PBP |
| RCO | Extrator de RCO |
| ELF, BIN, JAR, JS | Envio de payloads |
| PUP | Extrator de firmware |
| BPS | Ferramenta para patches BPS |
| Pasta de um jogo | As ferramentas para a consola do jogo |

Também pode largar um ficheiro no ícone do programa ou iniciar o programa com um caminho como argumento.

## Pesquisa

Ctrl+K, no macOS Cmd+K, abre a pesquisa. Esta encontra ferramentas, transferências e consolas pelo nome, por exemplo “webman”, “iso” ou “kstuff”. As setas escolhem, Enter abre, Esc fecha.

## Bibliotecas

1. Abra uma consola e prima **Adicionar pasta**. O programa procura em todas as subpastas e memoriza a pasta para o próximo arranque.
2. Selecione um item para ver os detalhes. O botão grande é a ação mais comum. As outras estão em **Mais ações** e no menu de contexto.
3. Os botões de filtro mostram jogos, atualizações e outros grupos. O campo no canto superior direito filtra por título ou ID.
4. O botão ao lado de “Adicionar pasta” lista as pastas da biblioteca. Aí, pode ler as pastas novamente, removê-las, guardar todas as capas como imagens ou guardar a lista como tabela.

Nada nas suas pastas é alterado até escolher uma ação que o indique. Remover uma pasta da biblioteca não elimina nenhum ficheiro.

Na PS3, o webMAN MOD mostra as capas que estão ao lado de um backup e têm o mesmo nome, por exemplo `Game.iso` e `Game.jpg`. “Guardar capas” cria essas imagens.

## Tarefas

Cada ferramenta mostra na sua própria página o progresso, um registo e um botão para cancelar. **Atividade** lista todas as tarefas e transferências da sessão. Pode sair de uma página enquanto a respetiva tarefa está em execução. Uma mensagem avisa quando a tarefa termina.

Um ficheiro só recebe o nome final quando está completo. As tarefas canceladas não deixam ficheiros incompletos para trás.

## Teclado

| Windows, Linux, FreeBSD | macOS | Ação |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Pesquisa |
| Alt+Seta para a esquerda | Cmd+[ | Voltar |
| Ctrl+Enter | Cmd+Enter | Iniciar a ferramenta |
| Ctrl+S | Cmd+S | Guardar, nos editores |
| Delete | Cmd+Backspace | Eliminar os ficheiros selecionados na consola ou no cartão de memória |
| | Cmd+, | Definições |
| Esc | Esc | Fechar uma caixa de diálogo ou a pesquisa |
