<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Primeiros passos

## A janela

- **Barra lateral**: Início, Atividade, um item por console, Configurações e Sobre.
- **Página do console**: todos os consoles têm as mesmas abas.
  - **Biblioteca** lista seus backups. No PSX, há **Projetos** no lugar dela.
  - **Ferramentas** lista todas as ferramentas para este console, organizadas por finalidade.
  - **Downloads** lista homebrew, payloads, firmware e mais.
  - **Console** tem o endereço do console e as ferramentas que se comunicam com ele.
  - **Guias** tem links para exploits, hosts na web e servidores DNS.
- **Voltar**: o botão no canto superior esquerdo de uma ferramenta ou Alt+Seta para a esquerda. Uma ferramenta mantém os valores até você fechar o programa.

Esta página descreve o programa para computador. Os aplicativos têm suas próprias páginas: [Android](Android.md), [iPhone e iPad](iOS.md).

## Abrir um arquivo

Solte um arquivo ou uma pasta em qualquer lugar da janela ou escolha o item na página Início. O programa o reconhece pelo conteúdo e abre a ferramenta adequada. Se houver várias, você escolhe uma.

| Arquivo | Abre |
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
| Pasta de um jogo | As ferramentas para o console do jogo |

Você também pode soltar um arquivo no ícone do programa ou iniciar o programa com um caminho como argumento.

## Busca

Ctrl+K, no macOS Cmd+K, abre a busca. Ela encontra ferramentas, downloads e consoles pelo nome, por exemplo “webman”, “iso” ou “kstuff”. As setas escolhem, Enter abre, Esc fecha.

## Bibliotecas

1. Abra um console e pressione **Adicionar pasta**. O programa procura em todas as subpastas e guarda a pasta para a próxima vez que for iniciado.
2. Selecione um item para ver os detalhes. O botão grande é a ação mais comum. As outras estão em **Mais ações** e no menu de contexto.
3. Os botões de filtro mostram jogos, atualizações e outros grupos. O campo no canto superior direito filtra por título ou ID.
4. O botão ao lado de “Adicionar pasta” lista as pastas da biblioteca. Ali, você pode ler as pastas novamente, removê-las, salvar todas as capas como imagens ou salvar a lista como tabela.

Nada nas suas pastas é alterado até você escolher uma ação que indique isso. Remover uma pasta da biblioteca não exclui nenhum arquivo.

No PS3, o webMAN MOD mostra capas que estão na pasta do backup e têm o mesmo nome, por exemplo `Game.iso` e `Game.jpg`. “Salvar capas” cria esses arquivos.

## Tarefas

Cada ferramenta mostra na própria página o progresso, um log e um botão para cancelar. **Atividade** lista todas as tarefas e todos os downloads da sessão. Você pode sair de uma página enquanto a tarefa dela está em execução. Uma mensagem avisa quando a tarefa termina.

Um arquivo só recebe o nome final quando está completo. Tarefas canceladas não deixam arquivos incompletos para trás.

## Teclado

| Windows, Linux, FreeBSD | macOS | Ação |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Busca |
| Alt+Seta para a esquerda | Cmd+[ | Voltar |
| Ctrl+Enter | Cmd+Enter | Iniciar a ferramenta |
| Ctrl+S | Cmd+S | Salvar, nos editores |
| Delete | Cmd+Backspace | Excluir os arquivos selecionados no console ou no cartão de memória |
| | Cmd+, | Configurações |
| Esc | Esc | Fechar uma caixa de diálogo ou a busca |
