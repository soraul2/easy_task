# TestFlight 1.0 (99) — iOS·macOS 업로드 완료

2026-12-02 iPhone 입력 중 동기화 후처리 경합 개선과 새 시작 로딩 화면을
iOS·iPadOS·내장 watchOS 및 macOS 패키지를 업로드했다.
iOS 16:01:59 KST·macOS 16:01:58 KST에 업로드 성공·Apple 처리 시작을 확인했다.
처리 완료와 실기기 설치는 아직 확인하지 않았다.

## 포함한 변경

- iPhone 텍스트 편집 중 성공 import의 전체 데이터 수렴·활동 기록 보정과 화면 자동 재조회를 보류하고, 입력 종료 후 보관한 요청을 처리한다. 칸반 빠른 입력 상태를 자식 입력창으로 옮긴다.
- iPhone·iPad·Mac 시작 화면에 칸반·완료 카드와 준비 표시 애니메이션을 추가한다. 저장된 테마·큰 글씨·동작 줄이기를 반영하고, 비활성 상태에서는 움직임을 멈춘다. 실제 시작을 지연시키거나 가짜 진행률을 만들지 않는다.
- 동기화 전송 주기·로컬 자동 저장·V11 스키마·호환 식별자·백업 형식은 변경하지 않는다. Watch 앱 자체에는 새 입력 모니터나 로딩 화면을 연결하지 않는다.
- 마케팅 버전 1.0을 유지하고 프로젝트 빌드 번호 14곳과 플랫폼 Info.plist 5개를 99로 맞췄다.

## 구현 검증

직전 전체 플랫폼 게이트는 2026-12-02 15:19:32~15:32:31 KST에 exit 0으로
완료됐다. Debug 797통과·42skip(총 839개), Release 792통과·10skip(총 802개),
iOS·macOS Debug/Release와 내장 Watch·위젯·privacy manifest 검사를 통과했다.
고정 소스 533개 manifest가 일치했다.

iPhone 입력 모니터와 합성 import UI 선택 12개, 최종 재검증 10개를 통과했다.
시작·큰 글씨 복구/탭 탐색 UI 2개도 통과했다. 공통 동기화 coordinator 선택 8개와
전체 병렬 테스트에서 저장 대기 초안을 확인하도록 테스트 컨텍스트의 자동 저장을
비활성화했다. 탭 탐색 테스트는 접힌 통계 영역을 먼저 펼치도록 보완했다.

격리 호스트에 실제 공통 로딩 컴포넌트를 컴파일해 iPhone 밝은/어두운 테마·최대 글씨·
320pt 너비, iPad 어두운 테마, Mac 밝은/어두운 테마와 작은 뷰포트를 확인했다.
동작 줄이기·비활성 전환은 소스 검토로 확인했고 실제 기기 설정을 전환하지는 않았다.
근거는 `.local/typing-sync-20261202/`와 `.local/loading-screen-20261202/`에 보존한다.

실제 iPhone 한글 입력과 운영 CloudKit 왕복이 겹칠 때의 체감·프레임 시간은 미측정이다.
자세한 입력 개선 범위는 [입력·동기화 후처리 기록](../plans/active/IPHONE_TYPING_SYNC_2026_12_02.md)을 따른다.

## 고정 소스와 배포 패키지

구현·버전 커밋은 `932cdeb5399dbc21acccb5af233b961553067e6d`이며
`origin/codex/kanban-card-design`에 푸시했다. 이 커밋의 534개 파일을
`.local/releases/build-99/source/`에 고정하고 manifest·tar·커밋·실제 원격 ref의
일치를 독립 확인했다. source.tar SHA-256은
`db23eec759e0a0b1734cb0d43fd7c0d42a87af840ae822e4e823c0ed55bff266`이다.

빌드 99 고정 커밋의 전체 게이트도 2026-12-02 15:44:04~15:59:02 KST에 exit 0으로
완료됐다. Debug 797통과·42skip, Release 792통과·10skip, iOS·macOS Debug/Release와
내장 Watch·위젯·privacy manifest 검사를 통과했고 종료 후 534개 manifest가 일치했다.

서명 Release archive는 macOS 15:47:33·iOS 15:49:22 KST, 로컬 App Store Connect
export는 macOS 15:49:30·iOS 15:51:16 KST에 각각 exit 0으로 완료됐다.

- iOS 앱·위젯·Watch 앱·Watch 위젯과 Mac 앱·위젯, 총 6개 번들의 버전 1.0(99), 기존 식별자·App Group·strict 서명·privacy manifest를 확인했다.
- Production 6개 번들의 배포 Team·Debug 권한 부재, 앱과 Watch의 CloudKit/APS Production·KVS 식별자를 확인했다.
- Watch 최소 버전 10.0·arm64_32/arm64와 Mac arm64/x86_64, archive/export 실행 파일과 dSYM UUID 일치를 확인했다.
- 신규 입력 진단 코드 등 DEBUG 표식·fixture가 Release 실행 파일에 없고, IPA 내부 실행 파일 4개와 실제 확장 파일의 바이트가 일치함을 독립 확인했다. Mac 설치 패키지의 배포 서명도 유효하다.

로컬 IPA SHA-256은 `564646517550e9c3b5b67688ad1c0ff57fa0377d1b51d6a3be9785de3942f8ae`,
PKG SHA-256은 `63bd1ac5948d06441f89f13ac55ab82b2c60a662a9d86d5ae7b1439ef0185713`이다.
서명 archive·패키지·검증 영수증·명령·상태·로그는 `.local/releases/build-99/`에 보존한다.

## 업로드 상태와 남은 확인

업로드 직전 커밋·실제 원격 ref·534개 고정 소스·tar·실행 파일·IPA/PKG SHA와 전체 게이트
exit 0을 재확인했다. 첫 업로드는 macOS 16:01:58·iOS 16:01:59 KST에 각각
`Upload succeeded.`, `Uploaded package is processing.`, `EXPORT SUCCEEDED`와
exit 0으로 완료됐다. 수락된 패키지는 재업로드하지 않는다.

성공 근거는 `upload-ios-01.log`·`upload-macos-01.log`와 각 `*-status.json`,
현재 상태는 `release-status.json`이다. Apple 처리 완료·TestFlight 실기기 설치는 미확인이다.
테스터 그룹과 공지 설정은 이번 작업에서 변경하지 않았다.

Apple은 iOS 26.5 SDK에 대해 2027년 4월부터 iOS 27 SDK/Xcode 27 이상이 필요하다는
향후 요구사항 경고를 반환했다. 이번 iOS 업로드는 경고와 함께 성공했고 macOS 업로드도
성공했다. 실제 iPhone IME·운영 CloudKit 체감, 로딩의 실기기 동작 줄이기 전환 인수는 남는다.
