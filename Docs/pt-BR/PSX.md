<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

O PSX (DESR) é o PS2 com um gravador em disco rígido. O PS Multi Tools instala jogos e homebrew no disco rígido dele e altera arquivos do menu.

O seu PSX precisa conseguir iniciar programas não assinados, por exemplo com um cartão de memória com FreeMcBoot.

## Conectar o disco rígido

Há duas formas:

| Forma | Do que você precisa |
| --- | --- |
| Pela rede | Um servidor NBD no PSX. O Open PS2 Loader contém um. O Windows também precisa do driver NBD, que a página **Projetos** instala. O Linux precisa do `nbd-client`. Para o macOS, não existe um driver para isso |
| Diretamente | O disco rígido do PSX conectado ao computador com um adaptador SATA ou IDE |

1. Abra **PSX DVR > Projetos**.
2. Para a conexão pela rede, digite o endereço IP do PSX e pressione **Conectar**. Para um disco rígido, pressione **Procurar unidades**.
3. O sistema pede permissão de administrador, porque os programas não podem abrir unidades sem ela. Só uma pequena parte do PS Multi Tools recebe essa permissão.
4. Escolha a unidade. A pergunta mostra o modelo e o tamanho.

O PS Multi Tools só aceita unidades que foram formatadas por um PS2 ou PSX. Unidades com partições de um computador e a unidade do sistema em uso nunca são oferecidas. Antes de cada alteração, o programa verifica novamente se ainda é a mesma unidade. Não há nenhuma função que formate uma unidade.

Faça uma cópia do disco rígido antes da primeira alteração. Sem ela, não é possível restaurar as gravações e os jogos que estão nele.

## Projetos

Um projeto é uma pasta com um jogo ou programa e com os textos e as imagens dele para o menu do PSX.

1. Pressione **Novo projeto** e escolha **Jogo de PS2**, **Jogo de PS1** ou **Homebrew**.
2. Escolha a imagem de disco ou o programa. Jogos de PS2 são arquivos ISO ou arquivos CUE. Jogos de PS1 precisam ser arquivos VCD. O [Conversor para POPS](PS1.md#conversor-para-pops) os cria.
3. **Carregar dados** obtém o título, os textos e as imagens de psxdatacenter.com. Você pode alterar tudo.
4. Salve o projeto e pressione **Preparar**. Isso empacota o programa de inicialização e cria os arquivos para o menu.
5. Abra **Instalar projeto**, conecte a unidade e pressione **Instalar**.

Na mesma página, você pode atualizar e remover os projetos instalados. Um projeto instalado só em parte aparece marcado.

### Arquivos que você precisa fornecer

Esses arquivos pertencem a outros desenvolvedores e não fazem parte do código-fonte. A página mostra o nome do arquivo que falta e da pasta dele.

| Arquivo | Usado para |
| --- | --- |
| `KRYPTO.KHN` | Empacotar programas para o PSX |
| `EXECUTE.KELF` ou `OPL-Launcher.elf` | Iniciar jogos de PS2. A página oferece o download |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Iniciar jogos de PS1 |

## Partições da unidade

Lista todas as partições, os jogos instalados e os arquivos dentro das partições.

- Copie arquivos nos dois sentidos, crie pastas, renomeie e exclua.
- Crie, renomeie e exclua partições. As partições do sistema são protegidas.
- **Editar jogo** define o título, os modos de compatibilidade e o modo de transferência de um jogo de PS2.
- **Abrir como unidade** mostra uma partição no gerenciador de arquivos. Para isso, o Windows precisa do [Dokan](https://github.com/dokan-dev/dokany/releases). Outras alterações na unidade esperam até a partição ser fechada.
- A aba **Arquivos para POPS e OPL** verifica se o POPS e o Open PS2 Loader têm tudo de que precisam.

## Arquivos do menu

Estas páginas trabalham com uma cópia do menu. Primeiro copie a pasta `xosd` ou `_system` da unidade com **Partições da unidade**, guarde uma cópia intacta e, no final, copie os arquivos alterados de volta.

| Página | O que faz |
| --- | --- |
| Arquivos do menu | Mostra imagens, vídeos, sons, fontes e textos e os substitui. **Restaurar** traz o original de volta |
| Textos do menu | Edita arquivos XML e DIC e os traduz com um servidor LibreTranslate. Digite o endereço de um servidor que você tenha permissão para usar |
| Cores de imagens | Substitui uma cor ou desloca todas as cores de uma imagem |
