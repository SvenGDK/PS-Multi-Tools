<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Biblioteca

Adicione uma pasta com imagens de disco (`.iso`, `.cso`, `.zso`), discos extraídos, homebrew (`EBOOT.PBP`) ou pacotes. A biblioteca mostra ícone, imagem de fundo, música, versão e o firmware necessário.

O botão grande inicia o jogo com um emulador. Na primeira vez, escolha o programa, normalmente o PPSSPP. Depois, pode mudá-lo na página **Emuladores**.

## Ferramentas

### Conversor de CSO

Comprime imagens de disco e volta a descomprimi-las.

| Opção | Significado |
| --- | --- |
| CSO | Funciona com todos os custom firmwares e emuladores |
| ZSO | Carrega mais depressa, mas precisa de um custom firmware mais recente ou do PPSSPP |
| Nível de compressão | 1 é rápido, 9 gera o ficheiro mais pequeno |
| Tamanho do bloco | 2 KB funciona em todos os casos. Blocos maiores geram ficheiros mais pequenos, mas nem todos os programas conseguem lê-los |

A descompressão lê CSO, ZSO e DAX.

### Empacotador de PBP

- **Desempacotar um PBP** guarda as partes de um `EBOOT.PBP`: PARAM.SFO, ícone, imagem de fundo, som e dados do programa.
- **Criar um PBP** cria um ficheiro PBP a partir de ficheiros individuais. Só o PARAM.SFO é necessário. Os campos vazios são deixados de fora.

### Conversor de PBP e ISO

Empacota uma imagem de disco num `EBOOT.PBP` assinado e volta a extrair a imagem de um ficheiro deste tipo. A conversão usa o programa IsoPbpConverter e só funciona no Windows.
