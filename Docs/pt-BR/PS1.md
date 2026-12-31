<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Biblioteca

Adicione uma pasta com imagens de disco: BIN com CUE, ISO e arquivos VCD para o POPS. Um jogo com vários arquivos BIN é um único item.

- O título e a região vêm do ID do título no disco. A capa e os dados do jogo vêm de psxdatacenter.com e ficam guardados para depois.
- O botão grande inicia o jogo com um emulador. Na primeira vez, você escolhe o programa, por exemplo o DuckStation. Depois, você pode mudá-lo na página **Emuladores**.
- Em **Mais ações**, você pode converter o jogo, ver a página da web dele, copiar os arquivos e criar um projeto para o PSX DVR.
- Quando um disco não tem um ID de título no lugar de costume, **Procurar o ID no arquivo inteiro** lê a imagem completa.

## Ferramentas

### Conversor de BIN/CUE

| Tarefa | Resultado |
| --- | --- |
| Faixas para ISO e WAV | Cada faixa em um arquivo próprio, dados como ISO e som como WAV |
| Unir em um único BIN | Um arquivo BIN com todas as faixas e um novo arquivo CUE |
| Dividir em faixas | Um arquivo BIN por faixa e um novo arquivo CUE |
| Criar TOC | O arquivo TOC de que os pacotes de PS1 para o PS4 precisam em jogos com faixas de música |

Escolha os arquivos CUE. O programa encontra os arquivos BIN por meio deles. Um arquivo BIN sem arquivo CUE conta como uma única faixa de dados. Se você não escolher uma pasta, os novos arquivos são gravados na pasta do original.

### Conversor para POPS

Cria arquivos VCD, o formato do emulador de PS1 POPS no PS2 e no PSX, e os converte de volta em BIN e CUE.

| Opção | Use para |
| --- | --- |
| Início das faixas | Jogos que tocam a música cedo demais ou tarde demais |
| Mudar o modo de vídeo para NTSC e deslocar a imagem (vmode) | Jogos PAL com a imagem deslocada ou preta |
| Ativar cheats (trainer) | O menu de teste oculto em três lançamentos conhecidos |

O POPS em um disco rígido precisa do nome de arquivo `IMAGE0.VCD`. O POPStarter aceita qualquer nome.

### Mais ferramentas

- A página **Cartões de memória** salva como imagem um cartão de PS1 que está no adaptador de cartão de memória do PS3, veja [PS2](PS2.md#cartões-de-memória).
- A página **Pacotes PS Classics** cria um pacote para o PS4 ou PS5, veja [Ferramentas para todos os consoles](Tools-for-all-consoles.md#pacotes-ps-classics).
- O **Gravador de discos** grava uma imagem em um CD-R, veja [Ferramentas para todos os consoles](Tools-for-all-consoles.md#gravador-de-discos).
