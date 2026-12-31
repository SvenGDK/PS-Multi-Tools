<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Compilação

## Requisitos

- [SDK do .NET 10](https://dotnet.microsoft.com/download) ou mais recente
- PowerShell 7.4 ou mais recente para o script de publicação
- Visual Studio com a carga de trabalho “Desktop development with C++”, só para `PSMT-Update.exe`
- O SDK do Android, só para a aplicação para Android. O [Android Studio](https://developer.android.com/studio) instala-o. A compilação transfere a plataforma e as ferramentas de compilação de que precisa. Também encontra ou transfere a versão certa do Java
- Um Mac com o Xcode 26 ou mais recente, só para a aplicação para iPhone e iPad

## Projetos

| Pasta | Conteúdo |
| --- | --- |
| `PSMultiTools` | O programa: janela, temas, páginas |
| `PSMultiTools.Core` | Formatos de ficheiro, ligações às consolas, leitura das bibliotecas, transferências, definições. Não usa a interface do programa |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, que atualiza no Windows as versões anteriores à 17 |
| `PSMultiTools.Android` | A aplicação para Android, veja [Aplicação para Android](#aplicação-para-android) |
| `PSMultiTools.iOS` | A aplicação para iPhone e iPad, veja [Aplicação para iOS](#aplicação-para-ios) |
| `Libraries/Managed` | LibOrbisPkg e LibProsperoPkg, compiladas a partir do respetivo código-fonte público |
| `Tools`, `Libraries`, `Drivers` | Programas externos com as respetivas bibliotecas e drivers, uma pasta por sistema. `Tools/Common` serve para todos os sistemas |
| `Translations` | Os textos do programa e dos guias em todos os idiomas, veja [Traduções](Translations.md) |
| `www` | O site [psmulti.tools](https://psmulti.tools), veja `www/README.md` |
| `Build` | Scripts de publicação e ficheiros para macOS e Linux |
| `Build/MacSignature` | Assina a versão para macOS. Não precisa de um Mac |
| `Build/Translations` | Grava os textos do programa, das aplicações e dos guias nos ficheiros para os tradutores, verifica estes ficheiros e cria os guias traduzidos |
| `Build/Website` | Grava no site os nomes e as descrições das ferramentas |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Empacotam os emuladores para a publicação |
| `Build/macOS/Tools` | Script e alterações de `fwpkg`, `pkg2zip` e `rcomage` para macOS |
| `Installers` | Scripts que instalam os pacotes necessários no Linux e no FreeBSD |
| `.github/workflows` | Publicam o site e oferecem uma nova versão aos programas instalados, veja [Publicar uma versão](#publicar-uma-versão) |

Cada consola tem a sua própria pasta em `PSMultiTools/Features`. Nela, uma classe de módulo regista a biblioteca, as ferramentas e as respetivas páginas.
Todas as cores vêm de `PSMultiTools/Theme/Palettes.axaml`.

## Compilar e iniciar

```
dotnet build
dotnet run --project PSMultiTools
```

A compilação copia os programas externos do seu sistema para a pasta de saída. `-p:CopyTools=false` ignora este passo.

## Aplicação para Android

A aplicação usa Kotlin e Jetpack Compose. Abra a pasta `PSMultiTools.Android` no Android Studio ou compile a aplicação na linha de comandos e inicie-a num dispositivo ligado:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Pasta | Conteúdo |
| --- | --- |
| `core` | Formatos de ficheiro, ligações às consolas, transferências e definições das ferramentas. Não usa o Android, por isso os testes são executados no computador |
| `app` | As páginas, o armazenamento, as notificações e tudo o mais que precisa do Android |
| `buildSrc` | Obtém textos, ícones, cores, imagens, licenças e o catálogo de transferências a partir dos ficheiros do programa para computador |

A aplicação e o programa para computador usam os mesmos ficheiros. Só tem de adicionar uma vez cada nova tradução, ícone ou transferência. O número da versão da aplicação também vem de `Directory.Build.props`.

| Comando | Efeito |
| --- | --- |
| `./gradlew :core:test` | Executa os testes dos formatos de ficheiro e das ligações |
| `./gradlew :app:connectedDebugAndroidTest` | Executa os testes do armazenamento, das bases de dados, das imagens e das páginas num dispositivo ligado. Depois, o Gradle remove desse dispositivo a versão de debug |
| `./gradlew :app:lintRelease` | Verifica se há erros na aplicação |
| `./gradlew :app:assembleRelease -PtestSigning` | Compila a versão de lançamento com uma chave de teste para os seus próprios dispositivos |

A versão de debug tem o nome `com.psmultitools.debug`. Assim, pode ficar no mesmo dispositivo que a versão de lançamento `com.psmultitools`.

### Chave de assinatura

O Android só instala uma atualização que tenha a mesma assinatura da versão instalada. Crie uma única chave para todas as versões e guarde uma cópia num lugar seguro. Sem esta chave, já não pode atualizar a aplicação.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Coloque o ficheiro em `PSMultiTools.Android` e crie `keystore.properties` na mesma pasta. O git ignora os dois ficheiros:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## Aplicação para iOS

A aplicação para iPhone e iPad usa Swift e SwiftUI, sem pacotes de outros programadores. Abra `PSMultiTools.iOS/PSMultiTools.xcodeproj` no Xcode, escolha um simulador ao lado do scheme `PSMultiTools` e prima **Run**.

No seu próprio dispositivo, a aplicação precisa da sua assinatura. Basta uma conta Apple gratuita:

1. Inicie sessão com a sua conta Apple nas definições do Xcode.
2. Selecione o projeto, depois o target `PSMultiTools` e **Signing & Capabilities**. Escolha a sua equipa e introduza um bundle identifier próprio, por exemplo `com.example.psmultitools`.
3. Ligue o dispositivo, escolha-o ao lado do scheme e prima **Run**.
4. No dispositivo, confie na sua conta e ative o modo de programação, veja [Primeiro arranque](Installation.md#primeiro-arranque).

| Pasta | Conteúdo |
| --- | --- |
| `Core` | Formatos de ficheiro, ligações às consolas, biblioteca e transferências. Não usa a interface da aplicação, por isso os testes em `CoreTests` são executados no Mac |
| `App` | As páginas, as definições, o armazenamento, o trabalho em segundo plano e tudo o mais que precisa do iOS |
| `UITests` | Testes que usam a aplicação como uma pessoa a usaria |
| `Scripts` | `prepare.sh` obtém textos, ícones, cores, imagens, licenças e dados a partir dos ficheiros do programa para computador. O Xcode executa-o antes de cada compilação |

A aplicação usa os mesmos ficheiros que o programa para computador e a aplicação para Android. O número da versão também vem de `Directory.Build.props`.

| Comando | Efeito |
| --- | --- |
| `swift test` em `PSMultiTools.iOS` | Executa no Mac os testes dos formatos de ficheiro e das ligações. Só este comando precisa de `Package.swift` |
| **Product > Test** no Xcode | Executa os testes da interface no simulador ou dispositivo escolhido. O scheme é `PSMultiTools` |
| `./Build/iOS.sh` | Executa os testes de `Core` e cria o ficheiro para publicação `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

O ficheiro para publicação não tem assinatura. Os utilizadores assinam-no com a sua própria conta Apple quando [o instalam](Installation.md#iphone-e-ipad).

| Opção de `Build/iOS.sh` | Efeito |
| --- | --- |
| `--lists <folder>` | Adiciona à aplicação `ps1ids.txt`, `ps2ids.txt` e `dkeydb.html` desta pasta |
| `--output <folder>` | Grava o ficheiro para publicação noutra pasta |
| `--no-tests` | Não executa os testes |

## Publicação

```
./Build/Publish.ps1
```

O script cria na pasta `artifacts`:

- uma pasta por sistema com o programa, pronto para iniciar
- `packages` com os pacotes de atualização, as aplicações `AndroidUpdate.apk` e `iOSUpdate.ipa`, os respetivos valores SHA-256 em `LatestBuild.json` e `PSMT-Update.exe`

O script verifica primeiro as traduções e interrompe a execução se faltar alguma. Para a aplicação para Android, precisa da [chave de assinatura](#chave-de-assinatura). Só um Mac pode compilar a aplicação para iOS: execute aí `./Build/iOS.sh` e indique com `-IosPackage` o ficheiro criado.

A versão para macOS recebe uma assinatura sem certificado. Esta abrange todos os ficheiros, por isso o macOS pergunta ao utilizador em vez de indicar que o programa está danificado. Para isso, só pode haver programas em `Contents/MacOS`. Tudo o resto fica em `Contents/Resources` e é mantido no lugar habitual através de links. Com um certificado de programador da Apple, pode assinar `PSMultiTools.app` novamente e enviá-lo à Apple para verificação. Nesse caso, a pergunta nem sequer aparece.

| Opção | Efeito |
| --- | --- |
| `-Targets win-x64` | Compila só os sistemas indicados. `android` e `ios` são as aplicações |
| `-IosPackage <file>` | O ficheiro `.ipa` que `Build/iOS.sh` criou num Mac. Se executar o script num Mac, é o próprio script que compila a aplicação |
| `-DataFolder <folder>` | Adiciona ficheiros que não fazem parte do repositório e cria versões completas em `artifacts/release`, para macOS como `PSMultiTools.app`. As aplicações são `PS-Multi-Tools-<version>-android.apk` e `PS-Multi-Tools-<version>-ios.ipa` na mesma pasta |
| `-PackageAddress <address>` | A pasta na internet de onde os programas instalados transferem os pacotes. Sem esta opção, os pacotes vêm do repositório. Veja [Publicar uma versão](#publicar-uma-versão) |
| `-UpdateRepository` | Copia os pacotes para a raiz do repositório, para versões que não estão numa release do GitHub |
| `-Notes "..."` | Um texto curto sobre a versão |

O número da versão está em `Directory.Build.props`.

### Publicar uma versão

Os pacotes da versão 17.1.0 e das posteriores ficam na release do GitHub, e não no repositório. Caso contrário, mais de 400 MB por versão ficariam no histórico dele.

1. Defina o número da versão em `Directory.Build.props` e execute `dotnet run --project Build/Website`.
2. Execute `./Build/iOS.sh --lists <folder>` num Mac.
3. Execute o script de publicação com o endereço da nova release:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Crie uma release no GitHub como rascunho (**draft**), com a tag `v17.1.0`. Envie os ficheiros de `artifacts/release` e `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` e `PSMT-Update.exe` servem só para versões anteriores à 17 e não fazem parte dela.
5. Publique a release quando todos os ficheiros estiverem lá.

Com a publicação, a atualização fica disponível. Os programas instalados consultam `LatestBuild.json` na branch `main`. O workflow **Update** obtém este ficheiro da release publicada, verifica se todos os pacotes estão lá com o tamanho certo e grava-o na `main`. A partir daí, todas as versões 17 oferecem a nova. Um rascunho ou uma pre-release não altera nada. O workflow **Website** também é iniciado, para que a página de transferência mostre os novos ficheiros.

As versões anteriores à 17 transferem `PSMT-Update.exe` ou `PSMTUpdate.sh` do repositório. Ambos instalam a versão indicada em `LatestBuild.json`. Uma cópia mais antiga destes dois ficheiros usa, em vez disso, os pacotes do repositório. Estes ficam na versão 17.0.0, que depois encontra a mais recente.

### Ficheiros para versões completas

Algumas funções precisam de ficheiros que não fazem parte do repositório, porque pertencem a outros programadores ou são muito grandes. Coloque-os numa pasta de dados e inicie o script com `-DataFolder`. A subpasta `Common` serve para todos os sistemas; `Windows`, `Linux` e `macOS` servem só para o respetivo sistema. Dentro delas, os ficheiros ficam no mesmo lugar que em `Tools`:

| Ficheiro ou pasta | Função |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Títulos de jogos de PS1 e PS2 |
| `libcrypt.txt` | Pacotes PS Classics de jogos europeus de PS1 |
| `dkeydb.html` | Chaves de disco de imagens de PS3, nomes da base de dados Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Empacotador KELF, projetos para a PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projetos para a PSX |
| `PS2/FMCB` | Instalar o FreeMcBoot num cartão de memória |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | Pacotes PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Informações da consola e ações rápidas |
| `NPXS40169`, `NPXS20102` | Instalador do browser |

Um ficheiro em falta só afeta a respetiva função. A página indica o nome do ficheiro e da pasta.

As aplicações usam `ps1ids.txt`, `ps2ids.txt` e `dkeydb.html` da subpasta `Common`. Para a aplicação para iOS, indique esta subpasta com a opção `--lists` de `Build/iOS.sh`. Numa aplicação sem estes ficheiros, os utilizadores adicionam os seus próprios ficheiros nas definições.

### Emuladores

Os emuladores não fazem parte do programa. Estes scripts transferem os mais recentes das páginas dos projetos, verificam as transferências e criam um ficheiro comprimido por sistema em `artifacts/release`:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

O primeiro cria os ficheiros comprimidos para Windows e Linux. O segundo cria os do macOS e precisa de um Mac. Envie os ficheiros comprimidos juntamente com a release. O site oferece-os quando os nomes contêm `Emulators` e terminam como os dos ficheiros do programa, por exemplo `Emulators-win-x64.zip`.

## Endereço do servidor de transferências

Alguns ficheiros mais antigos não têm página oficial. O programa transfere-os do servidor do autor. O endereço deste servidor não faz parte do código-fonte. A versão de lançamento do programa e das aplicações lê-o em `PSMultiTools.Core/Data/mirror.txt`, um ficheiro de uma só linha ignorado pelo git. O programa e as aplicações também funcionam sem este ficheiro, e pode introduzir um endereço nas definições.
