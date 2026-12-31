<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Biblioteca

Adicione uma pasta com imagens de disco: ISO, CSO, ZSO ou BIN com CUE. Os títulos vêm do ID do título no disco. As capas e os dados dos jogos vêm de psxdatacenter.com.

- O botão grande inicia o jogo com o PCSX2.
- **Enviar para PS4 ou PS5** abre o Envio de payloads com o jogo. O console inicia o jogo com o mast1c0re e o Network Game Loader dele, veja [PS5](PS5.md#envio-de-payloads).
- **Criar projeto de PSX** prepara o jogo para o disco rígido do PSX DVR.
- Em **Mais ações**, você pode compactar, converter e copiar o jogo.

## Ferramentas

### Patch ESR

O ESR inicia jogos gravados em disco em um PS2 sem chip de desbloqueio. O patch faz o console ler o disco como um DVD de vídeo.

1. Escolha o arquivo ISO de um jogo em DVD. Jogos em CD não funcionam com o ESR.
2. Pressione **Aplicar patch**. Ative **Manter o original e alterar uma cópia** se o próprio arquivo precisa permanecer como está.
3. Grave a imagem em um DVD-R e inicie o disco com o ESR no PS2.

**Remover o patch** restaura a imagem exatamente como era.

### Empacotador KELF

Coloca um programa de PS2 (`.elf`) no contêiner que o disco rígido do PS2 e o menu do PSX iniciam. Escolha o console a que o arquivo se destina. O PSX e o PS2 procuram o nome `EXECUTE.KELF`.

### Arquivos PAK e pacotes STAR

As duas páginas funcionam da mesma forma. **Abrir arquivo compactado** lista os arquivos e extrai um, vários ou todos. **Criar arquivo compactado** cria um novo:

- Um arquivo PAK precisa de um manifesto, um arquivo de texto com uma linha por arquivo. **Salvar manifesto** o cria a partir de um arquivo PAK existente.
- Um pacote STAR precisa de `metadata.xml` e `install.txt` na pasta escolhida.

### Conversor de cheats

Converte cheats PNACH do PCSX2 em códigos RAW do Open PS2 Loader e vice-versa. Cole o texto ou abra um arquivo. O resultado aparece imediatamente.

**Obter nome a partir do jogo** lê o ID e o checksum de uma imagem de disco. O PCSX2 e o Open PS2 Loader encontram um arquivo de cheats por esse nome.

### Cartões de memória

Lê e grava cartões de memória de PS2. Há dois tipos possíveis:

| Cartão | Como funciona |
| --- | --- |
| Arquivos de imagem do PCSX2 (`.ps2`), do PS3 (`.vm2`) e do Open PS2 Loader (`.bin`) | Abra-os ou crie um cartão vazio com **Nova imagem** |
| Cartões reais | Precisam do adaptador de cartão de memória do PS3 (CECHZM1) e de um cartão original de PS2 com 8 MB |

Com um cartão aberto, você adiciona e extrai arquivos e pastas, cria pastas, exclui e formata. **Cartão > Salvar cartão como imagem** guarda uma cópia de segurança de um cartão real. Faça isso antes de alterar um cartão.

**Instalar FreeMcBoot 1.94** copia o FreeMcBoot para o cartão. Isso leva de 4 a 5 minutos. Não desconecte o adaptador durante esse tempo.

No Windows, o adaptador precisa de um driver. A página oferece o driver quando ele falta. O Linux precisa de uma regra que permita o uso do adaptador. A página mostra a linha para copiar.

Um cartão de PS1 no adaptador pode ser salvo como imagem. Não é possível gravar em cartões de PS1.

### Mais ferramentas

- **Conversor de BIN/CUE** e **Conversor para POPS**: veja [PS1](PS1.md#ferramentas).
- **Conversor de CSO**: veja [PSP](PSP.md#conversor-de-cso). O Open PS2 Loader lê arquivos ZSO, mas não arquivos CSO.
- **Gravador de discos**: veja [Ferramentas para todos os consoles](Tools-for-all-consoles.md#gravador-de-discos).
