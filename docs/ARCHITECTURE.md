# PlanBase Architecture

## 개요

PlanBase는 macOS 데스크톱 앱, iPhone·iPad universal 앱과 독립 실행형 watchOS 앱을
하나의 저장소에서 관리한다. 세 앱은 같은 SwiftData 모델과 순수 서비스 로직을 공유하고,
화면 구현만 플랫폼별로 분리한다.

## 구조

```text
PlanBase.xcodeproj          # iPhone/macOS/watchOS 앱 번들 타겟과 공유 scheme
Package.swift               # SwiftPM 기반 공통 코어/테스트 구성
mobile/
  App/                      # iPhone·iPad 앱 구현
  Widget/                   # iOS/macOS 캘린더·플래너, iOS 잠금 화면·Live Activity 소스
  Configuration/            # iOS/Widget Info.plist, entitlements, export 설정
  Tests/                    # iPhone scheduler 단위 테스트와 UI 테스트
desktop/
  App/                      # macOS 앱 구현
  Configuration/            # macOS 앱·위젯 Info.plist, entitlements, export 설정
watch/
  App/                      # 독립 실행형 watchOS 앱과 오늘 snapshot 발행
  Widget/                   # Watch accessory 컴플리케이션
  Configuration/            # Watch 앱·위젯 Info.plist와 entitlements
shared/
  Core/                     # 공통 모델, 서비스, 공유 SwiftUI 조각과 테마
  PlanBaseCore/             # EasyTaskCore의 공개 re-export 계층
  Resources/                # 양 플랫폼 공용 에셋과 마이그레이션 리소스
  WidgetSupport/            # 양 앱 target이 공유하는 snapshot publisher
  Tests/                    # 공통 로직 단위 테스트
docs/                       # 운영 문서와 plans 아래 작업 기록
scripts/                    # 빌드와 CloudKit 검증 스크립트
.local/
  backups/                  # Git에서 제외되는 로컬 저장소 안전 백업
  releases/                 # Git에서 제외되는 배포 소스 사본·패키지·검증 증거
```

## 공통 코어

`PlanBaseCore`는 앱 타겟이 사용하는 공개 패키지 제품이다. 실제 모델·서비스와
양 플랫폼에서 재사용하는 소수의 SwiftUI 조각·테마는 내부 호환 타깃
`EasyTaskCore`에서 컴파일한다. AppKit, UIKit, WidgetKit 같은 플랫폼 프레임워크는
코어에 두지 않는다. 배포된 SwiftData 모델의 모듈 정체성을 유지하기 위해
`PlanBaseCore`가 `EasyTaskCore`를 다시 노출한다.

- SwiftData 모델: `Task`, `TaskChecklistItem`, `CalendarEvent`, `TaskTemplate`, `TaskTemplateItem`, `TemplatePlacement`, `DailyReview`, `DiaryBlock`, `DiaryAttachment`, `Memo`, `MemoDrawing`, `MemoChecklistItem`, `TaskCompletionActivity`, `TaskProgressEvent`, `FocusSession`, `SavedTaskCategory`, `SavedTaskRemoval`
- 저장소 구성: 동결된 `EasyTaskSchemaV1`~`V11`, 현재 `EasyTaskSchemaV12`, `EasyTaskMigrationPlan`, `PlanBaseContainerFactory`
- 데이터 무결성: `DataIntegrityService`
- 저장 명령 경계: `PersistenceCommandService`의 명시적 save/rollback
- 동기화 상태: `CloudKitSyncMonitor`, 이벤트별 진행·오류 추적
- 날짜/보드 규칙: `DayKey`, `TaskRules`, `TaskLifecycleService`, `TaskProgressEventRules`
- 제한 조회: `BoundedQueryService`, 날짜 범위 descriptor와 action-time 관계 fetch
- 기록 조회: `ArchiveQueryRules`, `ArchiveFilter`, `ArchiveQuerySession`
- 활동 통계: `ActivityOverviewSession`, 별도 ModelContext의 `ActivityOverviewReader`
- 화면 갱신: `PersistenceViewRevision`, `VisibleDataRefresh`, `planBaseContentIsActive`
- 저장한 작업과 분류는 `SavedTaskLibraryService`, `SavedTaskCategoryService`, `SavedTaskBoardActions`와 공용 화면에서 처리한다.
- `FocusSessionService`와 `LegacyFocusRetirement`는 이전 버전의 기록과 활성 상태 정리를 담당한다.
- 메모: `MemoRules`, `MemoService`, `MemoContentService`, `MemoQuerySession`, `MemoEditorSession`
- 템플릿 규칙: `TemplateService`, `TemplateListRules`
- 캘린더 이벤트 계산: `CalendarEventTimeline`
- 위젯 계약: `CalendarWidgetSnapshot`, `CalendarWidgetSnapshotStore`, `LockScreenWidgetRules`, `PlannerWidgetRules`, `PlanBaseDeepLink`
- `BackupCodec`은 JSON V1~V3을, `BackupPackageCodec`은 패키지 V2~V11을 읽는다. V11은 연결·분류·삭제 표식과 이전 집중 기록을 포함한다.
- 회고 첨부: `DiaryAttachmentService`, 레거시 입력용 `DiaryImageFileStore`
- 한국 특일: 코드 내 기본 목록을 사용하고, 번들에 `SpecialDays.kr.json`이 있으면 이를 우선 사용
- 테마 토큰: `AppTheme`, `CalendarEventPalette`
- 테마 환경설정: `ThemePreferenceStore`가 선택 테마와 테마별 활동 그래프 표시 방식·이모지를 로컬에 즉시 저장하고 iCloud key-value store로 동기화

## 플랫폼 경계

macOS 앱은 `desktop/App`에 둔다.

- 데스크톱 칸반 보드, 캘린더, 기록, 글 메모·체크리스트 편집과 이전 필기 읽기 전용 미리보기를 제공하는 분할형 메모 UI
- AppKit 기반 파일 패널 wrapper
- 데스크톱 전용 드래그/호버 UX
- `CalendarWidgetSnapshotPublisher`로 캘린더와 8일 Task 요약·플래너 미리보기를 App Group에 발행
- 위젯의 캘린더 날짜와 오늘 보드 deep link를 네이티브 화면으로 연결
- Xcode `PlanBase-macOS` 타겟에서 `PlanBaseCore` 패키지 제품에 의존한다.

iPhone·iPad 앱은 `mobile/App`에 둔다.

- `MobileBoardView`는 작업을 할 일·진행 중·완료로 나눠 보여 준다. 왼쪽 위 **회고**는
  보드에서 선택한 날짜의 회고 작성 화면을 열고, 오른쪽 위에는 이월함을 둔다.
- `MobileCalendarView`와 `CalendarMonthPager`는 월간 달력, 일정 편집, 작업 묶음 배치를 제공한다.
  날짜 칸을 왼쪽으로 밀면 다음 달, 오른쪽으로 밀면 이전 달로 이동한다. 연·월과 요일은 제자리에 두고
  날짜와 일정만 움직인다. 화살표와 스와이프는 같은 날짜 이동 처리를 사용하며 여러 달에 걸친 배치 선택을 유지한다.
  요일 아래의 높이를 5주 또는 6주로 나눠 날짜 칸과 일정 막대에 함께 적용한다. 한 주에 54pt를 확보하기
  어려운 경우에만 날짜 영역을 세로로 스크롤하고 마지막 주 아래에 여백을 둔다.
- `MobileArchiveView`의 **날짜로 기록 찾기**는 목록 필터와 무관하게 오늘의 하루 기록을 연다.
  기록이 없는 날로도 이동해 회고를 작성할 수 있다.
- `MobileMemoView`는 검색·고정 목록, 글 메모·체크리스트 자동 저장 편집기와 이전 필기 미리보기를 제공한다.
  목록 오른쪽 위 `MobileSettingsMenu`에서 테마 선택, 활동 그래프, iCloud 동기화 상태와 앱 정보를
  열면 `MobileAppRootView`가 해당 화면을 표시한다. 알림 설정은 기기의 PlanBase 알림 설정으로 연결한다.
- `MobileReviewComposerSheet`: 이미지 첨부 가능한 회고 작성
- `CalendarWidgetSnapshotPublisher`: 캘린더와 8일 Task 요약·플래너 미리보기를 App Group 스냅샷으로 발행
- `TaskNotificationScheduler`: iPhone 로컬 알림 예약·즉시 취소·전체 수렴
- `TaskLiveActivityCoordinator`: 오늘 진행 Task의 Live Activity 시작·갱신·종료와 intent 후 수렴
- `MobileBackupService`: Files document picker를 통한 package 내보내기·검증·비파괴 가져오기
- Xcode `PlanBase-iOS` 타겟과 같은 이름의 공유 scheme을 사용한다.

iOS/macOS Widget Extension 소스는 `mobile/Widget`에 둔다.

- 캘린더 위젯은 소형의 오늘 이벤트 최대 4개, 중형의 적응형 5/6주 그리드와 얇은 기간
  막대, 대형·초대형의 주간 lane·이벤트 제목을 iOS/iPadOS와 macOS에서 공유한다.
- 플래너 위젯은 중형에서 오늘 Task 최대 2개와 미니 월간 달력을 간결하게 보여 주고, 대형·초대형에서는 월간 캘린더와 오늘 Task 최대 6개를 좌우로 보여 준다. 대형 캘린더는 색상 막대, 충분한 폭의 초대형은 일정 제목을 사용한다.
- macOS 앱은 같은 extension을 네이티브 바탕화면·알림 센터 위젯으로 embed한다.
- iPhone·iPad 잠금 화면에는 작업 요약과 별도로 [PlanBase 오늘 일정](CALENDAR_LOCK_SCREEN_WIDGET_GUIDE.md)을 제공한다.
  `accessoryInline`과 `accessoryRectangular`는 캘린더 일정 제목을 최대 1개와 2개씩 표시하고
  `accessoryCircular`는 개수를 표시한다. `planbase://calendar?scope=today` 링크는 앱에서 오늘 날짜를 연다.
  잠금 화면 위젯은 macOS 빌드에서 제외한다.
- iPhone Live Activity는 오늘 미완료 Task의 제목·상태·완료 수치를 제공한다. `todo`에는
  시작/다음, `doing`에는 누적 진행 시간과 완료/다음 intent를 제공한다. 상태 변경은 앱 프로세스의 기존 컨테이너와
  `TaskLifecycleService`를 사용하고, 연속 입력은 action gate로 보호한다.
- 위젯은 SwiftData나 CloudKit을 직접 열지 않고 `group.com.soraul2.easytask`의 JSON 스냅샷만 읽는다.
- 스냅샷 v5에는 선택 테마, 캘린더 범위, 오늘부터 8일간의 최소 Task/Event 요약과
  날짜별 Task 미리보기 최대 6개를 포함한다. Task 제목은 위젯에서 `privacySensitive()`로 보호한다.
- 날짜 탭은 `planbase://calendar?date=yyyy-MM-dd`로 앱의 해당 날짜 캘린더를 연다.
- 잠금 화면 탭은 처리 시점의 오늘을 해석하는 `planbase://board?scope=today`로 보드를 연다.
  명시적 보드 날짜는 `planbase://board?date=yyyy-MM-dd`를 사용한다.
  기존 위젯과 링크를 위해 `easytask://`도 계속 수신한다.
- Xcode `PlanBaseWidgetExtension` 타겟은 `PlanBaseCore` 패키지 제품에 의존하고 각 플랫폼의 `PlanBase.app`에 내장된다.

Apple Watch 앱과 전용 Widget Extension은 `watch/`에 둔다.

watchOS 10은 `WatchCompanionView`에서 로컬 목록·outbox·타이머를 관리하고 iPhone의
`WatchCompanionBridge`/`WatchCompanionService`를 통해 저장한다. 아래 독립 CloudKit 경로는
watchOS 11 이상에 적용한다. 상세 전송·충돌·실기기 인수 절차는 [Watch 운영 문서](WATCHOS.md)를 따른다.

- `PlanBase-watchOS`는 `PlanBaseContainerFactory`로 같은 V12 private CloudKit 저장소를 열어
  iPhone 연결 없이 오늘 작업·일정을 조회하고 작업을 생성하거나 상태를 변경한다.
- 상태 변경은 `PersistenceCommandService`와 `TaskLifecycleService` 경계를 그대로 사용해
  완료 활동과 진행 이벤트를 함께 기록한다.
- `PlanBaseWatchWidgetExtension`은 SwiftData를 열지 않고 Watch 앱이 기기 로컬 App Group에
  쓴 `WatchWidgetSnapshot`만 읽는다.
- 원형·직사각형·인라인·코너 accessory family를 지원하며 `PlanBase-iOS` 앱 번들 안에
  Watch 앱과 확장이 함께 내장된다.

세 앱 타겟은 공통 코어 소스를 직접 컴파일하지 않고 로컬 Swift Package의
`PlanBaseCore` 제품을 링크한다.

## 테마 환경설정 동기화

선택한 앱 테마와 테마별 활동 그래프 표시 방식(색상/이모지), 사용자 이모지는
작은 환경설정으로 다룬다. `ThemePreferenceStore`는 변경을 `UserDefaults`에 먼저
저장하고 `NSUbiquitousKeyValueStore`에 반영한다. 따라서 오프라인이거나 iCloud 상태가
좋지 않아도 현재 기기의 설정은 유지되며, 같은 iCloud 계정의 iPhone·iPad·Mac에서
앱이 활성화되면 외부 변경을 가져온다.

이 경로는 Task·회고 등의 SwiftData/CloudKit private database 동기화와 분리된다.
위젯은 key-value store에 직접 접근하지 않고 기존 App Group snapshot만 읽는다.

테마 목록은 밝은 10개·다크 5개로 구성된다. `apple2020`·`navyBlush`는 `appleSystem`
(Clean White), `solarBerry`는 `maroonEmber`(Apricot)의 별칭으로 인식한다.
앱과 위젯은 `AppThemeColorSet.backgroundGradient(from:to:)`로 배경을 그린다.
겨울 테마 `firstSnow`, `pinkFrost`, `polarNight`는 중간색을 지정한다. 기존 테마는 양 끝 색을 유지한다.
새 ID를 모르는 구버전 앱은 기본 테마로 해석한다. 저장된 snapshot의 테마 ID는 수정하지
않고 팔레트를 조회할 때 별칭을 해석한다. 출처와 배색 기준은 [앱 테마](THEMES.md)를 따른다.

활동 그래프 설정을 통합할 때는 필드마다 기존 정식 키의 유효한 값을 우선하고,
값이 없으면 현재 선택된 과거 테마, 그다음 별칭 ID 정렬 순으로 가져온다. 과거 키는
삭제하지 않으며, 이모지 모드에서 사용하던 암묵적 기본 이모지도 명시적인 값으로
보존한다. 원격의 유효한 정식 키는 기존 동기화 정책대로 우선한다. 이후 들어온 과거
별칭 키는 비어 있는 정식 설정만 채우며 이미 정한 정식 설정을 덮어쓰지 않는다.

`AppThemeColorSet`은 대표색의 버튼 채움(`accentFill`), 버튼 글자(`onAccent`),
표면 위 글자·아이콘(`accentForeground`), 선택 배경(`selectedTab`)을 분리한다.
Live Activity처럼 시스템이 배경 밝기를 정하는 화면에는 `accent(forSystemAppearance:)`를
사용한다. 잠금 화면의 본문·버튼 영역은 밝기별 불투명 표면을 제공해 배경화면과
강조색이 섞이지 않게 한다. 일정 분류 팔레트는 테마 대표색과 독립적이며 여섯 색상 ID의 의미를 유지한다.
흐린 일정도 `eventBackground(at:isDimmed:)`로 실제 불투명 배경을 먼저 결정한 뒤
대비를 만족하는 글자색을 선택한다. 테마 미리보기는 같은 토큰을 쓰는
`ThemePalettePreview`를 양 플랫폼이 공유한다.

## 배포 호환성 식별자

앱 브랜드, 프로젝트, 타깃, scheme, 공개 패키지 제품과 소스 심볼은
`PlanBase`로 통일한다. 아래 값은 이미 배포된 앱과 데이터를 같은 제품으로
인식시키기 위해 변경하지 않는다.

- App Store bundle ID: `com.soraul2.easytask`
- CloudKit container: `iCloud.com.soraul2.easytask`
- App Group: `group.com.soraul2.easytask`
- 백업 UTI와 확장자: `com.soraul2.easytask.backup-package`, `.easytaskbackup`
- 동결된 SwiftData 타입: `EasyTaskSchemaV1`~`V11`, 현재 `EasyTaskSchemaV12`, `EasyTaskMigrationPlan`
- 레거시 저장소·이미지 이관에 사용되는 기존 폴더와 marker 이름

이 값들은 [PlanBaseCompatibility.swift](../shared/Core/Persistence/PlanBaseCompatibility.swift)와
플랫폼 entitlement/Info.plist에만 유지한다. 새 사용자 노출 이름에는 사용하지 않는다.

## 데이터 흐름

V12는 `Task`와 `TaskTemplate`을 새 타입으로 교체하고 `SavedTaskCategory`와 `SavedTaskRemoval`을 추가한다.
V11의 `quickEntryAlias`를 그대로 사용한다.
`SavedTaskShortcutRules`가 정규화·검색·정확한 일치를 담당하고, 양 플랫폼은 공용
controller와 후보 UI를 사용한다. 정확한 입력어 하나 또는 명시적으로 선택한 후보만
작업을 생성한다. 동기화로 같은 입력어가 생겨도 자동 삭제하거나 임의 선택하지 않는다.
후보는 `/` 진입 시 불러오고 저장 알림·동기화 이벤트 및 제출 시 다시 확인한다.
백업 V10부터 입력어를 포함하며, 이전 DTO의 필드 부재는 현재 입력어 보존,
새 DTO의 빈 문자열은 명시적 해제를 의미한다.

1. iOS, macOS와 watchOS 11 이상 앱은 `PlanBaseContainerFactory`에서 같은 V12 스키마와 private CloudKit 설정을 사용하는 컨테이너를 생성한다.
2. 저장소는 V1 → V2 → V3 → V4 → V5 → V6 → V7 → V8 → V9 → V10 → V11 → V12 순서로 이동하며 이미 배포된 V1~V11 정의는 수정하지 않는다.
   TemplatePlacement 도입 전의 초기 macOS 저장소는 별도 레거시 브리지를 거친다.
3. 앱 시작 시 무결성 정리를 하나의 저장 명령으로 실행하고, 레거시 이미지 이관 뒤 seed와 lazy archive 규칙을 실행한다.
4. 사용자는 칸반에서 날짜별 작업을 추가하고 상태를 변경한다.
5. 완료된 작업은 당일에는 보드에 남고, 이후 조회 시 보관 흐름으로 이동한다.
   이월함의 `오늘로`는 배치일을 오늘로 옮기고 상태를 할 일로 되돌린다.
   `원래 날짜에 모두 완료`는 배치일을 바꾸지 않고 각 작업의 `plannedDayKey`를
   `completedDayKey`로 사용하며, `completedAt`에는 실제 처리 시각을 기록한다.
   과거 보드의 일반 완료는 `오늘 완료`로 표시하고 실제 처리일을 완료일로 기록한다.
   미완료 작업 메뉴의 `선택한 날짜에 완료로 기록`은 선택한 과거 계획일을 완료일로
   지정한다. `TaskCompletionRules`로 날짜를 확인하며, 알림 확인창에서도 선택한
   날짜를 유지한다. 두 단일 완료 방식 모두 실행 취소가 가능하고 완료 카드에는
   계획일·완료일을 함께 표시한다. 실제 처리 시각·진행 종료·captured 활동일은 현재 시각을 유지한다.
6. 캘린더 이벤트는 기간 이벤트로 보이며, 작업 세부 계획은 보드에서 조정한다.
7. 회고는 날짜별 `DailyReview`로 저장되고 기록 탭에서 완료 작업과 함께 검색된다.
8. 새 회고 이미지는 `DiaryAttachment.data`에 external storage로 저장되고 파일명 필드는 이관 입력으로만 사용한다.
9. 메모는 날짜·Task·회고와 독립적으로 글 메모·체크리스트를 작성하며 600ms 자동 저장과 상단 고정을 제공한다. 이전 버전의 필기는 읽기 전용으로 보존한다.
10. 백업 V11은 `manifest.json`, `records.json`, `attachments/`로 구성된 `.easytaskbackup` 패키지이며 V2~V11을 읽는다.
11. 각 기기에서 이전 버전이 남긴 타이머만 한 번 종료 처리한다. 저장된 `FocusSession`은 기록·백업·동기화에 유지한다.
12. `Task.reminderAt`이 알림 원본이자 설정 기록이고 iPhone의 pending notification은 재생성 가능한 로컬 캐시다.
    미완료 미래 알림만 예약한다. 완료 전환은 값을 보존하되 미래 알림일 때 확인창을 표시하고,
    저장 성공 직후 신규·레거시 식별자의 pending/delivered 요청을 제거한다. 재개 시 미래 값만 다시 예약한다.
13. 보드는 선택 날짜, 달력은 한 달 화면마다 5~6주(최대 42일)를 조회한다. iPhone·iPad에서 가로로 미는 동안만
    이동 방향의 달을 한 화면 더 불러온다. 이동을 마치면 도착한 달의 조회 결과를 재사용하고, 취소하면 원래 달을 유지한다.
    작업 묶음의 날짜를 고를 때는 월별 일정과 배치 내역을 새로 조회하지 않는다. iOS 보드·달력은 데이터나 날짜가 바뀌면
    활성 화면에서 갱신한다. 기록은 완전한 날짜 그룹 30개, 메모는 40개씩 조회한다.
14. iPhone과 macOS 앱은 이벤트 변경·앱 활성화·CloudKit import 뒤 캘린더 snapshot을,
    Watch 앱은 당일 최소 snapshot을 각 기기의 App Group에 갱신하고 WidgetKit 타임라인을 다시 요청한다.

## 저장과 동기화 런타임

- 컨테이너 개방 실패는 앱을 종료하지 않고 원인과 재시도 버튼이 있는 복구 화면으로 표시한다.
- 주요 생성·수정·이동·삭제는 `PersistenceCommandService`를 거쳐 저장하며 실패 시 해당 명령을 rollback한다.
- CloudKit setup/import/export 이벤트는 식별자별로 추적한다. 동시에 실행 중인 이벤트가 있으면 동기화 중 상태를 유지한다. 같은 종류의 후속 작업이 성공하면 그 작업 시작 전에 끝난 실패를 해제한다. 병렬로 겹친 작업이나 다른 종류의 실패, 별도 데이터 점검 오류는 유지한다. 이벤트 시각으로 늦게 전달된 이전 실패도 구분한다.
- 성공한 import 뒤 무결성 정리를 같은 저장 명령 안에서 실행한다. 정리나 저장이 실패하면 변경을 남기지 않는다.
- iOS는 앱이나 해당 화면이 비활성 상태이거나 글을 입력하는 동안 예약된 두 검사를 보류한다. 활성 상태로 돌아오고 입력이 끝나면 마지막 요청을 재개한다. 이미 시작한 동기식 저장 명령은 끝까지 실행한다.
- iOS·macOS는 같은 import와 같은 컨텍스트의 일반 검사가 성공하면 그 뒤의 완료 기록 보완에서 중복 검사를 줄인다. 같은 저장소에 추가 저장이 있거나 미저장 편집, 새 요청, 보류 전환, 보완 기록 생성 등이 있으면 다시 검사한다.
- 앱 활성화, 자정, 시스템 시간대 변경 때 오늘 키를 갱신한다. 사용자가 오늘 보드를 보고 있었다면 새 오늘을 따라가고, 과거·미래 날짜를 보고 있었다면 날짜 키를 보존해 새 시간대에서 다시 구성한다.
- 동기화 상태 화면은 iCloud 계정 상태, 진행 여부, 최근 성공 시각, 동기화 오류와 데이터 정리 오류를 구분해 표시한다.
- 작업 상세는 `TaskEditingService`가 편집 시작 당시의 Task와 체크리스트 값·물리 ID·수정 시각을 저장 직전에 재검증한다. 동시 완료·날짜 이동·체크 항목 추가·삭제·대표 교체가 있으면 초안을 유지하고 저장을 거절한다. `TaskEstimateRules`는 기존 저장한 작업·템플릿과 동일하게 비어 있거나 0 이상의 분 값을 허용하며, 표시용 합계 overflow는 원래 값을 수정하지 않고 안내한다.
- 회고 편집은 `DiaryReviewEditingBaseline`과 `saveEditedReview`를 사용한다. 사용자가 처음 불러온 사진 중 명시적으로 제거한 항목만 삭제하고 이후 수신된 새 사진은 보존한다. 기존 사진·본문·제목·레거시 참조의 동시 변경이나 삭제는 충돌로 안내하며 입력 초안을 유지한다.
- 앱 루트는 전체 모델을 상시 구독하지 않는다. 데모 seed는 로컬 demo 정책에서만 일회성 fetch하고 lazy archive는 미보관 완료 후보만 조회한다.
- 저장 명령은 실제 변경 모델의 영역(작업·일정·템플릿·메모·회고)을 포함해 알림을 게시한다. 무변경 명령은 알리지 않고, 각 소비처는 필요한 영역만 갱신한다. 명령 직전에 따로 저장한 대기 편집은 후속 명령 실패 시에도 해당 영역을 알린다.
- CloudKit import는 이미 저장된 레코드도 포함하므로 정리 결과가 무변경이어도 `invalidating: .all`로 갱신한다. 영역 정보 없는 기존 백업/import 알림도 모든 영역에 적용한다.
- 기록·메모 세션은 이미 불러온 페이지 깊이를 유지하며, 메모 갱신 실패 시 기존 목록과 재시도 위치를 보존한다. 하루 기록의 진행 시간은 실제 시작·닫힌 구간이 있는 날짜만 계산하고 달력의 하루 경계를 사용한다.
- 메모는 필기·체크리스트를 모두 읽은 뒤 편집을 허용한다. 읽기 오류를 빈 데이터로 저장하지 않는다. 메모 선택과 뒤로 가기는 `MemoEditorSession.flush()` 성공을 확인하며 실패한 초안과 대기 중 고정 변경은 재시도까지 유지한다. macOS에서 탭을 떠날 때 저장에 실패한 세션은 앱 루트가 보관한다. 저장에 성공한 세션은 해제해 다음 진입에서 최신 데이터를 읽는다.
- 새 메모는 글 메모·체크리스트 중 선택한다. 빈 화면에는 두 유형의 직접 생성 버튼을 제공한다. 빈 초안에서만 유형을 다시 선택할 수 있고, 의미 있는 내용을 입력한 뒤에는 해당 편집기를 유지한다. 선택·취소·빈 체크 항목만으로는 레코드를 생성하지 않는다. 저장한 메모의 내용을 모두 지워도 저장된 편집 유형은 유지한다. 이전 필기 전용 메모는 빈 필기도 포함해 읽기 전용으로 연다.
- `MemoTypeRules`는 실제 텍스트·체크리스트·이전 필기 내용으로 단일/복합 표시 정책을 계산한다. 영속 `preferredModeRawValue`와 기존 `drawing` raw value는 유지한다. 복합 메모는 글·체크리스트를 편집하고 실제 필기가 있을 때만 이전 필기 보기로 전환한다. 구버전 기기가 추가한 필기는 읽기 전용으로 보존하며 신규 필기 작성·지우기는 제공하지 않는다.
- 메모 체크리스트의 빈 입력 행은 DB에 저장하지 않고 화면 draft로 유지한다. 저장 후 갱신에서도 원래 ID·완료 상태·순서를 보존하고 같은 ID의 원격 항목과 중복하지 않는다.
- 편집 세션은 갱신 알림과 저장 직전에 수정하지 않은 종류의 최신 내용을 읽어 합친다. 로컬 초안은 유지하고 다른 종류의 동기화 내용을 오래된 스냅샷으로 덮어쓰지 않는다. 같은 종류의 동시 편집은 기존 저장·수렴 정책을 따른다.
- 동기화로 물리 레코드가 바뀌면 논리 ID의 활성 후보를 기존 `DataIntegrityService` 순서로 선택해 편집 세션을 최신 대표에 연결한다. 고정만 저장하는 경우에도 적용하며, 이미 supersede된 원본은 수정하지 않는다. 활성 레코드가 사라지면 자동 복원하지 않고 초안을 유지한 채 저장 실패를 알린다.
- 메모 저장·읽기가 실패하면 남은 초안을 텍스트로 복사하거나 새 논리 ID의 메모로 복구할 수 있다. 복구는 체크 항목 ID를 새로 만들고 이전 필기와 고정 상태를 한 명령에서 저장하며 실패하면 초안을 유지한다. 초기 로드가 불완전하면 누락 가능성을 확인받는다. 초안 폐기는 명시적인 확인 뒤 세션만 비우며 저장된 원본을 삭제하지 않는다.
- 메모 목록은 페이지에 속한 ID의 체크리스트와 이전 필기 갱신 시각으로 `MemoListSummary`를 만든다. 필기 원본은 보이는 행에서만 최대 240px 미리보기로 변환한다. iOS·macOS 모두 이전 필기는 읽기 전용이며 일반 편집 저장은 필기 레코드를 교체하지 않는다. 스키마·백업·무결성 정리에는 호환용 필기 모델을 유지한다.

## 화면 갱신과 반응성

iOS 루트는 선택한 탭에 `planBaseContentIsActive`를 전달한다. 좁은 캘린더의 월간·상세 전환도
같은 활성 상태를 사용한다. 탭마다 화면 계층을 유지해 편집 세션·검색·선택 날짜·스크롤 상태를 보관한다.

- `planBaseStartupContext`는 iPhone·iPad, Mac 기본 창에 초기 준비를 마친
  동일한 화면용 ModelContext를 전달한다. SwiftUI의 `modelContainer`도 기본 컨텍스트를
  설정하므로 명시한 화면 컨텍스트를 뷰에 더 가까운 위치에 주입한다. 이렇게 해야
  앱 시작 시 연결한 Watch·인텐트와 화면 관찰자가 동일한 저장 알림을 받는다.
- `PersistenceViewRevision`은 해당 ModelContext의 명령 저장·직접 저장·자동 저장과 성공한
  CloudKit import, 날짜·시간대 변경을 관찰한다. 필요한 데이터 영역의 변경만 revision에 기록하고,
  저장 알림의 모델 정보를 알 수 없을 때는 누락을 막기 위해 전체 영역을 갱신 대상으로 처리한다.
- `refreshVisibleData`는 비활성 화면에서 revision을 기록하되 조회를 미룬다. 활성 화면·앱 전경에서
  날짜 등의 요청 키, revision, 전경 복귀 여부를 확인해 갱신한다. 일반 bounded fetch는 UI의
  ModelContext에서 실행하므로 모든 화면 조회가 백그라운드로 옮겨진 것은 아니다.
- 보드·캘린더·날짜 상세는 범위 조회 결과를 보관한다. 캘린더 상세의 작업 정렬 결과는 표시별로
  반복 계산하지 않는다. 템플릿 관계는 필요한 시점에 해당 ID로 조회한다.
- `ActivityOverviewSession`은 별도 실행 영역에서 생성한 `ActivityOverviewReader`의
  `@ModelActor`·ModelContext로 활동 통계를 조회·집계한다. UI context의 저장 대기 변경은 값과
  식별자로 전달하고 SwiftData 모델 객체를 실행 영역 사이에 넘기지 않는다. 데이터 revision,
  날짜·달력·표시 주 수·대기 변경이 같으면 결과를 재사용하며 취소된 요청의 결과는 적용하지 않는다.
- `ArchiveQuerySession.refreshIfNeeded`는 변경 없는 재진입에서 결과와 페이지 깊이를 재사용한다.
  화면 진입과 가시성 관찰이 같은 요청을 보내면 진행 중인 읽기와 실패 안내를 유지한다. 새 저장,
  필터 변경, 미저장 편집, 취소 후 복귀와 명시적인 재시도는 다시 읽을 수 있다.
- 하루 활동은 `DailyProgressIndexReader`가 별도 컨텍스트에서 기간 내 진행 이력을 한 번만 읽고
  필요한 작업의 이전 이력을 보충한다. 날짜별 계산과 정렬에는 값만 전달한다. 화면 컨텍스트에서는
  작업과 집중 기록을 논리 ID 100개씩 읽고, 서로 다른 날짜의 완료 활동과 과거 완료 작업을 중복으로
  표시하지 않는다. 검색어가 있을 때만 체크리스트를 읽는다.
- 메모는 기존 `MemoEditorSession`의 초안 보존·외부 변경 병합 규칙을 유지한다.
- iOS 가져오기는 입력·비활성 상태에서 요청을 보류한다. 일반 무결성 검사와 완료 활동 보완은
  각각 별도 `ImportReconciliationWorker`의 전용 ModelContext에서 실행한다. 활동 보완은
  완료 작업을 200개씩 읽는다. 일반 검사에는 여러 테이블의 중복과 부모 관계가 필요하며
  CloudKit 완료 알림만으로 모든 변경 UUID를 알 수 없어 전체 관계를 검사한다.
  저장 직전까지 취소, 다른 컨텍스트 저장, 편집 시작을 감시하고 오래된 결과는 취소·재요청한다.
  앱에는 변경한 영구 ID를 전달해 이미 등록된 행만 200개씩 다시 읽는다. 편집 중인 값은 제외한다.
  같은 가져오기의 일반 검사가 끝나기 전에 활동 보완 시각이 되어도 둘을 동시에 스캔하지 않는다.
- `CalendarWidgetSnapshotPublisher`는 화면 재계산마다 모델 비교 문자열을 만들지 않는다.
  작업·일정 저장, 성공한 import, 테마·날짜·시간대 변경, 앱 활성화로 발행을 요청한다.
  150ms 요청 병합과 순차 쓰기 보호를 유지한다. iOS 전경에서는 정리 완료 시점에 저장과
  가져오기 요청을 합치고 입력 중 강제 갱신 요청도 보존한다. 비활성 앱에서는 이미 도착한
  저장·가져오기 알림을 기준으로 갱신을 시도한다.

이 정책은 화면 조회·집계·위젯 발행 비용을 줄이는 구조다. CloudKit의 네트워크 동기화 주기나
import 후 무결성 수렴 규칙을 바꾸지 않는다. 이전 측정은
[2026-09-28 결과](plans/active/TAB_RESPONSIVENESS_AND_FOCUS_2026_09_28_RESULTS.md),
가져오기와 기록 화면의 후속 측정은 [P0~P3 결과](plans/active/PLANBASE_P0_P3_RESULTS.md)를 참조한다.

## 저장한 작업과 날짜별 카드

- `TaskTemplate.id`가 원본의 논리 ID다. `savedItemId`가 실제 내용을 가진 `TaskTemplateItem`을 지정한다.
  `Task.savedTaskId`가 원본을 참조한다. `sourceTemplateItemId`는 적용 당시의 항목 출처이며 배치 해제 뒤에도 유지한다.
  등록·해제는 `listingUpdatedAt`, 분류는 `categoryUpdatedAt`, 카드 연결은 `savedLinkUpdatedAt`으로 순서를 판정한다.
  연결을 바꿀 때 `Task.updatedAt`을 그대로 두어 완료 실행 취소와 편집 충돌 검사를 보호한다.
- 카드를 처음 저장할 때 같은 카드에서 생성한 원본과 항목은 각각 동일한 논리 ID를 얻는다. 물리 ID는 별도로 부여한다.
  기존 카드의 제목으로 자동 연결하지 않는다. `setSaved`는 목표 상태와 사용자가 본 원본·항목·버전을 다시 확인한다.
  원본 추가와 연결은 한 번에 저장한다. 이후 날짜별 카드는 본문·체크리스트를 복사하고, 알림·상태·진행·완료 기록은 복사하지 않는다.
- 보관함 전용 원본과 일반 묶음을 분리한다. 구버전 단일 항목 템플릿은 실제 사용 시 해당 항목을 겸용으로 고정한다.
  해제하면 같은 원본을 보는 모든 카드와 빠른 입력에서 제외한다. 명시적 삭제만 `SavedTaskRemoval`로 기록한다.
  미도착 항목은 대기 상태로 유지한다. 삭제된 전용 원본의 본문을 새 백업에 다시 포함하지 않는다.
- 저장한 작업과 템플릿은 V12의 같은 `SavedTaskCategory` 목록과 `TaskTemplate.categoryId`를 쓴다.
  분야와 세부 분류는 최대 두 단계다. 기본 제안은 선택할 때 고정된 ID로 저장한다.
  상위 분야 필터는 직속·하위 원본을 모두 포함한다. 분류 삭제 시 일반 템플릿과 저장 해제한 원본도 같이 옮기고
  늦게 도착한 변경은 삭제 표식의 `replacementId`를 따라 처리한다.
- 분류는 원본 하나에 하나씩 지정한다. 두 목록에 함께 보이는 원본은 분류가 함께 바뀌며 저장한 작업만 삭제하면
  남아 있는 템플릿의 분류는 유지된다. 일반 템플릿을 분류해도 보관함 등록 상태와 날짜별 배치는 바뀌지 않는다.
  편집과 일괄 이동은 선택 당시의 분류 ID와 수정 시각을 재검증한다. 복제는 분류를 이어받고 ‘이번에만 조정’은 원본을 수정하지 않는다.
  빌드 110의 백업 검증기는 일반 템플릿의 분류 필드가 비어 있어야 한다고 가정한다. 새 분류를 사용한 백업은
  템플릿 분류를 지원하는 앱에서 가져온다. 패키지 V11과 JSON V3의 필드 구성은 그대로다.
- 보드는 표시할 카드의 원본과 항목만 묶어서 조회한다. 보관함은 정렬된 값 목록에서 검색·즐겨찾기·분류를 함께 적용한다.
  추가 여부는 시트 수명 안에서 날짜와 원본 ID 조합으로 구분한다. 같은 날 반복하려면 ‘한 번 더 추가’를 선택한다.
- 보관함의 완료 횟수는 `SavedTaskCompletionService`가 별도 읽기 컨텍스트에서 계산한다.
  `Task.savedTaskId`와 `sourceTemplateItemId`가 원본과 해당 항목에 모두 일치하고 유효한 `TaskCompletionActivity`가
  있는 카드만 논리 ID당 한 번 센다. 마지막 완료일은 활동 날짜 중 가장 최근 날짜다. 같은 카드의 재완료와
  실행 취소는 남은 활동으로 계산한다. 보관 처리한 카드는 포함하고, 삭제되어 출처를 확인할 수 없는 카드는 제외한다.
  원본에 누적값을 저장하지 않으며 보관함 검색과 빠른 입력은 활동을 다시 조회하지 않는다.
- 입력어 후보를 선택하면 표시했던 원본 항목 ID를 실행 직전에 다시 검증한다. 해제된 원본의
  입력어를 다른 작업에서 쓰고 있다면 원래 입력어를 유지한다. 다시 등록할 때 충돌을 확인한
  사용자가 동의한 경우에만 재등록하는 원본의 입력어를 비운다. 충돌이 이미 풀렸다면 보존한다.

## 이전 집중 기록

앱의 저장소가 열린 뒤 기기별 활성 상태와 종료 초안을 확인한다. 기한이 지난 집중은 마감 시각에 종료하고,
진행·정지 중인 집중은 최초 정리 시각을 고정해 양수 구간만 저장한다. 휴식이나 0초 구간은 기록을 만들지 않는다.
이전 파일과 물리 ID가 충돌하거나 저장에 실패하면 파일을 보존하고 다시 시도할 수 있다.
저장 후 세션·물리 ID·revision을 다시 확인한 뒤 같은 파일만 지운다. 일반 작업의 상태나 진행 이력은 변경하지 않는다.

이전 집중 알림과 토큰만 정리하고, 이미 발급된 집중 인텐트는 명령을 실행하지 않는다.
`TaskLiveActivityCoordinator`는 남아 있는 집중 전용 카드를 종료하고 보드의 일반 작업 표시를 이어 간다.
과거 구간은 양수 기록이 있는 날짜에 ‘이전 집중 기록’으로 따로 표시한다.
Watch 기기와 iPhone의 전송 경로는 [Watch 운영 문서](WATCHOS.md)를 따른다.

## 무결성 규칙

- `id`는 기기 간에 유지되는 논리 ID이고 `instanceID`는 물리 레코드를 구분한다.
- 같은 논리 ID나 자연 키가 중복되면 가장 큰 `(updatedAt, instanceID)` 후보 자체가 대표 레코드가 된다.
- 이전 후보의 스칼라는 덮어쓰지 않고 `supersededAt`만 표시해 각 `instanceID`의 원본을 보존한다.
- 날짜별 회고는 `dayKey`, 기본 템플릿과 항목은 `seedKey`를 자연 키로 병합한다.
- 중복 레코드는 즉시 삭제하지 않고 참조를 대표 레코드로 옮긴 뒤 `supersededAt`으로 표시한다.
- 상태, 우선순위, 이벤트 색상, 날짜 키와 UUID 참조는 앱 시작과 백업 직전에 정리한다.
- 템플릿 배치 소속의 원본은 `Task.templatePlacementId`이며, 백업의 `taskIds`는 내보낼 때 계산하는 호환 값이다.
- 체크리스트는 `TaskChecklistItem.taskId`로 Task에 연결한다. 날짜 이동, 이월, 완료·재개는 연결과 항목 완료 상태를 유지하고 Task 삭제만 연결 항목을 함께 삭제한다.
- 모든 체크리스트 항목이 완료돼도 상위 Task 상태는 자동 변경하지 않는다. 빈 제목은 비활성화하고, 상위 작업이 확인된 활성 항목 순서는 100 단위로 다시 계산한다.
- `진행 중` 카드에서는 체크리스트를 펼쳐 완료 상태만 바로 바꿀 수 있다. 항목 추가·수정·삭제·정렬은 작업 상세에서만 처리하고 iOS는 한 번에 한 카드만 펼친다.
- 상태 전환은 `TaskLifecycleService`에서 Task 변경과 `TaskProgressEvent` 기록을 한 저장 명령으로 처리한다. started/stopped 이벤트의 논리 중복은 결정적으로 수렴하며, 구버전 기기에서 닫힌 구간은 임의 시간을 합성하지 않고 시간 미상으로 표시한다.
- macOS·iOS 보드의 단일 완료는 `TaskCompletionUndoService`가 15초간 기기 로컬 취소 영수증을 제공한다. Task와 관련 기록이 완료 직후 버전 그대로일 때 이번 완료에서 새로 만든 활동·종료 이벤트만 비활성화하고 이전 상태·순서를 복구한다. 일반 재진행은 과거 완료 이력을 보존한다. [완료 취소의 범위와 검증](plans/active/KANBAN_FLOW_IMPROVEMENT.md)을 따른다.
- 취소된 captured 기록과 같은 완료 시각의 legacy 활동, 같은 종료 시각의 compatibility 진행 경계가 늦게 들어오면 비활성 원본을 근거로 정리한다. 취소 전 백업을 명시적으로 병합하는 것은 기존 기록 복원 정책을 따른다.
- 완료 기록을 보완할 때 현지 날짜와 UTC 날짜가 다르더라도 같은 작업의 유효한 실제 완료가 1초 이내에 있으면 보완 기록을 새로 만들지 않는다. 취소된 실제 완료도 같은 기준을 적용한다. 무결성 검사는 저장된 활성 기록만 정렬하고 저장 전 변경과 재활성화는 별도로 처리한다. 이전에 비활성화한 기록은 보존한다.
- 템플릿은 체크리스트 제목과 순서만 저장하며 적용 시 모든 항목을 미완료로 생성한다.
- 메모 중복은 같은 `id` 내에서 가장 최신 `updatedAt`을 우선하고 `instanceID`로 결정적으로 수렴한다.
- 필기는 메모당 활성 `MemoDrawing` 하나로 수렴하고, 메모 체크리스트는 빈 제목을 비활성화하고 상위 메모가 확인된 항목 순서를 100 단위로 정규화한다.
- 첨부는 `reviewId`로 대표 회고에 재연결하며 MIME, 크기, SHA-256을 원본 데이터에서 다시 계산한다.
- 활성 첨부는 회고당 최대 10개이며, 백업 병합은 무결성 정리 후의 최종 개수를 저장 전에 다시 검증한다.
- 백업 병합은 `(id, instanceID)` 후보를 보존하고 최종 저장 전에 같은 무결성 규칙으로 수렴시킨다.
- 완료·재개는 `Task.reminderAt`을 지우지 않는다. 완료 또는 과거 시각은 예약 집합에서만 제외하고,
  사용자가 알림 토글을 명시적으로 끈 경우에만 값을 `nil`로 만든다.

### 동기화 중 연결과 이전 비활성 기록

CloudKit의 가져오기 한 번이 끝나도 다른 기록은 다음 묶음에서 도착할 수 있다. 시작·동기화·병합에서 `DataIntegrityService`의 기본 범위는 `live`다. 상위 작업·메모·회고·일정이 보이지 않아도 연결 UUID와 유효한 하위 기록을 보존한다. 대표가 확정된 중복은 기존 규칙으로 다시 연결하고 명시적 삭제는 해당 삭제 명령이 처리한다. 기존 고아 정리는 전체 내용이 검증된 교체용 스냅샷(`closedSnapshot`)에 한정한다. `export`는 필요한 연결이 아직 없으면 정규화·저장 전에 중단한다. 오래 기다렸다는 이유만으로 기록을 비활성화하지 않는다.

iOS와 macOS의 기록 메뉴에서 **숨겨진 기록 복구**를 연다. 별도 읽기 컨텍스트로 작업·메모 체크리스트와 회고 사진을 검사한다. 비활성화 시각과 수정 시각이 같은 것은 이전 정리의 단서일 뿐이다. 상위 기록과 논리·물리 식별자가 유일하고 내용이 검증된 행만 후보로 제시한다. 선택한 값과 상위 기록을 새 컨텍스트에서 재검사하고 사진 한도까지 통과하면 한 번에 저장한다. 이미 삭제된 행이나 지워진 연결은 생성하지 않는다. 복구를 원하지 않는 후보는 그대로 둔다.

사용자가 활성 체크 항목이나 사진을 직접 지울 때는 같은 상위 기록·논리 ID를 가진 비활성 사본도 확인한다. 기존 중복 정리 시각이 원본의 수정 시각과 일치하는 사본은 같은 저장 명령에서 비활성화 시각만 삭제 시각으로 갱신한다. 두 시각이 1ms 미만으로 겹치면 수정 시각에서 2ms 뒤로 구분해 기록한다. 원본과 수정 시각, 다른 논리 ID의 복구 후보를 유지한다. 과거 버전의 삭제나 다른 기기에만 있는 사본의 비활성 사유는 추정하지 않는다.

## 이미지와 백업

- PNG, JPEG, HEIC만 허용하며 20MB 이하인지와 ImageIO 실제 디코딩 가능 여부를 저장 전에 확인한다.
- 목록과 작성 화면의 미리보기는 원본을 직접 디코딩하지 않는다. iOS는 최대 1,280px, macOS는 최대 1,600px로 백그라운드 다운샘플하고 제한된 메모리 캐시와 진행 중 요청 병합을 사용한다.
- Mac 메모의 PencilKit 미리보기는 처음 열거나 필기 데이터가 바뀔 때 만들고 긴 변을 최대 1,800px로 제한한다. 원본 필기 데이터는 바꾸지 않는다. 메모 목록의 텍스트 미리보기는 최대 240자와 생략 표시이며 검색·편집은 전체 원문을 사용한다.
- 기록 화면은 회고별 첨부·레거시 블록 인덱스를 한 번 구성해 카드마다 전체 배열을 반복 검색하지 않는다.
- 새 이미지 추가·삭제는 회고 본문과 한 번의 SwiftData 저장으로 확정되어 별도 고아 파일을 만들지 않는다.
- V2의 `imageFileNames`와 이미지 `DiaryBlock`은 V3 개방 후 앱 지원 폴더에서 점진적으로 옮긴다.
- 누락되거나 손상된 기존 파일은 참조를 지우지 않고 다음 실행에서 재시도하며, 모두 옮긴 회고만 레거시 참조를 정리한다.
- 기존 이미지가 10개를 넘으면 처음 10개까지만 옮기고 초과 참조는 보존한다. 배열과 block-only 참조를 함께 표시하며 미해결 레거시 항목은 삭제해 백업 차단을 해소할 수 있다.
- 미해결 레거시 항목이 남은 동안 canonical 이미지 추가·삭제는 잠그고, 마지막 항목을 정리해 저장할 때 기존 메타데이터와 이미지 블록을 제거한다.
- 백업 V11은 records와 각 첨부의 크기·SHA-256, MIME, Task/체크리스트 참조, 메모·필기·메모 체크리스트·진행 이벤트·집중 기록 식별자와 빠른 입력어 무결성을 전부 확인한 뒤 비파괴 병합한다.
- 회고가 대표 ID로 재연결된 첨부는 병합 전 공통 부분집합과 병합 후 전체 incoming 부분집합의 상대 순서가 일치해야 한다.
- 다만 로컬 첨부가 백업 후보보다 최신이면 해당 후보는 과거 순서 검증에서 제외해 최신 로컬 정렬을 보존한다.
- `.easytaskbackup`은 `public.package` 계열의 고정 UTI로 등록해 Finder와 파일 패널에서 하나의 패키지로 다룬다.
- `BackupTransferService`는 저장된 사진의 개수와 총 바이트를 100건씩 조회해 내보내기 전에 표시한다. 사진 제외 시 원본은 건드리지 않으며 회고 본문은 내보낸다. 글과 필기 등 별도 메타데이터 용량은 사진 용량에 포함되지 않는다.
- 원본 총량 200MiB까지는 일반 패키지 V11을 쓴다. 초과하면 `BackupArchive`가 동일한 V11 기록과 전체 목록을 유지하고 사진은 최대 200MiB씩 나눠 `part-000001`부터 저장한다. `volumes.json`에는 분할 형식 버전, 전체 백업 UUID, 총 묶음 수, 목록 해시와 순번을 담는다. 각 사진은 한 묶음에 온전히 남는다. 분할본을 지원하는 앱에서 패키지 전체를 선택해야 한다.
- 사진을 읽는 컨텍스트는 원본 한 장을 읽고 해제한다. 전용 작업자는 임시 패키지를 다시 열어 모든 파일을 검증한 뒤 같은 볼륨에서 원자적으로 교체한다. iOS는 검증된 패키지를 시스템 파일 선택기에 넘긴다. 최종 외부 위치의 실제 복사는 파일 제공자가 담당한다.
- 가져오기는 분할본의 누락·중복·다른 묶음 혼입을 검사하고 병합 시 본문과 사진을 다시 대조한다. 한 번 저장하기 직전 취소와 경쟁 저장 여부를 확인한다. 기존 패키지 V2~V11 및 JSON V1~V3도 읽을 수 있다. JSON의 이미지 참조는 원본을 포함하지 않으므로 누락 파일을 보고하고 결정적 `instanceID`로 병합한다.

### 비밀번호가 있는 백업

- 같은 확장자 안에서 `protection.bin`의 `PBEX` 네 바이트, 버전 1 한 바이트, 무작위 salt 16바이트로 보호 형식을 구분한다. 비밀번호는 한글 정규화 NFC 뒤 UTF-8로 처리한다. Apple CommonCrypto의 PBKDF2-HMAC-SHA256에 버전별 고정 반복 횟수 600,000을 적용해 256비트 키를 얻는다. 파일이 반복 횟수를 정할 수 없다. [OWASP의 PBKDF2 설정 참고](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html#pbkdf2).
- [Apple CryptoKit AES.GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm)으로 목록, 본문, 묶음 표식과 사진을 각각 암호화한다. 각 파일의 결합 형식은 12바이트 난수 nonce, 암호문, 16바이트 태그 순서다. 추가 인증 데이터는 `PlanBase backup`의 UTF-8과 0바이트 하나, 원래 헤더, 패키지 내부 상대 경로의 UTF-8을 순서대로 붙인다. 패키지 이름은 바꿀 수 있다. 내부 파일명과 위치를 바꾸면 검증에 실패한다. 파일 수, 대략적인 크기와 묶음 구조는 공개된다.
- 보호된 패키지의 `manifest.bin`, `records.bin`, `volumes.bin`과 `asset-N.bin`에는 암호문을 바로 쓴다. 원본 파일명, UUID, 사진과 메모는 공개 이름이나 평문 임시 파일에 쓰지 않는다. 인증에 성공한 메모리 안의 내용에 기존 형식·용량·이미지·연결 검증을 적용한다. 앱은 비밀번호나 복구 키를 저장하지 않는다. 비밀번호를 잊으면 파일을 복구할 수 없다. 보호를 끈 일반 파일은 별도 비밀번호 없이 열 수 있다.
- 백업 가져오기 전에 잔여 집중 상태를 정리한다. 저장 직전 새 상태가 발견되면 병합을 중단하고 재시도를 안내한다. 기존 백업의 알림·기록을 유지하며, 구형 DTO에 없는 선택 필드가 새 연결·분류·해제를 덮어쓰지 않도록 한다.

## 초기 macOS 저장소 브리지

- `PlanBaseContainerFactory.makeAppPersistent`는 앱 저장소를 열기 전에 초기 macOS 스키마인지 검사한다.
- 해당하는 경우 SQLite 원본과 WAL/SHM, 검증된 JSON 스냅샷을 `EasyTaskLegacyBackups`에 먼저 보존한다.
- 원본 백업이 끝난 뒤 현재 스키마 저장소를 만들고 기존 레코드를 비파괴 병합한다.
- 병합이 끝나기 전에는 pending marker를 유지한다. 중단되면 다음 실행에서 불완전한 현재 저장소만 버리고 보존된 스냅샷으로 재시도한다.
- 성공 후에도 원본 백업은 자동 삭제하지 않는다. 테스트용 `makePersistent`는 이 앱 시작 전용 브리지를 실행하지 않는다.

## macOS 배포 경계

- macOS Debug 빌드는 기존 개발 데이터와 병행 실행을 위해 `com.soraul2.easytask.macos`와 비샌드박스 설정을 유지한다.
- Mac App Store/TestFlight용 Release 빌드는 iPhone과 같은 `com.soraul2.easytask`를 사용하며 App Sandbox, CloudKit, 사용자 선택 파일 읽기·쓰기를 활성화한다.
- 첫 샌드박스 실행 때 `container-migration.plist`가 기존 `Application Support`의 SwiftData 저장소, 브리지 백업과 회고 이미지 폴더를 동일한 상대 경로로 컨테이너에 옮긴다.
- Release 앱 이름은 `PlanBase`이고 최소 지원 버전은 macOS 26.0이다. archive는 Automatic signing으로 만들고 App Store Connect export에서 앱과 위젯을 배포 서명으로 재서명한다.

## 현재 MVP 범위

- V12 버전 스키마를 사용하며 앱 타겟은 private CloudKit 저장소를 사용한다.
- 공통 컨테이너는 `iCloud.com.soraul2.easytask`이며 iOS, macOS와 watchOS가 같은 컨테이너를 명시적으로 선택한다.
- 테스트, 파일 마이그레이션, 복구 도구는 기본 로컬 저장 모드를 유지해 CloudKit에 접근하지 않는다.
- CloudKit import가 성공적으로 끝나면 공통 무결성 정리를 실행하고, 동기화 모드에서는 Debug 샘플 데이터를 만들지 않는다.
- CloudKit Production은 V11의 `TaskTemplate.quickEntryAlias`와 Core Data 대응 asset 필드까지 배포됐다. Development 독립 저장소의 생성·변경·해제·삭제 왕복을 통과했으며, 빠른 입력어·FocusSession의 실기기 쌍 인수는 별도 확인 대상이다.
- macOS, iOS와 watchOS는 같은 모델 스키마를 공유한다.
- iOS는 iPhone 우선이며 상태 필터와 상태 슬라이더를 중심으로 작업을 변경한다.
- 양 플랫폼 작업 상세는 제목, 보드 날짜, 상태, 메모, 우선순위, 예상 시간, 태그와 선택형 체크리스트를 편집한다.
- iOS와 macOS는 공용 템플릿 화면에서 보드의 작업을 묶어 저장하고, 분야·세부 분류·즐겨찾기와 이름·항목·분류 검색을 함께 적용한다.
- 기본 내보내기는 이미지 원본, Task 알림·체크리스트·복합 메모·진행 이벤트·집중 기록·빠른 입력어를 포함한 백업 V11이며 패키지 V2~V11과 JSON V1~V3은 가져오기 호환 경로로 유지한다.
- Board는 선택일·이월·겹침 이벤트 쿼리를 분리하고 다음 순서를 데이터베이스 최대값으로 계산한다.
- Calendar는 표시 월의 적응형 5/6주 범위(최대 42일) 이벤트·배치만 조회하며 관계 삭제는 이벤트/배치 ID로 필요한 작업만 조회한다.
- iOS·macOS 일정 편집기는 열 때의 `CalendarEventEditSnapshot`을 값으로 보관한다. `CalendarEventEditing`은 저장할 때 같은 논리 ID의 전체 버전에서 활성 대표를 다시 선택하고 물리 ID와 저장 행을 대조한다. 이름·기간·메모·색상을 각각 비교하며 기간은 두 날짜와 두 날짜 키를 함께 변경한다. 서로 다른 편집은 합치고, 같은 항목의 상이한 편집과 삭제·비활성화·대표 교체는 초안을 유지한 채 알려 준다. 사용자는 최신 내용을 확인하거나 작업 연결 없이 새 일정으로 저장할 수 있다. 삭제는 확인할 때와 실행할 때의 일정이 같고 활성 대표가 한 건일 때만 작업 연결 해제와 함께 저장한다.
- 일정 추천은 최근 수정된 활성 일정 최대 200개를 편집 세션의 값 snapshot으로 준비한다. 논리 대표·제목 정규화·수정 시각 순서는 한 번 준비하고, 입력별로 정확·접두어·포함 일치를 계산해 최대 5개를 표시한다. 정규화 검색어와 제외 일정 ID가 같으면 진행 중 조회와 결과를 재사용한다.
- 추천 snapshot은 해당 context의 일정 저장·삭제, 성공한 CloudKit import, 날짜·시간대 변경과 실패 재시도 때 만료한다. 열린 추천만 다시 조회하며 닫힘·적용 상태와 되돌리기 기록은 유지한다. 갱신 중 이전 카드는 배치용으로만 표시하고 클릭·키보드·접근성 적용 대상에서 제외한다.
- 기록 검색은 300ms debounce를 적용하고 행 수가 아닌 완전한 날짜 30개 단위로 페이지를 추가한다.
- 메모 검색은 기록과 분리하고 제목·텍스트·체크리스트 항목을 대상으로 40개씩 조회한다. 글·체크리스트는 600ms debounce로 저장하며 화면 이탈·백그라운드 전환 시 즉시 flush한다. iPhone·iPad·macOS는 이전 필기를 읽기 전용 미리보기로 표시하며 필기 원본과 기존 백업을 보존한다.
- 회고 작성은 선택 날짜의 회고와 선택 회고 ID의 블록·첨부만 조회한다.
- iOS/iPadOS와 macOS 캘린더 위젯은 소형·중형·대형·초대형을 지원하며 현재 월 기준 이전 1개월부터 이후 3개월까지 최대 256개의 활성 이벤트를 사용한다. 실제 노출 family는 플랫폼과 배치 위치의 WidgetKit 정책을 따른다.
- iOS/iPadOS와 macOS 플래너 위젯은 중형·대형·초대형을 지원한다. 중형은 오늘 Task 최대 2개와 일정 날짜 점이 있는 미니 월간 달력을, 대형·초대형은 오늘 Task 최대 6개와 확장 월간 일정을 표시한다.
- iOS 잠금 화면 오늘 위젯은 세 accessory family를 지원한다. 앱이 무결성 수렴을 마친 뒤 bounded query로 8일 요약·미리보기를 발행하며 캘린더, 플래너, iOS 잠금 화면 kind를 함께 reload한다.
- watchOS 앱은 오늘 작업·일정, 빠른 추가와 상태 변경을 제공한다. 전용 컴플리케이션은
  당일 Task/Event 개수와 대표 제목만 담은 snapshot v1을 사용한다.

## 현재 배포 상태와 다음 단계

최신 배포 버전·확인 범위는 [문서 지도](README.md)와 해당 배포 기록을 따른다.
현재 소스는 V12·백업 패키지 V11을 사용한다. 운영 CloudKit은 여전히 V11이다.
새 필드의 Development 검증과 Production 반영, 기능별 기기 간 왕복은 출시 전에 확인한다.
그 밖의 운영 게이트는 active 계획에 기록된 실제 기기별
위젯 갤러리·접근성·저휘도 표현, 오프라인 충돌·재설치·iCloud 재로그인 같은 명시적
수동 인수 시나리오다.

데이터 스키마, 백업, 이미지, CloudKit 동기화의 최초 전환 순서와 당시 Git 운영 기록은
[`DATA_FOUNDATION_PLAN.md`](DATA_FOUNDATION_PLAN.md)에 보존한다.
개발 컨테이너 발급과 검증 절차는 [`CLOUDKIT_SYNC.md`](CLOUDKIT_SYNC.md)를 따른다.
Task 1회성 알림의 V4 스키마, iOS 예약 수명주기와 검증 순서는
[`Task 알림 완료 기록`](plans/completed/TASK_REMINDER_PLAN.md)을 따른다.


## 이월함·회고 탐색과 남은 작업 실시간 카드

- `CarryoverInboxSession`은 실제 오늘을 기준으로 과거 미완료 논리 작업을 조회한다. 후보 ID의 활성
  형제 레코드까지 조회해 대표를 정한 뒤 날짜·상태를 판정하므로 늦은 동기화의 이전 레코드를 세지 않는다.
  기기 로컬 확인 키는 `(task.id, plannedDayKey)`이며 최초 성공 조회를 기준으로 삼는다. 표시된 목록만
  확인 처리하고 현재 열린 화면의 새 작업 묶음은 유지한다. 확인/안내 상태는 Task나 CloudKit에 쓰지 않는다.
- `ArchiveScreenState`는 활동 기록과 회고의 검색·기간·페이지·스크롤·선택을 별도로 보존한다.
  `ReviewDiscoveryQueryService`는 존재하는 회고 날짜를 64행씩 탐색하며 경계 날짜의 중복을 완성하고
  Task/진행/집중 이력을 읽지 않는다. 날짜 대표를 먼저 정한 뒤 본문·제목·날씨·기분·첨부·레거시 블록
  내용을 판정한다. 수정은 기존 작성기를 재사용하며 작성기가 다루지 않는 날씨·기분은 보존한다.
- `TaskLiveActivitySelectionStore`는 오늘 todo/doing 중 표시할 논리 작업과 선택 버전을 기기에 보존한다.
  `TaskLiveActivityCommandService.browse`는 표시만 바꾸고 `start/complete`는 최신 선택·상태를 확인한 뒤
  `PersistenceCommandService`와 `TaskLifecycleService`로 작업과 진행 이벤트를 함께 저장한다.
  기존 정적 위젯의 token 없는 시작은 ‘다른 doing 없음’ 정책을 그대로 적용한다.
- `TaskLiveActivityCoordinator`는 오늘 미완료 후보가 있으면 하나의 Activity를 생성·갱신한다.
  모든 후보가 없어지면 즉시 종료한다. ContentState의 todo는 타이머 대신
  할 일과 시작 버튼을 표시한다. 기존 payload의 `updatedAt` wire key와 상태 필드 누락 호환성을 유지한다.
- Activity 수명은 작업 시작 시각이 아니라 Activity 생성 시각으로 계산한다. `TaskLiveActivityLifetimeStore`는
  앱의 종료를 먼저 기록하고, 관찰된 수명 만료와 원인 불명 사라짐을 분리한다. ActivityKit은 해제 주체를
  보장하지 않으므로 후자는 당일 자동 재생성을 억제한다. 새 요청은 foreground/지원 Intent 등 허용된
  경로에서만 수행한다. 무기한 백그라운드 유지나 서버 push-to-start는 제공하지 않는다.
- 모델 스키마·호환 bundle/App Group/CloudKit 식별자는 변경하지 않는다. 테스트 fixture·로컬 설정은
  `--ui-testing`과 명시적 fixture 인수를 함께 요구하고 UUID별 테스트 저장소를 사용한다.
