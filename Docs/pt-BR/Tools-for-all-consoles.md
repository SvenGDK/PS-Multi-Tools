<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Ferramentas para todos os consoles

## Aplicativo para celular e tablet

Instala o PS Multi Tools no seu [iPhone ou iPad](iOS.md) ou no seu [dispositivo Android](Android.md). Abra esta ferramenta com **Instalar o aplicativo** na página inicial ou pela busca.

![Instalação do aplicativo em um celular](../images/install-app.png)

| Dispositivo | Do que você precisa |
| --- | --- |
| iPhone e iPad | Um cabo e uma Conta Apple. Uma conta gratuita é suficiente. [Instalação](Installation.md#instalar-com-o-ps-multi-tools) mostra todos os passos |
| Android com cabo | Depuração USB: abra **Configurações > Sobre o dispositivo** e toque sete vezes no número da versão. Os dispositivos Samsung mostram esse número em **Informações do software**. Depois, ative **Depuração USB** nas opções do desenvolvedor, conecte o dispositivo e permita nele o acesso deste computador |
| Android sem cabo | A câmera: escaneie o código QR na página. O navegador do dispositivo baixa o aplicativo do GitHub |

Para dispositivos Android conectados por cabo, o PS Multi Tools usa o programa `adb` do Google. Se ele não estiver no seu computador, a página o baixa do Google depois que você concordar.

A página sempre instala a versão mais recente. **Escolher arquivo** instala um arquivo `.ipa` ou `.apk` do seu computador. As suas configurações são mantidas quando você instala uma nova versão por cima da antiga.

Um iPhone ou iPad só inicia aplicativos assinados. O PS Multi Tools assina o aplicativo com um certificado que a Apple cria para a sua conta. Estes servidores participam do processo:

| Servidor | O que recebe |
| --- | --- |
| Apple | A sua conta, o identificador e o nome do seu dispositivo e uma prova de que você sabe a senha. A Apple cria um certificado e um ID de aplicativo na sua conta |
| Um servidor mantido por voluntários, por exemplo ani.iloader.app ou ani.sidestore.io | Um número aleatório para este computador. O servidor calcula os códigos que um Mac enviaria no início de sessão. Ele não recebe nem a sua conta nem a sua senha |

Os dados da sessão ficam no seu computador, por isso a próxima instalação não precisa da senha. **Finalizar sessão** remove esses dados. Se você quiser, o certificado e o ID de aplicativo também são excluídos da sua conta. Nesse caso, o aplicativo não inicia mais nos seus dispositivos.

## Informações do pacote

Abre pacotes de PS3, PS4, PS5, PSP e PS Vita, `EBOOT.PBP`, `PARAM.SFO` e pastas com jogos.

| Aba | Conteúdo |
| --- | --- |
| Detalhes | Título, IDs, versões, firmware necessário, tipo, região, tamanho, idiomas. Todos os valores podem ser copiados |
| Arquivos | Todos os arquivos do pacote com o tamanho. É possível salvar arquivos individuais ou todos os arquivos |
| PARAM.SFO ou param.json | Todos os parâmetros. Eles podem ser salvos ou abertos no editor |
| Imagens | Ícone e planos de fundo, salvos como PNG |
| Troféus | Troféus com as imagens deles, se o pacote os contiver |
| Alterações | Texto sobre as alterações de uma atualização (PS4) |
| Checksums | CRC-32, MD5, SHA-1 e SHA-256, e um campo para compará-los com um valor conhecido |

**Abrir com** passa o arquivo para as outras ferramentas deste console.

Parte do conteúdo continua fechada: arquivos de pacotes de PS Vita precisam da licença do jogo, e os nomes dos troféus de PS4 são criptografados.

## Editor de PARAM.SFO

Cria e edita arquivos PARAM.SFO de PS3, PS4, PSP e PS Vita.

1. Abra um arquivo ou escolha um tipo em **Novo**.
2. **Formulário** mostra os parâmetros conhecidos com o significado. O X remove um parâmetro do arquivo, e digitar um valor adiciona o parâmetro.
3. **Todos os parâmetros** lista tudo o que está no arquivo em uma tabela, com o tipo e o tamanho do campo.
4. **Salvar** substitui o arquivo, **Salvar como** cria um novo.

Um número ao lado de um campo mostra quantos bytes dele são usados. O editor avisa sobre valores que o console não aceitaria. Os parâmetros que ele não conhece permanecem inalterados no arquivo.

## Navegador FTP

Mostra lado a lado os arquivos deste computador e do console.

1. Escolha PS3, PS4 ou PS5, verifique o endereço e pressione **Conectar**.
2. Selecione arquivos ou pastas e pressione **Enviar** ou **Baixar**. Também é possível arrastar arquivos da área de trabalho.
3. Os botões acima das listas criam pastas, renomeiam e excluem. Antes de excluir, o programa pergunta e mostra os nomes dos arquivos.

Se uma pasta já existe, você escolhe entre unir, substituir e cancelar.

O menu à direita tem mais comandos. No PS4 e no PS5, **Liberar a gravação nas pastas do sistema** é necessário antes de alterar arquivos em pastas do sistema. Alterações erradas nelas podem inutilizar o console, por isso guarde uma cópia de cada arquivo que você substituir.

## Procurar consoles

Procura um PS3, PS4 ou PS5 na sua rede e salva o endereço dele para todas as ferramentas. Cada campo para um endereço oferece a mesma busca no botão com a antena parabólica.

- O PS4 e o PS5 respondem com o nome e o software do sistema, também no modo de repouso.
- A busca reconhece um PS3 pela interface web ou pelo servidor FTP do webMAN MOD.
- Um dispositivo que só tem portas abertas aparece como desconhecido. Nesse caso, você escolhe qual console ele é.

## Capturas de tela e vídeos

Copia as capturas de tela e os vídeos de um PS4 ou PS5 para este computador. O console precisa de um servidor FTP, por exemplo o do GoldHEN, o do etaHEN ou o ftpsrv. Os arquivos no console permanecem como estão.

1. Escolha o console e pressione **Ler a lista**.
2. Escolha um jogo ou os arquivos que você quer.
3. Pressione **Copiar**.

Cada jogo recebe a sua própria pasta em `Captures`. A ferramenta pula os arquivos que já estão lá, por isso você pode repetir a cópia depois de cada sessão.

O PS5 salva as capturas HDR como JPEG XR (`.jxr`). O PS Multi Tools as mostra e as salva como JPG. Desative **Salvar as capturas HDR como JPG** para manter os arquivos originais.

## Renomear backups

Dá aos backups nomes que seguem um padrão, por exemplo `Title [BLES01234]`.

1. Escolha uma pasta. O programa encontra pastas, pacotes e imagens de disco e, se você quiser, procura também em todas as subpastas.
2. Escolha um padrão ou escreva o seu próprio. Os botões inserem os campos:

| Campo | Conteúdo |
| --- | --- |
| `{Title}` | Título do jogo |
| `{Id}` | ID do título |
| `{Region}` | Europa, EUA, Japão, Ásia, Coreia ou China |
| `{Version}` | Versão do jogo |
| `{Type}` | Jogo, Atualização ou Expansão |
| `{Console}` | PS3, PS4 e assim por diante |
| `{ContentId}` | ID do conteúdo de um pacote |
| `{Firmware}` | Firmware mínimo |
| `{Redump}` | Nome do disco no banco de dados Redump, para imagens de PS3 |
| `{Name}` | O nome atual |

3. A lista mostra todos os novos nomes antes de qualquer alteração. Os nomes que já existem são marcados e deixados de fora.
4. Pressione **Renomear**.

Com **Renomear também capas e chaves**, os arquivos com o mesmo nome também recebem o novo nome. Os arquivos CUE são alterados para que continuem encontrando os arquivos BIN deles. **Desfazer última execução** devolve os nomes antigos a todos os itens, mesmo depois de reiniciar o programa.

## Gravador de discos

Grava imagens ISO em discos CD, DVD e Blu-ray.

1. Insira um disco vazio ou regravável e escolha a unidade.
2. Escolha a imagem. A página mostra se ela cabe no disco.
3. Pressione **Gravar disco**.

| Opção | Significado |
| --- | --- |
| Verificar o disco após a gravação | Lê o disco novamente e o compara com a imagem. Isso leva aproximadamente o mesmo tempo que a gravação |
| Finalizar o disco | Depois disso, não é possível adicionar mais nada. Mais aparelhos e consoles leem discos finalizados |
| Velocidade | Velocidades menores ajudam quando os discos são lidos com dificuldade |

Discos regraváveis com conteúdo são apagados depois de uma confirmação. **Apagar disco** faz só isso.

O Windows e o macOS gravam com funções próprias. O Linux e o FreeBSD precisam do pacote `xorriso`.

## Pacotes PS Classics

Cria um pacote para o PS4 ou PS5 a partir de um jogo seu de PS1, PS2 ou PSP. O pacote contém um emulador, que não faz parte do código-fonte. A página mostra a pasta em que ele deve ficar: `Tools/PS4/emus`.

1. Escolha o console do jogo e adicione os discos na ordem certa.
2. O título e o ID do título vêm do disco. Altere-os quando necessário. Dois pacotes com o mesmo ID de título substituem um ao outro no console.
3. Escolha o ícone e o plano de fundo ou mantenha as imagens do emulador.
4. Altere as configurações do emulador só quando o jogo precisar. Para muitos jogos de PS2, a página oferece configurações de um banco de dados.
5. Escolha uma pasta de saída e pressione **Criar pacote**.

O console precisa aceitar pacotes fake, por exemplo com o GoldHEN no PS4.

| Opção | Use para |
| --- | --- |
| Compactar o pacote | Um pacote menor. Desative esta opção se o jogo não iniciar |
| Valor LibCrypt (PS1) | Jogos europeus de PS1 com esta proteção contra cópia. Os valores conhecidos são preenchidos |
| Cartão de memória (PS2) | Os seus próprios dados salvos nos cartões de memória do jogo |
| Patch de widescreen (PS2) | Imagem em 16:9 para jogos que têm um patch no banco de dados |
| Descriptografar EBOOT.BIN (PSP) | A maioria dos jogos de PSP. O emulador só inicia programas que não estão criptografados |

## Emuladores

Mostra os emuladores para cada console e o programa usado para ele. O PS Multi Tools encontra sozinho os emuladores instalados e os do [arquivo compactado com emuladores](Installation.md#emuladores). **Escolher programa** define outro.

Alguns emuladores precisam de arquivos do seu próprio console para iniciar jogos. **Adicionar BIOS** copia uma BIOS de PS1 ou PS2 para a pasta certa. O firmware do PS3 e do PS Vita é instalado na primeira vez que você inicia um jogo.
