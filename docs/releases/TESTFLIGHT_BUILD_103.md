# TestFlight 1.0 (103) — CarPlay·Dynamic Island 디자인, 배포 준비

2026-12-15 CarPlay 카드와 Dynamic Island 가독성 개선을 iOS·iPadOS·내장 watchOS
TestFlight 배포로 준비한다. macOS 업로드는 이번 변경 범위에 포함하지 않으며 최신
업로드 1.0(102)을 유지한다. App Store 심사 제출·공개와 TestFlight 업로드는 구분한다.

## 변경

- CarPlay·Watch Smart Stack 작은 카드에 테마색 세로선·옅은 배경·아이콘과
  오늘 전체 작업 완료 수/진행 막대를 표시한다. 긴 제목에 맞춰 보조 정보를 줄인다.
- Dynamic Island 기본 제목·시간은 12pt, 확장 제목은 기본 17pt·primary·최대 2줄,
  확장 시간은 18pt로 조정한다.
- 최소 표시와 iOS 27의 제한된 폭에서는 작은 타이머 대신 상태 심볼을 사용한다.
  정확한 시간은 기본·확장 화면과 접근성 시간 값으로 제공한다.
- 100시간의 기본 타이머 잘림을 보완했다. 날짜 기반 시스템 타이머와 payload를 유지한다.
- 마케팅 버전 1.0을 유지하고 프로젝트 14곳·플랫폼 Info.plist 5개의 빌드 번호를 103으로 맞춘다.
  V11·최소 OS·CloudKit/App Group·백업 형식은 변경하지 않는다.

## 기능 확인 범위

[CarPlay 디자인 기록](../plans/active/CARPLAY_LIVE_ACTIVITY_CARD_2026_12_15.md)과
[Dynamic Island 가독성 기록](../plans/active/DYNAMIC_ISLAND_READABILITY_2026_12_15.md)을 따른다.
CarPlay 15개 macOS 격리 배치·6개 iOS 배치, Dynamic Island 12개 초기 배치·최종 4개
시간 배치를 확인했다. iOS 27.2의 상태 테스트 13개와 호스트 UI 1개가 통과했다.
호스트 검사와 마지막 축소율 조정 소스의 차이는 위 기록에 명시한다.

이 결과는 build 102 번호의 준비 제품에서 얻은 기능 검증이다. 새 build 103의
서명된 Release 바이너리로 실기기 UI 검증을 완료했다는 뜻은 아니다.
실제 차량·Watch·iPhone 가독성, 저휘도와 VoiceOver의 남은 범위는 그대로 유지한다.

## 배포 진행

소스 commit과 별도 manifest/tar를 고정한 뒤 전체 플랫폼 게이트, iOS Release archive,
로컬 Production export, 4개 번들의 서명·권한·SDK·최소 OS·패키지 검증을 수행한다.
검증 자료와 실제 명령·종료 코드는 `.local/releases/build-103/`에 보존한다.

현재는 배포 준비 단계다. App Store Connect 웹 세션은 재로그인이 필요하며,
업로드 성공·Apple 처리 완료는 후속 검증 후 기록한다.
