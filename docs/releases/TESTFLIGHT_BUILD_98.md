# TestFlight 1.0 (98) — iOS 업로드 완료

2026-12-02 CarPlay Live Activity에서 상태 문구 대신 작업 제목을 표시하도록 변경하고
TestFlight 업로드 성공·Apple 패키지 처리 시작을 확인했다.
이번 업로드 대상은 iOS·iPadOS·내장 watchOS이며, macOS 최신 업로드는
[1.0 (97)](TESTFLIGHT_BUILD_97.md)을 유지한다.

## 포함한 변경

- Live Activity의 `.small` family에 제목 전용 카드를 추가했다. 기존 compact 표시를 조합할 때 보이던 ‘할 일’ 상태 문구와 타이머 대신 제목에 공간을 사용한다.
- 제목은 최대 4줄, Dynamic Type 크기와 최소 80% 축소를 지원한다. 시스템이 제공하는 영역보다 긴 제목은 잘릴 수 있다.
- CarPlay와 iPhone Live Activity를 미러링하는 Watch Smart Stack은 같은 small family를 사용하므로 두 화면에 함께 적용된다. iPhone 잠금 화면·Dynamic Island와 독립 Watch 앱·컴플리케이션의 UI는 유지한다.
- 개인정보 가림 상태에서는 제목과 접근성 이름에 ‘작업’을 표시한다. 카드의 기존 Focus 또는 오늘 보드 deep link를 유지한다.
- 모델·스키마·CloudKit 식별자·백업 형식은 변경하지 않았다. 마케팅 버전 1.0을 유지하고 프로젝트 빌드 번호 14곳과 플랫폼 Info.plist 5개를 98로 맞췄다.

## 구현 검증

iOS Simulator Debug 빌드가 통과했다. 실제 제목 컴포넌트를 추출한 격리 SwiftUI 렌더에서
짧은 제목·긴 한국어·작은 밝은 카드·Watch 크기 카드·개인정보 가림·매우 긴 제목의
6개 배치를 확인했다. 이는 CarPlay 시스템 호스트나 실제 차량에서의 검증은 아니다.
근거는 `.local/carplay-title-20261202/`에 보존한다.

고정 배포 소스의 전체 플랫폼 회귀 게이트는 2026-12-02 14:07:56~14:22:03 KST에
exit 0으로 완료됐다. 공통 Debug 787통과·42skip(총 829개), Release 782통과·10skip
(총 792개), iOS·macOS Debug/Release와 내장 Watch·위젯·privacy manifest 검사를
통과했다. 종료 후에도 526개 소스 manifest가 일치했다.

## 배포 패키지

구현·버전 커밋은 `d0ca29cdfa546ba6532c3f733194a5e76a4e8592`이며
`origin/codex/kanban-card-design`에 푸시했다. 이 커밋의 526개 파일을
`.local/releases/build-98/source/`에 고정했다. manifest·tar·git archive와 commit의
일치를 독립 확인했다. source.tar SHA-256은
`145fc7de6b88b3a71c7fac4ee371434055566533309338da3bcff89a0a42b62b`다.

서명된 iOS Release archive는 14:12:48 KST, App Store Connect용 로컬 export는
14:14:16 KST에 각각 exit 0으로 완료됐다.

- iOS 앱·위젯·Watch 앱·Watch 위젯 4개 번들의 버전 1.0(98), 기존 식별자, App Group, strict 서명과 privacy manifest를 확인했다.
- Production 배포 Team과 Debug 권한 부재, 앱·Watch의 Production CloudKit·APS와 기존 KVS 식별자를 확인했다.
- Watch 최소 버전 10.0과 arm64_32·arm64, archive·Production 실행 파일 UUID 일치와 개발용 미리보기 문자열 제외를 확인했다.
- archive 4개·Production 4개 실제 번들의 서명·실행 파일 SHA·UUID·권한과 검증 영수증을 독립 대조했다. IPA 내부 바이트와 확장한 번들, IPA SHA가 일치했다.

로컬 IPA SHA-256은 `319cc86502081c47308581e73c329e6ae7ca3f4d9f78db26318b261d37a4ea50`다.
검증 기록·archive·패키지·명령·상태·로그는 `.local/releases/build-98/`에 보존한다.

## 업로드 상태와 남은 확인

업로드 직전 전체 게이트 exit 0, 고정 소스·tar·commit·원격 추적 ref 일치와 기존
archive·로컬 export 성공, IPA SHA를 재확인했다. 첫 업로드는
2026-12-02 14:24:10 KST에 `Upload succeeded.`, `Uploaded package is processing.`,
`EXPORT SUCCEEDED`와 exit 0으로 완료됐다. 수락된 패키지는 재업로드하지 않는다.
성공 근거는 `.local/releases/build-98/upload-ios-01.log`와
`upload-ios-01-status.json`, 현재 상태는 `release-status.json`에 기록한다.

Apple은 iOS 26.5 SDK로 빌드됐다는 향후 요구사항 경고를 반환했다. 2027년 4월부터
iOS 27 SDK/Xcode 27 이상이 필요하다는 안내이며, 이번 업로드는 성공했다.

한국어 테스트 안내는 로컬 초안이며 App Store Connect의 공지·테스터 그룹에는 반영하지 않았다.

실제 차량 CarPlay와 Watch Smart Stack의 제목 표시, Apple 처리 완료와
TestFlight 실기기 설치는 아직 확인하지 않았다.
