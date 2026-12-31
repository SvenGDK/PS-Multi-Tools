<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Biblioteca

Adicione uma pasta com imagens de disco: ISO, CSO, ZSO ou BIN com CUE. Os títulos vêm do ID do título no disco. As capas e os dados dos jogos vêm de psxdatacenter.com.

- O botão grande inicia o jogo com o PCSX2.
- **Enviar para PS4 ou PS5** abre o Envio de payloads com o jogo. A consola inicia o jogo com o mast1c0re e o respetivo Network Game Loader, veja [PS5](PS5.md#envio-de-payloads).
- **Criar projeto de PSX** prepara o jogo para o disco rígido da PSX DVR.
- Em **Mais ações**, pode comprimir, converter e copiar o jogo.

## Ferramentas

### Patch ESR

O ESR inicia jogos gravados em disco numa PS2 sem chip de desbloqueio. O patch faz a consola ler o disco como um DVD de vídeo.

1. Escolha o ficheiro ISO de um jogo em DVD. Os jogos em CD não funcionam com o ESR.
2. Prima **Aplicar patch**. Ative **Manter o original e alterar uma cópia** se o próprio ficheiro tiver de permanecer como está.
3. Grave a imagem num DVD-R e inicie o disco com o ESR na PS2.

**Remover o patch** restaura a imagem exatamente como era.

### Empacotador KELF

Coloca um programa de PS2 (`.elf`) no contentor que o disco rígido da PS2 e o menu da PSX iniciam. Escolha a consola a que o ficheiro se destina. A PSX e a PS2 procuram o nome `EXECUTE.KELF`.

### Ficheiros PAK e pacotes STAR

As duas páginas funcionam da mesma forma. **Abrir ficheiro comprimido** lista os ficheiros e extrai um, vários ou todos. **Criar ficheiro comprimido** cria um novo:

- Um ficheiro PAK precisa de um manifesto, um ficheiro de texto com uma linha por ficheiro. **Guardar manifesto** cria-o a partir de um ficheiro PAK existente.
- Um pacote STAR precisa de `metadata.xml` e `install.txt` na pasta escolhida.

### Conversor de cheats

Converte cheats PNACH do PCSX2 em códigos RAW do Open PS2 Loader e vice-versa. Cole o texto ou abra um ficheiro. O resultado aparece imediatamente.

**Obter nome a partir do jogo** lê o ID e o checksum de uma imagem de disco. O PCSX2 e o Open PS2 Loader encontram um ficheiro de cheats através deste nome.

### Cartões de memória

Lê e grava cartões de memória de PS2. Há dois tipos possíveis:

| Cartão | Como funciona |
| --- | --- |
| Ficheiros de imagem do PCSX2 (`.ps2`), da PS3 (`.vm2`) e do Open PS2 Loader (`.bin`) | Abra-os ou crie um cartão vazio com **Nova imagem** |
| Cartões físicos | Precisam do adaptador de cartão de memória da PS3 (CECHZM1) e de um cartão original de PS2 com 8 MB |

Com um cartão aberto, pode adicionar e extrair ficheiros e pastas, criar pastas, eliminar e formatar. **Cartão > Guardar cartão como imagem** guarda uma cópia de segurança de um cartão físico. Faça-o antes de alterar um cartão.

**Instalar FreeMcBoot 1.94** copia o FreeMcBoot para o cartão. Demora 4 a 5 minutos. Não desligue o adaptador durante esse tempo.

No Windows, o adaptador precisa de um driver. A página oferece o driver quando falta. O Linux precisa de uma regra que permita a utilização do adaptador. A página mostra a linha para copiar.

Um cartão de PS1 no adaptador pode ser guardado como imagem. Não é possível gravar em cartões de PS1.

### Mais ferramentas

- **Conversor de BIN/CUE** e **Conversor para POPS**: veja [PS1](PS1.md#ferramentas).
- **Conversor de CSO**: veja [PSP](PSP.md#conversor-de-cso). O Open PS2 Loader lê ficheiros ZSO, mas não ficheiros CSO.
- **Gravador de discos**: veja [Ferramentas para todas as consolas](Tools-for-all-consoles.md#gravador-de-discos).
