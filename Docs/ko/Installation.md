<!-- This guide comes from Translations/Guides/ko.po. Change its texts there, see Docs/Translations.md. -->

# 설치

PS Multi Tools는 Windows, Linux, macOS, FreeBSD에서 실행되며 Android, iPhone, iPad용 앱도 있습니다. .NET 런타임은 프로그램에 포함되어 있으므로 따로 설치할 필요가 없습니다.

| 운영 체제 | 요구 사항 |
| --- | --- |
| Windows | Windows 10 또는 11, 64비트 |
| Linux | 데스크톱 환경이 있는 64비트 PC(x86-64), 2019년 이후에 나온 배포판(glibc 2.28) |
| macOS | macOS 14 이상, Apple Silicon 또는 Intel |
| FreeBSD | FreeBSD 14 이상, Linux 호환 계층 필요 |
| Android | Android 8 이상의 휴대전화, 폴더블 또는 태블릿 |
| iPhone 및 iPad | iOS 17 또는 iPadOS 17 이상, Apple 계정, 첫 설치에 사용할 컴퓨터 |

## Windows

1. [릴리스 페이지](https://github.com/SvenGDK/PS-Multi-Tools/releases)에서 Windows용 최신 릴리스를 다운로드하세요.
2. 쓰기 권한이 있는 폴더에 압축을 푸세요(예: `C:\PS Multi Tools`). 업데이트하려면 쓰기 권한이 필요하므로 `C:\Program Files`는 사용하지 마세요.
3. `PSMultiTools.exe`를 시작하세요.

일부 도구에는 드라이버가 필요합니다. 드라이버가 없으면 도구 페이지에서 알려 줍니다:

| 드라이버 | 용도 |
| --- | --- |
| 메모리 카드 어댑터(**메모리 카드** 페이지에서 설치) | 실제 PS2 메모리 카드 |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD 드라이버(PSX의 **프로젝트** 페이지에서 설치) | 네트워크로 연결한 PSX 하드 디스크 |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | PSX 파티션을 드라이브로 표시 |

일부 외부 프로그램에는 Microsoft의 C++ 런타임이 필요합니다. 첫 번째 런타임은 대부분의 컴퓨터에 이미 설치되어 있습니다:

| 런타임 | 용도 |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | 네트워크로 연결한 PSX 하드 디스크 |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | PS Vita 콘텐츠 복호화 |

## Linux

1. Linux용 최신 릴리스를 다운로드하고 압축을 푸세요(예: `~/PS Multi Tools`).
2. 사용 중인 배포판용 설치 스크립트를 한 번 실행하세요. 스크립트는 프로그램에 필요한 패키지를 설치하고 프로그램 메뉴에 항목을 추가합니다:

| 배포판 | 스크립트 |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. `./PSMultiTools`를 시작하거나 프로그램 메뉴의 항목을 사용하세요.

스크립트에는 두 가지 옵션이 있습니다. `--minimal`은 프로그램을 시작하는 데 필요한 패키지만 설치합니다. `--dry-run`은 명령만 표시하고 아무것도 변경하지 않습니다.
시스템에 `sudo`가 없으면 `su`로 root가 된 다음 스크립트를 실행하세요. 그래도 프로그램은 계속 프로그램 폴더 소유자의 것으로 유지됩니다.

패키지를 직접 설치하려면 다음 그룹을 참고하세요:

| 용도 | Debian 및 Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| 프로그램 시작 | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| 사운드 및 동영상 | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| 프로그램 안에서 웹페이지 표시 | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| 디스크 굽기 | xorriso | xorriso | libisoburn |
| PS3용 메모리 카드 어댑터 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| PS Vita 콘텐츠 복호화 | libcurl4 | libcurl | curl |
| PSX 드라이브 | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| 디스크 이미지를 드라이브로 사용 | udisks2 | udisks2 | udisks2 |
| 릴리스 압축 파일의 에뮬레이터 | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| 일본어, 한국어, 중국어 글자 | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows 프로그램 | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

첫 번째 행을 제외한 모든 패키지는 선택 사항입니다. 패키지가 없으면 해당 기능만 사용할 수 없습니다.

프로그램 자체는 2019년 이후에 나온 배포판에서 시작됩니다. 외부 프로그램 두 개에는 더 새로운 배포판이 필요합니다:

| 기능 | 최소 배포판 버전 |
| --- | --- |
| PSX 드라이브에 게임 설치 | Debian 12, Ubuntu 22.04, Fedora 35 |
| PS5 프로그램 서명 | Debian 13, Ubuntu 24.04, Fedora 39 |

`at9tool` 같은 Windows 프로그램을 Wine으로 사용한다면 `./Installers/WineVCRuntimes.sh`를 sudo 없이 한 번 실행하세요. 이런 프로그램에 필요한 C++ 런타임을 설치합니다.

## macOS

1. 사용 중인 Mac에 맞는 릴리스를 다운로드하세요. Apple Silicon은 `osx-arm64`, Intel은 `osx-x64`입니다.
2. 압축을 풀고 `PSMultiTools.app`을 `Applications`(응용 프로그램) 폴더로 옮기세요. 업데이트와 직접 추가한 파일은 이 폴더에서만 작동합니다.
3. 프로그램을 시작하세요. Apple의 유료 인증서가 없는 프로그램이므로 macOS가 프로그램을 확인할 수 없다고 알립니다. **완료**를 누르세요.
4. **시스템 설정 > 개인정보 보호 및 보안**을 열고 아래로 스크롤해 **그래도 열기**를 누르세요. 이 과정은 한 번만 거치면 됩니다.
5. 프로그램이 로컬 네트워크에서 기기를 찾도록 허용할지 macOS가 묻습니다. 허용하세요. 그러지 않으면 콘솔에 연결할 수 없습니다.

3단계와 4단계 대신 터미널에서 다운로드 표시를 제거해도 됩니다:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

일부 기능은 [Homebrew](https://brew.sh)의 패키지를 사용합니다:

| Homebrew 패키지 | 용도 |
| --- | --- |
| `brew install libusb libusb-compat` | PS3용 메모리 카드 어댑터 |
| `brew install openssl@3` | PSP 프로그램 복호화 |
| `brew install --cask macfuse` | PSX 파티션을 폴더로 표시 |
| `brew install --cask wine-stable` | `at9tool` 같은 Windows 프로그램 |

포함된 프로그램은 모두 Apple 및 Intel 프로세서에서 실행됩니다. Wine과 일부 에뮬레이터는 Apple 프로세서에서 Rosetta가 필요합니다. Rosetta는 `softwareupdate --install-rosetta`로 설치하세요.

## FreeBSD

FreeBSD용 PS Multi Tools는 Linux용 프로그램입니다. Linux 호환 계층에서 실행됩니다.

1. Linux용 릴리스를 다운로드하고 압축을 푸세요.
2. `su`로 root가 되거나 `sudo` 또는 `doas`를 사용해 `./Installers/FreeBSD_Installer.sh`를 실행하세요. 스크립트가 Linux 호환 계층을 켜고 필요한 패키지를 설치합니다. 이미 설치된 패키지는 변경하지 않습니다.
3. 일반 사용자로 `./PSMultiTools`를 시작하거나 프로그램 메뉴의 항목을 사용하세요.

일본어, 한국어 또는 중국어 글자를 표시하려면 `noto-jp`, `noto-kr`, `noto-sc` 또는 `noto-tc`를 설치하세요.

`pkg`가 더 새로운 FreeBSD 버전에 대해 물으면 `n`으로 답하고 먼저 `freebsd-update`로 시스템을 업데이트하세요. 그 패키지는 현재 버전에서 시작되지 않을 수 있습니다.

다음 기능은 FreeBSD에서 작동하지 않습니다. FreeBSD의 Linux 계층이 하드웨어에 접근할 수 없거나 필요한 라이브러리가 없기 때문입니다. 해당 페이지에서도 이를 알려 줍니다:

- PSX 드라이브
- PS3용 메모리 카드 어댑터. 메모리 카드의 이미지 파일은 사용할 수 있습니다
- PPPwn
- PS5 프로그램 서명
- 프로그램 안에서 웹페이지와 동영상 표시. 웹페이지는 브라우저에서 열립니다

## Android

1. 기기에서 [릴리스 페이지](https://github.com/SvenGDK/PS-Multi-Tools/releases)를 열고 이름이 `android.apk`로 끝나는 파일을 다운로드하세요.
2. 파일을 여세요. 브라우저의 앱 설치를 허용할지 Android가 묻습니다. 허용하세요.
3. **PS Multi Tools**를 시작하세요.

컴퓨터의 PS Multi Tools로도 케이블을 사용해 [앱을 설치](Tools-for-all-consoles.md#휴대전화-및-태블릿용-앱)할 수 있습니다. 케이블이 없으면 1단계 대신 스캔할 수 있는 QR 코드가 표시됩니다.

도구에 권한이 처음 필요할 때 앱이 권한을 요청합니다:

| 권한 | 용도 |
| --- | --- |
| 근처 기기(Android 17부터) | 네트워크에 있는 콘솔에 연결하는 모든 기능 |
| 알림(Android 13부터) | 다른 앱을 사용하는 동안 전송과 다운로드의 진행 상황 표시 |
| 파일(Android 8~10만) | `Download/PS Multi Tools` 폴더에 파일 저장 |
| USB 드라이브 접근(드라이브마다) | USB 이미지 쓰기 |

[Android](Android.md) 페이지에서 앱을 설명하고 모든 도구를 소개합니다.

## iPhone 및 iPad

앱은 App Store에 없으며 파일에는 서명이 없습니다. iOS는 서명된 앱만 시작하므로 직접 앱에 서명해야 합니다. 컴퓨터의 프로그램이 본인의 Apple 계정으로 앱에 서명하고 앱을 설치합니다. 이 방법을 사이드로드라고 합니다. 무료 Apple 계정이면 충분합니다.

### PS Multi Tools로 설치하기

Windows, macOS, Linux용 PS Multi Tools는 직접 앱에 서명하고 앱을 설치합니다. USB 케이블이 필요합니다.

1. Windows에서는 Microsoft Store의 무료 앱 [Apple Devices(Apple 기기)](https://apps.microsoft.com/detail/9np83lwlpz9k)를 설치하고 한 번 여세요. Linux에서는 `usbmuxd` 패키지를 설치하세요. Mac에는 추가로 필요한 것이 없습니다.
2. PS Multi Tools를 시작하고 “홈” 페이지에서 **앱 설치**를 누르세요.
3. 기기를 케이블로 연결하고 잠금을 해제하세요. 목록에 기기가 표시됩니다.
4. **설치**를 누르세요. 컴퓨터를 신뢰할지 기기에서 물으면 **신뢰**를 누르고 기기의 암호를 입력하세요.
5. Apple 계정과 비밀번호를 입력하세요. 그런 다음 Apple이 다른 기기나 문자 메시지로 보내는 코드를 입력하세요.
6. [첫 실행](#첫-실행)으로 넘어가세요. 설치가 끝나면 페이지에도 이 단계가 표시됩니다.

프로그램은 GitHub에서 최신 버전을 다운로드하고 SHA-256 값을 확인합니다. Apple에서 인증서, 앱 ID, 프로파일을 받아 앱에 서명하고 기기로 복사합니다. 다음부터는 **다시 설치**만 누르면 됩니다.

비밀번호는 Apple에서만 확인하며 프로그램은 비밀번호를 절대 저장하지 않습니다. 이 용도로 본인의 계정을 사용하고 싶지 않으면 계정을 하나 더 만드세요. 기기에서 사용하는 계정이 아니어도 됩니다. 누가 어떤 데이터를 받는지는 [휴대전화 및 태블릿용 앱](Tools-for-all-consoles.md#휴대전화-및-태블릿용-앱)에서 볼 수 있습니다.

### 다른 프로그램으로 설치하기

다음 프로그램으로도 앱을 설치할 수 있습니다. AltStore와 SideStore는 케이블 없이 앱을 갱신할 수 있습니다:

| 프로그램 | 컴퓨터 | 앱을 계속 사용하는 방법 |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | 7일마다 앱을 다시 설치해야 합니다. 기기가 연결되어 있거나 같은 Wi-Fi 네트워크에 있으면 Sideloadly가 대신 설치할 수 있습니다 |
| [AltStore Classic](https://altstore.io) | Windows, macOS | 기기에 있는 AltStore가 앱을 갱신합니다. 컴퓨터가 켜져 있고 같은 Wi-Fi 네트워크에 있어야 합니다 |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | 기기에 있는 SideStore가 앱을 갱신합니다. 컴퓨터는 처음 설치할 때만 필요합니다 |
| [Xcode](https://developer.apple.com/xcode/) | macOS | 개발자용입니다. 소스 코드로 앱을 빌드합니다. [빌드](Building.md#ios-앱) 참고 |

이 프로그램들은 다른 개발자의 것이므로 링크된 페이지에서만 다운로드하세요. 이 프로그램들도 Apple 계정과 비밀번호를 요구합니다.

### Sideloadly로 설치하기

1. Windows에서는 Apple 웹페이지에서 받은 iTunes와 iCloud를 설치하세요. Microsoft Store의 버전은 작동하지 않습니다. 올바른 버전의 링크는 Sideloadly 다운로드 페이지에 있습니다.
2. [Sideloadly](https://sideloadly.io)를 설치하고 시작하세요.
3. 컴퓨터에서 [릴리스 페이지](https://github.com/SvenGDK/PS-Multi-Tools/releases)를 열고 이름이 `ios.ipa`로 끝나는 파일을 다운로드하세요.
4. 기기를 케이블로 연결하고 잠금을 해제한 다음 **신뢰**를 누르세요.
5. 파일을 Sideloadly 창으로 끌어다 놓고 Apple 계정을 입력한 다음 **Start**를 누르세요. Apple에서 보낸 코드를 입력하세요.
6. [첫 실행](#첫-실행)으로 넘어가세요.

### AltStore로 설치하기

1. 컴퓨터에는 AltServer를, 기기에는 AltStore를 설치하세요. AltStore 웹사이트에서 [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)와 [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos)의 모든 단계를 안내합니다. AltStore Classic을 사용하세요. AltStore PAL은 Apple이 확인한 앱만 설치합니다.
2. 기기에서 [릴리스 페이지](https://github.com/SvenGDK/PS-Multi-Tools/releases)를 열고 이름이 `ios.ipa`로 끝나는 파일을 다운로드하세요.
3. AltStore를 열고 **My Apps**로 이동한 다음 **+** 버튼을 누르고 파일을 선택하세요. 컴퓨터에서 AltServer가 실행 중이어야 합니다.
4. [첫 실행](#첫-실행)으로 넘어가세요.

AltStore에는 iOS 17.4 이상이 필요합니다.

### SideStore로 설치하기

1. 컴퓨터에서 iloader 프로그램으로 SideStore를 설치하세요. SideStore 웹사이트에서 Windows, macOS, Linux의 [모든 단계](https://docs.sidestore.io/docs/installation/prerequisites)를 안내합니다.
2. 기기에서 [릴리스 페이지](https://github.com/SvenGDK/PS-Multi-Tools/releases)를 열고 이름이 `ios.ipa`로 끝나는 파일을 다운로드하세요.
3. SideStore를 설정할 때 추가한 VPN을 켜세요. 이 VPN은 본인의 기기로만 다시 연결되며 서버를 사용하지 않습니다.
4. SideStore를 열고 **My Apps**로 이동한 다음 **+** 버튼을 누르고 파일을 선택하세요.
5. [첫 실행](#첫-실행)으로 넘어가세요.

SideStore는 아직 베타 버전입니다. Linux에서는 [iloader](https://iloader.app)로 파일을 직접 설치할 수도 있습니다. 이 경우 7일마다 다시 설치해야 합니다.

### 첫 실행

1. 기기에서 **설정 > 일반 > VPN 및 기기 관리**를 열고 본인의 Apple 계정을 누른 다음 **신뢰**를 누르세요. iOS 18부터는 이때 기기가 다시 시작됩니다. **허용 및 재시작**을 눌러 확인하세요.
2. **설정 > 개인정보 보호 및 보안 > 개발자 모드**를 열고 개발자 모드를 켠 다음 기기를 다시 시작하세요. 다시 시작한 뒤 확인 메시지에 동의하고 암호를 입력하세요. 이렇게 하면 기기의 보안 수준이 낮아진다고 iOS가 알려 줍니다. 개발자 모드가 꺼져 있으면 iOS는 사이드로드한 앱을 시작하지 않습니다.
3. **PS Multi Tools**를 시작하세요. 콘솔에 처음 연결할 때 앱이 로컬 네트워크에서 기기를 찾도록 허용할지 iOS가 묻습니다. 허용하세요. 그러지 않으면 콘솔에 연결할 수 없습니다.

1단계와 2단계는 한 번만 필요합니다. AltStore와 SideStore는 설치하는 동안 이 단계를 요청합니다.

| 권한 | 용도 |
| --- | --- |
| 로컬 네트워크 | 콘솔에 연결하는 모든 기능 |
| 알림 | 다른 앱을 사용하는 동안 작업에 대한 메시지 표시 |
| 사진(추가만) | 콘솔의 스크린샷과 동영상을 사진 보관함에 저장 |

### 앱 갱신 및 업데이트

- 7일이 지나면 iOS가 앱을 시작하지 않고 더 이상 사용할 수 없다고 알립니다. 같은 프로그램과 같은 Apple 계정으로 파일을 다시 설치하세요.
- AltStore와 SideStore는 백그라운드에서 앱을 갱신합니다. 갱신되지 않았으면 해당 앱을 열고 **Refresh All**을 누르세요.
- 새 버전이 나오면 앱이 알려 줍니다. **정보** 페이지에서 **다운로드**를 누르고 처음과 같은 방법으로 새 파일을 설치하세요.

갱신하거나 업데이트하기 전에 앱을 삭제하지 마세요. 그래야 설정과 파일이 유지됩니다.

### 무료 Apple 계정의 제한

[Apple이 정한 다음 제한](https://developer.apple.com/help/account/basics/about-your-developer-account)은 사이드로드한 모든 앱에 함께 적용됩니다:

| 제한 | 의미 |
| --- | --- |
| 7일 | 앱을 7일 동안 사용할 수 있습니다. 그 뒤에는 갱신해야 합니다 |
| 기기당 앱 3개 | AltStore와 SideStore도 포함됩니다 |
| 7일 동안 앱 ID 10개 | 사이드로드한 앱마다 앱 ID가 하나 이상 필요합니다. PS Multi Tools에는 하나가 필요합니다 |
| 7일 동안 기기 3대 | 최대 세 대의 기기에 앱을 설치할 수 있습니다 |

유료 [Apple Developer Program](https://developer.apple.com/programs/) 멤버십이 있으면 앱을 최대 1년 동안 사용할 수 있습니다.

[iPhone 및 iPad](iOS.md) 페이지에서 앱을 설명하고 모든 도구를 소개합니다.

## 에뮬레이터

릴리스에는 사용 중인 운영 체제용 에뮬레이터가 들어 있는 압축 파일도 있습니다(예: `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`). 컴퓨터에서 백업 게임을 플레이할 때만 필요합니다.

| 운영 체제 | 에뮬레이터 | 수행할 작업 |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | PS Multi Tools 폴더에 압축을 푸세요. 그러면 `Emulators` 폴더가 `PSMultiTools.exe`와 같은 위치에 놓입니다 |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | PS Multi Tools 폴더에 압축을 푸세요. 그러면 `Emulators` 폴더가 `PSMultiTools`와 같은 위치에 놓입니다 |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | 에뮬레이터를 `Applications`(응용 프로그램) 폴더로 옮기세요 |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | 에뮬레이터를 `Applications`(응용 프로그램) 폴더로 옮기세요 |

Linux와 macOS에서 PS1 게임을 플레이하려면 [DuckStation](https://www.duckstation.org)을 직접 설치하세요. 라이선스에 따라 다른 사람이 DuckStation을 배포할 수 없습니다. **에뮬레이터** 페이지에는 프로그램이 찾은 에뮬레이터가 표시됩니다. 직접 설치한 에뮬레이터도 사용합니다. FreeBSD에서는 `pkg`로 설치하세요.

## 업데이트

프로그램은 시작할 때 새 버전을 확인합니다. 이 기능은 설정에서 끌 수 있습니다.

1. **정보**를 열고 **업데이트 확인**을 누르세요.
2. **설치하고 다시 시작**을 누르세요. 프로그램이 패키지를 다운로드하고, SHA-256 값을 확인하고, 파일을 바꾼 다음 다시 시작합니다. 설정과 `Tools`에 직접 추가한 파일은 유지됩니다.

바꿀 수 없는 파일이 있으면 이전 버전이 온전하게 유지되고, 다시 시작한 뒤 이유를 알려 줍니다.

17보다 오래된 버전은 자체 기능으로 업데이트합니다. 이 기능은 버전 17을 다운로드하고, 처음 시작할 때 이전 버전의 파일을 약 300개 삭제합니다.

Android용 앱도 새 버전이 나오면 알려 줍니다. **정보** 페이지에서 **다운로드**를 누르고 다운로드한 파일을 여세요. 설정은 유지됩니다.

iPhone 및 iPad용 앱도 새 버전이 나오면 알려 줍니다. 새 버전은 [기존 앱 위에 설치](#앱-갱신-및-업데이트)하세요.

## 프로그램이 파일을 저장하는 위치

| | Windows | Linux 및 FreeBSD | macOS |
| --- | --- | --- | --- |
| 설정 및 로그 | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| 커버 및 임시 파일 | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

버전 16의 설정(`psmt-config.ini`)은 처음 시작할 때 가져옵니다.

iPhone이나 iPad에 앱을 설치하고 나면 설정 폴더에 `apple.dat` 파일도 생깁니다. 이 파일에는 로그인 정보와 서명에 사용하는 키가 들어 있지만 비밀번호는 들어 있지 않습니다. 본인의 사용자 계정으로만 읽을 수 있습니다. **휴대전화 및 태블릿용 앱** 페이지에서 **로그아웃**을 누르면 로그인 정보가 삭제됩니다.

Android에서는 설정, 커버, 임시 파일이 앱 안에 저장됩니다. 도구로 만든 파일은 `Download/PS Multi Tools`에 있습니다. 설정에서 다른 폴더를 선택할 수 있습니다.

iPhone과 iPad에서도 설정, 커버, 임시 파일이 앱 안에 저장됩니다. 도구로 만든 파일은 파일 앱의 **나의 iPhone > PS Multi Tools** 또는 **나의 iPad > PS Multi Tools**에 있습니다. 설정에서 다른 폴더를 선택할 수 있습니다.

## 프로그램 제거

프로그램 폴더와 위 표에 있는 두 폴더를 삭제하세요. Linux에서는 `~/.local/share/applications/ps-multi-tools.desktop`도 삭제하세요.
`.pkg` 파일을 PS Multi Tools로 열도록 설정했다면 먼저 설정에서 이 기능을 끄세요.

Android에서는 다른 앱과 같은 방법으로 앱을 제거하세요. `Download/PS Multi Tools`의 파일은 그대로 남습니다.

iPhone과 iPad에서는 다른 앱과 같은 방법으로 앱을 삭제하세요. 이때 iOS가 파일 앱에 있는 앱 폴더도 삭제하므로, 보관할 파일은 먼저 다른 곳으로 옮기세요.
