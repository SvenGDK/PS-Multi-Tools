<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

A PSX (DESR) é a PS2 com um gravador em disco rígido. O PS Multi Tools instala jogos e homebrew no disco rígido e altera ficheiros do menu.

A sua PSX tem de conseguir iniciar programas não assinados, por exemplo com um cartão de memória com FreeMcBoot.

## Ligar o disco rígido

Há duas formas:

| Forma | O que é necessário |
| --- | --- |
| Através da rede | Um servidor NBD na PSX. O Open PS2 Loader contém um. O Windows também precisa do driver NBD, que a página **Projetos** instala. O Linux precisa do `nbd-client`. Para o macOS, não existe um driver para isto |
| Diretamente | O disco rígido da PSX ligado ao computador com um adaptador SATA ou IDE |

1. Abra **PSX DVR > Projetos**.
2. Para a ligação através da rede, introduza o endereço IP da PSX e prima **Ligar**. Para um disco rígido, prima **Procurar unidades**.
3. O sistema pede permissões de administrador, porque os programas não podem abrir unidades sem elas. Só uma pequena parte do PS Multi Tools recebe estas permissões.
4. Escolha a unidade. A pergunta mostra o modelo e o tamanho.

O PS Multi Tools só aceita unidades que foram formatadas por uma PS2 ou PSX. As unidades com partições de um computador e a unidade do sistema em uso nunca são oferecidas. Antes de cada alteração, o programa verifica novamente se ainda é a mesma unidade. Não há nenhuma função que formate uma unidade.

Faça uma cópia do disco rígido antes da primeira alteração. Sem ela, não é possível restaurar as gravações e os jogos que estão nele.

## Projetos

Um projeto é uma pasta com um jogo ou programa e com os respetivos textos e imagens para o menu da PSX.

1. Prima **Novo projeto** e escolha **Jogo de PS2**, **Jogo de PS1** ou **Homebrew**.
2. Escolha a imagem de disco ou o programa. Os jogos de PS2 são ficheiros ISO ou ficheiros CUE. Os jogos de PS1 têm de ser ficheiros VCD. O [Conversor para POPS](PS1.md#conversor-para-pops) cria-os.
3. **Carregar dados** obtém o título, os textos e as imagens de psxdatacenter.com. Pode alterar tudo.
4. Guarde o projeto e prima **Preparar**. Isto empacota o programa de arranque e cria os ficheiros para o menu.
5. Abra **Instalar projeto**, ligue a unidade e prima **Instalar**.

Na mesma página, pode atualizar e remover os projetos instalados. Um projeto instalado só em parte aparece assinalado.

### Ficheiros que tem de fornecer

Estes ficheiros pertencem a outros programadores e não fazem parte do código-fonte. A página indica o nome do ficheiro em falta e da respetiva pasta.

| Ficheiro | Usado para |
| --- | --- |
| `KRYPTO.KHN` | Empacotar programas para a PSX |
| `EXECUTE.KELF` ou `OPL-Launcher.elf` | Iniciar jogos de PS2. A página oferece a transferência |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Iniciar jogos de PS1 |

## Partições da unidade

Lista todas as partições, os jogos instalados e os ficheiros dentro das partições.

- Copie ficheiros nos dois sentidos, crie pastas, renomeie e elimine.
- Crie, renomeie e elimine partições. As partições do sistema estão protegidas.
- **Editar jogo** define o título, os modos de compatibilidade e o modo de transferência de um jogo de PS2.
- **Abrir como unidade** mostra uma partição no gestor de ficheiros. Para isso, o Windows precisa do [Dokan](https://github.com/dokan-dev/dokany/releases). As outras alterações na unidade esperam até a partição ser fechada.
- O separador **Ficheiros para POPS e OPL** verifica se o POPS e o Open PS2 Loader têm tudo aquilo de que precisam.

## Ficheiros do menu

Estas páginas trabalham com uma cópia do menu. Copie primeiro a pasta `xosd` ou `_system` da unidade com **Partições da unidade**, guarde uma cópia intacta e, no fim, volte a copiar os ficheiros alterados para a unidade.

| Página | O que faz |
| --- | --- |
| Ficheiros do menu | Mostra imagens, vídeos, sons, tipos de letra e textos e substitui-os. **Restaurar** repõe o original |
| Textos do menu | Edita ficheiros XML e DIC e traduz os respetivos textos com um servidor LibreTranslate. Introduza o endereço de um servidor que tenha permissão para usar |
| Cores de imagens | Substitui uma cor ou desloca todas as cores de uma imagem |
