<!-- This guide comes from Translations/Guides/ko.po. Change its texts there, see Docs/Translations.md. -->

# 빌드

## 요구 사항

- [.NET 10 SDK](https://dotnet.microsoft.com/download) 이상
- PowerShell 7.4 이상(릴리스 스크립트용)
- “C++를 사용한 데스크톱 개발” 워크로드가 설치된 Visual Studio(`PSMT-Update.exe`에만 필요)
- Android SDK(Android 앱에만 필요). [Android Studio](https://developer.android.com/studio)를 설치하면 함께 설치됩니다. 빌드하면 필요한 플랫폼과 빌드 도구를 다운로드합니다. 알맞은 Java 버전도 찾거나 다운로드합니다
- Xcode 26 이상이 설치된 Mac(iPhone 및 iPad용 앱에만 필요)

## 프로젝트

| 폴더 | 내용 |
| --- | --- |
| `PSMultiTools` | 프로그램: 창, 테마, 페이지 |
| `PSMultiTools.Core` | 파일 형식, 콘솔 연결, 라이브러리 스캐너, 다운로드, 설정. 사용자 인터페이스는 사용하지 않습니다 |
| `PSMultiTools.Updater` | Windows에서 17보다 오래된 버전을 업데이트하는 `PSMT-Update.exe` |
| `PSMultiTools.Android` | Android용 앱, [Android 앱](#android-앱) 참고 |
| `PSMultiTools.iOS` | iPhone 및 iPad용 앱, [iOS 앱](#ios-앱) 참고 |
| `Libraries/Managed` | 공개된 소스 코드로 빌드한 LibOrbisPkg와 LibProsperoPkg |
| `Tools`, `Libraries`, `Drivers` | 외부 프로그램과 그 라이브러리 및 드라이버. 운영 체제마다 폴더가 하나씩 있습니다. `Tools/Common`은 모든 운영 체제용입니다 |
| `Translations` | 모든 언어로 된 프로그램과 가이드의 텍스트, [번역](Translations.md) 참고 |
| `www` | 웹사이트 [psmulti.tools](https://psmulti.tools), `www/README.md` 참고 |
| `Build` | 릴리스 스크립트와 macOS 및 Linux용 파일 |
| `Build/MacSignature` | macOS용 릴리스에 서명합니다. Mac이 필요하지 않습니다 |
| `Build/Translations` | 프로그램, 앱, 가이드의 텍스트를 번역용 파일에 기록하고, 이 파일을 확인하고, 번역된 가이드를 만듭니다 |
| `Build/Website` | 도구의 이름과 설명을 웹사이트에 기록합니다 |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | 릴리스에 넣을 에뮬레이터를 압축합니다 |
| `Build/macOS/Tools` | macOS용 `fwpkg`, `pkg2zip`, `rcomage`를 위한 스크립트와 변경 사항 |
| `Installers` | Linux와 FreeBSD에서 필요한 패키지를 설치하는 스크립트 |
| `.github/workflows` | 웹사이트를 게시하고 설치된 프로그램에 새 릴리스를 제공합니다. [버전 게시](#버전-게시) 참고 |

콘솔마다 `PSMultiTools/Features`에 전용 폴더가 있습니다. 이 폴더의 모듈 클래스가 라이브러리, 도구, 도구 페이지를 등록합니다.
모든 색상은 `PSMultiTools/Theme/Palettes.axaml`에서 가져옵니다.

## 빌드 및 시작

```
dotnet build
dotnet run --project PSMultiTools
```

빌드하면 사용 중인 운영 체제용 외부 프로그램이 출력 폴더에 복사됩니다. `-p:CopyTools=false`를 사용하면 이 과정을 건너뜁니다.

## Android 앱

앱은 Kotlin과 Jetpack Compose를 사용합니다. Android Studio에서 `PSMultiTools.Android` 폴더를 열거나, 명령줄에서 앱을 빌드해 연결된 기기에서 시작하세요:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| 폴더 | 내용 |
| --- | --- |
| `core` | 파일 형식, 콘솔 연결, 다운로드, 도구 설정. Android를 사용하지 않으므로 테스트는 컴퓨터에서 실행됩니다 |
| `app` | 페이지, 저장소, 알림 등 Android가 필요한 모든 부분 |
| `buildSrc` | 데스크톱 프로그램의 파일에서 텍스트, 아이콘, 색상, 그림, 라이선스, 다운로드 카탈로그를 가져옵니다 |

앱과 데스크톱 프로그램은 이 파일을 함께 사용합니다. 새 번역, 아이콘, 다운로드는 한 번만 추가하면 됩니다. 앱의 버전 번호도 `Directory.Build.props`에서 가져옵니다.

| 명령 | 동작 |
| --- | --- |
| `./gradlew :core:test` | 파일 형식과 연결에 대한 테스트를 실행합니다 |
| `./gradlew :app:connectedDebugAndroidTest` | 연결된 기기에서 저장소, 데이터베이스, 그림, 페이지에 대한 테스트를 실행합니다. 테스트가 끝나면 Gradle이 기기에서 디버그 버전을 제거합니다 |
| `./gradlew :app:lintRelease` | 앱에 오류가 있는지 검사합니다 |
| `./gradlew :app:assembleRelease -PtestSigning` | 본인의 기기에서 사용할 릴리스 버전을 테스트 키로 빌드합니다 |

디버그 버전의 이름은 `com.psmultitools.debug`이므로 릴리스 버전 `com.psmultitools`와 한 기기에 함께 설치할 수 있습니다.

### 서명 키

Android는 설치된 버전과 서명이 같은 업데이트만 설치합니다. 모든 버전에 사용할 키를 하나 만들고 사본을 안전한 곳에 보관하세요. 이 키가 없으면 더 이상 앱을 업데이트할 수 없습니다.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

파일을 `PSMultiTools.Android`에 넣고 같은 폴더에 `keystore.properties`를 만드세요. git은 두 파일을 모두 무시합니다:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS 앱

iPhone 및 iPad용 앱은 Swift와 SwiftUI를 사용하며 다른 개발자의 패키지는 사용하지 않습니다. Xcode에서 `PSMultiTools.iOS/PSMultiTools.xcodeproj`를 열고 `PSMultiTools` 스킴 옆에서 시뮬레이터를 선택한 다음 **Run**을 누르세요.

본인의 기기에서 실행하려면 앱에 본인의 서명이 필요합니다. 무료 Apple 계정이면 충분합니다:

1. Xcode 설정에서 Apple 계정으로 로그인하세요.
2. 프로젝트를 선택한 다음 `PSMultiTools` 타깃과 **Signing & Capabilities**를 선택하세요. 팀을 선택하고 고유한 번들 식별자를 입력하세요(예: `com.example.psmultitools`).
3. 기기를 연결하고 스킴 옆에서 선택한 다음 **Run**을 누르세요.
4. 기기에서 본인의 계정을 신뢰하고 개발자 모드를 켜세요. [첫 실행](Installation.md#첫-실행)을 참고하세요.

| 폴더 | 내용 |
| --- | --- |
| `Core` | 파일 형식, 콘솔 연결, 라이브러리, 다운로드. 사용자 인터페이스를 사용하지 않으므로 `CoreTests`의 테스트는 Mac에서 실행됩니다 |
| `App` | 페이지, 설정, 저장소, 백그라운드 작업 등 iOS가 필요한 모든 부분 |
| `UITests` | 사람처럼 앱을 사용하는 테스트 |
| `Scripts` | `prepare.sh`가 데스크톱 프로그램의 파일에서 텍스트, 아이콘, 색상, 그림, 라이선스, 데이터를 가져옵니다. Xcode가 빌드할 때마다 먼저 실행합니다 |

앱은 이 파일을 데스크톱 프로그램 및 Android 앱과 함께 사용합니다. 버전 번호도 `Directory.Build.props`에서 가져옵니다.

| 명령 | 동작 |
| --- | --- |
| `PSMultiTools.iOS`에서 `swift test` | Mac에서 파일 형식과 연결에 대한 테스트를 실행합니다. `Package.swift`는 이 명령에만 필요합니다 |
| Xcode에서 **Product > Test** | 선택한 시뮬레이터나 기기에서 UI 테스트를 실행합니다. 스킴은 `PSMultiTools`입니다 |
| `./Build/iOS.sh` | `Core`의 테스트를 실행하고 릴리스 파일 `artifacts/release/PS-Multi-Tools-<version>-ios.ipa`를 만듭니다 |

릴리스 파일에는 서명이 없습니다. 사용자가 [앱을 설치](Installation.md#iphone-및-ipad)할 때 본인의 Apple 계정으로 서명합니다.

| `Build/iOS.sh`의 옵션 | 동작 |
| --- | --- |
| `--lists <folder>` | 이 폴더의 `ps1ids.txt`, `ps2ids.txt`, `dkeydb.html`을 앱에 추가합니다 |
| `--output <folder>` | 릴리스 파일을 다른 폴더에 저장합니다 |
| `--no-tests` | 테스트를 실행하지 않습니다 |

## 릴리스

```
./Build/Publish.ps1
```

스크립트는 `artifacts` 폴더에 다음 항목을 만듭니다:

- 바로 시작할 수 있는 프로그램이 들어 있는 운영 체제별 폴더
- `packages`: 업데이트 패키지, 앱 `AndroidUpdate.apk`와 `iOSUpdate.ipa`, 이들의 SHA-256 값이 들어 있는 `LatestBuild.json`, `PSMT-Update.exe`

스크립트는 먼저 번역을 확인하고, 빠진 번역이 있으면 중지합니다. Android 앱을 만들려면 [서명 키](#서명-키)가 필요합니다. iOS 앱은 Mac에서만 빌드할 수 있습니다. Mac에서 `./Build/iOS.sh`를 실행하고, 만든 파일을 `-IosPackage`로 지정하세요.

macOS용 릴리스에는 인증서 없이 서명합니다. 이 서명은 모든 파일에 적용되므로 macOS는 프로그램이 손상되었다고 하지 않고 사용자에게 묻습니다. 이를 위해 `Contents/MacOS`에는 프로그램만 있어야 합니다. 나머지는 모두 `Contents/Resources`에 있고, 링크를 통해 원래 위치에서도 찾을 수 있습니다. Apple 개발자 인증서가 있으면 `PSMultiTools.app`에 다시 서명하고 Apple의 확인을 받을 수 있습니다. 그러면 질문이 아예 나타나지 않습니다.

| 옵션 | 동작 |
| --- | --- |
| `-Targets win-x64` | 지정한 운영 체제용만 빌드합니다. `android`와 `ios`는 앱입니다 |
| `-IosPackage <file>` | Mac에서 `Build/iOS.sh`로 만든 `.ipa` 파일입니다. Mac에서 스크립트를 실행하면 앱도 직접 빌드합니다 |
| `-DataFolder <folder>` | 리포지토리에 없는 파일을 추가하고 `artifacts/release`에 전체 릴리스를 만듭니다. macOS용은 `PSMultiTools.app` 형태입니다. 앱은 같은 폴더에 `PS-Multi-Tools-<version>-android.apk`와 `PS-Multi-Tools-<version>-ios.ipa`로 만들어집니다 |
| `-PackageAddress <address>` | 설치된 프로그램이 패키지를 다운로드할 인터넷 폴더입니다. 지정하지 않으면 리포지토리에서 가져옵니다. [버전 게시](#버전-게시) 참고 |
| `-UpdateRepository` | GitHub 릴리스에 없는 버전을 위해 패키지를 리포지토리의 루트에 복사합니다 |
| `-Notes "..."` | 버전에 대한 짧은 설명 |

버전 번호는 `Directory.Build.props`에 있습니다.

### 버전 게시

버전 17.1.0부터 패키지는 리포지토리가 아니라 GitHub 릴리스에 있습니다. 리포지토리에 넣으면 버전마다 400MB가 넘는 데이터가 기록에 남기 때문입니다.

1. `Directory.Build.props`에서 버전 번호를 지정하고 `dotnet run --project Build/Website`를 실행하세요.
2. Mac에서 `./Build/iOS.sh --lists <folder>`를 실행하세요.
3. 새 릴리스의 주소를 지정해 릴리스 스크립트를 실행하세요:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. GitHub에서 `v17.1.0` 태그를 사용해 릴리스를 **draft**(초안)로 만드세요. `artifacts/release`와 `artifacts/packages`의 파일을 업로드하세요. `FreeBSDUpdate.zip`, `LatestBuild.txt`, `PSMT-Update.exe`는 17보다 오래된 버전에만 필요하므로 이 릴리스에 넣지 않습니다.
5. 모든 파일이 올라가면 릴리스를 게시하세요.

게시하면 업데이트가 배포됩니다. 설치된 프로그램은 `main` 브랜치의 `LatestBuild.json`을 확인합니다. **Update** 워크플로는 게시된 릴리스에서 이 파일을 가져와 모든 패키지가 올바른 크기로 들어 있는지 확인한 다음 `main`에 저장합니다. 그때부터 모든 버전 17이 새 버전을 안내합니다. 초안이나 사전 릴리스는 아무것도 바꾸지 않습니다. **Website** 워크플로도 시작되므로 다운로드 페이지에 새 파일이 표시됩니다.

17보다 오래된 버전은 리포지토리에서 `PSMT-Update.exe` 또는 `PSMTUpdate.sh`를 다운로드합니다. 두 파일 모두 `LatestBuild.json`에 적힌 버전을 설치합니다. 이 두 파일의 이전 복사본은 대신 리포지토리에 있는 패키지를 사용합니다. 이 패키지는 17.0.0으로 유지되며, 17.0.0이 그다음 최신 버전을 찾습니다.

### 전체 릴리스용 파일

일부 기능에는 리포지토리에 없는 파일이 필요합니다. 다른 개발자의 소유이거나 크기가 매우 크기 때문입니다. 이 파일을 데이터 폴더에 넣고 `-DataFolder`를 지정해 스크립트를 실행하세요. 하위 폴더 `Common`은 모든 운영 체제용이고, `Windows`, `Linux`, `macOS`는 각 운영 체제용입니다. 그 안에서 파일의 위치는 `Tools`에서와 같습니다:

| 파일 또는 폴더 | 기능 |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 및 PS2 게임의 제목 |
| `libcrypt.txt` | 유럽판 PS1 게임용 PS Classics 패키지 |
| `dkeydb.html` | PS3 이미지의 디스크 키, Redump 데이터베이스의 이름 |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF 변환, PSX용 프로젝트 |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | PSX용 프로젝트 |
| `PS2/FMCB` | 메모리 카드에 FreeMcBoot 설치 |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classics 패키지 |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | 콘솔 정보 및 빠른 작업 |
| `NPXS40169`, `NPXS20102` | 웹 브라우저 설치 |

파일이 없으면 해당 기능만 사용할 수 없습니다. 필요한 파일과 폴더는 도구 페이지에 표시됩니다.

앱은 하위 폴더 `Common`에서 `ps1ids.txt`, `ps2ids.txt`, `dkeydb.html`을 가져옵니다. iOS 앱을 빌드할 때는 `Build/iOS.sh`의 `--lists` 옵션으로 이 하위 폴더를 지정하세요. 앱에 이 파일이 없으면 사용자가 설정에서 직접 추가합니다.

### 에뮬레이터

에뮬레이터는 프로그램에 포함되어 있지 않습니다. 다음 스크립트는 각 프로젝트의 페이지에서 최신 에뮬레이터를 다운로드해 확인하고, `artifacts/release`에 운영 체제별 압축 파일을 만듭니다:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

첫 번째 스크립트는 Windows 및 Linux용 압축 파일을, 두 번째 스크립트는 macOS용 압축 파일을 만듭니다. 두 번째 스크립트에는 Mac이 필요합니다. 압축 파일을 릴리스와 함께 업로드하세요. 파일 이름에 `Emulators`가 들어 있고 끝부분이 프로그램 파일과 같으면(예: `Emulators-win-x64.zip`) 웹사이트에 표시됩니다.

## 다운로드 서버의 주소

오래된 파일 중에는 공식 페이지가 없는 것도 있습니다. 프로그램은 이런 파일을 제작자의 서버에서 다운로드합니다. 이 서버의 주소는 소스 코드에 들어 있지 않습니다. 프로그램과 앱의 릴리스 빌드는 `PSMultiTools.Core/Data/mirror.txt`에서 주소를 읽습니다. 이 파일은 한 줄로 되어 있으며 git에서 무시됩니다. 이 파일이 없어도 프로그램과 앱은 모두 작동하며, 설정에서 주소를 입력할 수 있습니다.
