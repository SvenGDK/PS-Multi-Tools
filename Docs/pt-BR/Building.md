<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Compilação

## Requisitos

- [SDK do .NET 10](https://dotnet.microsoft.com/download) ou mais recente
- PowerShell 7.4 ou mais recente para o script de publicação
- Visual Studio com a carga de trabalho “Desenvolvimento para desktop com C++”, só para `PSMT-Update.exe`
- O SDK do Android, só para o aplicativo para Android. O [Android Studio](https://developer.android.com/studio) o instala. A compilação baixa a plataforma e as ferramentas de compilação de que precisa. Ela também encontra ou baixa a versão certa do Java
- Um Mac com Xcode 26 ou mais recente, só para o aplicativo para iPhone e iPad

## Projetos

| Pasta | Conteúdo |
| --- | --- |
| `PSMultiTools` | O programa: janela, temas, páginas |
| `PSMultiTools.Core` | Formatos de arquivo, conexões com consoles, leitura das bibliotecas, downloads, configurações. Não usa a interface do programa |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, que atualiza no Windows as versões anteriores à 17 |
| `PSMultiTools.Android` | O aplicativo para Android, veja [Aplicativo para Android](#aplicativo-para-android) |
| `PSMultiTools.iOS` | O aplicativo para iPhone e iPad, veja [Aplicativo para iOS](#aplicativo-para-ios) |
| `Libraries/Managed` | LibOrbisPkg e LibProsperoPkg, compiladas a partir do código-fonte público delas |
| `Tools`, `Libraries`, `Drivers` | Programas externos com suas bibliotecas e drivers, uma pasta por sistema. `Tools/Common` vale para todos os sistemas |
| `Translations` | Os textos do programa e dos guias em todos os idiomas, veja [Traduções](Translations.md) |
| `www` | O site [psmulti.tools](https://psmulti.tools), veja `www/README.md` |
| `Build` | Scripts de publicação e arquivos para macOS e Linux |
| `Build/MacSignature` | Assina a versão para macOS. Não precisa de um Mac |
| `Build/Translations` | Grava os textos do programa, dos aplicativos e dos guias nos arquivos para os tradutores, verifica esses arquivos e cria os guias traduzidos |
| `Build/Website` | Grava no site os nomes e as descrições das ferramentas |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Empacotam os emuladores para a publicação |
| `Build/macOS/Tools` | Script e alterações de `fwpkg`, `pkg2zip` e `rcomage` para macOS |
| `Installers` | Scripts que instalam os pacotes necessários no Linux e no FreeBSD |
| `.github/workflows` | Publicam o site e oferecem uma nova versão aos programas instalados, veja [Publicar uma versão](#publicar-uma-versão) |

Cada console tem sua própria pasta em `PSMultiTools/Features`. Nela, uma classe de módulo registra a biblioteca, as ferramentas e as páginas delas.
Todas as cores vêm de `PSMultiTools/Theme/Palettes.axaml`.

## Compilar e iniciar

```
dotnet build
dotnet run --project PSMultiTools
```

A compilação copia os programas externos do seu sistema para a pasta de saída. `-p:CopyTools=false` pula essa etapa.

## Aplicativo para Android

O aplicativo usa Kotlin e Jetpack Compose. Abra a pasta `PSMultiTools.Android` no Android Studio ou compile o aplicativo na linha de comando e inicie-o em um dispositivo conectado:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Pasta | Conteúdo |
| --- | --- |
| `core` | Formatos de arquivo, conexões com consoles, downloads e configurações das ferramentas. Não usa o Android, por isso os testes são executados no computador |
| `app` | As páginas, o armazenamento, as notificações e tudo o mais que precisa do Android |
| `buildSrc` | Obtém textos, ícones, cores, imagens, licenças e o catálogo de downloads dos arquivos do programa para computador |

O aplicativo e o programa para computador usam os mesmos arquivos. Você adiciona uma nova tradução, um ícone ou um download uma única vez. O número da versão do aplicativo também vem de `Directory.Build.props`.

| Comando | Efeito |
| --- | --- |
| `./gradlew :core:test` | Executa os testes dos formatos de arquivo e das conexões |
| `./gradlew :app:connectedDebugAndroidTest` | Executa os testes do armazenamento, dos bancos de dados, das imagens e das páginas em um dispositivo conectado. Depois, o Gradle remove dele a versão de debug |
| `./gradlew :app:lintRelease` | Verifica se há erros no aplicativo |
| `./gradlew :app:assembleRelease -PtestSigning` | Compila a versão de lançamento com uma chave de teste para os seus próprios dispositivos |

A versão de debug tem o nome `com.psmultitools.debug`. Assim, ela pode ficar no mesmo dispositivo que a versão de lançamento `com.psmultitools`.

### Chave de assinatura

O Android só instala uma atualização que tenha a mesma assinatura da versão instalada. Crie uma única chave para todas as versões e guarde uma cópia dela em um lugar seguro. Sem essa chave, você não pode mais atualizar o aplicativo.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Coloque o arquivo em `PSMultiTools.Android` e crie `keystore.properties` na mesma pasta. O git ignora os dois arquivos:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## Aplicativo para iOS

O aplicativo para iPhone e iPad usa Swift e SwiftUI, sem pacotes de outros desenvolvedores. Abra `PSMultiTools.iOS/PSMultiTools.xcodeproj` no Xcode, escolha um simulador ao lado do scheme `PSMultiTools` e pressione **Run**.

No seu próprio dispositivo, o aplicativo precisa da sua assinatura. Uma Conta Apple gratuita é suficiente:

1. Inicie a sessão com a sua Conta Apple nas configurações do Xcode.
2. Selecione o projeto, depois o target `PSMultiTools` e **Signing & Capabilities**. Escolha sua equipe e digite um bundle identifier próprio, por exemplo `com.example.psmultitools`.
3. Conecte o dispositivo, escolha-o ao lado do scheme e pressione **Run**.
4. No dispositivo, confie na sua conta e ative o Modo de Desenvolvimento, veja [Primeira inicialização](Installation.md#primeira-inicialização).

| Pasta | Conteúdo |
| --- | --- |
| `Core` | Formatos de arquivo, conexões com consoles, biblioteca e downloads. Não usa a interface do aplicativo, por isso os testes em `CoreTests` são executados no Mac |
| `App` | As páginas, as configurações, o armazenamento, o trabalho em segundo plano e tudo o mais que precisa do iOS |
| `UITests` | Testes que usam o aplicativo como uma pessoa usaria |
| `Scripts` | `prepare.sh` obtém textos, ícones, cores, imagens, licenças e dados dos arquivos do programa para computador. O Xcode o executa antes de cada compilação |

O aplicativo usa os mesmos arquivos que o programa para computador e o aplicativo para Android. O número da versão dele também vem de `Directory.Build.props`.

| Comando | Efeito |
| --- | --- |
| `swift test` em `PSMultiTools.iOS` | Executa no Mac os testes dos formatos de arquivo e das conexões. Só este comando precisa de `Package.swift` |
| **Product > Test** no Xcode | Executa os testes da interface no simulador ou dispositivo escolhido. O scheme é `PSMultiTools` |
| `./Build/iOS.sh` | Executa os testes de `Core` e cria o arquivo para publicação `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

O arquivo para publicação não tem assinatura. Os usuários o assinam com a própria Conta Apple quando [o instalam](Installation.md#iphone-e-ipad).

| Opção de `Build/iOS.sh` | Efeito |
| --- | --- |
| `--lists <folder>` | Adiciona ao aplicativo `ps1ids.txt`, `ps2ids.txt` e `dkeydb.html` desta pasta |
| `--output <folder>` | Grava o arquivo para publicação em outra pasta |
| `--no-tests` | Não executa os testes |

## Publicação

```
./Build/Publish.ps1
```

O script cria na pasta `artifacts`:

- uma pasta por sistema com o programa, pronto para iniciar
- `packages` com os pacotes de atualização, os aplicativos `AndroidUpdate.apk` e `iOSUpdate.ipa`, os valores SHA-256 deles em `LatestBuild.json` e `PSMT-Update.exe`

Primeiro, ele verifica as traduções e para se faltar alguma. Para o aplicativo para Android, ele precisa da [chave de assinatura](#chave-de-assinatura). Só um Mac pode compilar o aplicativo para iOS: execute `./Build/iOS.sh` nele e indique com `-IosPackage` o arquivo criado.

A versão para macOS recebe uma assinatura sem certificado. Ela abrange todos os arquivos, por isso o macOS pergunta ao usuário em vez de dizer que o programa está danificado. Para isso, só pode haver programas em `Contents/MacOS`. Todo o resto fica em `Contents/Resources`, e links o mantêm no lugar de costume. Com um certificado de desenvolvedor da Apple, você pode assinar `PSMultiTools.app` novamente e enviá-lo à Apple para verificação. Nesse caso, a pergunta nem aparece.

| Opção | Efeito |
| --- | --- |
| `-Targets win-x64` | Compila só os sistemas indicados. `android` e `ios` são os aplicativos |
| `-IosPackage <file>` | O arquivo `.ipa` que `Build/iOS.sh` criou em um Mac. Se você executar o script em um Mac, ele mesmo compila o aplicativo |
| `-DataFolder <folder>` | Adiciona arquivos que não fazem parte do repositório e cria versões completas em `artifacts/release`, para macOS como `PSMultiTools.app`. Os aplicativos são `PS-Multi-Tools-<version>-android.apk` e `PS-Multi-Tools-<version>-ios.ipa` na mesma pasta |
| `-PackageAddress <address>` | A pasta na internet de onde os programas instalados baixam os pacotes. Sem esta opção, eles vêm do repositório. Veja [Publicar uma versão](#publicar-uma-versão) |
| `-UpdateRepository` | Copia os pacotes para a raiz do repositório, para versões que não estão em uma release do GitHub |
| `-Notes "..."` | Um texto curto sobre a versão |

O número da versão está em `Directory.Build.props`.

### Publicar uma versão

Os pacotes da versão 17.1.0 e das posteriores ficam na release do GitHub, e não no repositório. Caso contrário, mais de 400 MB por versão ficariam no histórico dele.

1. Defina o número da versão em `Directory.Build.props` e execute `dotnet run --project Build/Website`.
2. Execute `./Build/iOS.sh --lists <folder>` em um Mac.
3. Execute o script de publicação com o endereço da nova release:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Crie uma release no GitHub como rascunho (**draft**), com a tag `v17.1.0`. Envie os arquivos de `artifacts/release` e `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` e `PSMT-Update.exe` servem só para versões anteriores à 17 e não fazem parte dela.
5. Publique a release quando todos os arquivos estiverem lá.

Com a publicação, a atualização entra no ar. Os programas instalados consultam `LatestBuild.json` na branch `main`. O workflow **Update** obtém esse arquivo da release publicada, verifica se todos os pacotes estão lá com o tamanho certo e o grava na `main`. A partir daí, todas as versões 17 oferecem a nova. Um rascunho ou uma pre-release não muda nada. O workflow **Website** também é iniciado, para que a página de download mostre os novos arquivos.

As versões anteriores à 17 baixam `PSMT-Update.exe` ou `PSMTUpdate.sh` do repositório. Os dois instalam a versão indicada em `LatestBuild.json`. Uma cópia mais antiga desses dois arquivos usa, em vez disso, os pacotes do repositório. Eles continuam na versão 17.0.0, que depois encontra a mais recente.

### Arquivos para versões completas

Algumas funções precisam de arquivos que não fazem parte do repositório, porque pertencem a outros desenvolvedores ou são muito grandes. Coloque-os em uma pasta de dados e inicie o script com `-DataFolder`. A subpasta `Common` vale para todos os sistemas; `Windows`, `Linux` e `macOS` valem para um deles. Dentro delas, os arquivos ficam no mesmo lugar que em `Tools`:

| Arquivo ou pasta | Função |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Títulos de jogos de PS1 e PS2 |
| `libcrypt.txt` | Pacotes PS Classics de jogos europeus de PS1 |
| `dkeydb.html` | Chaves de disco de imagens de PS3, nomes do banco de dados Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Empacotador KELF, projetos para o PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projetos para o PSX |
| `PS2/FMCB` | Instalar o FreeMcBoot em um cartão de memória |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | Pacotes PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Informações do console e ações rápidas |
| `NPXS40169`, `NPXS20102` | Instalador do navegador da web |

Um arquivo que falta só afeta a função dele. A página mostra o nome do arquivo e da pasta.

Os aplicativos usam `ps1ids.txt`, `ps2ids.txt` e `dkeydb.html` da subpasta `Common`. Para o aplicativo para iOS, indique essa subpasta com a opção `--lists` de `Build/iOS.sh`. Em um aplicativo sem esses arquivos, os usuários adicionam os próprios arquivos nas configurações.

### Emuladores

Os emuladores não fazem parte do programa. Estes scripts baixam os mais recentes das páginas dos projetos, verificam os downloads e criam um arquivo compactado por sistema em `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

O primeiro cria os arquivos compactados para Windows e Linux. O segundo cria os do macOS e precisa de um Mac. Envie os arquivos compactados junto com a release. O site os oferece quando o nome deles contém `Emulators` e termina como o dos arquivos do programa, por exemplo `Emulators-win-x64.zip`.

## Endereço do servidor de downloads

Alguns arquivos mais antigos não têm página oficial. O programa os baixa do servidor do autor. O endereço dele não faz parte do código-fonte. A versão de lançamento do programa e dos aplicativos lê esse endereço de `PSMultiTools.Core/Data/mirror.txt`, um arquivo de uma linha que o git ignora. Todos funcionam também sem esse arquivo, e você pode digitar um endereço nas configurações.
