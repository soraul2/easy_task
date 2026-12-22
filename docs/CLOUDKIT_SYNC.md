# PlanBase CloudKit Sync

## 범위

- CloudKit 컨테이너: `iCloud.com.soraul2.easytask`
- 데이터베이스: private database
- 앱 ID: iOS/macOS Release `com.soraul2.easytask`, macOS Debug `com.soraul2.easytask.macos`, Watch `com.soraul2.easytask.watchkitapp`
- `EasyTaskSchemaV12`에 필요한 추가 항목을 2026-12-21 Production에 반영했다.
- Development에서 같은 Mac의 독립 저장소로 V11·V12 왕복을 검증했다. 운영 환경의 실제 기기 간 왕복은 확인이 필요하다.

iOS·macOS·watchOS 앱은 각각의 로컬 SwiftData 복제본을 유지하고 같은 private CloudKit
컨테이너를 통해 변경을 교환한다. 네트워크가 없어도 로컬 편집은 가능하다.

선택 테마와 테마별 활동 그래프 설정은 앱 레코드가 아닌 작은 환경설정이므로
`NSUbiquitousKeyValueStore`를 사용한다. iOS·macOS 앱은 같은
`8QCW4WP3SM.com.soraul2.easytask` key-value store identifier를 사용하며, 현재 기기에는
`UserDefaults`로 즉시 저장한다. key-value store 전파는 비동기이므로 다른 기기에
즉시 표시되는 것을 전제로 하지 않는다.

macOS Debug 앱은 Development 환경과 `com.soraul2.easytask.macos`를 사용하고,
TestFlight의 iOS/macOS 앱은 Production 환경과 `com.soraul2.easytask`를 사용한다.
같은 Apple ID여도 Development와 Production 데이터는 서로 동기화되지 않는다.

### 로컬 우선 저장

CloudKit 모드는 별도의 네트워크 전용 저장소가 아니라 로컬 SwiftData 저장소에 먼저
저장한 뒤 변경 사항을 CloudKit으로 내보낸다. 네트워크 단절, iCloud 로그아웃 또는
사용자 iCloud 용량 부족으로 export가 실패해도 현재 기기의 데이터는 유지된다. 이때
다른 기기에는 전파되지 않으며, 원인이 해결된 뒤 앱을 다시 열어 동기화를 재시도한다.
동기화 성공 전 앱을 삭제하면 아직 업로드되지 않은 로컬 데이터가 사라질 수 있다.

로컬 데이터베이스는 `Application Support/PlanBase/default.store`에 격리한다. 이전
전역 `Application Support/default.store`는 실제 PlanBase 스키마로 확인된 경우에만
원본을 유지한 채 새 위치로 복사한다. 다른 SwiftData 앱의 전역 저장소는 열거나 이동하지
않는다.

화면 갱신과 CloudKit 전송은 구분한다. 최근 탭 반응성 개선은 조회·집계·위젯 발행 비용을
줄이는 변경이며, 네트워크 동기화 주기나 import 후 무결성 수렴을 변경하지 않았다.
구현은 [아키텍처의 화면 갱신](ARCHITECTURE.md#화면-갱신과-반응성), 실제 확인 범위는
[2026-09-28 결과](plans/active/TAB_RESPONSIVENESS_AND_FOCUS_2026_09_28_RESULTS.md)를 따른다.

## 최초 연결

1. Xcode Settings > Accounts에서 Apple Developer 계정을 로그인하거나 다시 인증한다.
2. 두 타겟의 Signing & Capabilities에서 Team `8QCW4WP3SM`과 자동 서명을 확인한다.
3. iCloud 목록에 `iCloud.com.soraul2.easytask`를 생성하거나 선택하고 CloudKit을 활성화한다.
4. Push Notifications를 활성화하고 iOS Background Modes에서 Remote notifications를 확인한다.
5. 두 기기 모두 같은 iCloud 계정으로 로그인하고 iCloud Drive를 활성화한다.

컨테이너는 생성 후 삭제하거나 이름을 바꿀 수 없으므로 다른 식별자를 만들지 않는다.

## 개발 스키마 초기화

프로비저닝이 완료된 뒤 macOS Debug 앱을 다음 인자와 함께 한 번 실행한다.

```text
--initialize-cloudkit-schema
```

초기화 코드는 명시적인 인자가 있는 Debug 빌드에서만 실행된다. 완료 후 CloudKit
Console의 Development 환경에서 기존 V11 record type, `Task.reminderAt`,
`TaskChecklistItem`, `TaskTemplateItem.checklistTitles`, `Memo`,
`MemoDrawing`, `MemoChecklistItem`, `TaskCompletionActivity`, `TaskProgressEvent`,
`FocusSession`과 `CD_TaskTemplate.CD_quickEntryAlias`(String)가 생성됐는지 확인한다.

### V12 저장한 작업 변경

서버를 사용하는 검증은 앱의 로컬 테스트와 별도로 진행한다.

1. 기존 타입과 함께 `CD_SavedTaskCategory`와 `CD_SavedTaskRemoval`을 확인한다.
   `Task`의 `savedTaskId`, `savedLinkUpdatedAt`, `sourceTemplateItemId`와
   `TaskTemplate`의 `libraryRoleRaw`, `savedItemId`, `createdFromTaskId`, `listingStateRaw`,
   `listingUpdatedAt`, `categoryId`, `categoryUpdatedAt` 및 대응 필드·인덱스를 대조한다.
2. 서로 다른 Development 저장소에서 같은 카드의 오프라인 저장, 원본과 항목의 역순 도착,
   분류 생성·이동·삭제, 해제·복원과 입력어 충돌, 일반 템플릿의 항목 편집을 검증한다.
   같은 논리 ID의 물리 복제본이 수렴한 뒤 원본 수와 날짜별 카드 ID·내용을 비교한다.
3. V11 앱은 새 목록 상태를 인식하지 못한다. 혼합 버전에서 해제한 작업이 구버전에 보일 수 있다.
   V11의 수정·삭제가 V12의 원본, 날짜별 연결과 기존 집중 기록을 손상시키지 않는지 확인한다.
4. 서버 변경 목록에서 의도한 유형·필드·인덱스만 추가되는지 확인한다. 기존 필드·보안 역할이나 `FocusSession`을 제거하지 않는다.
   Production 반영과 왕복을 확인한 뒤 V12를 쓰는 TestFlight 빌드를 준비한다.

### V12 운영 반영 기록

2026-12-21 17:17 KST에 Apple CloudKit Console에서 Production 배포 완료를 확인했다.
배포 직전 다시 불러온 비교 결과는 최초 검토한 추가 항목과 일치했다.
배포 후 운영의 전체 유형 목록과 아래 네 유형의 필드 105개 및 단일 필드 인덱스를 다시 대조했다.

| 유형 | 필드 수 변경 | 추가 인덱스 |
|---|---|---:|
| `CD_Task` | 38 → 41 | 8 |
| `CD_TaskTemplate` | 21 → 30 | 19 |
| `CD_SavedTaskCategory` | 새 유형 20개 필드 | 30 |
| `CD_SavedTaskRemoval` | 새 유형 14개 필드 | 17 |

필드 수에는 CloudKit 시스템 필드가 포함된다. 기존 두 유형에 추가한 필드 12개 중 2개는
`libraryRoleRaw`와 `listingStateRaw`의 대응 `_ckAsset`이다. 인덱스는 총 74개를 추가했다.
서버 이력의 역할 변경 3건은 새 두 유형에 각각 `_creator` 쓰기, `_icloud` 생성, `_world` 읽기를
부여한 내용이다. 배포 후 세 역할의 전체 권한을 대조해 기존 47개가 유지되고 새 유형에만 6개가
추가됐음을 확인했다. 기존 필드와 `CD_FocusSession`은 그대로 유지했다.

- Development에서 격리한 V12 저장소 두 개와 이전 빌드 109의 V11 코어로 등록·해제·재등록,
  분류 이동·제거, 입력어 충돌 차단, 항목이 원본보다 먼저 도착하는 경우, 일반 템플릿 편집과
  이전 집중 기록 보존을 확인했다. 첫 전송이 시간 초과해 같은 저장소에서 전송을 재개했다.
- V11은 해제한 원본을 계속 표시한다. V11에서 수정한 원본의 연결과 분류, 날짜별 카드의 내용은
  V12에 남았다. V11에서 따로 삭제한 원본의 카드는 연결 대기로 남아 중복 저장을 차단했다.
  같은 보관함을 쓰는 모든 기기를 110 이상으로 업데이트한 뒤 편집·삭제하는 것이 안전하다.
- 두 저장소가 오프라인에서 같은 카드를 각각 저장한 뒤 서버로 전송했다. 독립 저장소 두 개에서
  물리 복제본 두 세트를 각각 가져와 같은 원본 하나로 표시됨을 확인했다. 해당 복제본만
  메모리로 복사해 무결성 정리 후 활성 카드와 원본이 각 하나인지 확인했다.
  첫 세 저장소에서 Core Data의 `.interim` 파일 복사 오류가 기록됐으나 가져오기는 성공했다.
  새 네 번째 저장소에서는 오류 없이 같은 결과를 확인했다. 임시 파일 오류의 원인은 확정하지 않았다.
- 위 두 검증에서 생성한 진단 ID만 정리했다. 다른 저장소 2개와 3개에서 각각 정리 결과를 확인했다.
  총 24단계와 운영 스키마 대조 자료는 `.local/releases/build-110/cloud/`에 보관한다.
  운영 데이터 쓰기, 실제 기기 간 동기화와 푸시 전달은 이 검증 범위에 포함하지 않았다.

### V11 빠른 입력어 배포 이력

빠른 입력어는 Development에서 입력어 지정·변경·해제와 삭제 전파를 확인하고,
Production schema 차이에 입력어 필드와 Core Data의 대응 asset 필드 및 인덱스만
포함되는지 검토한다. 2026-09-04에는 V11 Development 초기화를 재시도해 완료한 뒤,
동일 Mac의 독립 SwiftData 저장소 두 개로 실제 Development 서버를 거치는 생성·변경·해제·삭제
8단계를 통과했다. writer의 export 성공을 기다린 뒤 반대 저장소의 import와 입력어,
예상 시간·체크리스트를 확인했고 진단 UUID에 해당하는 레코드만 정리했다.
기존 iPhone TestFlight 68은 교체하지 않았다. 이 검증은 서로 다른 물리 기기나 실시간 push
수신 검증이 아니며, 기기 쌍·오프라인 중복 입력어 및 기존 작업·집중 기록의 현장 인수는 남는다.

배포 diff는 `CD_TaskTemplate`의 `CD_quickEntryAlias` String,
`CD_quickEntryAlias_ckAsset` Asset 추가와 String의 Queryable/Searchable/Sortable 인덱스
3개만 포함했다. 기존 필드 삭제나 security role 변경은 없었다. CloudKit Console에서
Production 배포 완료를 확인했다. 자료는 `.local/releases/build-69/`에 보관한다.

## 검증 순서

1. 기존 macOS 데이터의 `.easytaskbackup` 백업을 만든다.
2. macOS 앱만 실행해 최초 export가 성공하는지 확인한다.
3. iPhone 앱을 설치하고 최초 import가 끝날 때까지 기다린다.
4. 작업, 체크리스트, 이벤트, 템플릿, 회고·이미지와 메모의 텍스트·필기·체크리스트를
   양쪽에서 확인한다.
5. 양쪽을 오프라인으로 둔 상태에서 같은 작업과 같은 날짜 회고를 각각 수정한다.
6. 다시 연결해 중복, 누락, 고아 이미지 없이 수렴하는지 확인한다.
7. iPhone 앱을 삭제 후 재설치해 데이터와 이미지가 복구되는지 확인한다.

앱의 iCloud 상태 버튼에서 계정 상태, 진행 여부, 최근 성공 시각과 최근 오류를 확인한다.
setup/import/export는 이벤트 식별자별로 추적하므로 동시에 진행되는 다른 전송이 있으면
동기화 중 표시를 유지한다. 성공한 import 뒤에는 별도 컨텍스트에서 일반 무결성 정리와
완료 기록 보완을 실행한다. 새 저장 또는 편집이 진행되면 안전한 시점에 다시 시도한다.
실패하면 데이터 정리 오류를 전송 오류와 별도로 표시한다.

공개 로그에는 이벤트 종류와 허용된 오류 도메인·코드만 남긴다. 화면의 오류 안내,
이벤트 ID, 경로, 원인과 복구 제안은 로그에 전달하지 않는다. 진단용 RESULT 출력은
종류·역할·성공 여부만 제공한다. 정리용 진단 UUID는 스크립트 전용 임시 폴더의
‘cleanup-markers’에 남기며, 기기 도구의 원본 출력과 함께 외부로 공유하지 않는다.

### 반복 가능한 양방향 진단

서명 가능한 Debug 빌드와 잠금 해제된 iPhone을 연결한 뒤 다음 스크립트를 실행한다.

```sh
PLANBASE_DEVICE_ID=<devicectl-device-id> \
PLANBASE_XCODE_DEVICE_ID=<iphone-udid> \
PLANBASE_PROBE_KIND=event \
./scripts/run-cloudkit-convergence.sh
```

`PLANBASE_PROBE_KIND`는 다음 범위를 선택한다.

- `event`: 2099-12-31의 숨은 이벤트로 기본 create/delete 전파를 양방향 확인한다.
- `media`: 2099-12-30의 진단 회고와 68바이트 PNG를 사용해 원본 바이트, SHA-256,
  MIME, 순서, 소유 관계와 삭제 전파를 양방향 확인한다.
- `conflict`: 2099-12-29에 같은 논리 ID를 가진 두 물리 이벤트를 만들고, 고정 수정
  시각이 더 큰 `newer` 후보로 양쪽이 수렴하는지 확인한다.
- `checklist`: 2099-12-28의 진단 Task와 완료/미완료 체크 항목 두 개를 사용해
  부모·자식 참조, 완료 메타데이터와 그래프 삭제 전파를 양방향 확인한다.
- `activity`: 2099-12-30의 익명 완료 활동을 사용해 활동일, 원본 종류, 생성과 삭제
  전파를 양방향 확인한다.
- `progress`: 익명 `started` 진행 이벤트를 사용해 종류, 원본, 생성과 삭제 전파를
  양방향 확인한다.
- `focus`: 익명 종료 FocusSession을 사용해 결과, 실제 집중 시간, 생성과 삭제 전파를
  양방향 확인한다.

모든 writer와 cleanup은 로컬 저장만 확인하지 않고 해당 저장으로 시작된 CloudKit export의
완료와 성공까지 기다린다. 진단 실행에서는 일반 앱 화면과 시작 시 전체 무결성 정리를
실행하지 않으며, 충돌 병합도 해당 이벤트 UUID만 대상으로 한다. 정리는 UUID와 전체 진단
표식이 모두 일치할 때만 수행하고 다른 후보가 섞이면 아무것도 삭제하지 않는다.

`conflict`는 서로 다른 CloudKit 물리 레코드가 같은 앱 논리 ID를 갖는 상황을 검증한다.
한 CloudKit 레코드의 change tag를 두 기기가 동시에 수정하는 진짜 오프라인 충돌을 완전히
재현하는 것은 아니므로, 비행기 모드를 사용하는 수동 검증은 별도로 남는다.

`PLANBASE_SKIP_BUILD=1`로 기존 Derived Data의 서명 빌드를 재사용할 수 있고,
`PLANBASE_DERIVED_DATA_PATH`와 `PLANBASE_PROBE_TIMEOUT`으로 경로와 대기 시간을 바꿀 수 있다.

### 사용자 상태를 바꾸는 수동 게이트

iPhone 앱 삭제·재설치와 iCloud 로그아웃·재로그인은 자동화하지 않는다. 실행 전 최신
`.easytaskbackup`을 만들고 양쪽 동기화 상태가 성공인지 확인한 뒤 사용자가 명시적으로
진행한다. 재설치 후에는 작업·이벤트·템플릿·회고 수와 이미지 원본 표시를 확인하고,
로그아웃 중 로컬 편집 금지와 재로그인 후 중복·고아 첨부 여부를 함께 점검한다.

2026-07-12 실제 iPhone 14 Pro와 macOS 개발 빌드에서 다음 네 단계가 모두 통과했다.

- macOS 생성 → iPhone 표시
- macOS 삭제 → iPhone 소멸
- iPhone 생성 → macOS 표시
- iPhone 삭제 → macOS 소멸

## 기존 macOS 데이터 최초 연결

macOS TestFlight 앱의 첫 샌드박스 실행은 `container-migration.plist`를 통해 기존
`Application Support/PlanBase` 폴더를 앱 컨테이너로 옮긴다. 이후 같은 로컬 저장소를
Production CloudKit에 연결해 내보내며, iPhone TestFlight 앱은 완료된 데이터를 가져온다.
이전이 끝나기 전에 기존 Debug 앱이나 원본 저장소를 삭제하지 않는다.

초기 macOS 로컬 저장소는 현재 V1과 체크섬이 달라 일반 staged migration으로 열 수 없다.
앱 시작 시 레거시 브리지가 이를 감지해 다음 순서로 처리한다.

1. 기존 SQLite 원본과 검증된 JSON 스냅샷을 `Application Support/EasyTaskLegacyBackups`에 저장한다.
2. 새 현재 스키마 CloudKit 저장소를 생성한다.
3. 기존 레코드를 결정적 `instanceID`로 병합해 재실행 시에도 중복되지 않게 한다.
4. 병합 성공 후 pending marker를 지우고 CloudKit export를 진행한다.

백업과 pending marker가 준비되기 전에는 기존 저장소를 제거하지 않는다. 중간 실패 시
다음 실행에서 보존된 스냅샷으로 다시 시작하며 원본 백업은 유지한다.

## 과거 검증·배포 기록

최초 브리지, V7~V11 서버 스키마 반영과 build 78까지의 기록은
[CloudKit·배포 이력](releases/CLOUDKIT_AND_RELEASE_HISTORY_THROUGH_78.md)으로 분리했다.
그 이후 업로드와 확인 범위는 [문서 지도](README.md)의 배포 목록을 따른다.
과거 수렴·테스트 통과가 최신 빌드의 실기기 인수를 대신하지 않는다.

## 운영 회귀 조건

- 두 기기 오프라인 충돌 시나리오 통과
- 이미지 추가, 삭제, 재설치 통과
- iCloud 로그아웃과 재로그인 통과
- Debug/Release 서명 빌드 통과
- iOS archive 업로드 전 앱과 위젯의 App Group/CloudKit 서명 권한 검증 통과
- CloudKit Console의 Production 로그와 private database 전송 상태 점검
- 체크리스트 생성·체크·정렬·삭제의 macOS ↔ iPhone 양방향 수렴 확인

TestFlight용 iOS archive는 서명되지 않은 상태로 내보내면 안 된다.
`CODE_SIGN_IDENTITY=''` 또는 `CODE_SIGNING_ALLOWED=NO`로 만든 archive는 export 단계가
성공하더라도 앱과 위젯의 요청 entitlement가 최종 서명에서 누락될 수 있다. 업로드 전에
반드시 다음 명령으로 archive 자체의 서명과 공유 권한을 확인한다.

```bash
./scripts/verify-ios-archive-entitlements.sh \
  /path/to/PlanBase-iOS.xcarchive
```

검증 대상은 앱과 위젯의 `group.com.soraul2.easytask` App Group, 앱의
`iCloud.com.soraul2.easytask` CloudKit container와
`8QCW4WP3SM.com.soraul2.easytask` key-value store identifier다. 로컬 Apple Distribution 개인 키가
없다면 Apple Development로 서명된 archive를 만든 뒤 App Store Connect 자동 서명으로
재서명해 업로드한다. 이 경우에도 위 검증을 통과한 archive만 export한다.
프로젝트의 Release 앱과 위젯은 이 경로를 반복할 수 있도록 Automatic signing을
사용하며, 특정 로컬 provisioning profile 이름을 project 설정에 고정하지 않는다.

V7 출시는 Development activity probe와 실기기 양방향 수렴을 통과한 뒤
CloudKit Console에서 `TaskCompletionActivity`를 Production에 추가 배포했다. 이후
macOS TestFlight 앱에서 기존 활동의 export 성공과 upload 대기 해소를 확인했다. 다음 스키마
변경에서도 새 record type이 Production에 없으면 TestFlight 앱의 export가 실패하므로,
같은 순서를 완료하기 전에는 해당 빌드를 테스터에게 배포하거나 App Review에 제출하지 않는다.

V8의 `TaskProgressEvent`는 2026-08-15 Development에서
`PLANBASE_PROBE_KIND=progress` macOS → iPhone, iPhone → macOS 생성·삭제 수렴을 모두
통과했다. 같은 날 CloudKit Console에서 record type과 관련 인덱스를 Production에
배포했고, 이후 iOS·macOS TestFlight build 60까지 Production 권한을 포함한 서명 archive와
업로드를 확인했다. 다음 스키마도 이 순서를 반복하며, active 계획에 남은 실제 기기
오프라인·재설치·로그인 전환 시나리오는 별도 운영 인수 게이트로 유지한다.
