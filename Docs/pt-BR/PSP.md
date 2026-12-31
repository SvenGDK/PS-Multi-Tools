<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Biblioteca

Adicione uma pasta com imagens de disco (`.iso`, `.cso`, `.zso`), discos extraídos, homebrew (`EBOOT.PBP`) ou pacotes. A biblioteca mostra ícone, plano de fundo, música, versão e o firmware necessário.

O botão grande inicia o jogo com um emulador. Na primeira vez, você escolhe o programa, normalmente o PPSSPP. Depois, você pode mudá-lo na página **Emuladores**.

## Ferramentas

### Conversor de CSO

Compacta imagens de disco e as descompacta novamente.

| Opção | Significado |
| --- | --- |
| CSO | Funciona com todos os custom firmwares e emuladores |
| ZSO | Carrega mais rápido, mas precisa de um custom firmware mais novo ou do PPSSPP |
| Nível de compactação | 1 é rápido, 9 gera o menor arquivo |
| Tamanho do bloco | 2 KB funciona em todos os casos. Blocos maiores geram arquivos menores, mas nem todos os programas conseguem lê-los |

A descompactação lê CSO, ZSO e DAX.

### Empacotador de PBP

- **Desempacotar um PBP** salva as partes de um `EBOOT.PBP`: PARAM.SFO, ícone, plano de fundo, som e dados do programa.
- **Criar um PBP** monta um arquivo PBP a partir de arquivos individuais. Só o PARAM.SFO é necessário. Campos vazios são deixados de fora.

### Conversor de PBP e ISO

Coloca uma imagem de disco em um `EBOOT.PBP` assinado e extrai a imagem de volta de um arquivo desse tipo. A conversão usa o programa IsoPbpConverter e só funciona no Windows.
