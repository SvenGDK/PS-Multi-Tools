<!-- This guide comes from Translations/Guides/ko.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## 라이브러리

앱 폴더(예: `PCSB00360`)나 패키지가 있는 폴더를 추가하세요. 커버는 커버 리포지토리에서, 배경과 음악은 백업 게임에서 가져옵니다.

큰 버튼을 누르면 Vita3K 에뮬레이터로 게임을 플레이합니다. 프로그램은 **에뮬레이터** 페이지에서 바꿀 수 있습니다.

## 도구

### PS Vita 패키지 추출

pkg2zip 프로그램으로 패키지를 풉니다. Vita 게임을 사용하려면 해당 게임의 zRIF 키가 필요합니다. 키는 직접 입력해야 합니다. PS Multi Tools는 키를 찾아 주지 않습니다. PSP 게임, PS1 게임, 테마 패키지에는 키가 필요하지 않습니다.

### PFS 콘텐츠 복호화

psvpfsparser 프로그램으로 게임 폴더의 보호된 파일을 복호화합니다. 폴더에 `sce_pfs`가 있어야 합니다. 게임의 zRIF 키를 입력하세요. NoNpDrm으로 만든 덤프에도 키가 필요합니다. 자체 키 파일(`sealedkey`)이 있는 폴더만 zRIF 키 없이 복호화할 수 있습니다.

psvpfsparser는 파일에 따라 달라지는 키를 `cma.henkaku.xyz` 서비스에 요청합니다. 이 서비스는 다른 사람이 운영하므로 접속할 수 없을 때도 있습니다. 이 프로그램은 Windows와 Linux에서 실행됩니다.

### 리소스 파일(RCO)

RCO 파일의 그림, 사운드, 텍스트를 보여 주고 저장합니다. [PS5](PS5.md#리소스-파일rco)를 참고하세요.
