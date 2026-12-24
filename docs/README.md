# PlanBase 문서 지도

현재 구현과 운영 절차는 아래 운영 문서를 기준으로 한다. `plans/`의 계획·측정값·검증 결과는
각 문서에 적힌 날짜와 소스 기준의 기록이며, 최신 빌드의 검증 결과로 간주하지 않는다.

## 현재 상태

배포 확인 기준일은 2026-12-24이다. 이전 빌드와 기능 검증은 각 항목에 적힌 날짜를 따른다.

| 항목 | 기준과 확인 범위 |
|---|---|
| 최신 업로드 | [TestFlight 1.0 (116)](releases/TESTFLIGHT_BUILD_116.md) · 12월 24일 17:05:22 KST iOS·내장 Watch 업로드 완료. 내부 그룹 ‘지인’(2명)에서 ‘테스트 중’을 확인했다. macOS는 115를 유지한다. |
| 빌드 116 변경 | 칸반 왼쪽 위에서 회고 작성. 메모 오른쪽 위의 톱니바퀴에서 테마 선택, 활동 그래프, iCloud 동기화, 알림 설정과 앱 정보에 접근할 수 있다. |
| 빌드 116 검증 | 공통 테스트 Debug 958건·Release 950건 통과, 플랫폼 빌드 6개 및 UI 테스트 43건, 위젯 통합 테스트 15건 통과. iPad에서 115 → 116 업데이트와 재실행 후 저장한 작업 연결과 완료 기록을 확인했다. |
| 빌드 115 배포 | [TestFlight 1.0 (115)](releases/TESTFLIGHT_BUILD_115.md) · 12월 24일 macOS 16:00:20, iOS·내장 Watch 16:00:38 KST 업로드 완료. 두 빌드 모두 내부 그룹 ‘지인’(2명)에서 ‘테스트 중’으로 표시된다. 한국어 테스트 안내도 저장하고 재확인했다. |
| 빌드 115 변경 | 저장한 작업을 꺼내 완료하면 카드당 한 번씩 세고 마지막 완료일도 표시한다. iPad에서 2026년 12월과 2027년 1월을 오갈 때 첫 주와 요일이 겹치던 문제를 고쳤다. |
| 빌드 115 검증 | Debug 958개 통과·41개 생략, Release 950개 통과·10개 생략. 플랫폼 빌드 6개와 iPhone·iPad UI 테스트 6건 통과. iPad 시뮬레이터에서 114를 115로 업데이트하고 재실행한 뒤 기존 데이터가 유지됐다. 두 버전의 백업을 반복 병합해도 완료 횟수가 유지됐다. |
| 빌드 114 배포 | [TestFlight 1.0 (114)](releases/TESTFLIGHT_BUILD_114.md) · 12월 23일 15:54:41 KST iOS·내장 Watch 업로드 완료. 내부 그룹 ‘지인’(2명)에서 ‘테스트 중’으로 확인했다. 당시 macOS는 113을 유지했다. |
| 빌드 114 변경 | iPhone·iPad에서 달력의 날짜 칸을 좌우로 밀어 월을 이동한다. 작업 묶음 배치 중 다른 달로 이동해도 선택한 날짜가 유지된다. |
| 빌드 114 검증 | 플랫폼 빌드 6개, 달력 UI 테스트 8건 통과. iPad Pro 12.9형 5세대·iPadOS 27.2 시뮬레이터에서 113번을 114번으로 업데이트하고 재실행해 칸반과 기존 데이터를 확인했다. |
| 빌드 113 배포 | [TestFlight 1.0 (113)](releases/TESTFLIGHT_BUILD_113.md) · 12월 23일 iOS·내장 Watch 01:48:44, macOS 01:50:43 KST 업로드 완료. 두 플랫폼 모두 내부 그룹 ‘지인’ 2명에게 테스트 중이며 한국어 안내를 저장하고 재확인했다. |
| 빌드 113 변경 | 이월함 일괄 처리 전 작업 수 확인, 빠른 입력 후 보드 날짜 표시, 같은 날의 활동 기록 다시 열기, iPad 그래프와 ‘1년 보기’를 개선했다. |
| 빌드 113 검증 | Debug 951개 통과·41개 생략, Release 943개 통과·10개 생략. 플랫폼 빌드 6개와 서명·배포본, 112번과 113번의 백업 호환성을 확인했다. iPad Pro 12.9형 5세대·iPadOS 27.2 시뮬레이터에서 112번을 113번으로 업데이트한 직후와 재실행 때 칸반과 저장 데이터가 유지됐다. |
| 빌드 112 배포 | [TestFlight 1.0 (112)](releases/TESTFLIGHT_BUILD_112.md) · 12월 22일 iOS·내장 Watch 19:43:55, macOS 19:44:08 KST 업로드 완료. 두 플랫폼 모두 내부 그룹 ‘지인’ 2명에게 테스트 중이며 한국어 안내를 저장하고 재확인했다. |
| 빌드 112 변경 | ‘작업 묶음’과 ‘달력’으로 이름을 바꿨다. 칸반에서 `/아침` 같은 입력어로 묶음을 추가한다. 날짜 선택과 도움말을 개선하고 달력에서 묶음 배치를 바로 열도록 했다. 기록 탭의 완료 활동 그래프는 기본으로 펼쳐진다. |
| 빌드 112 검증 | Debug 947개 통과·41개 생략, Release 939개 통과·10개 생략. 플랫폼 빌드 6개와 서명·배포본, 111번과 112번의 백업 호환성을 확인했다. iPad Pro 12.9형 5세대·iPadOS 27.2 시뮬레이터에서 111번을 112번으로 업데이트하고 재실행해 칸반과 저장한 데이터가 유지되는지 확인했다. |
| 빌드 111 배포 | [TestFlight 1.0 (111)](releases/TESTFLIGHT_BUILD_111.md) · 12월 21일 macOS 20:27:22, iOS·내장 Watch 20:29:43 KST 업로드 완료. 두 플랫폼 모두 내부 그룹 ‘지인’ 2명에게 테스트 중이며 한국어 안내를 저장하고 재확인했다. |
| 빌드 111 변경 | 칸반과 캘린더에서 템플릿에 저장한 작업과 같은 분야·세부 분류를 지정하고 여러 개를 함께 옮길 수 있다. 일반 템플릿에 분류 이력이 있는 백업은 111 이상에서 복원한다. SwiftData와 CloudKit은 V12를 유지한다. |
| 빌드 111 검증 | Debug 935개 통과·41개 생략, Release 927개 통과·10개 생략. 플랫폼 빌드 6개, 서명·배포본, 110번과 111번의 백업 호환성을 확인했다. iPad Pro 12.9형 5세대·iPadOS 27.2 시뮬레이터에서 110번을 111번으로 업데이트하고 재실행해 작업과 템플릿 보존을 확인했다. |
| 빌드 110 배포 | [TestFlight 1.0 (110)](releases/TESTFLIGHT_BUILD_110.md) · 12월 21일 iOS·내장 Watch 17:23:36, macOS 17:27:45 KST 업로드 완료. 두 플랫폼 모두 ‘지인’ 2명에게 테스트 중이며 저장한 한국어 안내를 재확인했다. |
| 빌드 110 변경 | [책갈피로 저장한 작업과 분류](plans/active/FOCUS_REMOVAL_AND_SAVED_TASKS_2026_12_21.md)를 도입했다. 집중·휴식 타이머를 제거하고 과거 기록을 보존한다. 같은 보관함을 편집하기 전 모든 기기를 110 이상으로 업데이트한다. |
| 빌드 110 검증 | 626개 파일을 고정해 공통 Debug 929개 통과·41개 생략, Release 921개 통과·10개 생략, 플랫폼 빌드 6개와 서명·배포본의 번들 6개씩을 확인했다. [CloudKit V12](CLOUDKIT_SYNC.md#v12-운영-반영-기록) 개발 서버 24단계와 운영 스키마 대조를 마쳤다. iPad Pro 12.9형 5세대 시뮬레이터 3개와 플랫폼 간 백업 8개 조합을 확인했고 실기기 왕복은 남아 있다. |
| 안정성 개선 | [P0~P3 실행 결과](plans/active/PLANBASE_P0_P3_RESULTS.md)에 9개 항목의 변경과 검증을 정리했다. 실기기 확인 사항은 따로 남겼다. |
| 빌드 109 배포 | [TestFlight 1.0 (109)](releases/TESTFLIGHT_BUILD_109.md) iPad 시작 중 날짜 비교 충돌 수정. 12월 21일 iOS·내장 Watch 13:06:31, Mac 13:06:42 KST 업로드 완료. 두 플랫폼 모두 기존 내부 그룹 2명에서 테스트 중이며 한국어 안내 저장·재조회를 확인했다. |
| 빌드 109 검증 | 커밋 `bbd22fe`의 614개 파일 기준. 공통 Debug 910개·Release 902개, 플랫폼 빌드 6개 통과. 아카이브·배포본의 번들 6개씩 및 문제 날짜 함수 참조 부재 검증. 동일 수정 코드의 iPad 시뮬레이터 화면 1개 통과, 초기 베타 실기기 재실행 확인 대기. |
| 빌드 108 배포 | [TestFlight 1.0 (108)](releases/TESTFLIGHT_BUILD_108.md) iPhone·iPad에서 활동 기록·회고 아래에 보이던 분홍색 띠 수정. 12월 18일 iOS·iPadOS·내장 Watch 20:11:58, macOS 20:12:29 KST 업로드 완료. 두 플랫폼 모두 기존 내부 그룹(2명)에서 테스트 중이며 한국어 안내를 저장했다. |
| 빌드 108 검증 | 커밋 `2ea16af`의 610개 파일 기준. 공통 Debug 909개·Release 901개, 앱 내부 64개, iPhone 9개·iPad 7개 통과. 플랫폼 빌드 6개와 아카이브·배포본의 번들 6개씩 검증. 실기기 화면은 미확인 |
| 빌드 107 배포 | [TestFlight 1.0 (107)](releases/TESTFLIGHT_BUILD_107.md) 겨울 테마 3개와 Pink Frost 일정 표시 개선. 12월 18일 iOS·iPadOS·내장 Watch 16:52:17, macOS 16:53:22 KST 업로드 완료. 두 플랫폼 모두 기존 내부 그룹(2명)에서 `테스트 중`이며 한국어 안내를 저장했다. |
| 빌드 107 검증 | 커밋 `22d445a`의 609개 파일 기준. 공통 Debug 909개·Release 901개, 앱 내부 64개, iPhone 6개·iPad 1개 통과. 플랫폼 빌드 6개, 아카이브와 배포본에서 서명한 번들 6개씩 확인. 실기기 간 테마 동기화와 위젯 갱신 시점은 미검증 |
| 빌드 106 검증 | 커밋 `8d0c864`의 608개 파일 기준. 공통 Debug 907개·Release 899개, 앱 내부 64개, iPhone 9개·iPad 2개 통과. 플랫폼 빌드 6개 통과. 아카이브와 배포본에서 서명한 번들 6개씩 확인. 실기기 종료 재발과 잠금 중 파일 보호는 미검증 |
| 빌드 105 검증 | 커밋 `4cc1d01`의 573개 파일로 전체 플랫폼 검사 통과. 공통 Debug 850개·Release 845개, iPhone 18개·iPad 2개 통과. iPhone 14 Pro 시뮬레이터에서 날짜 경계 포함 108회 검사 중 중복 생성 0건. 메모 생성 시 기존 화면 크기 경고가 남았고 실기기 종료 재발 여부는 확인 대기 |
| 빌드 104 검증 | 커밋 `4fbf82c`의 571개 파일로 전체 플랫폼 검사 통과. 공통 Debug 842개 통과·42개 건너뜀, Release 837개 통과·10개 건너뜀. 시뮬레이터 UI 검사 iPhone 4개·iPad 2개 통과. 아카이브와 배포본의 번들 6개씩, IPA·PKG 검증 완료 |
| 초기 로딩 최적화 | [시작 반복 작업 개선](plans/active/STARTUP_LOADING_2026_12_15.md)으로 날짜 검증 결과를 재사용하고 이전 회고 이미지 이관과 진행 기록 조회량을 줄였다. 합성 macOS 저장소에서 준비 시간 중앙값 6.29~8.56% 단축·저장 값 일치. 실기기 시작 속도는 미측정 |
| App Store 출시 준비 | [출시 준비 현황](app-store/LAUNCH_READINESS.md)에 공개 정책과 지원, 한국어 소개, 스크린샷과 심사 기록을 정리했다. 12월 18일 iOS·macOS 모두 1.0 (106)으로 교체해 심사 제출. 수동 출시 설정 유지. 107~115는 TestFlight 전용 |
| CarPlay 디자인 후속 | [2026-12-15 작은 카드 개선](plans/active/CARPLAY_LIVE_ACTIVITY_CARD_2026_12_15.md): 테마 강조색·아이콘·오늘 완료 현황, 긴 제목 우선 적응형 배치. Watch Smart Stack에도 적용. build 103 업로드 완료, 실제 차량·Watch 표시 확인 대기 |
| Dynamic Island 가독성 | [2026-12-15 폰트·배치 개선](plans/active/DYNAMIC_ISLAND_READABILITY_2026_12_15.md): 확장 제목 17pt·2줄, 기본 제목·시간 12pt, 최소·제한된 폭의 작은 시간 대신 상태 심볼. build 103 업로드 완료 |
| 호환 변경 | [watchOS 10·SE 1세대 iPhone 연동 모드](WATCHOS.md): 구현·공통 테스트·전체 플랫폼 빌드 검증 완료. build 90 포함, 실제 SE 1 설치·iPhone 왕복은 확인 대기 |
| 메모 개선 | 글 메모·체크리스트 중심 UI, 이전 필기 읽기 전용 보존, 입력·검색·진행률과 iPad 열 전환 개선(build 96). [구현·검증 기록](plans/completed/MEMO_TEXT_CHECKLIST_SIMPLIFICATION.md) |
| 일정 추천 구현 | 편집 세션의 최근 200개 값 snapshot·같은 정규화 검색 재사용, 일정 변경·성공 import 시 만료, 로딩 중 이전 카드 배치 유지와 적용 차단. [TestFlight 1.0 (97)](releases/TESTFLIGHT_BUILD_97.md) 업로드 완료 |
| 일정 추천 후속 검증 | 2026-11-27 전체 게이트 exit 0: Debug 787통과·42skip / Release 782통과·10skip, iOS·macOS Debug/Release와 내장 Watch·위젯 검사. 추천 선택 테스트 24개, iPhone 3개·iPad 2개 UI 통과. 합성 230ms 간격 5회 입력에서 조회 5→1, 격리 Mac 공통 뷰의 갱신 전후 600×503pt 유지·이전 후보 AX 버튼 0개 확인. 실기기 입력 지연·프레임 개선 수치는 미측정 |
| build 103 확인 | 고정 commit `c20c43d`·568파일, 전체 게이트 exit 0: Debug 834통과·42skip / Release 829통과·10skip. iOS archive·Production 각각 4번들·6slice·dSYM·IPA 핵심 8파일 독립 대조, 업로드 전 실제 원격 commit·clean 상태 확인. 실기기 UI·TestFlight 설치는 미확인 |
| build 102 변경·검증 | 앱 정보·개인정보·지원 진입점. 고정 소스 565개·전체 게이트 exit 0: Debug 834통과·42skip / Release 829통과·10skip, archive·Production 6+6번들·IPA/PKG 독립 검증. 기능 입력 447개 SHA 일치로 준비 snapshot UI 2개 성공 결과 재사용 |
| build 102 배포 확인 | 업로드 01의 Xcode 인증 오류를 로그인으로 해결. 2026-12-03 iOS 17:59:44·macOS 17:59:57 KST 업로드 02 성공·Apple 처리 완료. 18:13 KST 양 플랫폼 App Store 심사 제출, 새로고침 후 `심사 대기 중` 확인. 실기기 사용은 소유자 수용, 독립 설치 시험·공개 완료와 구분 |
| build 101 변경 | 작업·회고 동시 편집 보호, 메모 초안 복구·복사·폐기와 큰 글자 배치, 예상시간 규칙 통일, 동기화 오류 표시·Focus 종료 알림·Watch 잔여시간·Mac 오늘 링크 보완 |
| build 101 배포 확인 | 2026-12-03 iOS 15:34:34·macOS 15:34:32 KST 업로드 성공. 이후 ASC에서 양 플랫폼 `제출 준비 완료` 확인, 실제 설치는 미확인 |
| build 101 확인 | 고정 commit `a8f1415`·543파일, 새 전체 게이트 exit 0·입력 불변: Debug 834통과·42skip / Release 829통과·10skip, 플랫폼 Debug/Release·내장 Watch·위젯 검사. 기능 입력 536개 SHA 동일로 직전 UI 11개·알림 hosted 6개 성공 결과 재사용. archive·Production 6번들·IPA/PKG와 SDK 27.2 독립 대조 |
| build 100 변경 | 정식 Xcode 27.2(27B52)·Swift 6.4.2·SDK 27.2로 전환. build 99 기능과 기존 최소 OS·스키마·식별자를 유지하고 빌드 번호만 100으로 갱신 |
| build 100 배포 확인 | 2026-12-02 iOS 16:55:33·macOS 16:55:12 KST 업로드 성공·Apple 패키지 처리 시작. 이번 업로드 로그에 ITMS-90725 없음. 처리 완료·실기기 설치는 미확인 |
| build 100 확인 | 고정 commit `100a507`·소스 534파일, 새 도구 전체 게이트 exit 0: Debug 797통과·42skip / Release 792통과·10skip, iOS·macOS Debug/Release와 내장 Watch·위젯 검사. iPhone 17e/iOS 27.2 선택 13개 통과. archive·Production 6번들·IPA/PKG와 SDK 27.2를 독립 대조 |
| build 99 변경 | iPhone 편집 중 import 수렴·활동 보정·화면 재조회 보류와 칸반 입력 상태 분리, iPhone·iPad·Mac 시작 로딩 애니메이션 |
| build 99 배포 확인 | 2026-12-02 iOS 16:01:59·macOS 16:01:58 KST 업로드 성공·Apple 패키지 처리 시작. 처리 완료·실기기 설치는 미확인 |
| build 99 확인 | 고정 commit `932cdeb`·소스 534파일, 전체 게이트 exit 0: Debug 797통과·42skip / Release 792통과·10skip, iOS·macOS Debug/Release와 내장 Watch·위젯 검사. 양 플랫폼 signed archive·Production 6번들·IPA/PKG 검증과 독립 대조 완료 |
| build 98 변경 | CarPlay Live Activity의 ‘할 일’ 상태 문구·타이머 대신 제목 최대 4줄 표시. 같은 small family인 Watch Smart Stack에도 적용. 실제 차량·Watch 표시와 화면 영역을 넘는 긴 제목은 실기기 확인 대기 |
| build 98 배포 확인 | 2026-12-02 14:24:10 KST iOS 업로드 성공·Apple 패키지 처리 시작. 처리 완료·TestFlight 설치는 미확인. macOS는 이번 업로드 대상에 포함하지 않음 |
| build 98 확인 | 고정 commit `d0ca29c`·소스 526파일, 전체 게이트 exit 0: Debug 787통과·42skip / Release 782통과·10skip, iOS·macOS Debug/Release와 내장 Watch·위젯 검사. signed iOS archive·Production 4번들·IPA 일치 검증과 격리 제목 렌더 6배치 확인 |
| build 97 배포 확인 | 2026-11-27 iOS 20:34:44·macOS 20:34:37 KST 업로드 성공·Apple 패키지 처리 시작. 양 플랫폼 TestFlight 업로드 목록에서 처리 중 확인. 처리 완료·실기기 설치는 미확인 |
| build 96 배포 확인 | 2026-11-27 iOS 16:05:33·macOS 16:05:13 KST 업로드 성공·Apple 패키지 처리 시작. 양 플랫폼 TestFlight 업로드 목록에서 처리 중 확인. 처리 완료·그룹 연결·실기기 설치는 미확인 |
| build 95 배포 확인 | 2026-11-11 iOS 13:40:10·macOS 13:40:25 KST 업로드 성공·Apple 패키지 처리 시작. 처리 완료·그룹 연결·실기기 설치는 미확인 |
| build 93 배포 확인 | 2026-10-19 11:55:46 KST macOS 업로드 성공·Apple 패키지 처리 시작. 처리 완료·그룹 연결·실기기 설치는 미확인 |
| build 92 배포 확인 | 2026-10-14 16:36:50 KST iOS 업로드 성공. 처리 완료·내부 지인 그룹 2명 연결·한국어 업데이트 공지 저장 완료 |
| build 91 배포 확인 | 2026-10-13 iOS 20:04:51·macOS 20:04:53 KST 업로드 성공·Apple 패키지 처리 시작. 두 플랫폼 처리 완료·내부 지인 그룹 연결·한국어 업데이트 공지 저장 완료 |
| build 90 배포 확인 | 2026-10-03 iOS 23:48:07·macOS 23:47:08 KST 업로드 성공·Apple 패키지 처리 시작. 설치 가능 상태·외부 테스트 심사·공개 출시는 확인 범위 밖 |
| 데이터 계약 | `EasyTaskSchemaV12`, CloudKit Production V12, 캘린더 위젯 snapshot v5, 백업 패키지 V11과 JSON V3 |
| 최근 변경 | 앱 정보·개인정보처리방침·지원 진입점(build 102), 동시 편집 보호·메모 초안 복구·알림과 위젯 안정성 보완(build 101), SDK 27.2 전환(build 100), iPhone 입력 후처리 경합 개선·시작 로딩 연출(build 99), CarPlay·Watch Smart Stack 제목 전용 카드(build 98), 일정 추천 반복 조회·계산과 갱신 배치 개선(build 97), 메모·체크리스트 정리와 이전 필기 보존(build 96), Mac·iPhone·iPad·분할 창의 일정 모달 배치와 CloudKit 가져오기 후 이미지 검사 결과 재사용(build 95). macOS 작업 입력 상태 분리(build 93), 잠금화면 화살표 인증 설정 수정(build 92), 기존 시작·조회·입력어·삭제·캘린더 링크 개선과 SE 1 호환 모드 유지. 빌드 107에서 [겨울 테마 3개](THEMES.md)를 추가해 총 15개 테마를 제공한다. |
| build 96 확인 | Debug 777통과·42skip / Release 772통과·10skip, 전체 게이트 exit 0. 고정 commit `f231ee8`·소스 525파일·양 플랫폼 signed archive 및 Production 6번들 검증. 첫 계약 오류 해결 후 동일 archive 재시도 두 플랫폼 exit 0 |
| build 95 확인 | 공통 Debug 771통과·42skip / Release 766통과·10skip, 전체 플랫폼 게이트 exit 0. Mac 실제 격리 화면·iPhone/iPad Simulator UI와 분할 창 확인. 두 플랫폼 서명 archive·Production 패키지 6번들 및 커밋 `5391aa7` 일치 검증 |
| build 93 확인 | 관련 선택 테스트 23개·macOS Debug/Release 빌드·전체 플랫폼 게이트 exit 0. 서명된 Release archive·Production 패키지 2번들·커밋과 고정 소스 520개 일치 확인. 실제 한글 입력 체감 비교는 포커스 문제로 미완료 |
| build 92 확인 | 공통 선택 6개·iOS 상태 13개·Simulator 카드 UI 1개 통과. Release archive·배포 패키지의 Production 4개 번들 검증. 고정 소스 519개, build 91 대비 기능 변경은 화살표 Intent 인증 정책 한 곳 |
| build 91 확인 | 기존 fullgate003와 shipping 439파일 SHA 일치로 PASS 재사용. Release archive·local export·Production 패키지6번들 확인. 빌드 번호만91로 변경, 고정 소스518개. 추가 성능·실기기 검증은 사용자 요청으로 보류 |
| build 90 확인 | Debug 703통과·36skip / Release 698통과·10skip, 연동 로직 10개·40mm 시뮬레이터 UI·전체 플랫폼 게이트·Production 패키지 6개 번들 검증 완료. 빌드 입력417개·고정 소스499개. 당시 시작 HEAD `d09d431`의 미커밋 작업 폴더에서 호환 변경을 배포했다 |
| 남은 확인 | CarPlay·Watch Smart Stack 제목 실제 표시, 잠금 화면 위젯 세 모양·Watch 오늘 목록·책갈피·일부 Mac·VoiceOver/IME 실제 화면 인수, 직접100ms 반응·실기기 배터리·운영 CloudKit 왕복, TestFlight 설치와 기존 실기기 미확인 항목 |

업로드 성공, 기능 검증 완료, 성능 개선 확인은 서로 다른 상태다. 이전 빌드의 테스트 통과나
측정값으로 최신 빌드의 체감 성능·실기기 동작을 보증하지 않는다.

## 운영 문서

| 문서 | 찾을 내용 |
|---|---|
| [App Store 출시 준비](app-store/LAUNCH_READINESS.md) | 공개 정책·지원, 한국어 소개·심사 안내, 이미지 규격과 심사 제출 기록 |
| [빠른 시작](../README.md) | 앱 소개, 개발 환경, scheme, 기본 검증 명령 |
| [안정성 회귀 검사](STABILITY_CHECKS.md) | 공통 테스트, 앱 내부와 화면, Watch 연결, 대용량 백업, 빌드 105 전후 측정, 실기기 인수 구분 |
| [에이전트 작업 지도](../AGENTS.md) | 접근 제한, 변경 경계, 기능별 수정 위치 |
| [프로젝트 구조](../PROJECT_STRUCTURE.md) | 디렉터리·주요 진입점·파일 추가 규칙 |
| [아키텍처](ARCHITECTURE.md) | 모듈 경계, 데이터 흐름, 화면 갱신, 무결성·백업 |
| [CloudKit 동기화](CLOUDKIT_SYNC.md) | entitlement, schema 배포, 수렴 진단과 운영 인수 절차 |
| [Apple Watch](WATCHOS.md) | watchOS 10 iPhone 연동·11 이상 독립 실행·컴플리케이션 흐름과 SE 1 인수 |
| [앱 테마](THEMES.md) | 밝은 테마 10개·다크 테마 5개, 겨울 테마 First Snow, Pink Frost, Polar Night, 배색 기준과 위젯 적용 경로 |

## 구현·검증 후속 작업

`plans/active/`에는 구현 중인 작업뿐 아니라 구현 후 실기기 확인이 남은 작업과 그 근거 문서를
함께 둔다. 아래 설명은 기록된 확인 범위이며, 이번 문서 정리에서 기능을 다시 검증한 것은 아니다.

### 반응성과 화면 품질

| 주제 | 상태와 연결 문서 |
|---|---|
| 시작 로딩 화면 | build 99 포함·업로드 완료. iPhone·iPad·Mac 공통 칸반·완료 카드와 준비 표시 애니메이션, 저장된 테마·큰 글씨·동작 줄이기 대응. 격리 시각 확인과 시작·복구/탭 탐색 UI 2개, 전체 플랫폼 게이트 통과(Debug 797통과·42skip / Release 792통과·10skip). 실기기 동작 줄이기 전환 확인 대기 |
| [2026-12-02 iPhone 입력·동기화 후처리](plans/active/IPHONE_TYPING_SYNC_2026_12_02.md) | build 99 포함·업로드 완료. 편집 중 전체 수렴·활동 보정·refreshVisibleData 재조회를 보류하고 칸반 입력 상태를 분리. iPhone 선택 12개·최종 재검증 10개와 전체 플랫폼 게이트 통과. 실제 기기 체감 확인 대기 |
| [2026-10-02 성능·사용 흐름 최적화](plans/active/OPTIMIZATION_2026_10_02_PLAN.md) | 9영역 조사·채택, 메뉴/초기 로딩10조건 비교, 최신 main UI2개·전체 플랫폼 게이트·안내 검토 완료. 소스 commit·push 후 사용자 로그인과 재개 요청으로 2026-10-03 TestFlight87 두 플랫폼 업로드를 완료했다. 실제 잠금 화면·Watch·일부 Mac 인수는 후속으로 보류하며 Goal 도구의 이전 blocked 상태와 화면 미완료 기록을 유지한다. [결과와 측정 한계](plans/active/OPTIMIZATION_2026_10_02_RESULTS.md), [Goal 실행 프롬프트](plans/active/OPTIMIZATION_2026_10_02_GOAL_PROMPT.md) |
| [2026-09-29 캘린더 추천 사용성](plans/active/CALENDAR_RECOMMENDATION_USABILITY_REVIEW_2026_09_29.md) | build 84 구현·공통/플랫폼 회귀·격리 화면·업로드 완료, 수동 IME·VoiceOver 등 미확인 범위 유지 |
| [2026-09-28 탭 반응성·Focus](plans/active/TAB_RESPONSIVENESS_AND_FOCUS_2026_09_28_RESULTS.md) | build 83 구현·빌드·업로드 완료, 기능·성능 실측 미실행 |
| [2026-09-22 UI·UX](plans/active/UI_UX_2026_09_22_PLAN.md) | 필수 로컬 구현·검증 완료. [결과·실기기 미확인 범위](plans/active/UI_UX_2026_09_22_RESULTS.md), [최초 점검](plans/active/UI_UX_2026_09_22_AUDIT.md), [접근성 54건 분류](plans/active/UI_UX_2026_09_22_ACCESSIBILITY.md), [실행 프롬프트](plans/active/UI_UX_2026_09_22_GOAL_PROMPT.md) |
| [2026-09-23 캘린더 두 줄 제목](plans/active/CALENDAR_SINGLE_DAY_TITLE_2026_09_23_RESULTS.md) | build 82 포함. iPhone·iPad 확인, 최종 Mac 화면과 일반 실행 영향 미확인 기록 유지 |
| [2026-09-22 전체 최적화](plans/active/OPTIMIZATION_2026_09_22_PLAN.md) | 9영역 조사·구현·전후 측정·로컬 검증 완료. [결과·외부 인수](plans/active/OPTIMIZATION_2026_09_22_RESULTS.md), [실행 프롬프트](plans/active/OPTIMIZATION_2026_09_22_GOAL_PROMPT.md) |
| [2026-09-14 추가 최적화](plans/active/OPTIMIZATION_2026_09_14_RESULTS.md) | 루틴·빠른 입력 반복 계산 개선과 당시 측정·회귀 결과 |
| [build 76 기준 전체 최적화](plans/active/OPTIMIZATION_BUILD_76.md) | 구현·로컬 검증 완료. [결과·실기기 인수](plans/active/OPTIMIZATION_BUILD_76_RESULTS.md) |
| [2026-09-04 반응성 최적화](plans/active/RESPONSIVENESS_OPTIMIZATION.md) | 당시 실기기 측정 기록과 남은 100ms 초기 피드백 확인 |
| [UI 디자인 일관성](plans/active/UI_DESIGN_CONSISTENCY.md) | build 71 기준 진행 기록·미확인 항목. [당시 UI 소스·화면 목록](plans/active/UI_DESIGN_SURFACE_INVENTORY.md) |
| [iPhone Duo 적응형 인터페이스](plans/active/IPHONE_DUO_INTERFACE_PLAN.md) | 일반 iPhone·iPad 적응형 구현·검증 완료, Duo 전용 환경 대기 |

### 작업·집중·기록과 데이터

- [집중 모드 제거와 저장한 작업 개선 구현 계획](plans/active/FOCUS_REMOVAL_AND_SAVED_TASKS_2026_12_21.md) — 카드 책갈피, 원본과 날짜별 작업 연결, 일상·업무 등 2단계 분류와 재사용, 기존 집중 기록·백업·동기화 보호. 빌드 110 내부 배포 완료, 실기기 인수 대기
- [계획 Task → 오늘 일정 배치 UI·UX](plans/active/TASK_DAY_SCHEDULING_UX_2026_12_19.md): 버튼 기반 시각·길이 편집과 넓은 화면의 drag 보조, 새 시간 블록·좌표·접근성 검토. 독립 동작 예시 검사 완료, SwiftUI·영속 모델·실기기 구현은 미시작
- [작업 시간 회고·저장 작업 구현 가능성](plans/active/TASK_TIME_REVIEW_FEASIBILITY_2026_12_19.md): 템플릿·저장한 작업·배치의 실제 중첩, 원본 연결·시간 확인 기록과 신규 스키마 필요성 검토. 기존 관련 검사 53개 통과·2개 생략, 메모리 재현. 새 기능 구현·이관·실기기 검증은 미시작
- [회고 재설계 초기 계획](plans/active/REVIEW_REDESIGN_2026_12_19.md): 텍스트 진입, 질문 하나·입력 하나, 자동 저장·초안 복구. 시간 회고로 구체화한 후속 기획은 위 타당성 검토를 먼저 따름
- [이월함·회고 탐색](plans/active/CARRYOVER_AND_REVIEW_DISCOVERY_PLAN.md): 구현·격리 화면·플랫폼 확인 완료. [결과·실기기 확인 범위](plans/active/CARRYOVER_AND_REVIEW_DISCOVERY_RESULTS.md), [잠금 화면 동작 계약](plans/active/LOCK_SCREEN_TASK_SELECTION_FOLLOWUP.md), [실행 프롬프트](plans/active/CARRYOVER_AND_REVIEW_DISCOVERY_GOAL_PROMPT.md)
- [칸반 입력·진행·완료와 실행 취소](plans/active/KANBAN_FLOW_IMPROVEMENT.md)
- [저장한 작업 빠른 입력어](plans/active/SAVED_TASK_SHORTCUT_PLAN.md): V11 도입·Development 왕복 기록과 실기기 인수
- [과거 Focus 모드·집중 타이머 설계](plans/active/FOCUS_MODE_PLAN.md): 최초 설계·플랫폼별 동작과 실기기 인수. build 83 후속 변경은 위 결과 문서 참조
- [회고 없이도 보이는 하루 기록](plans/active/ARCHIVE_DAILY_ACTIVITY_PLAN.md), [구현 검증](plans/active/ARCHIVE_DAILY_ACTIVITY_VALIDATION.md)
- [활동 스트릭·히트맵·통계](plans/active/ACTIVITY_STREAK_HEATMAP_PLAN.md)
- [일정 재사용과 계획일·완료일 기록](plans/active/EVENT_REUSE_AND_TASK_DATE_HISTORY_PLAN.md)
- [Task 완료 전환 알림 보존](plans/active/TASK_REMINDER_COMPLETION_RETENTION_PLAN.md)
- [macOS·iPhone 기능 정합성](plans/active/CROSS_PLATFORM_PARITY_PLAN.md): 수동 백업·CloudKit 왕복 인수 포함

### 위젯과 Live Activity

- [2026-12-15 CarPlay 카드 디자인](plans/active/CARPLAY_LIVE_ACTIVITY_CARD_2026_12_15.md): 테마색·오늘 완료 현황과 제목 우선 배치. build 103 iOS 업로드 완료·실제 차량/Watch 확인 대기
- [2026-12-15 Dynamic Island 가독성](plans/active/DYNAMIC_ISLAND_READABILITY_2026_12_15.md): 기본·확장 폰트와 긴 제목 개선, 최소·제한된 폭 상태 심볼. build 103 업로드 완료
- [CarPlay·Watch Smart Stack 제목 카드](releases/TESTFLIGHT_BUILD_98.md): build 98 iOS 업로드 완료, 최대 4줄 제목·개인정보 가림·격리 렌더 확인. 실제 차량·Watch 표시 확인 대기
- [2026-09-29 Dynamic Island 작업 시간 멈춤 분석](plans/active/DYNAMIC_ISLAND_TASK_TIMER_ANALYSIS_2026_09_29.md): build 85 업로드 완료, iOS 27/26.5 연속 갱신 및 최소·가로 표시 검증, 실기기 확인 대기
- [캘린더 위젯 밀도](plans/active/CALENDAR_WIDGET_DENSITY_PLAN.md)
- [macOS 바탕화면 네이티브 위젯](plans/active/MACOS_DESKTOP_WIDGET_PLAN.md)
- [월간 일정·오늘 작업 플래너 위젯](plans/active/PLANNER_WIDGET_PLAN.md)
- [잠금 화면 위젯](plans/active/LOCK_SCREEN_WIDGET_PLAN.md)
- [오늘 캘린더 일정 잠금 화면 위젯 사용 안내](CALENDAR_LOCK_SCREEN_WIDGET_GUIDE.md)에서 iPhone·iPad에 위젯을 추가하는 방법과 모양별 표시 내용, 개인정보 가림 및 갱신 시점을 확인한다.
- [Task 중심 잠금 화면·Live Activity](plans/active/LOCK_SCREEN_TASK_LIVE_ACTIVITY_PLAN.md)

실제 위젯 갤러리·잠금 인증·저휘도·알림 전달과 Watch 햅틱은 각 문서의 미완료 항목을 따른다.
CloudKit의 오프라인 충돌·재설치·재로그인·기기 간 왕복은 [운영 절차](CLOUDKIT_SYNC.md)에 따라 별도로 확인한다.

## 완료된 설계·구현 기록

- [테마 정리와 대표색](plans/completed/THEME_REFINEMENT_PLAN.md)
- [칸반 작업 카드 디자인](plans/completed/KANBAN_CARD_DESIGN.md)
- [글 메모·체크리스트 중심 정리](plans/completed/MEMO_TEXT_CHECKLIST_SIMPLIFICATION.md): 그림 작성·편집 제거, 이전 필기 읽기 전용 보존과 메모 UI 개선
- [메모 생성 유형 분리](plans/completed/MEMO_TYPE_CREATION_PLAN.md): 로컬 기능 검증 완료. 과거 일반 CloudKit 실행 영향의 미확인 기록 유지
- [저장한 루틴 중심 템플릿 UI/UX](plans/completed/TEMPLATE_UX_IMPROVEMENT.md)
- [집중모드 화면과 예상 시간](plans/completed/FOCUS_EXPERIENCE_POLISH_PLAN.md)
- [칸반 화면·버튼·테마 완성도](plans/completed/KANBAN_SERVICE_POLISH_PLAN.md)
- [저장한 작업](plans/completed/SAVED_TASK_LIBRARY_PLAN.md)
- [접근성·문구·파일 구조](plans/completed/ACCESSIBILITY_AND_MAINTAINABILITY_PLAN.md)
- [기록·회고 UI/UX](plans/completed/ARCHIVE_REVIEW_UI_UX_PLAN.md)
- [캘린더 경험 디자인](plans/completed/CALENDAR_EXPERIENCE_DESIGN_PLAN.md)
- [iPad 네이티브 지원](plans/completed/IPAD_SUPPORT_PLAN.md)
- [칸반 상태 UI/UX](plans/completed/KANBAN_STATUS_UI_UX_PLAN.md)
- [UI 리팩터링](plans/completed/REFACTORING_PLAN.md)
- [Task 알림 최초 구현](plans/completed/TASK_REMINDER_PLAN.md)

완료는 각 작업에서 정한 범위의 완료를 뜻한다. 문서 안의 당시 파일 크기·테마 수·스키마·측정값과
미확인 기록은 보존하고, 현재 구현은 운영 문서를 기준으로 판단한다.

## 배포·기반 전환 이력

| 기록 | 내용 |
|---|---|
| [TestFlight 1.0 (116)](releases/TESTFLIGHT_BUILD_116.md) | 2026-12-24 칸반 회고 버튼과 메모 설정 메뉴. iOS·내장 Watch 배포, iPad 업데이트와 잠금 화면 위젯 데이터 확인 |
| [TestFlight 1.0 (115)](releases/TESTFLIGHT_BUILD_115.md) | 2026-12-24 저장한 작업의 완료 횟수·마지막 완료일 표시와 iPad 새해 달력 수정. iPad 업데이트와 백업 호환성 검증, iOS·macOS 내부 배포 |
| [TestFlight 1.0 (114)](releases/TESTFLIGHT_BUILD_114.md) | 2026-12-23 iPhone·iPad에서 좌우로 밀어 월 이동. 여러 달에 걸친 작업 묶음 배치와 iPad 업데이트 검증 |
| [TestFlight 1.0 (113)](releases/TESTFLIGHT_BUILD_113.md) | 2026-12-23 이월함 일괄 처리 확인과 빠른 입력, 하루 기록 다시 열기와 iPad 그래프 개선. iPad 업데이트와 백업 호환성 검증, iOS·macOS 내부 배포 |
| [TestFlight 1.0 (112)](releases/TESTFLIGHT_BUILD_112.md) | 2026-12-22 작업 묶음 빠른 입력과 달력·날짜 선택, 도움말과 기록 그래프. iPad 업데이트와 백업 호환성 검증, iOS·macOS 내부 배포 |
| [TestFlight 1.0 (111)](releases/TESTFLIGHT_BUILD_111.md) | 2026-12-21 템플릿 분류·일괄 이동과 검색, iPad 업데이트와 백업 호환성 검증, iOS·macOS 내부 배포 |
| [TestFlight 1.0 (110)](releases/TESTFLIGHT_BUILD_110.md) | 2026-12-21 저장한 작업 책갈피·분류, 과거 집중 기록 보존과 타이머 제거. CloudKit V12 운영 반영 및 iOS·macOS 내부 테스트 확인 |
| [TestFlight 1.0 (109)](releases/TESTFLIGHT_BUILD_109.md) | 2026-12-21 iPadOS 27.2 초기 베타에서 시작 중 날짜 비교 충돌 수정. 두 플랫폼 내부 배포 |
| [TestFlight 1.0 (108)](releases/TESTFLIGHT_BUILD_108.md) | 2026-12-18 iPhone·iPad 기록 화면 배경 수정. iOS·macOS 내부 그룹 배포와 한국어 안내 확인 |
| [TestFlight 1.0 (107)](releases/TESTFLIGHT_BUILD_107.md) | 2026-12-18 First Snow·Pink Frost·Polar Night 추가. iOS·macOS 내부 그룹 배포와 한국어 안내 확인 |
| [TestFlight 1.0 (106)](releases/TESTFLIGHT_BUILD_106.md) | 2026-12-18 데이터 보존과 선택 복구, 백업·편집 안정성 개선. iOS·macOS 업로드 완료. 두 플랫폼 모두 기존 내부 그룹(2명)에서 `테스트 중`이며 한국어 안내를 저장했다. |
| [TestFlight 1.0 (105)](releases/TESTFLIGHT_BUILD_105.md) | 2026-12-17 완료 기록 중복 생성 방지, 활성 기록 조회와 동기화 후 검사 개선. iOS·macOS 업로드, 내부 그룹 연결, 한국어 안내 등록 완료 |
| [TestFlight 1.0 (104)](releases/TESTFLIGHT_BUILD_104.md) | 2026-12-16 초기 로딩 최적화. 전체 플랫폼 검사와 서명·배포 패키지 검증 완료. iOS·macOS 업로드 성공, Apple 처리 완료와 기존 내부 그룹 연결 확인 |
| [TestFlight 1.0 (103)](releases/TESTFLIGHT_BUILD_103.md) | 2026-12-15 CarPlay 카드·Dynamic Island 가독성 개선. 고정 소스 전체 게이트·서명·Production 패키지 독립 대조 및 iOS 업로드 성공·Apple 처리 완료·기존 내부 그룹 연결 확인. macOS는 102 유지 |
| [TestFlight 1.0 (102)](releases/TESTFLIGHT_BUILD_102.md) | 앱 정보·개인정보·지원 진입점. 고정 소스 전체 게이트·서명·Production 패키지 검증 및 iOS·macOS 업로드 성공·ASC 제출 준비 완료 |
| [TestFlight 1.0 (101)](releases/TESTFLIGHT_BUILD_101.md) | 2026-12-03 동시 편집·메모 초안·예상시간·동기화 상태·Focus/Watch/Mac 링크 보완. 고정 소스 전체 게이트·패키지 대조 및 iOS·macOS 업로드 성공·Apple 처리 시작 |
| [TestFlight 1.0 (98)](releases/TESTFLIGHT_BUILD_98.md) | 2026-12-02 CarPlay·Watch Smart Stack 제목 카드, 전체 게이트·iOS 패키지 검증과 업로드 완료·Apple 처리 시작. macOS 최신 업로드는 97 유지 |
| [TestFlight 1.0 (97)](releases/TESTFLIGHT_BUILD_97.md) | 2026-11-27 일정 추천 조회·계산과 갱신 배치 개선, 전체 게이트·패키지 검증 완료. Xcode 인증 후 iOS·macOS 업로드 완료·처리 중 확인 |
| [TestFlight 1.0 (96)](releases/TESTFLIGHT_BUILD_96.md) | 2026-11-27 메모·체크리스트 정리, 전체 게이트·패키지 검증 완료. 계약 오류 해결 후 iOS·macOS 업로드 완료·처리 중 확인 |
| [TestFlight 1.0 (95)](releases/TESTFLIGHT_BUILD_95.md) | 2026-11-11 일정 모달·이미지 검사 재사용. 전체 게이트·두 플랫폼 패키지 검증과 iOS·macOS 업로드 완료 |
| [TestFlight 1.0 (93)](releases/TESTFLIGHT_BUILD_93.md) | 2026-10-19 macOS 작업 입력 상태 분리, 전체 게이트·배포 패키지 검증과 macOS 업로드 완료 |
| [TestFlight 1.0 (92)](releases/TESTFLIGHT_BUILD_92.md) | 2026-10-14 잠금화면 화살표 인증 설정 수정, iOS·iPadOS·Watch 업로드 완료 |
| [TestFlight 1.0 (91)](releases/TESTFLIGHT_BUILD_91.md) | 2026-10-13 시작·조회·입력어·삭제 카드·캘린더 링크 개선, 최소 배포 검사와 두 플랫폼 업로드 완료 |
| [TestFlight 1.0 (90)](releases/TESTFLIGHT_BUILD_90.md) | 2026-10-03 watchOS 10·SE 1 iPhone 연동 모드, 두 플랫폼 업로드 완료, 실기기 확인 대기 |
| [TestFlight 1.0 (89)](releases/TESTFLIGHT_BUILD_89.md) | 2026-10-03 라이트 2개·다크 2개 추가, 두 플랫폼 업로드 완료, 업데이트 공지 방식과 한국어 초안 |
| [TestFlight 1.0 (88)](releases/TESTFLIGHT_BUILD_88.md) | 2026-10-03 과거 보드의 완료일 선택·날짜 표시·실행 취소, 두 플랫폼 업로드 완료 |
| [TestFlight 1.0 (87)](releases/TESTFLIGHT_BUILD_87.md) | 2026-10-03 최적화·오늘 일정 잠금 화면 위젯 업로드 완료, 실제 화면 인수 후속 보류 |
| [TestFlight 1.0 (86)](releases/TESTFLIGHT_BUILD_86.md) | 2026-10-02 저장한 작업 `/` 빠른 입력 안내 |
| [TestFlight 1.0 (85)](releases/TESTFLIGHT_BUILD_85.md) | 2026-09-29 Dynamic Island 타이머·Focus 상태·장시간 표시 개선 |
| [TestFlight 1.0 (84)](releases/TESTFLIGHT_BUILD_84.md) | 2026-09-29 캘린더 최근 일정 추천 사용성·검색 개선 |
| [TestFlight 1.0 (83)](releases/TESTFLIGHT_BUILD_83.md) | 2026-09-28 탭 반응성·Focus, 테스트·계측 생략 |
| [TestFlight 1.0 (82)](releases/TESTFLIGHT_BUILD_82.md) | 2026-09-23 캘린더 두 줄 제목·UI 접근성 |
| [TestFlight 1.0 (81)](releases/TESTFLIGHT_BUILD_81.md) | 2026-09-22 최적화·안정성 |
| [TestFlight 1.0 (80)](releases/TESTFLIGHT_BUILD_80.md) | 2026-09-17 이월함·회고·잠금 화면 |
| [TestFlight 1.0 (79)](releases/TESTFLIGHT_BUILD_79.md) | 2026-09-16 업로드·검증 근거 |
| [build 78까지의 CloudKit·배포 이력](releases/CLOUDKIT_AND_RELEASE_HISTORY_THROUGH_78.md) | 2026-07~09 서버 스키마·실기기 수렴·TestFlight 기록 |
| [데이터 기반 전환 계획](DATA_FOUNDATION_PLAN.md) | 최초 데이터 안전 전환 순서·Git 운영 규칙·남은 기반 인수 |
| [구조 정리 체크리스트](STRUCTURE_CLEANUP_CHECKLIST.md) | 2026-07 완료 당시 구조 정리 스냅샷 |

## 문서 갱신 규칙

- 최신 업로드는 이 문서의 현재 상태와 해당 `releases/` 문서에 기록한다. 구조·운영 문서에는 배포 이력을 반복해서 쌓지 않고 연결한다.
- 구현 결과에는 기준 소스, 변경 범위, 실제 수행한 확인과 미실행 항목을 구분한다. 과거 결과를 최신 빌드의 검증으로 바꾸지 않는다.
- 새 문서는 이 목록에 연결하고, 이동 시 기존 상대 링크도 함께 수정한다. 계획·결과·실행 프롬프트는 같은 주제로 묶는다.
- 미완료 확인이 남은 작업은 업로드만으로 `completed/`로 옮기지 않는다. 후속 문서로 넘기는 경우 원문과 새 문서를 서로 연결한다.
- `.local/`의 진단·배포 자료는 Git 비추적 증거다. 공유해야 할 결론은 문서에 남기며 `.local/backups/`는 임의로 정리하거나 덮어쓰지 않는다.
