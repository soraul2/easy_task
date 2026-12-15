# TestFlight 1.0 (103) — CarPlay·Dynamic Island 디자인

2026-12-15 CarPlay 카드와 Dynamic Island 가독성 개선을 iOS·iPadOS·내장 watchOS
TestFlight에 업로드했다. macOS 업로드는 이번 변경 범위에 포함하지 않으며 최신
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

## Release 검증

소스 commit `c20c43dee70420c026643f70f807054a0f8428a4`의 568파일을 고정했다.
Git blob·manifest·tar·실제 파일의 바이트와 모드가 일치하며 tar SHA-256은
`9435e265dbef68c4e9b35b0d1095eb946476c8d4a098a88e7e1833a5017a15f1`이다.
후속 배포 문서 변경은 이 바이너리의 소스 commit과 구분한다.

- Xcode 27.2(27B52), Swift 6.4.2, SDK 27.2로 전체 플랫폼 게이트 exit 0.
  Debug 834통과·42skip / Release 829통과·10skip, iOS·macOS Debug/Release와
  내장 Watch·위젯·privacy manifest 검사 완료. 새 Live Activity 코드의 경고·오류는 없다.
  기존 Watch deprecated·테스트·도구 진단은 로그와 독립 검토에 보존한다.
- iOS signed Release archive, 로컬 Production export와 검증 4단계 모두 exit 0.
- archive·Production 각각 앱/위젯/Watch/Watch 위젯 4번들의 strict 서명,
  App Group·SDK와 최소 OS를 독립 대조했다. Production 앱·Watch의
  CloudKit Production·APS production·KVS 권한을 확인했다. 위젯에 이 CloudKit
  권한들이 있다고 보지 않으며, archive의 개발용 권한과 Production 권한을 구분한다.
  전체 6개 Mach-O slice와 dSYM/실행파일 UUID, archive↔Production UUID가 일치한다.
- Release DEBUG fixture 문자열 제외, IPA 핵심 8파일(4개 실행파일·4개 Info.plist)과
  풀어놓은 파일의 바이트 일치·중복 ZIP 이름 없음을 확인했다. 모든 ZIP 파일의 바이트를
  별도로 대조했다는 의미는 아니다.
- 로컬 IPA 45,809,913 bytes, SHA-256
  `c586a9c7eac347b715eb6c25f9e0ce8e1334f15efdbd4b7bd941e8e7d720657e`.
  업로드는 검증한 동일 archive를 Xcode에서 다시 export하는 방식이다.
  로컬 IPA 바이트 그대로 전송했다는 주장은 하지 않는다.
- 업로드 직전 Git HEAD·tracking·실제 원격 commit 일치와 clean 상태,
  고정 소스·패키지·도구의 불변 및 이전 build 102 보호 파일 81개 불변을 재확인했다.

## 업로드 확인

2026-12-15 16:13:38 KST iOS 업로드 01 exit 0. `Upload succeeded.`,
`Uploaded package is processing.`, `EXPORT SUCCEEDED`를 확인했다.
이번 업로드 로그에 ITMS 코드와 ITMS-90725 경고는 없다.
App Store Connect 업로드 목록에서 1.0(103)의 `처리 중`을 확인한 뒤,
같은 날 16:17 KST 새로고침 후 `제출 준비 완료`를 확인했다.
상세 화면에서도 1.0(103)과 기존 내부 `지인` 그룹(테스터 2명)의 연결을 확인했다.
Apple 처리는 완료됐으며 실제 TestFlight 설치는 확인하지 않았다.
그룹·테스터·테스트 내용은 변경하지 않았다.

같은 날 앱 목록에서 iOS·macOS 1.0이 모두 `개발자 출시 대기 중`임을 읽기 확인했다.
iOS App Store 선택 빌드는 102이며, 이번 TestFlight 업로드에서 심사 빌드 교체나
App Store 공개는 수행하지 않았다.

검증 자료와 실제 명령·종료 코드, 독립 검토 및 업로드 로그는
`.local/releases/build-103/`에 보존한다.
