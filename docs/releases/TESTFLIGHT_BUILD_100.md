# TestFlight 1.0 (100) — SDK 27.2 전환·iOS·macOS 업로드 완료

2026-12-02 정식 Xcode 27.2(27B52)·Swift 6.4.2·SDK 27.2로 다시 빌드했다.
iOS·iPadOS·내장 watchOS는 16:55:33 KST, macOS는 16:55:12 KST에 업로드 성공과
Apple 패키지 처리 시작을 확인했다. 처리 완료·TestFlight 설치는 아직 확인하지 않았다.

## 변경 범위

- build 99의 ITMS-90725(iOS 26.5 SDK) 경고에 대응해 배포 도구와 SDK를 갱신했다. Apple은 [2027년 4월부터 SDK 27 이상을 요구한다](https://developer.apple.com/app-store/submitting/).
- 버전 1.0을 유지하고 프로젝트 빌드 번호 14곳·플랫폼 Info.plist 5개를 100으로 맞췄다. 앱 기능 코드는 build 99와 같다.
- iPhone 입력 중 import 후처리 보류·입력 상태 분리, 시작 로딩 애니메이션, CarPlay 제목 카드를 유지한다. V11 스키마·CloudKit·App Group·백업 형식과 최소 iOS 18·macOS 26·watchOS 10은 그대로다.
- 기존 Xcode 26.6은 `/Applications/Xcode-26.6.0.app`에 보관하고 `/Applications/Xcode.app`을 App Store 정식 27.2로 갱신했다. 검증·archive·export·upload는 같은 `DEVELOPER_DIR`을 명시하고 상속 `SDKROOT`를 제거했다.

## 새 도구 검증

고정 commit `100a507f94612adbd2b04605382a252328bf731d`의 534개 파일로 전체 게이트를
16:36:34~16:48:32 KST 실행했다. exit 0, 종료 후 manifest 일치를 확인했다.

- 공통 Debug 797통과·42skip(총 839개), Release 792통과·10skip(총 802개).
- iOS·macOS Debug/Release와 내장 Watch 앱·위젯·privacy manifest 검사 통과.
- iPhone 17e·정식 iOS 27.2(24B8117)에서 입력 감지 hosted 9개와 입력·동기화 2개, 시작/탭 탐색·큰 글씨 복구 2개 등 13개 통과, 실패·skip 0. 테스트용 Simulator는 종료했다.

기본 런타임 다운로드가 iPhone Duo 전용 24B91014를 선택해 17e 생성이 거부됐다.
앱 테스트 실행 전의 환경 문제였으며, Apple 인덱스의 정식 24B8117을 명시적으로 설치하고
지원 기기 목록·17e 생성·부팅을 확인한 뒤 위 13개를 실행했다. Watch 27.2(24S118)도 설치했다.

새 컴파일러에는 비치명 경고가 남는다. Mac 일정 편집 파일의 명시적 SwiftData import 누락,
Watch delegate API deprecation, 일부 테스트의 actor/autoclosure·weak 변수 경고다.
로그의 `command failed with exit code 0` 문구는 실제 경고와 함께 출력됐으며,
각 빌드·번들 검사와 전체 게이트 및 선택 테스트는 exit 0으로 완료됐다.
이번 배포에서 해당 코드나 테스트를 수정하지 않았다.

## 서명·패키지 대조

서명 archive는 macOS 16:39:01·iOS 16:40:13 KST, 로컬 Production export는
macOS 16:41:21·iOS 16:42:20 KST에 각각 exit 0으로 완료됐다.

- archive 6개와 Production 6개 번들의 버전 1.0(100), `DTXcodeBuild=27B52`, `DTSDKName` 27.2 및 모든 Mach-O slice의 SDK 27.2를 확인했다.
- archive와 Production의 strict 서명·App Group·privacy manifest를 확인했다. Production 번들의 배포 Team·Debug 권한 부재와 앱의 CloudKit/APS Production·KVS도 확인했다. iOS 앱의 `UILaunchScreen={}`와 scene manifest는 유지됐다.
- Mac arm64/x86_64와 최소 26.0, Watch arm64_32/arm64를 유지했다. Watch Info 최소 10.0·arm64_32 slice 최소 10.0, arm64 slice 최소 26.0은 build 99와 같다.
- archive 실행 파일·dSYM·export UUID, 원본 archive 및 Production 실행 파일 SHA, IPA 내부 실행 파일·Info.plist 4세트의 바이트 일치, PKG 설치 서명을 독립 대조했다. Release 입력 진단 fixture 제외 검사도 통과했다.

소스 tar SHA-256은 `f76fa683b11254b9ba01abac6625596d8edf4f4e469bb0765cc5d9a80e7b3fe9`,
로컬 IPA는 `d43432b1c3a5bf5f75da417eb3efd4dd445fd3e566591da497fa55be8fc54e57`,
로컬 PKG는 `f47d6d81aeb574890b91c91c372edbfdb167dec57f3e1a4af9087cc4bb3b5c3b`다.
고정 소스·명령·SDK 선택·서명·테스트·업로드 증거는 `.local/releases/build-100/`에 보존한다.

## 업로드 결과와 확인 범위

업로드 직전 실제 원격 ref·고정 소스·tar·패키지 SHA·전체 게이트·13개 테스트를 재확인했다.
첫 업로드에서 양 플랫폼 모두 exit 0과 `Upload succeeded.`,
`Uploaded package is processing.`, `EXPORT SUCCEEDED`를 확인했다.
이번 업로드 로그에 ITMS-90725는 없다. 수락된 빌드는 재업로드하지 않는다.

Apple 처리 완료·TestFlight 설치·실제 iPhone IME와 운영 CloudKit 왕복 체감,
차량 CarPlay·Watch·Intel Mac 실기기 확인은 이번 검증 범위 밖이다.
테스터 그룹·공지 설정은 변경하지 않았다.
