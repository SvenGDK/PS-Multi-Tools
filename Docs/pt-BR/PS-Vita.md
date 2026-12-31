<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Biblioteca

Adicione uma pasta com pastas de aplicativos (por exemplo `PCSB00360`) ou pacotes. As capas vêm do repositório de capas. O plano de fundo e a música vêm do backup.

O botão grande inicia o jogo com o emulador Vita3K. Na página **Emuladores**, você pode mudar o programa.

## Ferramentas

### Extrator de pacotes de PS Vita

Desempacota um pacote com o programa pkg2zip. Um jogo de PS Vita só pode ser usado com a chave zRIF dele. Você mesmo digita essa chave. O PS Multi Tools não procura chaves. Pacotes com jogos de PSP, jogos de PS1 e temas não precisam de chave.

### Descriptografar conteúdo PFS

Descriptografa os arquivos protegidos de uma pasta de jogo com o programa psvpfsparser. A pasta precisa conter `sce_pfs`. Digite a chave zRIF do jogo, também para dumps feitos com o NoNpDrm. Só pastas com um arquivo de chave próprio (`sealedkey`) funcionam sem ela.

O psvpfsparser pede ao serviço `cma.henkaku.xyz` uma chave que depende dos arquivos. O serviço pertence a outras pessoas e pode estar fora do ar. O programa funciona no Windows e no Linux.

### Arquivos de recursos (RCO)

Mostra e salva as imagens, os sons e os textos de arquivos RCO, veja [PS5](PS5.md#arquivos-de-recursos-rco).
