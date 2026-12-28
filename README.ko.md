<h1 align="center">
  <picture>
    <source media="(max-width: 600px)" srcset="media/cover-ko-compact.webp">
    <img src="media/cover-ko.webp" width="100%" alt="HideFromShare — macOS 공유 화면에서만 앱을 가립니다">
  </picture>
</h1>

<p align="center">
  <a href="README.md">English</a> · <strong>한국어</strong>
</p>
<p align="center">
  <a href="https://github.com/nailtheproblem/HideFromShare/releases/latest">다운로드</a> ·
  <a href="#설치">설치</a> ·
  <a href="#화상-회의">화상 회의</a> ·
  <a href="#공유-설정">공유 설정</a> ·
  <a href="#hdmi와-프로젝터">HDMI</a> ·
  <a href="#개인정보와-보호-범위">보호 범위</a> ·
  <a href="#개발">개발</a>
</p>

**HideFromShare**는 내 Mac에서 평소처럼 앱을 사용하면서 회의나 프로젝터로 공유하는 화면에서만 선택한 앱을 가립니다.

| 내 Mac | 참석자에게 보이는 공유 창 |
| :---: | :---: |
| ![발표 자료 앞에 메시지 창이 열린 예시 화면](docs/images/ko/local.webp) | ![발표 자료는 그대로 보이고 메시지 창만 검게 가려진 화면](docs/images/ko/shared.webp) |

<p align="center"><sub>예시 창에 HideFromShare의 가림 처리를 적용한 결과입니다.</sub></p>

**회의 앱에서는 ‘HideFromShare 공유창’ 하나만 공유하세요.** 원본 화면 전체나 다른 앱을 직접 공유하거나 HDMI 미러링을 사용하면 선택한 앱이 그대로 보입니다.

## 설치

**macOS 14.2 이상**에서 실행됩니다. Swift, AppKit, SwiftUI, ScreenCaptureKit을 사용하며 외부 패키지가 필요하지 않습니다.

### 소스에서 설치

Xcode 16.3 또는 호환되는 Swift 6 개발 도구가 필요합니다. 실행 중인 HideFromShare를 종료하고 터미널에서 다음 명령을 실행합니다. 이미 소스 폴더에 있다면 처음 두 줄은 건너뜁니다.

```sh
git clone https://github.com/nailtheproblem/HideFromShare.git
cd HideFromShare
make install
open "$HOME/Applications/HideFromShare.app"
```

### 범용 ZIP으로 설치

[범용 ZIP 다운로드](https://github.com/nailtheproblem/HideFromShare/releases/download/v1.0.0/HideFromShare-1.0.0-macOS-universal.zip) 후 압축을 풀고 앱을 응용 프로그램 폴더로 옮깁니다. Apple Silicon과 Intel Mac을 모두 지원합니다. 로컬 임시 서명을 사용하며 Apple 공증을 거치지 않았습니다. macOS가 실행을 차단하면 위 절차에 따라 소스에서 빌드합니다.

무결성을 확인하려면 ZIP과 [SHA-256 체크섬](https://github.com/nailtheproblem/HideFromShare/releases/download/v1.0.0/HideFromShare-1.0.0-macOS-universal.zip.sha256)을 같은 폴더에 두고 해당 폴더에서 `shasum -a 256 -c HideFromShare-1.0.0-macOS-universal.zip.sha256`을 실행합니다.

## 화상 회의

1. **실행 중**에서 가릴 앱을 선택합니다. **전체** 탭이나 돋보기, **⌘F**로 설치된 앱을 검색합니다. 실행 전 미리 선택한 앱도 나중에 열면 가려집니다.
2. **공유 창 열기**를 누릅니다. 처음 실행할 때 화면 기록 권한을 허용합니다. macOS가 재시작을 요청하면 앱을 다시 열고 같은 버튼을 누릅니다.
3. 회의 앱에서 **HideFromShare 공유창**을 선택하고 참석자에게 보일 화면을 미리 확인합니다. 공유하는 동안 이 창을 열어 둡니다.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ko/dark.png">
    <img src="docs/images/ko/selected.png" width="322" alt="실행 중인 앱에서 메시지와 Mail을 선택한 화면">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ko/all-dark.png">
    <img src="docs/images/ko/all.png" width="322" alt="전체 탭의 검색창과 실행 상태 표시. 아직 실행하지 않은 Mail도 선택되어 있습니다.">
  </picture>
</p>

**전체** 목록은 기본 응용 프로그램 폴더와 로컬 Spotlight 색인에서 앱을 찾습니다. 앱 이름과 각 언어의 별칭, 파일명, 번들 ID로 검색할 수 있습니다. 목록에 없는 앱은 **… → 앱 추가…**에서 직접 선택합니다.

앱 언어는 기본적으로 macOS 설정을 따릅니다. **… → 언어**에서 한국어, 영어, 일본어, 중국어 간체·번체를 선택하면 공유 창 제목과 안내도 함께 바뀝니다.

## 공유 설정

선택한 앱 옆의 파란색 **둘 다**를 눌러 가릴 화면을 바꿀 수 있습니다. **… → 공유 설정**에서 바꾸면 선택한 모든 앱과 이후에 선택하는 앱에 같은 설정이 적용됩니다.

| 가릴 화면 | Discord 등에서 공유하는 창 | 확장 디스플레이 |
| --- | --- | --- |
| **둘 다** (기본값) | 가림 | 가림 |
| **화면 공유만** | 가림 | 표시 |
| **HDMI만** | 표시 | 가림 |

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ko/sharing-dark.png">
    <img src="docs/images/ko/sharing.png" width="322" alt="메시지는 공유 창에서만, Mail은 프로젝터에서만 가리도록 설정하고 양쪽 출력을 선택한 화면">
  </picture>
</p>

두 화면을 함께 쓰려면 **출력 위치**에서 **공유 창 + 외부 화면 이름**을 선택하고 **양쪽에 표시**를 누릅니다. 출력마다 가릴 앱이 하나 이상 있어야 합니다. 한쪽에서만 가리도록 설정한 앱은 다른 쪽에 보일 수 있습니다.

출력 중 가릴 화면을 바꾸거나 가리던 앱의 선택을 해제하면 모든 출력이 검게 전환됩니다. 설정을 확인한 뒤 **다시 표시**를 누릅니다. 한쪽에 가릴 앱이 없어지면 해당 화면에 가릴 앱을 추가하거나 **출력 종료** 후 사용할 화면을 선택합니다.

## HDMI와 프로젝터

시스템 설정 → 디스플레이에서 미러링을 끄고 화면을 확장합니다. **출력 위치**에서 외부 디스플레이를 선택한 뒤 **외부 화면에 표시**를 누릅니다. **… → 원본 화면**에서 공유할 디스플레이를 바꿀 수 있습니다.

케이블을 연결하는 순간 원본 화면이 먼저 보일 수 있습니다. 준비가 끝날 때까지 프로젝터 화면을 꺼 두고 출력 내용을 확인하세요. **출력 종료**를 누르거나 앱을 종료하면 일반 확장 데스크톱이 다시 보입니다.

## 제어 방법

| 동작 | 결과 |
| --- | --- |
| **… → 검게 가리기** | 선택한 앱의 창을 검은 사각형으로 덮습니다. |
| **… → 어둡게 흐리기** | 선택한 창을 제외한 다음 그 뒤의 화면을 어둡게 흐립니다. |
| **… → 창 숨기기** | 해당 창 뒤에 있는 다른 창이 보입니다. |
| **전체 가리기** 또는 출력 중 메뉴 막대 아이콘 우클릭 | **다시 표시**를 누를 때까지 출력 전체가 검게 바뀝니다. 버튼에 단축키가 표시되면 **⌃⌥⌘B**도 사용할 수 있습니다. |
| **⌘W** 또는 빨간 버튼 | 설정 창을 닫아도 공유는 유지됩니다. 공유 창을 닫으면 캡처가 멈추고 함께 사용하던 HDMI 화면은 다시 표시하거나 출력을 종료할 때까지 검게 유지됩니다. |
| **⌘0** 또는 Dock·메뉴 막대 아이콘 클릭 | 설정 창을 다시 엽니다. 최소화된 공유 창은 **공유 창 보기**로 복원합니다. |
| **⌘M** · **⌃⌘F** · **⌘Q** | 각각 최소화, 전체 화면 전환, 앱 종료입니다. |

설정 창과 공유 창은 macOS 기본 창 조작을 지원합니다. 노란 버튼은 최소화, 초록 버튼은 전체 화면 전환, **윈도우 → 확대/축소**는 창 크기를 조절합니다. 설정 창을 넓히면 목록이 여러 열로 정렬됩니다. 공유 영상은 원본 비율을 유지합니다.

## 개인정보와 보호 범위

- ScreenCaptureKit으로 원본 화면의 허용된 앱만 캡처합니다. 각 출력에서 가리도록 지정한 앱과 HideFromShare, 메뉴 막대, Dock은 제외됩니다. 일부 보조 창도 빠질 수 있습니다.
- 가림 영역은 창의 사각형 경계를 따릅니다. 창을 빠르게 움직이거나 투명한 창과 겹치면 경계가 달라질 수 있습니다. 창 숨기기를 사용하기 전에 뒤에 보일 내용을 확인하세요.
- 앱 단위로 가리므로 다른 앱에 복사된 내용과 개별 브라우저 탭은 구분하지 않습니다. 회의 앱에서 별도로 공유하는 오디오에도 영향을 주지 않습니다.
- 가릴 앱 목록, 앱별 공유 설정, 언어, 가리는 방식, 포인터 표시 설정은 이 Mac에 저장합니다. HideFromShare는 영상을 파일로 저장하거나 네트워크로 보내지 않으며 오디오를 캡처하지 않습니다.

## 개발

```sh
make build       # 현재 Mac용 앱 빌드
make check       # 단위 테스트와 오프라인 공유 검사
make examples    # .build/shots/에 예시 화면 생성
make package     # 범용 ZIP과 SHA-256 체크섬 생성
```

코드 구조와 윈도우·실시간 캡처 검사 절차는 [기여 안내](CONTRIBUTING.md)에 정리했습니다.

## 라이선스

[MIT](LICENSE). 개발 문서는 [Austin’s Docs Architecture](https://github.com/nailtheproblem/austin-docs-architecture)를 참고했습니다. 문서 템플릿의 고지는 [별도 파일](THIRD_PARTY_NOTICES.md)에 있습니다.
