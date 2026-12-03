# TestFlight 1.0 (101) — 기능 안정성 보완·iOS·macOS 업로드 완료

2026-12-03 iOS·iPadOS·내장 watchOS는 15:34:34 KST, macOS는 15:34:32 KST에
업로드 성공과 Apple 패키지 처리 시작을 확인했다. 처리 완료·TestFlight 설치는 미확인이다.

## 변경 범위

- 작업 상세 저장 직전에 편집 시작 당시 Task와 체크리스트를 대조한다. 다른 곳에서 완료·이동·체크 항목 변경이나 대표 교체가 발생했으면 초안을 보존하고 저장 충돌을 안내한다.
- 회고 편집은 처음 불러온 사진 중 명시적으로 제거한 항목만 삭제한다. 이후 수신된 새 사진은 보존하고, 기존 본문·사진의 동시 변경은 충돌로 안내한다.
- 메모 저장·읽기 실패 시 남은 내용을 새 메모로 복구하거나 텍스트로 복사하고, 확인 후 초안을 버리고 나갈 수 있다. 복구는 새 메모·체크 항목 ID를 사용하며 이전 필기와 고정 상태를 함께 보존한다. 큰 글자에서는 복구 버튼을 세로로 배치하고 영역을 스크롤한다.
- 작업·저장한 작업·템플릿의 예상시간을 비어 있거나 0 이상의 정수로 통일한다. 기존 0·1441 이상 값은 유지하며 합계 overflow는 표시 단계에서 처리한다.
- 같은 종류의 후속 동기화가 성공하면 그 작업 시작 전의 실패 경고를 해제한다. 병렬·다른 종류의 오류와 데이터 점검 오류는 유지한다.
- 화면 없는 Focus 일시정지·재개·종료 명령도 종료 알림을 직접 재조정한다. Watch 집중 위젯에는 분 단위 미래 entry를 제공하고, Mac은 `calendar?scope=today` 링크를 처리한다.
- 버전 1.0, Xcode 27.2(27B52)·SDK 27.2, 최소 iOS 18·macOS 26·watchOS 10과 V11 스키마·CloudKit·App Group·백업 호환 식별자를 유지한다.

## 고정 소스와 검증

배포 소스 commit `a8f14156fba15efd526f27d82137f3b6a8df1520`의 543개 파일을 고정했다.
소스 tar SHA-256은 `447c4977006730d89d86c8e5c0db1712b86db5fd5fa7e039dd8ee9d4922133a4`다.
정식 Xcode 27.2(27B52)·Swift 6.4.2·SDK 27.2로 archive·export·upload와 검증을 실행했다.

- 새 고정 소스 전체 게이트는 15:19:35~15:31:59 KST, exit 0이다. 종료 후 manifest 불변을 확인했다.
- 공통 Debug 834통과·42skip(총 876개), Release 829통과·10skip(총 839개).
- iOS·macOS Debug/Release, 내장 Watch 앱·위젯과 privacy manifest 검사를 통과했다.
- 직전 기능 검증의 iPhone 17e/iOS 27.2 UI 9개, 최종 메모 복구·큰 글자 폐기 UI 2개, 별도 알림 hosted 6개는 성공 결과를 재사용했다. 기능 소스·리소스·테스트 등 536개 입력의 SHA가 동일하며, 기존 파일의 차이는 빌드 번호 6개뿐이고 새 파일 1개는 이 배포 문서다. 새 빌드 101 바이너리로 UI 검사를 다시 실행했다는 뜻은 아니다.
- 알림 hosted 검사는 격리 저장소와 fake notification center에서 실제 명령 executor를 호출했다. OS의 실제 알림 전달 검사는 아니다.

## 서명·패키지 대조

iOS·macOS 서명 archive는 각각 15:24:03·15:22:36 KST, 로컬 Production export는
각각 15:25:41·15:23:47 KST에 exit 0으로 완료됐다.

archive 6개와 로컬 Production 6개 번들의 버전 1.0(101), strict 서명, App Group,
앱 CloudKit·KVS와 DEBUG fixture 제외를 독립 대조했다.
Production export에서는 앱의 CloudKit/APS Production 권한과 디버그 권한 부재를 확인했다.
번들 실행 파일의 모든 Mach-O slice에서 SDK 27.2, iOS 최소 18·Mac arm64/x86_64 최소 26,
Watch arm64_32 최소 10·arm64 최소 26과 Info 최소 10을 유지한다.
실행 파일·dSYM·export UUID와 로컬 검증 기록의 실행 파일·Info SHA가 일치한다.
IPA 내부 실행 파일·Info.plist 8개의 바이트 및 Mac PKG 설치 서명도 확인했다.

로컬 IPA SHA-256은 `bf41cb34b8307786c6b78788e8c56a75e050f687c3cfcf0e286d14a9082c88d2`,
로컬 PKG는 `340aae2752a2d7c77b1c6e53e3201ef793049c05fca1d533cf8baa22fe1a3903`다.

## 업로드 결과

고정 소스와 실제 원격 ref, 전체 게이트, 독립 검사 및 패키지 SHA를 확인한 후 같은
검증 archive를 Xcode가 다시 export하여 업로드했다. 첫 시도에서 양 플랫폼 모두 exit 0과
`Upload succeeded.`, `Uploaded package is processing.`, `EXPORT SUCCEEDED`를 확인했다.
이번 업로드 로그에는 ITMS-90725가 없다. 수락된 빌드는 재업로드하지 않았다.

기능 검증 자료는 `.local/feature-fixes-20261203/`, 고정 소스·명령·서명·패키지·게이트·업로드
증거는 `.local/releases/build-101/`에 보존한다. 테스터 그룹·공지 설정은 변경하지 않았다.

## 확인 범위

Apple 처리 완료·TestFlight 설치, 실제 다중 기기 CloudKit 전송,
Watch face·CarPlay 표시·OS 알림 전달과 Mac·실기기 입력 지연은 확인 범위 밖이다.
키보드 표시 중 `Invalid frame dimension (negative or non-finite)` 경고가 남는다.
위 UI 검사는 통과했으며 경고의 소스 원인은 확정하지 않았다.
