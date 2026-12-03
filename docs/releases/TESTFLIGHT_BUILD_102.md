# TestFlight 1.0 (102) — 앱 정보·개인정보·지원 진입점, 업로드·심사 제출 완료

2026-12-03 iOS·iPadOS·내장 watchOS는 17:59:44.504 KST, macOS는 17:59:57.918 KST에
두 번째 업로드가 exit 0으로 성공했다. 이후 App Store Connect TestFlight 빌드 목록에서
양 플랫폼 102의 `제출 준비 완료` 상태를 확인했다. 이후 소유자의 실기기 사용 수용과
명시적 제출 승인에 따라 18:13 KST 양 플랫폼 App Store 심사를 접수했고 `심사 대기 중`을
확인했다. 첫 계정 인증 실패 기록과 검증한 배포 입력은 그대로 보존한다.

## 변경 범위

- iPhone·iPad 테마 화면과 Mac 하단 정보 버튼에서 앱 정보 화면을 연다.
- 공개 개인정보처리방침·지원 페이지와 이메일 문의, 인터넷 없이 읽는 개인정보 처리 요약을 제공한다.
- 문의를 열어도 기록이나 백업 파일을 자동 첨부·전송하지 않는다.
- 공개 지원 연락처와 정책 페이지, 한국어 스토어 설명·심사 안내·실제 격리 화면 9장을 준비했다.
- 버전 1.0, Xcode 27.2(27B52)·SDK 27.2, 최소 OS·V11 스키마·기존 호환 식별자를 유지한다.

## 고정 소스와 전체 게이트

배포 소스 commit `fa6026a42f85681234a38edba2f5ed870e55ba96`의 565개 파일을 고정했다.
소스 tar SHA-256은 `02482ff194da0995b0f1fd05f6f4708ef4d5ff5971dc2c829fc62d24e3710aee`다.
commit·manifest·tar·추출 소스의 파일 목록·바이트·0644/0755 권한이 일치함을 독립 대조했다.
정식 Xcode 27.2(27B52)·Swift 6.4.2·각 SDK 27.2를 명시적으로 선택했다.

새 고정 소스 전체 게이트는 17:33:42~17:45:18 KST에 실행되어 exit 0으로 완료됐다.
종료 후 소스 565개와 tar·배포 실행 파일·패키지 해시가 유지됨을 확인했다.

- 공통 Debug 834통과·42skip(총 876개), Release 829통과·10skip(총 839개), 실패 0개.
- iOS·macOS Debug/Release 빌드, 내장 Watch 앱·위젯, 각 privacy manifest 검사를 통과했다.
- 게이트 로그에는 `command failed with exit code 0` 진단 5건과 SDK 경고가 있다. 해당 기록을 삭제하거나 무경고 빌드로 표기하지 않으며, 전체 게이트의 실제 종료 코드는 0이다.

## 기능 UI 검증의 재사용 범위

iPhone 17e/iOS 27.2 Simulator에서 앱 정보 링크·테마·보드 초안 보존과
AX5 캘린더·기록 사용성 검사 2개가 통과했다. 직접 조회한 xcresult 요약은
2통과·0실패·0skip이며 runtime warning은 0개다. 이 실행은 별도 준비 snapshot의
Debug 제품에서 수행했으며 새 build 102 바이너리로 UI 검사를 재실행했다는 뜻은 아니다.

준비 snapshot과 102 고정 소스의 기능·리소스·테스트·스크립트·패키지 입력 447개는
SHA가 동일하다. 비문서 기존 파일의 차이는 프로젝트 빌드 번호 14곳과 Info.plist
5개의 `101`→`102`뿐임을 바이트 단위로 확인했다. 문서 변경 5개·추가 12개와 삭제 0개를
별도 기록했다. 최초 준비 게이트와 후속 UI snapshot의 차이는 UI 테스트 파일 1개다.
Mac 격리 앱에서 앱 정보 시트의 실제 표시도 확인했다.

재사용 근거는 `.local/releases/build-102/feature-regression-reuse.json`,
UI 결과는 `.local/app-store-launch-20261203/followup-ui.xcresult`에 보존한다.

## 서명·로컬 Production 패키지

macOS 서명 archive는 17:36:35 KST, iOS·내장 Watch archive는 17:37:48 KST에
각각 exit 0으로 완료됐다. 로컬 Production export·확장·검증도 macOS는
17:38:05 KST, iOS는 17:38:15 KST에 모두 완료됐다.

archive 6개와 로컬 Production 6개 번들의 버전 1.0(102), strict 서명,
App Group·앱 CloudKit·KVS, Production CloudKit/APS 권한과 디버그 권한 부재를
독립 대조했다. DEBUG fixture 포함 여부와 실행 파일·Info receipt 해시,
archive·export·dSYM UUID도 일치했다.

모든 Mach-O slice의 SDK 27.2와 기존 최소 OS를 유지한다. iOS는 18,
Mac arm64/x86_64는 26, Watch arm64_32는 10·arm64는 26이며 Watch Info 최소 버전은 10이다.
IPA 내부 실행 파일·Info.plist 8개의 바이트를 대조했고, Mac PKG도 독립 임시 확장으로
실행 파일·Info 4개와 deep strict 서명·설치 패키지 서명을 확인했다.

| 로컬 패키지 | 크기 | SHA-256 |
|---|---:|---|
| IPA | 45,772,948 bytes | `24428cda1397d543ca5a50e533ba4b5d4e8942c4582571abb27dafee2d9e1958` |
| PKG | 35,108,908 bytes | `fa262ac8340c7cc806bd7a7ef1f2c53a54805299be7e761c81fc1dfdd00e36ab` |

기존 build 101 보호 파일 53개와 102의 고정 소스·원본 검증 기록은 유지했다.
첫 준비 시 tar 기본 권한 차이를 검증 guard가 거절한 부분 결과도 보존했으며,
실제 배포 입력은 commit 권한과 일치하는 별도 canonical tar다.

## 업로드 첫 실패·두 번째 성공과 Apple 처리 상태

업로드 전 preflight에서 실제 원격 ref·고정 commit, 소스/tar 565개,
전체 게이트·도구 체인·독립 검토·로컬 패키지 해시를 확인했다. 검증한 같은 archive를
Xcode가 다시 export하는 업로드 방식이며, 로컬 IPA/PKG 파일의 바이트를 그대로
전송했다고 주장하지 않는다.

| 플랫폼 | 시도 | 완료 시각(KST) | 결과 |
|---|---|---|---|
| iOS·iPadOS·내장 watchOS | 01 | 17:45:46 | exit 70, `Failed to Use Accounts`, `EXPORT FAILED` |
| macOS | 01 | 17:45:45 | exit 70, `Failed to Use Accounts`, `EXPORT FAILED` |
| iOS·iPadOS·내장 watchOS | 02 | 17:59:44.504 | exit 0, 업로드 성공·Apple 처리 시작 |
| macOS | 02 | 17:59:57.918 | exit 0, 업로드 성공·Apple 처리 시작 |

첫 시도의 인증 실패 로그·상태는 보존했다. Xcode 초기 설정·Accounts 인증을 확인한 뒤
새 attempt 02로 재시도했다. 재시도 preflight의 문서 HEAD는
`b3478dbafcd36fb71ba67e8e6c3d3f197a0f0248`이며 앱 소스 commit은 위 고정 commit과 같다.
그 사이 변경은 문서뿐임을 확인했다. 계정 식별자·자격 증명은 이 기록에 포함하지 않는다.

02의 두 로그에서 `Upload succeeded.`·`Uploaded package is processing.`·`EXPORT SUCCEEDED`를
각각 한 번씩 확인했다. `ITMS-90725`를 포함한 ITMS 코드·error·warning 기록은 없다.
업로드 후에도 고정 소스 565개·tar·6개 helper, archive 6개와 Production 6개 번들의
실행 파일·Info SHA 및 로컬 IPA/PKG 해시가 검증 기록과 일치한다.

업로드 로그가 직접 증명하는 것은 업로드 성공과 Apple 처리 시작이다. 별도의 후속 UI 증거인
`.local/app-store-launch-20261203/asc/testflight-build102-03-ios.json`과
`testflight-build102-04-macos.json`에서 각 `빌드 102` 행의 `제출 준비 완료` 상태를 확인해
Apple 처리 완료도 대조했다. 이 상태는 실제 기기 설치·App Store 버전의 심사 제출·공개 완료를
뜻하지 않는다.

고정 소스·명령·게이트·서명·패키지·실패 로그는 `.local/releases/build-102/`에 보존한다.
주요 근거는 `local-verification-complete.json`, `independent-package-102-summary.json`,
`upload-preflight.json`·`retry-02-preflight.json`, 시도 01·02의 플랫폼별 상태·로그,
`post-upload-verification.json`·`post-upload-asc-ready-verification.json`이다.
후속 검증 기록은 로그 성공·처리 시작과 UI의 처리 완료 확인을 분리하며 원본 증거를 덮어쓰지 않았다.

양 플랫폼 App Store 버전 `1.0`에 build `102`만 선택해 저장하고 새로고침 후 유지됨을
확인했다. 수동 출시·소개·심사 연락처·노트와 기존 스크린샷을 보존했다.
선택 근거는 `.local/app-store-launch-20261203/asc/ios-build102-selected-summary-20261203.json`과
`.local/asc/mac-build102-selected-summary-20261203T090550Z.json`이다.
저장 후 양 플랫폼의 공개 문구·비공개 연락처를 로컬 메타데이터 원본과 다시 대조했다.
이는 최종 접수 전에 완료한 초안 설정 기록이다.

## App Store 심사 접수

소유자의 명시적 승인 후 iOS·macOS 각각 1.0(102) 항목의 최종 제출 버튼을 한 번씩
실행했다. 각 플랫폼에서 `1개의 항목 제출됨` 성공 응답을 받았고, 새로고침 후 정확한
빌드 102와 `심사 대기 중`, 수동 출시 설정이 유지됨을 확인했다. 별도 App Review 목록에서도
18:13 KST iOS·macOS 제출 각각 1개 항목과 같은 대기 상태를 확인했다.

접수 근거는 `.local/app-store-launch-20261203/asc/submission-actual-ios-summary-20261203.json`,
`.local/asc/mac-actual-submit-20261203-01-persisted-full-proof.json`,
`.local/app-store-launch-20261203/asc/submission-actual-review-overview-root.json`이다.
무료·한국 한정·승인 후 수동 공개를 유지하며 심사 승인이나 App Store 공개는 아직 확인하지 않았다.

## 출시 준비와 최종 인수

[출시 준비 현황](../app-store/LAUNCH_READINESS.md)을 따른다. 소유자가 실제 사용 상태를
수용했으며, 개별 기기·OS의 설치·CloudKit 왕복·알림·Watch·CarPlay·입력 체감 매트릭스에 대한
독립 검증 기록은 별도로 유지한다. 현재 App Store 심사 승인과 수동 공개를 기다린다.
