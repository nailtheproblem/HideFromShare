# 1. 폴더 구조

| 경로 | 역할 |
| --- | --- |
| `Sources/HideFromShare/` | AppKit 수명 주기와 창, SwiftUI 설정, 공유 흐름과 ScreenCaptureKit 연결 |
| `Sources/HideFromShareCore/` | 앱 검색, 식별과 공개 범위 판정, 화면 합성, 언어 선택 및 번역 |
| `Resources/` | macOS 앱 번들의 Info.plist |
| `Scripts/` | 아이콘 생성, 앱 패키징, 윈도우 및 화면 공유 통합 검사 |
| `Tests/HideFromShareCoreTests/` | SwiftPM 단위 테스트와 합성 프레임 검사 |
| `Tests/Fixtures/` | 검사용 앱과 창, 실제 캡처 없이 실행하는 가상 환경 |
| `media/`, `docs/images/` | README 배너와 예시 화면 |
| `docs/reports/`, `docs/todo/` | 주요 작업 기록과 보류 작업 |

`Application.swift`는 메뉴와 설정 창을 관리한다. `Panel.swift`에서 받은 선택을 `Model.swift`가 저장한다. `Sharing.swift`는 앱별 규칙을 공유 창과 외부 디스플레이에 나눠 적용한다. `Capture.swift`가 선별한 화면을 코어에서 합성한 뒤 `Output.swift`가 지정된 창에 표시한다.
