<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Biblioteca

Adicione uma pasta com pastas de aplicações (por exemplo `PCSB00360`) ou pacotes. As capas vêm do repositório de capas. A imagem de fundo e a música vêm do backup.

O botão grande inicia o jogo com o emulador Vita3K. Na página **Emuladores**, pode mudar o programa.

## Ferramentas

### Extrator de pacotes de PS Vita

Desempacota um pacote com o programa pkg2zip. Um jogo de Vita precisa da respetiva chave zRIF para funcionar. Tem de introduzir a chave manualmente, porque o PS Multi Tools não procura chaves. Os pacotes com jogos de PSP, jogos de PS1 e temas não precisam de chave.

### Desencriptar conteúdo PFS

Desencripta os ficheiros protegidos de uma pasta de jogo com o programa psvpfsparser. A pasta tem de conter `sce_pfs`. Introduza a chave zRIF do jogo, mesmo em dumps feitos com o NoNpDrm. Só as pastas com um ficheiro de chave próprio (`sealedkey`) funcionam sem ela.

O psvpfsparser pede ao serviço `cma.henkaku.xyz` uma chave que depende dos ficheiros. Este serviço é mantido por terceiros e pode estar indisponível. O programa funciona no Windows e no Linux.

### Ficheiros de recursos (RCO)

Mostra e guarda as imagens, os sons e os textos de ficheiros RCO, veja [PS5](PS5.md#ficheiros-de-recursos-rco).
