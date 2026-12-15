# CarPlay Live Activity 카드 디자인

2026-12-15 제목만 표시하던 작은 Live Activity 카드를 개선했다. 최초 UI 작업은
소스 변경과 기능 확인 범위이며, 아래 후속 TestFlight 배포 기록과 구분한다.

## 표시 방식

- 선택한 테마의 강조색을 세로선, 옅은 배경과 아이콘에 적용한다.
- 작업 제목을 최대 4줄 표시한다. 공간에 따라 `제목 + 오늘 완료 수 + 진행 막대`,
  `제목 + 오늘 완료 수`, `제목` 순으로 보조 정보를 줄인다.
- 완료 수는 **오늘 전체 작업의 완료 수/전체 수**다. 표시한 작업 하나의 진행률이나
  캘린더 이벤트 수를 뜻하지 않는다. 큰 수치는 먼저 `완료` 접미사를 생략하고,
  그래도 가로 공간이 부족하면 숫자를 숨긴다.
- 집중 모드 또는 전체 작업 수가 0인 경우 완료 수와 막대를 표시하지 않는다.
- 개인정보 가림 시 실제 제목과 완료 수를 숨기며, 접근성 이름은 `작업`이다.
  장식은 접근성 탐색에서 제외한다.
- 기존 `할 일` 상태 문구와 타이머를 다시 추가하지 않는다. Focus/오늘 보드 링크를 유지한다.

구현은 `mobile/Widget/PlanBaseTaskLiveActivity.swift`의 `.small` family에만 적용한다.
같은 family를 사용하는 Watch Smart Stack에도 적용되며, iPhone 잠금 화면과
Dynamic Island, 독립 Watch 앱·컴플리케이션의 레이아웃은 변경하지 않는다.
ActivityKit payload, SwiftData 스키마, CloudKit, 백업 형식의 변경은 없다.

## 확인

- 실제 작은 카드와 테마 struct를 추출한 macOS SwiftUI 격리 렌더 15개를 확인했다.
  CarPlay 240×100·240×78·170×78, Watch 152×69.5, 긴 한국어·무공백 제목,
  밝음/어두움, 개인정보 가림, Focus, 완료 0건과 큰 완료 수를 포함한다.
- iOS 27.2의 별도 UIKit/SwiftUI 렌더 앱에서 6개 배치를 추가 확인했다.
  실제 `ScaledMetric` 값은 기본 크기의 제목 17/보조 11pt에서 접근성 최대 크기의
  48/35pt로 변경됐다. 좁은 카드·큰 수치·개인정보 가림과 제목 전용 전환을 확인했다.
  큰 글씨에서는 영역에 맞춰 말줄임이 생기므로 제목 전체 표시를 보장하지 않는다.
- 최종 소스의 iOS Debug Simulator 빌드는 exit 0이며, 실행 전후 소스 SHA가 같다.
  코드 서명을 끄고 위젯·내장 Watch를 포함해 빌드했다. 실제 PlanBase 앱은 실행하지 않았다.
- `git diff --check`가 통과했다. 공통 모델과 저장 로직 변경이 없어 전체 회귀 게이트나
  실제 CloudKit 진단은 실행하지 않았다.
- 자료: `.local/carplay-card-20261215/`. 과거 build 98 렌더 자료는 보존한다.

실제 차량 CarPlay와 Watch Smart Stack 시스템 호스트의 표시·가림·테마 전환은
실기기 확인이 남는다. 격리 렌더는 차량 연결 검증과 구분한다.

## 설계 기준

[Apple Live Activities 가이드](https://developer.apple.com/design/human-interface-guidelines/live-activities)의
CarPlay 카드 크기와 Watch 크기를 참고했다. CarPlay에서는 Live Activity의 인터랙션이
비활성화되므로 새 버튼을 추가하지 않고 제목과 완료 현황을 표시한다.

## 배포 후속

같은 날 [TestFlight 1.0(103)](../../releases/TESTFLIGHT_BUILD_103.md)에 포함해
iOS·iPadOS·내장 Watch 업로드를 완료했다. 고정 소스의 새 전체 플랫폼 게이트와
서명된 Release 검증은 위 배포 기록을 따른다. 실제 차량·Watch 확인은 여전히 남는다.
