<!-- This guide comes from Translations/Guides/ko.po. Change its texts there, see Docs/Translations.md. -->

# 문제 해결

## 프로그램이 시작되지 않을 때

| 운영 체제 | 수행할 작업 |
| --- | --- |
| Windows | 먼저 압축 파일 전체를 푸세요. 압축 파일 안에서 프로그램을 시작하지 마세요. |
| Linux | 사용 중인 배포판용 설치 스크립트를 실행하세요. [설치](Installation.md)를 참고하세요. 메시지를 보려면 터미널에서 프로그램을 시작하세요. `Couldn't find a valid ICU package`는 `libicu` 패키지가 없다는 뜻입니다. |
| macOS | “‘PSMultiTools.app’을(를) 열지 않음”: **완료**를 누른 다음 **시스템 설정 > 개인정보 보호 및 보안**에서 **그래도 열기**를 누르세요. “‘PSMultiTools.app’은(는) 손상되었기 때문에 열 수 없습니다”는 처음 시작하기 전에 프로그램에 파일을 추가하면 나타납니다. `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`으로 다운로드 표시를 제거하세요. |
| FreeBSD | `kldstat`로 `linux64.ko` 모듈이 로드되었는지 확인하세요. `service linux start`를 실행하면 모듈이 로드됩니다. |
| Android | 앱에는 Android 8 이상이 필요합니다. “패키지가 기존 패키지와 충돌하여 앱이 설치되지 않았습니다”는 서명이 다른 버전(예: 직접 빌드한 버전)이 기기에 있다는 뜻입니다. 먼저 그 버전을 제거하세요. |
| iPhone 및 iPad | “신뢰하지 않는 개발자”: **설정 > 일반 > VPN 및 기기 관리**에서 본인의 Apple 계정을 신뢰하세요. “개발자 모드가 필요함”: **설정 > 개인정보 보호 및 보안**에서 개발자 모드를 켜세요. “앱을 확인할 수 없음”: 기기를 인터넷에 연결하고 다시 시도하세요. “PS Multi Tools을(를) 더 이상 사용할 수 없음”: 서명의 유효 기간 7일이 지났습니다. [앱을 갱신](Installation.md#앱-갱신-및-업데이트)하세요. |

## iPhone 또는 iPad에 앱을 설치할 수 없을 때

| 문제 | 수행할 작업 |
| --- | --- |
| 컴퓨터가 기기를 찾지 못함 | 기기의 잠금을 해제하고 **신뢰**를 누르세요. 다른 케이블을 사용해 보세요. Windows용 PS Multi Tools에는 Microsoft Store의 Apple Devices(Apple 기기) 앱이 필요합니다. 이 앱을 한 번 여세요. Sideloadly에는 그 대신 Apple 웹페이지에서 받은 iTunes와 iCloud가 필요합니다. |
| “This device has reached the maximum number of installed apps using a free developer profile” | 무료 Apple 계정으로는 기기 한 대에 사이드로드한 앱을 세 개까지 설치할 수 있습니다. 다른 앱 중 하나를 삭제하세요. |
| “Your maximum App ID limit has been reached” | 무료 Apple 계정으로는 7일 동안 서로 다른 앱을 10개까지 서명할 수 있습니다. 며칠 기다리거나 다른 Apple 계정을 사용하세요. |
| “Could not find AltServer” | 컴퓨터에서 AltServer를 시작하세요. 기기가 같은 Wi-Fi 네트워크에 있거나 케이블로 연결되어 있어야 합니다. |
| Apple 계정으로 로그인하지 못함 | [account.apple.com](https://account.apple.com)에서 비밀번호를 확인하세요. 그런 다음 PS Multi Tools 또는 사용 중인 다른 프로그램을 업데이트하세요. Apple은 가끔 로그인 방식을 변경합니다. |
| “Apple이 이 계정을 잠갔습니다” | [iforgot.apple.com](https://iforgot.apple.com)에서 잠금을 해제하거나 다른 계정을 사용하세요. Apple은 예를 들어 잘못된 비밀번호를 여러 번 입력했거나 오랫동안 로그인하지 않았을 때 계정을 잠급니다. |
| “Apple에 이 컴퓨터를 식별해 주는 서버 중 지금 사용할 수 있는 서버가 없습니다” | 이 서버는 자원봉사자들이 운영합니다. 나중에 다시 시도하거나 다른 프로그램을 사용하세요. |
| 계정에 인증서가 너무 많음 | PS Multi Tools에 계정의 인증서가 표시됩니다. 바꿔도 되는 오래된 인증서를 선택하세요. 그 인증서로 설치한 앱은 다시 설치할 때까지 작동하지 않습니다. |

[설치](Installation.md#iphone-및-ipad)에서 모든 단계를 설명합니다.

## 케이블로 Android 기기에 앱을 설치할 수 없을 때

| 문제 | 수행할 작업 |
| --- | --- |
| 컴퓨터가 기기를 찾지 못함 | 개발자 옵션에서 **USB 디버깅**을 켜고 데이터도 전송되는 케이블을 사용하세요. 일부 제조업체는 웹페이지에서 Windows용 드라이버를 제공합니다. |
| “기기에서 USB 디버깅을 허용하세요” | 기기의 잠금을 해제하고 확인 메시지에 동의하세요. 메시지가 나타나지 않으면 케이블을 뽑았다가 다시 연결하세요. |
| “현재 사용자에게 이 기기에 대한 권한이 없습니다”(Linux) | udev 규칙이 들어 있는 패키지를 설치하세요(예: Debian과 Ubuntu의 `android-sdk-platform-tools-common`, Arch의 `android-udev`). 그런 다음 기기를 다시 연결하세요. |
| “기기에서 설치를 허용하지 않았습니다” | 기기에 표시되는 확인 메시지에 동의하세요. Xiaomi 기기에서는 개발자 옵션의 **USB로 설치**를 켜세요. |

## 도구에 프로그램이나 파일이 없다고 표시될 때

메시지에 파일과 폴더의 이름이 나와 있습니다. 파일을 그 폴더에 복사하거나 전체 릴리스를 다운로드하세요. 전체 릴리스에는 업데이트보다 더 많은 파일이 들어 있습니다.
일부 프로그램은 Sony의 소유이며 PS Multi Tools에 포함되어 있지 않습니다. [외부 프로그램](External-programs.md)을 참고하세요.

일부 프로그램은 실행 파일이나 드라이브를 변경하기 때문에 바이러스 백신이 삭제할 수 있습니다. 파일을 복원하고 PS Multi Tools 폴더를 예외로 추가하세요.

## Linux와 FreeBSD에서 사운드나 동영상이 재생되지 않을 때

Linux에서는 VLC를 설치하세요. [설치](Installation.md)를 참고하세요. PS Multi Tools는 VLC의 라이브러리를 사용합니다. 라이브러리가 없으면 `mpv`, `ffplay`, `cvlc` 중 설치된 프로그램으로 사운드를 재생합니다.
FreeBSD에서는 `ffmpeg` 또는 `mpv`를 설치하세요. FreeBSD에서는 프로그램 안에서 동영상을 재생할 수 없습니다.

## 프로그램에 Rosetta가 필요하다고 macOS가 알릴 때

Wine과 일부 에뮬레이터는 Intel 프로세서용으로 만들어졌습니다. 터미널에 `softwareupdate --install-rosetta`를 한 번 입력하세요.

## macOS가 프로그램을 임시 폴더에서 시작할 때

Finder로 `PSMultiTools.app`을 옮기기 전까지 이런 일이 생깁니다. 프로그램을 종료하고 `Applications`(응용 프로그램) 폴더로 옮긴 다음 그곳에서 시작하세요. 그러지 않으면 업데이트와 `Tools`의 파일이 작동하지 않습니다.

## 프로그램 안의 페이지가 비어 있을 때

이 페이지에는 시스템의 웹뷰가 필요합니다. Windows에서는 WebView2(Windows 11에는 포함되어 있음, Windows 10용은 [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)에서 다운로드), Linux에서는 WebKitGTK입니다. 웹뷰가 없으면 브라우저를 여는 버튼이 페이지에 표시됩니다. FreeBSD에서는 항상 이 버튼이 표시됩니다.

## 다운로드가 실패할 때

- “파일이 더 이상 서버에 없습니다”: 프로젝트에서 파일을 삭제했습니다. 화살표 버튼으로 프로젝트 페이지를 여세요.
- “이 빌드에는 다운로드 서버 주소가 없습니다”: **설정 > 다운로드**에 주소를 입력하거나 공식 릴리스를 사용하세요.
- “다운로드한 파일의 체크섬이 잘못되어 파일을 삭제했습니다”: 전송 중에 파일이 손상되었습니다. 다시 시작하세요.

## 문제 신고

1. **정보 > 로그 파일**을 여세요. 가장 최근 파일에 오늘 날짜가 붙어 있습니다. Android용 앱에서는 파일을 저장하거나 공유할 수 있고, iPhone 및 iPad용 앱에서는 공유할 수 있습니다.
2. **정보 > 문제 신고**를 열고 문제가 발생한 과정, 사용 중인 운영 체제, 버전을 설명하세요.
3. 로그 파일을 첨부하세요. 로그 파일에는 파일의 경로가 들어 있으므로 공유하고 싶지 않은 내용은 지우세요.
