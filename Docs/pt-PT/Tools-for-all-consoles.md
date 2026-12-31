<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Ferramentas para todas as consolas

## Aplicação para telemóvel e tablet

Instala o PS Multi Tools no seu [iPhone ou iPad](iOS.md) ou no seu [dispositivo Android](Android.md). Abra esta ferramenta com **Instalar a aplicação** na página inicial ou através da pesquisa.

![Instalação da aplicação num telemóvel](../images/install-app.png)

| Dispositivo | O que é necessário |
| --- | --- |
| iPhone e iPad | Um cabo e uma conta Apple. Basta uma conta gratuita. [Instalação](Installation.md#instalar-com-o-ps-multi-tools) mostra todos os passos |
| Android com cabo | Depuração USB: abra **Definições > Acerca do telemóvel** e toque sete vezes no número de compilação. Os dispositivos Samsung mostram-no em **Informações de software**. Depois, ative **Depuração USB** nas opções de programador, ligue o dispositivo e permita nele o acesso deste computador |
| Android sem cabo | A câmara: leia o código QR na página. O browser do dispositivo transfere a aplicação do GitHub |

Para dispositivos Android ligados por cabo, o PS Multi Tools usa o programa `adb` da Google. Se não estiver no seu computador, a página transfere-o da Google com a sua autorização.

A página instala sempre a versão mais recente. **Escolher ficheiro** instala um ficheiro `.ipa` ou `.apk` do seu computador. As suas definições são mantidas quando instala uma nova versão por cima da antiga.

Um iPhone ou iPad só inicia aplicações assinadas. O PS Multi Tools assina a aplicação com um certificado que a Apple cria para a sua conta. Estes servidores participam no processo:

| Servidor | O que recebe |
| --- | --- |
| Apple | A sua conta, o identificador e o nome do seu dispositivo e uma prova de que sabe a palavra-passe. A Apple cria um certificado e um ID de aplicação na sua conta |
| Um servidor mantido por voluntários, por exemplo ani.iloader.app ou ani.sidestore.io | Um número aleatório para este computador. O servidor calcula os códigos que um Mac enviaria no início de sessão. Não recebe nem a sua conta nem a sua palavra-passe |

Os dados da sessão ficam no seu computador, por isso a próxima instalação não precisa da palavra-passe. **Terminar sessão** remove esses dados. Se quiser, o certificado e o ID de aplicação também são eliminados da sua conta. Nesse caso, a aplicação já não inicia nos seus dispositivos.

## Informações do pacote

Abre pacotes de PS3, PS4, PS5, PSP e PS Vita, `EBOOT.PBP`, `PARAM.SFO` e pastas com jogos.

| Separador | Conteúdo |
| --- | --- |
| Detalhes | Título, IDs, versões, firmware necessário, tipo, região, tamanho, idiomas. Todos os valores podem ser copiados |
| Ficheiros | Todos os ficheiros do pacote com o tamanho. É possível guardar ficheiros individuais ou todos os ficheiros |
| PARAM.SFO ou param.json | Todos os parâmetros. Podem ser guardados ou abertos no editor |
| Imagens | Ícone e imagens de fundo, guardados como PNG |
| Troféus | Troféus com as respetivas imagens, se o pacote os contiver |
| Alterações | Texto sobre as alterações de uma atualização (PS4) |
| Checksums | CRC-32, MD5, SHA-1 e SHA-256, e um campo para os comparar com um valor conhecido |

**Abrir com** passa o ficheiro para as outras ferramentas desta consola.

Parte do conteúdo continua fechada: os ficheiros de pacotes de PS Vita precisam da licença do jogo, e os nomes dos troféus de PS4 estão encriptados.

## Editor de PARAM.SFO

Cria e edita ficheiros PARAM.SFO de PS3, PS4, PSP e PS Vita.

1. Abra um ficheiro ou escolha um tipo em **Novo**.
2. **Formulário** mostra os parâmetros conhecidos com o respetivo significado. O X remove um parâmetro do ficheiro, e introduzir um valor adiciona o parâmetro.
3. **Todos os parâmetros** lista tudo o que está no ficheiro numa tabela, com o tipo e o tamanho do campo.
4. **Guardar** substitui o ficheiro, **Guardar como** cria um novo.

Um número ao lado de um campo mostra quantos bytes são usados. O editor avisa sobre valores que a consola não aceitaria. Os parâmetros que o editor não conhece permanecem inalterados no ficheiro.

## Navegador FTP

Mostra lado a lado os ficheiros deste computador e da consola.

1. Escolha PS3, PS4 ou PS5, verifique o endereço e prima **Ligar**.
2. Selecione ficheiros ou pastas e prima **Enviar** ou **Transferir**. Também é possível arrastar ficheiros do ambiente de trabalho.
3. Os botões por cima das listas criam pastas, renomeiam e eliminam. Antes de eliminar, o programa pergunta e mostra os nomes dos ficheiros.

Se uma pasta já existir, escolha entre unir, substituir e cancelar.

O menu à direita tem mais comandos. Na PS4 e na PS5, **Ativar escrita nas pastas do sistema** é necessário antes de alterar ficheiros em pastas do sistema. Alterações erradas nessas pastas podem inutilizar a consola, por isso guarde uma cópia de cada ficheiro que substituir.

## Procurar consolas

Procura uma PS3, PS4 ou PS5 na sua rede e guarda o respetivo endereço para todas as ferramentas. Todos os campos de endereço têm a mesma pesquisa no botão com a antena parabólica.

- A PS4 e a PS5 respondem com o nome e o software do sistema, também no modo de repouso.
- A pesquisa reconhece uma PS3 pela interface web ou pelo servidor FTP do webMAN MOD.
- Um dispositivo que só tem portas abertas aparece como desconhecido. Nesse caso, escolha de que consola se trata.

## Capturas de ecrã e vídeos

Copia as capturas de ecrã e os vídeos de uma PS4 ou PS5 para este computador. A consola precisa de um servidor FTP, por exemplo o do GoldHEN, o do etaHEN ou o ftpsrv. Os ficheiros na consola permanecem como estão.

1. Escolha a consola e prima **Ler a lista**.
2. Escolha um jogo ou os ficheiros que quiser.
3. Prima **Copiar**.

Cada jogo recebe a sua própria pasta em `Captures`. A ferramenta ignora os ficheiros que já lá estão, por isso pode repetir a cópia depois de cada sessão.

A PS5 guarda as capturas HDR como JPEG XR (`.jxr`). O PS Multi Tools mostra-as e guarda-as como JPG. Desative **Guardar as capturas HDR como JPG** para manter os ficheiros originais.

## Renomear backups

Dá aos backups nomes que seguem um modelo, por exemplo `Title [BLES01234]`.

1. Escolha uma pasta. O programa encontra pastas, pacotes e imagens de disco e, se quiser, procura também em todas as subpastas.
2. Escolha um modelo de nome ou escreva o seu próprio. Os botões inserem os campos:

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
| `{Redump}` | Nome do disco na base de dados Redump, para imagens de PS3 |
| `{Name}` | O nome atual |

3. A lista mostra todos os novos nomes antes de qualquer alteração. Os nomes que já existem são marcados e deixados de fora.
4. Prima **Renomear**.

Com **Renomear também capas e chaves**, os ficheiros com o mesmo nome também recebem o novo nome. Os ficheiros CUE são alterados para continuarem a encontrar os respetivos ficheiros BIN. **Anular última execução** devolve os nomes antigos a todos os itens, mesmo depois de reiniciar o programa.

## Gravador de discos

Grava imagens ISO em discos CD, DVD e Blu-ray.

1. Insira um disco vazio ou regravável e escolha a unidade.
2. Escolha a imagem. A página mostra se cabe no disco.
3. Prima **Gravar disco**.

| Opção | Significado |
| --- | --- |
| Verificar o disco após a gravação | Lê o disco novamente e compara-o com a imagem. Demora mais ou menos o mesmo tempo que a gravação |
| Finalizar o disco | Depois disso, não é possível adicionar mais nada. Os discos finalizados funcionam em mais leitores e consolas |
| Velocidade | As velocidades mais baixas ajudam quando os discos são lidos com dificuldade |

Discos regraváveis com conteúdo são apagados depois de uma confirmação. **Apagar disco** faz só isso.

O Windows e o macOS gravam com funções próprias. O Linux e o FreeBSD precisam do pacote `xorriso`.

## Pacotes PS Classics

Cria um pacote para a PS4 ou PS5 a partir de um jogo seu de PS1, PS2 ou PSP. O pacote contém um emulador, que não faz parte do código-fonte. A página indica a pasta em que este deve ficar: `Tools/PS4/emus`.

1. Escolha a consola do jogo e adicione os discos na ordem certa.
2. O título e o ID do título vêm do disco. Altere-os quando necessário. Dois pacotes com o mesmo ID de título substituem-se um ao outro na consola.
3. Escolha o ícone e a imagem de fundo ou mantenha as imagens do emulador.
4. Altere as definições do emulador só quando o jogo precisar. Para muitos jogos de PS2, a página oferece definições de uma base de dados.
5. Escolha uma pasta de saída e prima **Criar pacote**.

A consola tem de aceitar pacotes fake, por exemplo com o GoldHEN na PS4.

| Opção | Use para |
| --- | --- |
| Comprimir o pacote | Um pacote mais pequeno. Desative esta opção se o jogo não iniciar |
| Valor LibCrypt (PS1) | Jogos europeus de PS1 com esta proteção contra cópia. Os valores conhecidos são preenchidos |
| Cartão de memória (PS2) | Os seus próprios dados guardados nos cartões de memória do jogo |
| Patch de widescreen (PS2) | Imagem em 16:9 para jogos que têm um patch na base de dados |
| Desencriptar EBOOT.BIN (PSP) | A maioria dos jogos de PSP. O emulador só inicia programas que não estão encriptados |

## Emuladores

Mostra os emuladores para cada consola e o programa usado para ela. O PS Multi Tools encontra automaticamente os emuladores instalados e os do [ficheiro comprimido com emuladores](Installation.md#emuladores). **Escolher programa** define outro.

Alguns emuladores precisam de ficheiros da sua própria consola para iniciar jogos. **Adicionar BIOS** copia uma BIOS de PS1 ou PS2 para a pasta certa. O firmware da PS3 e da PS Vita é instalado na primeira vez que inicia um jogo.
