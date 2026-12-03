# App Store 한국어 메타데이터·심사 노트

작성일: 2026-12-03. build 101의 기능과 새 앱 정보 화면을 포함한 build 102 후보를 설명한다. 새 앱 정보 화면은 빌드 101에 포함되지 않는다. 아래 소개·심사 노트는 iOS·Mac ASC에 저장하고 원문과 대조했으며, 양 플랫폼 버전 1.0에 build 102를 선택·저장하고, 소유자의 실기기 사용 수용과 명시적 승인 후 18:13 KST 심사에 제출했다. 현재 양 플랫폼 심사 대기 중이며 승인 후 수동 공개를 유지한다.

기계 검사 원본은 [metadata-ko.json](metadata-ko.json)이다. 아래 코드 블록은 JSON의 해당 문자열과 같으며, 블록 밖 제목·설명은 스토어에 붙여넣지 않는다. 개인정보 처리방침 본문과 출시 체크리스트는 별도 문서에서 관리한다.

## 공통 앱 정보

| 항목 | 초안 |
| --- | --- |
| 이름 | 플랜베이스 |
| 부제 | 할 일, 일정, 메모와 집중을 한곳에 |
| 기본 카테고리 제안 | 생산성 (`PRODUCTIVITY`) |
| 보조 카테고리 | 미지정 (`null`) |
| 심사용 앱 로그인 | 불필요 (`signInRequired=false`) |

이름·부제·생산성 카테고리를 App Store Connect에 저장했다. 사용자가 확정한 무료·한국만 첫 출시 설정도 저장 후 재진입해 확인했다. 한국어 로컬라이제이션 `ko-KR`과 한국어 UI를 기준으로 하며 심사 제출·공개 완료와 구분한다.

## 한국어 홍보 문구

JSON: `localizations.ko-KR.promotionalText`

```text
칸반으로 오늘 할 일을 정리하고, 앱 안의 달력으로 일정을 살펴보세요. 메모와 사진 회고로 하루를 남기고, 집중 타이머로 지금 할 일에 시간을 써 보세요.
```

## 검색 키워드

JSON: `localizations.ko-KR.keywords`. iOS·macOS 공통 초안이며 쉼표를 포함한 UTF-8 바이트를 센다.

```text
할일관리,일정관리,체크리스트,집중타이머,칸반보드,하루기록,글메모
```

## iOS·iPadOS 설명

JSON: `localizations.ko-KR.iosDescription`

```text
플랜베이스는 할 일, 일정, 메모와 하루 기록을 한곳에서 관리하는 개인 생산성 앱입니다. 계획을 세우고, 한 가지에 집중하고, 끝낸 일을 돌아보세요.

오늘 할 일을 칸반으로
할 일, 진행 중, 완료 상태로 작업을 정리하세요. 작업별 체크리스트와 예상 시간을 적고, 필요한 알림을 설정할 수 있습니다. 지난 작업을 살펴보고 오늘 계획에 다시 담을 수 있습니다.

앱 안의 달력으로 일정 보기
월간 달력에서 날짜별 작업과 기간 일정을 함께 살펴보세요. 일정에 색상을 지정하고, 필요한 날짜에 작업 묶음을 배치해 계획을 이어 갈 수 있습니다.

자주 하는 일은 다시 사용하기
자주 쓰는 작업과 체크리스트를 저장하거나 템플릿으로 묶어 두세요. 저장한 작업에 빠른 입력어를 지정하면 칸반에서 /로 찾아 추가할 수 있습니다.

지금 할 일에 집중하기
작업을 골라 집중 타이머를 시작하고, 필요할 때 일시정지하거나 휴식으로 전환하세요. 마친 집중 시간은 기록으로 남습니다. iPhone에서는 잠금 화면 실시간 현황으로 진행 중인 작업과 집중 상태를 확인할 수 있습니다.

글과 체크리스트로 메모하기
날짜와 관계없이 생각을 적고, 체크리스트로 정리하세요. 자주 보는 메모는 고정해 두고 다시 찾아볼 수 있습니다.

하루를 돌아보기
기록에서 완료한 작업과 활동을 살펴보고, 제목과 본문, 사진을 담은 회고를 작성하세요. 사진을 포함한 백업 파일을 내보내고 가져오는 기능도 제공합니다.

위젯과 Apple Watch
캘린더·플래너·잠금 화면 위젯으로 일정과 작업 요약을 확인하세요. Apple Watch에서는 오늘 작업과 일정, 빠른 작업 추가, 상태 변경, 집중 타이머와 컴플리케이션을 사용할 수 있습니다.

iCloud로 이어 보는 기록
별도 앱 계정 가입 없이 사용할 수 있습니다. iCloud를 사용하면 같은 Apple 계정의 iPhone, iPad, Mac에서 저장한 데이터를 이어 볼 수 있습니다. 기기 간 반영 시점은 네트워크와 시스템 상태에 따라 달라질 수 있습니다. 실행 중인 집중 타이머는 시작한 기기에서 관리합니다.

iPhone과 iPad는 iOS·iPadOS 18 이상을 지원합니다. Apple Watch는 watchOS 10에서 연결된 iPhone을 통해 데이터를 주고받으며, watchOS 11 이상에서는 iCloud에 직접 연결합니다.
```

## macOS 설명

JSON: `localizations.ko-KR.macosDescription`

```text
플랜베이스는 Mac에서 할 일, 일정, 메모와 하루 기록을 함께 관리하는 개인 생산성 앱입니다. 오늘의 계획부터 집중과 회고까지 한 흐름으로 이어 보세요.

한눈에 정리하는 칸반보드
할 일, 진행 중, 완료 상태로 작업을 나누고 체크리스트와 예상 시간을 기록하세요. 지난 작업을 살펴보고 오늘 할 일을 정리할 수 있습니다.

앱 안의 달력으로 계획하기
월간 달력에서 날짜별 작업과 기간 일정을 함께 확인하세요. 일정에 색상을 지정하고, 작업 템플릿을 필요한 날짜에 배치해 반복해서 쓰는 계획을 간편하게 준비할 수 있습니다.

저장한 작업과 빠른 입력어
자주 사용하는 작업과 체크리스트를 저장해 다시 불러오세요. 빠른 입력어를 지정한 작업은 칸반보드에서 /로 찾아 추가할 수 있습니다.

별도 창으로 띄우는 집중 타이머
작업을 고르고 집중 시간을 정하세요. 집중 화면을 별도 창으로 띄워 두고 일시정지, 재개, 휴식을 관리할 수 있습니다. 마친 집중 시간은 기록으로 남습니다.

생각은 메모에, 하루는 회고에
글 메모와 체크리스트를 작성하고 중요한 메모를 고정하세요. 기록에서는 완료한 작업과 활동을 돌아보고, 본문과 사진을 담은 회고를 남길 수 있습니다.

Mac 위젯과 백업
바탕화면과 알림 센터의 캘린더·플래너 위젯에서 일정과 오늘 작업 요약을 확인하세요. 사진을 포함한 백업 파일 내보내기와 가져오기도 제공합니다.

iCloud로 이어 보는 기록
별도 앱 계정 가입 없이 사용할 수 있습니다. iCloud를 사용하면 같은 Apple 계정의 iPhone, iPad, Mac에서 저장한 데이터를 이어 볼 수 있습니다. 동기화 시점은 네트워크와 시스템 상태에 따라 달라질 수 있습니다. 실행 중인 집중 타이머는 시작한 기기에서 관리합니다.

Mac 앱은 macOS 26 이상에서 Apple silicon과 Intel Mac을 지원합니다. 작업 알림과 잠금 화면 실시간 현황은 iOS 앱에서 제공됩니다.
```

## iOS·내장 watchOS 심사 노트

JSON: `review.iosNotes`. 심사 연락처는 별도 비공개 필드에 등록했다. build 102 후보의 앱 정보 진입 방법을 포함했으며 실제 기기·OS 시험 결과는 최종 인수 후 추가한다.

```text
PlanBase 1.0 is a personal task, calendar, memo and daily review app for iPhone and iPad, with an embedded Apple Watch app.

The initial release is intended for South Korea. The app UI is in Korean. The app is free, with no in-app purchases, subscriptions or ads.

No app-specific sign-in or registration is required. No demo credentials are needed. Reviewers can create their own sample tasks, events, memos and reviews.

Suggested review flow:
1. Open the Kanban tab (칸반), select today and add a task. Open its details to edit its checklist, estimated duration and optional reminder.
2. In task details, use the focus action to start a focus timer. Pause, resume or finish it, then start a break if desired. Ending a focus timer does not automatically complete the task; task completion is a separate action.
3. Open Calendar (캘린더) and add an event. These are PlanBase's internal events; the app does not import or edit Apple Calendar or Google Calendar events.
4. Open Records (기록) to view completed work and write a daily review, optionally attaching an image with the system photo picker.
5. Open Memo (메모) to create a text memo or checklist. Saved tasks and templates can be accessed from the Kanban workflow.
6. To view the privacy policy and support information, open the theme sheet using the palette button, then App Info (앱 정보). Its website and email links use system apps; a support message is never sent automatically.

Data and synchronization:
Records are stored locally. When iCloud is available, supported records synchronize through the user's private CloudKit database in iCloud.com.soraul2.easytask, using the device's system Apple Account. There is no public feed or app-specific cloud account. Cross-device review requires the same iCloud account on the devices. Synchronization is automatic and asynchronous; network conditions and system scheduling can defer it. A recently saved item is not guaranteed to appear immediately on another device.

Active focus timers are local to the device that started them. They are not a shared remote-control timer. Completed focus-session records can synchronize with other records.

Task reminders and focus-ending alerts require notification permission and are subject to system notification settings. Live Activity visibility also depends on system settings. Widgets read a local app-generated snapshot; their refresh timing is managed by the OS.

Apple Watch:
On watchOS 10, open PlanBase on the paired iPhone first. The watch receives today's list through WatchConnectivity, and queued changes are acknowledged by the iPhone. Background delivery is asynchronous. On watchOS 11 and later, the Watch app opens its own local store and connects directly to the same private CloudKit database. Watch focus timers belong to the Watch; they do not control an iPhone timer. The Watch app offers today's tasks/events, quick task entry, status changes, focus and complications, rather than the full memo/review/template UI.

The minimum versions are iOS/iPadOS 18 and watchOS 10. Existing memo drawings, if any, are shown read-only; new drawing creation is not offered.
```

## macOS 심사 노트

JSON: `review.macosNotes`. 심사 연락처는 별도 비공개 필드에 등록했다. build 102 후보의 앱 정보 진입 방법을 포함했으며 실제 기기·OS 시험 결과는 최종 인수 후 추가한다.

```text
PlanBase 1.0 is a native macOS personal task, calendar, memo and daily review app. The minimum system version is macOS 26. The binary includes Apple silicon and Intel architectures.

The initial release is intended for South Korea. The app UI is in Korean. The app is free, with no in-app purchases, subscriptions or ads.

No app-specific sign-in or registration is required, and no demo credentials are needed. Reviewers can create sample records directly.

Suggested review flow:
1. Open Kanban Board (칸반보드), select today and add a task. Open task details to edit the checklist and estimated duration. Saved tasks and templates support reusable task entry.
2. Start a focus session for a task and open its separate focus window. Pause, resume, finish or start a break. Ending focus does not automatically complete the task.
3. Open Calendar (캘린더) to create an internal PlanBase event. This calendar does not import or modify Apple Calendar or Google Calendar events.
4. Open Records (기록) to inspect completed work and create a daily review with text and optional photos. Its menu provides backup export and import using user-selected files.
5. Open Memo (메모) to create text and checklist memos, and pin a memo if desired.
6. Use the bottom App Info button (앱 정보 및 지원) to view the privacy policy and support information. Website and email links use system apps; a support message is never sent automatically.

Data and synchronization:
Records are persisted locally. When iCloud is available, supported records synchronize through the user's private CloudKit database in iCloud.com.soraul2.easytask, using the system Apple Account. No app-specific cloud login or public feed is involved. To compare devices, use the same iCloud account. Sync is automatic and asynchronous, and may be deferred by network conditions or system scheduling.

Active focus timers belong to the device that started them; completed focus-session records can synchronize. The Mac focus window does not remotely control an iPhone or Watch timer. Focus-ending notifications depend on notification permission and OS settings. Task reminder delivery and Live Activities are features of the iOS app, not the Mac app.

Mac calendar and planner widgets read a local app-generated snapshot, rather than opening CloudKit themselves. The system controls widget refresh timing.

The separate iPhone/Watch apps can use the same stored records. WatchOS 10 uses the paired iPhone's WatchConnectivity path after opening the iPhone app; watchOS 11 and later connect directly to private CloudKit. This Mac app is not the watchOS 10 companion transport.

The app is sandboxed. Backup import/export and image import use files explicitly selected by the reviewer. Existing memo drawings are preserved as read-only previews; the current app creates text/checklist memos rather than new drawings.
```

## 확정 대기 정보

사용자가 개인 운영 형태와 공개 이메일을 확인했다. JSON `pending.operatorName`은 공개 표시명 `PlanBase 개인 개발자`, `pending.publicSupportEmail`은 `goxodn@naver.com`으로 반영했다. 이 표시명 자체는 법적 실명을 확인했다는 뜻이 아니다. 사용자는 저작권 표기 `2026 김태우`를 별도로 확정했다. 공개 운영 표시명과 App Store 계정의 법적 등록 형태는 구분한다. 개인정보·지원 URL은 공개 응답 확인 후 아래 실제 값으로 반영했다. 사용자는 무료·한국 첫 출시를 확정했다. `pending.price`는 숫자 `0`, `pending.territories`는 `["KOR"]`, `pending.businessModel`은 `Free app without in-app purchases, subscriptions or ads`로 반영했다. 앱 내 구입·구독·광고 구현은 현재 코드에서 발견되지 않았다. 저작권은 `2026 김태우`로 확정했고 심사 연락처는 root의 비공개 App Store Connect 등록 완료 확인에 따라 `{"status":"registered_privately_in_app_store_connect"}`만 기록한다. 담당자 이름·전화번호는 공개 저장소에 넣지 않는다. `pending`은 준비 데이터의 기존 키 이름이며 모든 스토어 등록·심사 준비가 완료됐다는 뜻은 아니다.

| JSON 키 | 값 또는 확정할 내용 |
| --- | --- |
| `operatorName` | `PlanBase 개인 개발자` — 개인 운영의 공개 표시명. 법적 실명 아님 |
| `publicSupportEmail` | `goxodn@naver.com` — 사용자가 공개를 승인한 이메일 |
| `privacyPolicyURL` | [공개 개인정보처리방침](https://soraul2.github.io/easy_task/privacy.html) — HTTPS 200 확인 |
| `supportURL` | [공개 지원 페이지](https://soraul2.github.io/easy_task/support.html) — HTTPS 200 확인 |
| `copyright` | `2026 김태우` — 사용자 확정 |
| `price` | `0` — 무료 가격 저장 후 재진입 확인 |
| `territories` | `["KOR"]` — 한국 1개 국가만 출시하도록 저장·확인 |
| `reviewContact` | `{"status":"registered_privately_in_app_store_connect"}` — 비공개 ASC 등록 완료 상태만 기록. 담당자 이름·전화는 공개하지 않음 |
| `businessModel` | `Free app without in-app purchases, subscriptions or ads` — 무료, 앱 내 구입·구독·광고 없음 |

2026-12-03 지원·개인정보 두 실제 URL에 인증 없는 HTTPS GET을 보내 HTTP 200과 연락 이메일·문의 링크·페이지 간 링크를 확인했다. 응답 HTML의 SHA-256은 로컬 게시본과 일치한다. 독립 확인 결과는 `.local/app-store-launch-20261203/independent-site-review.json`에 보존했다. 지원 URL은 양 플랫폼 버전 정보에, 개인정보 URL은 App Privacy에 저장했다. 소유자는 별도 수집 서버 없이 개인 iCloud를 사용한다고 확인하고 개인정보 응답을 위임했다. 데이터 미수집 응답을 게시한 뒤 새로고침해 게시·미수집 표시 유지를 확인했다. 지원·개인정보 URL을 로컬 파일 경로나 임시 예시 URL로 대체하지 않는다. 현재 개인정보 manifest가 있다는 사실은 공개 개인정보 처리방침이나 App Privacy 답변 확정을 대신하지 않는다. 무료·앱 내 구입 없음·구독 없음·광고 없음과 한국 첫 출시는 사용자 결정 및 현재 코드 범위로 반영했다. 무제한 사용 등 그 밖의 조건은 약속하지 않는다.

소유자는 타사 콘텐츠를 포함·표시·이용하지 않는다고 확인했다. ASC 콘텐츠 권리의 해당 `아니요` 응답은 최상단 저장 후 새로고침해 유지됨을 확인했다. 한국 연락처는 소유자가 이메일 인증을 완료한 뒤 활성화됐으며 연락 이메일과 한국 BRN 없음 응답도 새로고침 후 유지됐다. 개인정보·콘텐츠 권리 증거는 `.local/app-store-launch-20261203/asc/privacy-published-verify-05-persisted.json`과 `rights-final-verify-04-persisted.json`, 한국 연락처 증거는 `.local/asc/kr-contact-verified-20261203T085329Z.json`에 보존한다. 공개 문서에는 인증 코드나 비공개 연락처를 기록하지 않는다.

## 길이 검사 결과

Python 3로 JSON을 다시 읽어 `len(value)`와 `len(value.encode("utf-8"))`를 검사했다. 개행은 LF 1자로 포함하며, 모든 원문은 NFC다. 제한 열의 단위는 문자 수와 UTF-8 바이트를 구분한다.

| JSON 필드 | 문자 수 | UTF-8 바이트 | 적용 제한 | 결과 |
| --- | ---: | ---: | --- | --- |
| `app.name` | 5 | 15 | 30자 | 통과 |
| `app.subtitle` | 20 | 46 | 30자 | 통과 |
| `ko-KR.promotionalText` | 86 | 206 | 170자 | 통과 |
| `ko-KR.keywords` | 35 | 93 | 100UTF-8 바이트 | 통과 |
| `ko-KR.iosDescription` | 1146 | 2573 | 4,000자 | 통과 |
| `ko-KR.macosDescription` | 952 | 2189 | 4,000자 | 통과 |
| `review.iosNotes` | 3125 | 3149 | 4,000UTF-8 바이트 | 통과 |
| `review.macosNotes` | 2850 | 2884 | 4,000UTF-8 바이트 | 통과 |

## 근거와 확인 범위

- 기능·최소 OS·기기별 활성 Focus 경계는 [아키텍처](../ARCHITECTURE.md), [Watch 운영](../WATCHOS.md), [build 101 배포 기록](../releases/TESTFLIGHT_BUILD_101.md)을 기준으로 했다. 앱 내부 캘린더이며 EventKit·외부 캘린더 연동을 문구에 약속하지 않는다.
- UI 테스트·패키지 검사와 실제 기기 알림 전달·다중 기기 CloudKit 전송·차량 화면 검증은 서로 다른 범위다. 이 문구는 미측정 성능이나 즉시 동기화, 실기기 검증 완료를 보증하지 않는다.
- Apple의 [App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/)에서 이름 2~30자·부제 최대 30자, iOS·macOS 개인정보 처리방침 URL 요건을 확인했다.
- Apple의 [Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)에서 홍보 문구 170자·일반 텍스트 설명 4,000자·키워드 100바이트·심사 Notes 4,000바이트, 지원 URL·저작권·심사 연락처 항목을 확인했다. 따라서 한글 키워드는 문자 수가 아닌 UTF-8 바이트로 제한한다.
- Apple의 [Creating your product page](https://developer.apple.com/app-store/product-page/)는 실제 기능을 알리는 설명, 가격을 직접 적지 않는 문구, 쉼표로 구분한 키워드를 안내한다. 제품 페이지 안내의 키워드 100자 표현보다 Help의 100바이트 제한을 엄격하게 적용했다.

이 문서는 심사에 제출한 스토어 문구와 확인 범위의 기록이다. 공개 URL과 표시명·이메일은 위 범위에서 확인했으며 무료·한국 첫 출시·앱 내 구입/구독/광고 없음은 사용자 결정과 현재 코드에 맞춰 반영했다. 저작권은 위 표기로 사용자 확정했고 심사 연락처는 비공개 ASC 등록 완료 상태만 보존한다. App Privacy 미수집 게시와 콘텐츠 권리 없음·한국 연락처 활성 상태는 위 소유자 답변과 새로고침 증거로 확인했다. 그 밖의 법적 운영 정보와 스크린샷·수출 규정은 실제 출시 정보와 대조한다. 연령 등급은 기술 설문 저장 후 Apple 계산 4+와 대한민국 전체가 표시됨을 확인했다. 소유자가 실제 사용 상태를 수용한 뒤 양 플랫폼 1.0(102) 심사를 접수했고 새로고침 후 심사 대기 중을 확인했다. 심사 승인·공개는 아직 대기 중이다. 기기·OS별 상세 매트릭스의 독립 시험 기록은 별도로 유지한다.
