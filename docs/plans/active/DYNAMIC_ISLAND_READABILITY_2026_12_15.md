# Dynamic Island 가독성 점검

2026-12-15 작은 글씨, 제목의 정보 위계와 화면 폭 대응을 점검하고 UI를 보완했다.
최초 UI 작업의 기능 확인과 아래 후속 TestFlight 배포 검증을 구분한다.

## 확인한 문제와 변경

| 영역 | 기존 | 변경 |
|---|---|---|
| 기본 제목 | caption2, 최대 폭 46pt, 최소 80% 축소 | 기본 12pt semibold, 최대 폭 50pt, 최소 90% 축소. 큰 글씨는 16pt까지 반영 |
| 기본 시간 | caption2, 폭 50pt | 12pt semibold, 폭 52pt. 장시간 숫자는 최소 80%까지 축소 |
| 확장 제목 | caption, 회색, 1줄 | 기본 17pt semibold, primary 색상, 최대 2줄. 큰 글씨는 22pt까지 반영 |
| 확장 시간 | headline, 폭 72pt | 18pt semibold, 폭 88pt. 일시정지·집중·휴식 심볼로 상태 구분 |
| 최소 표시 | 7pt 시간, 최저 65% 축소(4.55pt) | 14pt 상태 심볼을 22×22pt 영역에 표시 |
| 제한된 폭 | 별도 대응 없음 | iOS 27 이상에서 시스템의 폭 제한 값을 읽어 leading 심볼만 표시하고 trailing은 비움 |

최소·제한된 폭에서는 정확한 초 단위 시간을 시각적으로 표시하지 않는다. 기본·확장 화면의
날짜 기반 시스템 타이머와 VoiceOver의 동적 시간 값은 유지한다. 기본 화면의 작업 제목은
공간상 말줄임이 생길 수 있으며, 확장 화면에서도 매우 긴 제목의 전체 표시를 보장하지 않는다.

## 변경 경계

- `mobile/Widget/PlanBaseTaskLiveActivity.swift`의 Dynamic Island 프레젠테이션을 수정했다.
  iOS 27의 폭 제한 환경값은 availability wrapper 안에서만 사용하므로 최소 iOS 18을 유지한다.
- 잠금 화면의 기존 시간 스타일은 별도로 유지한다. 이전 작업에서 개선한 CarPlay 작은 카드와
  테마 struct는 그대로이며 작은 카드 컴포넌트의 추출 SHA 일치를 확인했다.
- ActivityKit payload, `updatedAt` 호환 키, 타이머 기준 시각·일시정지 계산,
  SwiftData 스키마·CloudKit·백업 형식은 변경하지 않는다.
- 확장 화면의 장식 심볼은 VoiceOver에서 제외하여 인접 시간 값의 중복 낭독을 피한다.
  제목의 개인정보 가림과 전체 제목 접근성 이름을 유지한다.

## 설계 근거

- [Apple Live Activities HIG](https://developer.apple.com/design/human-interface-guidelines/live-activities):
  작은 글씨를 줄이고 medium 이상 굵기의 읽기 쉬운 글씨 사용, 제한된 폭은 28pt 원 안에서
  짧은 표현이나 그래픽으로 단순화.
- [폭 제한 환경값](https://developer.apple.com/documentation/swiftui/environmentvalues/isdynamicislandlimitedinwidth):
  제한된 폭에서 leading만 표시하고 trailing을 비울 수 있음. API는 iOS 27 이상.
- 날짜 기반 시간 갱신의 배경과 이전 검증은
  [2026-09-29 타이머 분석](DYNAMIC_ISLAND_TASK_TIMER_ANALYSIS_2026_09_29.md)을 따른다.

## 검증 결과와 한계

- iOS 27.2의 별도 UIKit/SwiftUI 렌더 앱으로 12개 배치를 확인했다. 기본·확장 제목,
  접근성 최대 글씨, 개인정보 가림, 일시정지·휴식·오류·할 일 심볼이 영역 안에 표시됐다.
- 첫 렌더에서 기본 시간의 100시간 숫자가 잘려 최소 축소율을 85%에서 80%로 조정했다.
  최종 소스를 다시 추출한 4개 렌더에서 `9:59:40`, `10:00:00`, `100:00:00`과
  확장 `100:00:00`의 전체 초기 표시를 확인했다. 이는 실시간 경계 전환 검증은 아니다.
- 별도의 iPhone 18 Pro / iOS 27.2 Simulator에서 상태 테스트 13개와
  `testAuditLiveTimerLongDurationLayouts` 1개가 통과했다(실패·skip 0개).
  실제 시스템 호스트 캡처에서 1·10시간의 기본 숫자 전체, 확장 제목·버튼의 비겹침,
  Safari 가로 화면에서 제한된 폭의 심볼 전환을 확인했다. 전환 중 캡처 2장은 근거에서 제외했다.
- 이 호스트 시험은 축소율 85%의 초기 소스(`e8c7abdc`) 기준이다. 최종 80% 변경은
  위 4개 렌더와 최종 iOS Debug 빌드(`0ab55742`, exit 0)로 따로 확인했다.
- `git diff --check`가 통과했다. 공통 모델·저장 로직 변경이 없어 전체 플랫폼 게이트와
  실제 CloudKit 진단은 실행하지 않았다. 모든 렌더·UI 시험은 합성 또는 메모리 데이터를
  사용했으며 생성한 시험용 Simulator는 종료했다.

실제 iPhone의 카메라 영역·저휘도·VoiceOver 낭독, 두 Live Activity의 동시 최소 표시,
긴 제목·큰 글씨·일시정지 Focus의 **시스템 호스트** 확인은 남는다.
정적 렌더와 캡처만으로 연속 타이머 갱신이나 모든 기기의 가독성을 보증하지 않는다.

자료는 `.local/dynamic-island-readability-20261215/`에 보관한다. 주요 근거는
`host-visual-review-01.json`, `ios-render-audit-01/verification-receipt.json`,
`ios-render-audit-02/verification-receipt.json`, `ios-debug-final-build.log`다.

## 배포 후속

같은 날 [TestFlight 1.0(103)](../../releases/TESTFLIGHT_BUILD_103.md)에 포함해
iOS·iPadOS·내장 Watch 업로드를 완료했다. 최종 소스의 새 전체 플랫폼 게이트와
Release 패키지 검증이 통과했다. 위 실기기·시스템 호스트 미확인 범위는 유지한다.
