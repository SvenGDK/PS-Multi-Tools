<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Biblioteca

Adicione uma pasta com imagens de disco: BIN com CUE, ISO e ficheiros VCD para o POPS. Um jogo com vários ficheiros BIN é um único item.

- O título e a região vêm do ID do título no disco. A capa e os dados do jogo vêm de psxdatacenter.com e ficam guardados para depois.
- O botão grande inicia o jogo com um emulador. Na primeira vez, escolha o programa, por exemplo o DuckStation. Depois, pode mudá-lo na página **Emuladores**.
- Em **Mais ações**, pode converter o jogo, ver a respetiva página web, copiar os ficheiros e criar um projeto para a PSX DVR.
- Quando um disco não tem um ID de título no lugar habitual, **Procurar o ID em todo o ficheiro** lê a imagem completa.

## Ferramentas

### Conversor de BIN/CUE

| Tarefa | Resultado |
| --- | --- |
| Faixas para ISO e WAV | Cada faixa num ficheiro próprio, dados como ISO e som como WAV |
| Unir num único BIN | Um ficheiro BIN com todas as faixas e um novo ficheiro CUE |
| Dividir em faixas | Um ficheiro BIN por faixa e um novo ficheiro CUE |
| Criar TOC | O ficheiro TOC de que os pacotes de PS1 para a PS4 precisam em jogos com faixas de música |

Escolha os ficheiros CUE. O programa encontra os ficheiros BIN através deles. Um ficheiro BIN sem ficheiro CUE conta como uma única faixa de dados. Se não escolher uma pasta, os novos ficheiros são gravados na pasta do original.

### Conversor para POPS

Cria ficheiros VCD, o formato do emulador de PS1 POPS na PS2 e na PSX, e converte-os de volta para BIN e CUE.

| Opção | Use para |
| --- | --- |
| Início das faixas | Jogos em que a música começa demasiado cedo ou demasiado tarde |
| Mudar o modo de vídeo para NTSC e deslocar a imagem (vmode) | Jogos PAL com a imagem deslocada ou preta |
| Ativar cheats (trainer) | O menu de teste oculto em três lançamentos conhecidos |

O POPS num disco rígido precisa do nome de ficheiro `IMAGE0.VCD`. O POPStarter aceita qualquer nome.

### Mais ferramentas

- A página **Cartões de memória** guarda como imagem um cartão de PS1 que está no adaptador de cartão de memória da PS3, veja [PS2](PS2.md#cartões-de-memória).
- A página **Pacotes PS Classics** cria um pacote para a PS4 ou PS5, veja [Ferramentas para todas as consolas](Tools-for-all-consoles.md#pacotes-ps-classics).
- O **Gravador de discos** grava uma imagem num CD-R, veja [Ferramentas para todas as consolas](Tools-for-all-consoles.md#gravador-de-discos).
