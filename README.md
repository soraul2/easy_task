# PlanBase

PlanBase는 iPhone, iPad, Apple Watch와 macOS에서 계획을 관리하는 개인 생산성 앱이다.
iOS universal 앱, watchOS 11 이상 독립 실행형 앱과 macOS 앱은 같은 SwiftData 모델과 private
CloudKit 컨테이너를 공유한다. watchOS 10은 iPhone 연동 모드로 같은 데이터를 사용한다.

현재 소스 기준은 앱 버전 `1.0`, 영속 스키마 `EasyTaskSchemaV11`, 위젯 스냅샷 v5,
백업 package V10이다. V11은 저장한 작업에 선택적인 빠른 입력어를 추가한다.
보드에서 `/`로 후보를 찾거나 `/운동`처럼 지정한 입력어로 작업을 바로 추가할 수 있다.
V10의 종료된 `FocusSession` 기록과 기기별 활성 타이머 snapshot은 유지한다.

CloudKit Production은 V11까지 배포됐다. iOS·iPadOS·내장 watchOS 및 macOS 최신 업로드는
[TestFlight 1.0 (102)](docs/releases/TESTFLIGHT_BUILD_102.md)이며, 2026-12-03
iOS 17:59:44·macOS 17:59:57 KST 업로드 성공 후 TestFlight 목록에서 양 플랫폼 `제출 준비 완료`를 확인했다. 정식 Xcode 27.2·SDK 27.2로 전환했고
이번 업로드 로그에 ITMS-90725 경고는 없다.
2026-12-03 양 플랫폼 App Store 버전 1.0(102)을 심사에 제출했고 `심사 대기 중`을 확인했다.
무료·한국 한정·승인 후 수동 출시 설정을 유지한다.
iPhone 편집 중 동기화 import 후처리·화면 재조회를 보류하고 칸반 입력 상태를 분리했다.
iPhone·iPad·Mac 시작 화면에는 저장된 테마와 동작 줄이기를 반영한 로딩 애니메이션을 제공한다.
CarPlay Live Activity는 ‘할 일’ 상태 문구 대신 작업 제목을 최대 4줄로 표시한다.
같은 작은 카드를 사용하는 Watch Smart Stack에도 적용되며, 긴 제목은 화면 영역에 따라 잘릴 수 있다.
일정 추천은 편집 세션의 후보와 같은 검색을 재사용하고 갱신 중 카드 배치를 유지한다.
메모는 글 메모·체크리스트 중심으로 정리하고 이전 필기는 읽기 전용으로 보존한다.
입력·검색·진행률·iPad 열 전환을 개선했으며 기존 일정 모달·이미지 검사 개선을 포함한다.
**watchOS 10·SE 1세대용 iPhone 연동 모드**와
watchOS 11 이상 독립 동기화를 유지한다. 총 12개 테마의 출처와 배색 기준은
[앱 테마](docs/THEMES.md)에 정리했다.
build 102의 고정 소스 565개에 대한 전체 플랫폼 회귀, 공통 Debug 834개·Release 829개 테스트와 양 플랫폼 Production 패키지 6번들 검사가 통과했다.
작업·회고 동시 편집 보호, 메모 초안 복구와 알림·위젯 보완을 포함한다.
새 앱 정보 화면의 기본·AX5 조건과 캘린더·기록 UI 검사 2개는 기능 입력 447개의 SHA 일치로 준비 snapshot의 성공 결과를 재사용했다.
Debug 42개·Release 10개는 실행 조건에 따라 건너뛰었다. TestFlight 실제 설치,
실제 CarPlay·Watch Smart Stack 표시, 실기기 원격 동기화 지연 비교와
기존 잠금 화면·Watch·Mac 인수의 미확인 항목은 유지한다.
최신 상태, 남은 확인, 기능별 계획과 과거 결과는 [문서 지도](docs/README.md)에 모았다.
공개 정책·지원 페이지, 스토어 소개·심사 안내와 실제 제출 전 남은 항목은
[App Store 출시 준비](docs/app-store/LAUNCH_READINESS.md)를 따른다. build 102는 앱 정보 화면에서
개인정보처리방침·지원·이메일 문의를 제공한다. 실기기 사용 상태는 소유자가 수용했으며,
App Store 심사 승인과 수동 공개를 기다린다.

## 시작하기

Swift 6 / Swift tools 6.3을 사용하며 현재 소스의 최소 지원은 iOS 18, macOS 26, watchOS 10이다.
배포 도구는 정식 Xcode 27.2를 기준으로 한다. TestFlight archive에는 정식 Xcode 27 이상과
iOS·watchOS 27 SDK 이상을 사용한다. SDK 갱신 시 앱의 최소 지원 버전을 함께 올리지 않는다.
여러 Xcode가 설치된 환경에서는 검증·archive·export에 같은 `DEVELOPER_DIR`을 지정하고
외부에서 상속된 `SDKROOT`는 제거한다.
watchOS 10은 iPhone 연동 모드이고, watchOS 11 이상은 기존 독립 실행 모드를 사용한다.
watchOS 10 호환 변경은 TestFlight build 90에 포함했다. 실제 SE 1 설치와 기기 간 왕복은 확인 대기다.
Xcode에서 `PlanBase.xcodeproj`를 열고 목적에 맞는 scheme을 선택한다.

- `PlanBase-iOS`: iPhone·iPad universal 앱과 캘린더·플래너·잠금 화면 위젯, Live Activity
- `PlanBase-macOS`: macOS 데스크톱 앱과 네이티브 캘린더·플래너 위젯
- `PlanBase-watchOS`: 오늘 작업·일정, 빠른 추가·상태 변경, 독립 Focus와 Watch 컴플리케이션

공통 모델과 서비스는 로컬 Swift Package의 `PlanBaseCore` 제품으로 공유한다.

## 구조

```text
mobile/      iPhone·iPad 앱, 멀티플랫폼 위젯 소스, 설정, UI 테스트
desktop/     macOS 앱과 설정
watch/       독립 실행형 watchOS 앱, 컴플리케이션 확장과 설정
shared/      공통 코어, 위젯 발행 지원, 리소스, 단위 테스트
docs/        운영 문서와 진행 중·완료된 설계 기록
scripts/     빌드 및 CloudKit 검증 도구
.local/      Git에 포함되지 않는 백업·진단·배포 증거
```

## 검증

```bash
swift test
./scripts/verify-platform-builds.sh
```

전체 플랫폼 검증과 iOS archive에는 현재 Xcode SDK와 일치하는 watchOS Simulator
runtime이 필요하다. Xcode의 Settings > Components에서 설치한다.

위 명령은 개발용 검증 안내다. 빌드별 실제 실행 여부와 결과는 배포 기록을 따른다.
`.local/backups/`는 안전 백업 영역이므로 명시적인 요청 없이 정리하거나 덮어쓰지 않는다.

문서 전체 분류는 [문서 지도](docs/README.md), 자세한 구조와 데이터 규칙은
[아키텍처 문서](docs/ARCHITECTURE.md), CloudKit 운영 절차는
[동기화 문서](docs/CLOUDKIT_SYNC.md), Watch 기능과 출시 절차는
[watchOS 운영 문서](docs/WATCHOS.md)를 참고한다.
