# PlanBase

PlanBase는 iPhone, iPad, Apple Watch와 macOS에서 계획을 관리하는 개인 생산성 앱이다.
iOS universal 앱, watchOS 11 이상 독립 실행형 앱과 macOS 앱은 같은 SwiftData 모델과 private
CloudKit 컨테이너를 공유한다. watchOS 10은 iPhone 연동 모드로 같은 데이터를 사용한다.

현재 소스는 앱 1.0, 영속 스키마 `EasyTaskSchemaV12`, 달력 위젯 스냅샷 v5,
백업 패키지 V11과 내부 JSON V3을 사용한다.

[TestFlight 1.0 (116)](docs/releases/TESTFLIGHT_BUILD_116.md)부터 iPhone·iPad 칸반 왼쪽 위에서
**회고**를 누르면 선택한 날짜에 회고를 쓸 수 있다. 테마와 활동 그래프, 동기화 상태, 알림 설정과
앱 정보는 **메모 오른쪽 위 톱니바퀴**에서 찾을 수 있다. 잠금 화면에서 일정 제목을 보려면
[PlanBase 오늘 일정](docs/CALENDAR_LOCK_SCREEN_WIDGET_GUIDE.md) 직사각형 위젯을 추가한다.

[빌드 115](docs/releases/TESTFLIGHT_BUILD_115.md)부터 iPhone·iPad·Mac의 ‘저장한 작업’에서
완료 횟수와 마지막 완료일을 볼 수 있다. iPad 달력에서 2026년 12월과 2027년 1월을 오갈 때
첫 주의 날짜와 일정이 요일에 겹치던 문제도 고쳤다.

[빌드 114](docs/releases/TESTFLIGHT_BUILD_114.md)부터 iPhone과 iPad에서 달력의 날짜 칸을
왼쪽으로 밀면 다음 달, 오른쪽으로 밀면 이전 달로 이동한다. 작업 묶음을 배치할 때는 다른 달로
이동해도 이미 고른 날짜가 유지된다.

[빌드 113](docs/releases/TESTFLIGHT_BUILD_113.md)에서는 이월함에서 일괄 처리할 작업 수를 먼저 확인한다.
빠른 입력 뒤 보드 날짜가 다시 보이고, 완료 활동 그래프에서 같은 날의 기록을 다시 열 수 있다.
iPad에서는 기록 목록의 너비에 맞춰 그래프가 바뀌며, 좁은 열에서도 ‘1년 보기’로 전체 활동을 볼 수 있다.

[빌드 112](docs/releases/TESTFLIGHT_BUILD_112.md)에서는 ‘템플릿’과 ‘캘린더’를
‘작업 묶음’과 ‘달력’으로 바꾸고 작업 묶음 빠른 입력과 날짜 선택, 기능별 도움말을 추가했다.
[빌드 111](docs/releases/TESTFLIGHT_BUILD_111.md)에서 추가한 작업 묶음 분류는 그대로 유지된다.

**보드 날짜와 자주 쓰는 작업**

- 칸반 상단의 날짜를 누르면 달력에서 날짜를 고를 수 있다. ‘적용’을 누르기 전에는 보드가 바뀌지 않는다. 작업 상세에서는 보드 날짜를 고른 뒤 ‘저장’을 눌러 카드를 옮긴다.
- ‘작업 묶음’에서 여러 작업을 한 번에 추가한다. ‘분류 관리’에서 저장한 작업과 같은 분야와 세부 분류를 쓸 수 있다. 여러 날짜에 추가하려면 달력 상단의 ‘작업 묶음 배치’를 누른다.
- 묶음을 만들거나 편집할 때 빠른 입력어에 ‘아침’을 지정한다. 칸반의 할 일 입력칸에 `/아침`을 쓰고 추가 버튼이나 엔터 키를 누르면 선택한 날짜에 묶음 전체가 추가된다. 같은 날짜에 이미 있는 제목은 건너뛴다. 일부만 입력했을 때는 후보를 직접 고른다.
- 하나의 입력어는 저장한 작업이나 작업 묶음 중 한 곳에만 지정할 수 있다. 예전 버전에서 저장한 작업과 연결된 묶음은 기존 입력어로 해당 작업 하나만 추가한다. 묶음 전체를 추가하려면 묶음을 복제한 뒤 새 입력어를 지정한다.
- 작업 묶음, 이월함, 저장한 작업 창에서 물음표를 누르면 사용법을 볼 수 있다. 기록 탭의 완료 활동 그래프는 앱을 열 때 기본으로 펼쳐진다.

**업데이트와 백업**

같은 보관함을 쓰는 기기는 먼저 111 이상으로 업데이트한다.
작업 묶음의 분류를 지정하거나 해제한 이력이 있는 백업은 111 이상에서 복원한다.
분류를 변경해도 이미 날짜별로 추가한 작업과 완료 기록은 유지된다.

[빌드 110](docs/releases/TESTFLIGHT_BUILD_110.md)에서
[저장한 작업과 분류](docs/plans/active/FOCUS_REMOVAL_AND_SAVED_TASKS_2026_12_21.md)를 추가하고
[CloudKit 운영 스키마](docs/CLOUDKIT_SYNC.md#v12-운영-반영-기록)를 V12로 업데이트했다.
109 이하에서는 저장 해제한 작업이 계속 보일 수 있다. 빌드 110의 백업은 110 이상에서 복원한다.

- 카드의 책갈피를 누르면 한 번 저장된다. ‘분류하기’에서 일상 › 장보기, 업무 › 회의 같은 분야를 고르거나 직접 만들 수 있다.
- 원하는 날짜에 ‘저장한 작업’을 열고 분야와 검색으로 찾거나 보드에 `/운동` 같은 지정 입력어를 입력한다. 각 카드는 별도로 수정·완료할 수 있다.
- 꺼내 쓴 카드를 완료하면 한 장당 1회로 센다. 같은 카드를 다시 완료해도 중복으로 세지 않는다. ‘실행 취소’를 누르면 방금 기록한 완료는 집계에서 빠진다.
- 저장을 해제하면 같은 원본을 쓰는 카드의 표시가 함께 바뀐다. 날짜별 작업은 남고 ‘관리 → 저장 해제한 작업’에서 복원할 수 있다.
- 집중·휴식 타이머를 제거했다. 과거 구간은 기록에서 ‘이전 집중 기록’으로 볼 수 있다. 일반 작업 진행 시간과 알림은 그대로 유지한다.

[빌드 109](docs/releases/TESTFLIGHT_BUILD_109.md)는 iPad에서 시작 중 종료될 수 있는 날짜 비교 문제를 수정했다.
[빌드 108](docs/releases/TESTFLIGHT_BUILD_108.md)에서는 iPhone·iPad의 기록 화면에서 활동 기록·회고 선택 막대 아래에 보이던 분홍색 띠를 없앴다.

[빌드 107](docs/releases/TESTFLIGHT_BUILD_107.md)에서 First Snow·Pink Frost·Polar Night를 추가했다.
iPhone·iPad의 Pink Frost 칸반에서
일정 이름은 연분홍 바탕에 표시하고, 달력 아이콘에는 일정 분류색을 유지한다.

[빌드 106](docs/releases/TESTFLIGHT_BUILD_106.md)부터 동기화 중 사진과 체크리스트를 보존하고
숨겨진 항목의 선택 복구를 지원한다. 대용량 백업, 사진 제외와 비밀번호 보호를 제공하며
일정 편집 충돌 시 초안을 보존한다. 알림 예약 실패를 구분하고 다시 시도할 수 있다.

[빌드 105](docs/releases/TESTFLIGHT_BUILD_105.md)에서는 현지 날짜와 UTC 날짜가 다를 때 완료 기록이 반복 생성되는 문제를 수정하고 동기화 후 검사 범위를 줄였다.
iPhone·iPad에서 앱이 비활성 상태이거나 글을 입력하는 동안에는 예약된 검사를 미룬다.
[빌드 104](docs/releases/TESTFLIGHT_BUILD_104.md)에서는 앱 시작 시 날짜 검증과 이전 회고 사진 이관, 작업 진행 기록 조회의 반복 작업을 줄였다.
[초기 로딩 측정 기록](docs/plans/active/STARTUP_LOADING_2026_12_15.md)에 합성 데이터 조건과 결과를 정리했다.

12월 18일 두 플랫폼 모두 App Store 심사 빌드를 102에서 106으로 교체해 제출했다. 빌드 107~115는 TestFlight용이다.
무료·한국 한정·수동 출시 설정을 유지한다.

iPhone 편집 중 동기화 import 후처리·화면 재조회를 보류하고 칸반 입력 상태를 분리했다.
iPhone·iPad·Mac 시작 화면에는 저장된 테마와 동작 줄이기를 반영한 로딩 애니메이션을 제공한다.
[빌드 103](docs/releases/TESTFLIGHT_BUILD_103.md)부터 CarPlay와 Watch Smart Stack의 작은 카드에
테마색과 오늘의 완료 현황을 표시하며, 긴 제목을 우선한다. Dynamic Island의 제목과 시간도 키웠다.
일정 추천은 편집 세션의 후보와 같은 검색을 재사용하고 갱신 중 카드 배치를 유지한다.
메모는 글 메모·체크리스트 중심으로 정리하고 이전 필기는 읽기 전용으로 보존한다.
입력·검색·진행률·iPad 열 전환을 개선했으며 기존 일정 모달·이미지 검사 개선을 포함한다.
**watchOS 10·SE 1세대용 iPhone 연동 모드**와
watchOS 11 이상 독립 동기화를 유지한다. 현재 소스에는 겨울 테마 First Snow, Pink Frost,
Polar Night를 포함해 총 15개 테마가 있다. 테마의 출처와 배색 기준은
[앱 테마](docs/THEMES.md)에 정리했다.
작업·회고 동시 편집 보호, 메모 초안 복구와 알림·위젯 보완을 포함한다.

빌드 108은 iOS·watchOS·macOS의 Debug·Release 빌드 6개와 배포용 번들 6개 검사를 통과했다.
공통 테스트는 Debug 909개·Release 901개가 통과했고 각각 41개·10개는 조건에 따라 건너뛰었다.
iOS 27.2 시뮬레이터에서 앱 내부 검사 64개가 통과했고 파일 보호 등급 검사 1개는 건너뛰었다.
iPhone 14 Pro와 iPad (A16) 시뮬레이터에서 26.5·27.2 화면 검사 16개가 통과했다.
실기기 설치, 기기 간 테마 동기화와 위젯 갱신 시점은 확인하지 않았다.
최신 상태, 남은 확인, 기능별 계획과 과거 결과는 [문서 지도](docs/README.md)에 모았다.
공개 정책·지원 페이지, 스토어 소개와 심사·출시 기록은
[App Store 출시 준비](docs/app-store/LAUNCH_READINESS.md)를 따른다.
[빌드 102](docs/releases/TESTFLIGHT_BUILD_102.md)부터 앱 정보 화면에서
개인정보처리방침·지원·이메일 문의를 제공한다.

## 시작하기

Swift 6 / Swift tools 6.3을 사용하며 현재 소스의 최소 지원은 iOS 18, macOS 26, watchOS 10이다.
배포 도구는 정식 Xcode 27.2를 기준으로 한다. TestFlight archive에는 정식 Xcode 27 이상과
iOS·watchOS 27 SDK 이상을 사용한다. SDK 갱신 시 앱의 최소 지원 버전을 함께 올리지 않는다.
여러 Xcode가 설치된 환경에서는 검증·archive·export에 같은 `DEVELOPER_DIR`을 지정하고
외부에서 상속된 `SDKROOT`는 제거한다.
watchOS 10은 iPhone 연동 모드이고, watchOS 11 이상은 기존 독립 실행 모드를 사용한다.
watchOS 10 호환 변경은 TestFlight build 90에 포함했다. 실제 SE 1 설치와 기기 간 왕복은 확인 대기다.
Xcode에서 `PlanBase.xcodeproj`를 열고 목적에 맞는 scheme을 선택한다.

- `PlanBase-iOS`: iPhone·iPad universal 앱과 달력·플래너·잠금 화면 위젯, Live Activity
- `PlanBase-macOS`: macOS 데스크톱 앱과 네이티브 달력·플래너 위젯
- `PlanBase-watchOS`: 오늘 작업·일정, 빠른 추가·상태 변경, 책갈피와 Watch 컴플리케이션

공통 모델과 서비스는 로컬 Swift Package의 `PlanBaseCore` 제품으로 공유한다.

## 구조

```text
mobile/      iPhone·iPad 앱, 멀티플랫폼 위젯 소스, 설정, UI 테스트
desktop/     macOS 앱과 설정
watch/       독립 실행형 watchOS 앱, 컴플리케이션 확장과 설정
shared/      공통 코어, 위젯 발행 지원, 리소스, 단위 테스트
docs/        운영 문서와 진행 중·완료된 설계 기록
scripts/     빌드, 앱·화면 회귀 검사, 성능 및 CloudKit 검증 도구
.local/      Git에 포함되지 않는 백업·진단·배포 증거
```

## 검증

```bash
swift test
./scripts/verify-platform-builds.sh
```

전체 플랫폼 검증은 Python 3.9 이상으로 실행 도구를 먼저 검사한다.
전체 플랫폼 검증과 iOS archive에는 현재 Xcode SDK와 일치하는 watchOS Simulator
runtime이 필요하다. Xcode의 Settings > Components에서 설치한다.

격리된 앱 내부와 화면 검사는 `./scripts/verify-stability.py apps`로 실행한다.
데이터 재현, 시스템 알림과 Watch 연결, 대용량 백업, 빌드 105 전후 성능 비교는
[안정성 회귀 검사](docs/STABILITY_CHECKS.md)에서 각각 별도 명령으로 실행한다.

위 명령은 개발용 검증 안내다. 빌드별 실제 실행 여부와 결과는 배포 기록을 따른다.
`.local/backups/`는 안전 백업 영역이므로 명시적인 요청 없이 정리하거나 덮어쓰지 않는다.

문서 전체 분류는 [문서 지도](docs/README.md), 자세한 구조와 데이터 규칙은
[아키텍처 문서](docs/ARCHITECTURE.md), CloudKit 운영 절차는
[동기화 문서](docs/CLOUDKIT_SYNC.md), Watch 기능과 출시 절차는
[watchOS 운영 문서](docs/WATCHOS.md)를 참고한다.
