# PlanBase P0~P3 안정성 개선 결과

2026년 12월 18일 오전 9시 14분(한국 시간) 최종 대조 · 시작 커밋 `3ec9c11` · 비교 기준 빌드 105의 `4cc1d01` · 수동 출시 대기 빌드 102 유지

[마지막 소스 검증](#마지막-소스-검증) · [통합 검사 집계](#최종-통합-검사-집계) · [iPhone 14 Pro 성능](#동기화-후-응답-최종-비교) · [변경 파일](#변경-파일-목록) · [교체 빌드 준비](#교체-빌드-준비) · [검사 재실행 방법](../../STABILITY_CHECKS.md) · [목표와 완료 조건](PLANBASE_P0_P3_GOAL_PROMPT.md)

**9개 항목의 구현과 로컬·시뮬레이터 검증을 마쳤다.** 공통 테스트 1,857개와 플랫폼 빌드 6개가 통과했다. iOS 26.5·27.2 통합 검사에서는 각 버전 258개가 통과했고, 시뮬레이터에서 파일 보호 등급을 확인할 수 없어 각 1개를 건너뛰었다. 27.2의 iPad 검사에서 애니메이션 응답 대기로 한 번 시간 초과가 발생해 해당 묶음 전체를 다시 실행했다. 재검사 18개는 모두 통과했지만 간헐적 대기의 재발 가능성은 남는다.

**출시 전 [별도 시험이 필요한 항목](#교체-전-확인할-사항)이 있다.** 실제 iPhone 14 Pro의 응답 시간 초과 종료, 기기 잠금 중 파일 보호, 실제 기기 간 CloudKit 수렴과 Watch 백그라운드 전송은 이 검증 범위 밖이다. 수동 출시 대기 빌드 102와 심사·출시 설정을 변경하지 않았다.

가장 큰 데이터 손실 위험은 동기화 도중 먼저 도착한 사진과 체크리스트를 삭제된 기록으로 보던 문제였다. 상위 기록이 늦으면 연결을 보존하고, 누락 여부를 판정할 수 없는 상태에서는 사용자에게 원인을 알리고 백업을 보류한다. 기존에 숨겨진 기록은 후보와 사유를 먼저 표시한다. 사용자가 고른 항목만 복구하며 이미 지워진 연결은 추측하지 않는다.

iPhone 14 Pro 시뮬레이터에서 작업이 5,000건일 때 회차별 최장 응답 간격의 중앙값이 iOS 26.5에서 592.74 → 30.37ms, 27.2에서 725.77 → 30.31ms로 줄었다. 전체 후처리 시간은 약 2.5초로 비슷했다. 실기기의 응답 시간 초과 종료가 사라졌는지는 별도 확인이 필요하다.

| 순서 | 우선순위 | 항목 | 상태 |
|---|---|---|---|
| 01 | P0 | [지연 도착 데이터 보존과 선택 복구](#01-지연-도착-데이터-보존과-선택-복구) | 여섯 조건에서 조회·복원 3/3, 중복 정리 뒤 직접 삭제 검사 통과 |
| 02 | P1 | [동기화 응답 지연](#02-iphone-14-pro-동기화-후-응답) | 마지막 소스 전후 240회와 동시 갱신 12회 통과, 실기기 미검증 |
| 03 | P1 | [대용량 백업·복원](#03-대용량-백업과-복원) | 203.5MiB 원본 37/37, 경계값·오류·재병합 통과 |
| 04 | P1 | [일정 동시 편집](#04-일정-동시-편집) | 저장·충돌·복제와 iOS 화면, Mac 창과 편집기 검사 통과 |
| 05 | P2 | [백업 암호화](#05-백업-암호화와-공유-주의) | 두 iOS에서 각각 양방향 8가지 통과, 잠금 시 파일 보호 실기기 미검증 |
| 06 | P2 | [진단 로그 보호](#06-동기화-로그에-남는-개인-정보) | Release 실시간·저장 로그 양성 확인, 원문 0건 |
| 07 | P2 | [알림 예약 결과와 재시도](#07-작업-저장과-알림-예약-결과-구분) | 모의 센터·화면 및 iOS 두 버전 시스템 배너 통과 |
| 08 | P2 | [자동 회귀 검사](#08-자동-회귀-검사) | 공통 Debug 948개·Release 909개, 플랫폼 빌드 6개 통과. 최종 통합 검사 버전별 258개 통과·실패 0개·건너뜀 1개 |
| 09 | P3 | [메모 화면 크기 경고](#09-새-글-메모의-화면-크기-경고) | 단독 재현 4 → 0건, iPhone 14 Pro·SE·iPad 재검사에서 크기 경고 0건 |

## 검증 범위

[변경 파일 목록](#변경-파일-목록)에서 파일마다 관련 작업 번호를 확인할 수 있다. 상세 증거는 작업 Mac의 `.local/planbase-stability-riTIRX/`에 보관한다. 통합 명령의 원본 로그는 각 실행에 적은 `.local/stability-…/`에 있다. 두 종류 모두 Git에 포함하지 않는다.

작업 중 별도로 만든 임시 시뮬레이터와 빌드 캐시를 정리했다. 결과 대조에 사용한 Xcode 검사 결과, 계측값, 합성 자료 화면과 로그는 남겼다. iPad 대기 현상을 분석하려고 별도 수집한 시스템 로그는 필요한 이벤트 유형과 시각만 추출해 기존 집계와 대조한 뒤 원문을 정리했다.

아래 01~09는 [목표 문서](PLANBASE_P0_P3_GOAL_PROMPT.md) 순서대로 재현한 원인, 변경 파일, 구현, 관련 검사 결과다. [추가 검증과 수정 이력](#추가-검증과-수정-이력)의 중간 실패와 반복 시험을 마지막 소스의 통과 수에 더하지 않는다. 격리한 로컬 저장소와 합성 데이터로 시험했다. 실제 사용자 기록이나 앱, 운영 CloudKit에 복구·이관·설치를 실행하지 않았다.

## 01 지연 도착 데이터 보존과 선택 복구

- 재현 환경은 iPhone 14 Pro의 iOS 26.5·27.2 시뮬레이터 Release와 macOS의 별도 로컬 저장소다. 서로 다른 컨텍스트에서 하위 3종과 일정 연결 작업을 저장하고, 앱과 같은 두 가져오기 후처리 조정기를 거쳐 원본을 추가했다. 묶음 사이를 50ms, 800ms, 800ms와 편집 보류로 나눴다. 상위 우선·반복 수신·재시작도 검사했다.
- 수정 전 두 iOS에서 800ms, 반복 수신, 재시작은 각각 조회·복원 0/3으로 실패하고 일정 링크도 지워졌다. 50ms, 보류, 상위 우선은 통과했다. 중간에 백업을 요청하면 빠진 채로 성공했다. `01-before.log`, `01-ios-before-{26,27}.log`와 105 보고서의 동일 조건을 대조했다.
- 원인은 한 번의 가져오기 후 상위 데이터가 없으면 삭제로 판단한 것이다. `shared/Core/Services/DataIntegrity{Service,Reconciliation}.swift`에서 실시간 처리와 완전한 교체용 스냅샷을 구분했다. `BackupCodec`, `BackupPackageCodec`, `BackupPackageModels`는 미해결 연결이 있으면 원본 변경 전에 내보내기를 중단한다. 병합은 전후 모두 실시간 보존 규칙을 쓴다.
- `RelatedDataRecovery.swift`, `RelatedDataRecoveryView.swift`, 양쪽 `ArchiveView`에 읽기 전용 검사와 사용자 선택·재확인 절차를 추가했다. `MemoContentService`는 보이지 않는 후보를 다른 편집의 삭제 대상으로 삼지 않는다. `PersistenceCommandService`는 별도 컨텍스트 저장 성공을 화면에 알린다. 사진·체크리스트만 지원한다. 상위 원본 부재, 중복, 불확실한 비활성화, 사진 검증 실패, 사진 수 제한은 제외 사유로 표시한다. 예전 버전이 지운 연결은 추정할 수 없다.
- `swift test --filter DeferredRelationshipTests`에서 실제 패키지를 새 로컬 저장소에 두 번 병합하고 건수·SHA-256·바이트·일정 UUID를 비교한다. 삭제, 이전 비활성 행, 검사 후 변경, 용량 초과 롤백, 재실행도 통과했다. 기존 부트스트랩 검사에서 미도착 UUID를 즉시 정리한다는 가정이 드러났다. 실시간 보존·내보내기 중단을 추가 검증하고 기존 완전한 자료의 정리 기대값도 유지했다. 관련 회귀 검사 269개 통과·14개 선택 검사 건너뜀(`01-regression.log`), 추가 예외 포함 6개 테스트 통과(`01-edges.log`).

| 상위 기록 도착 조건 | 수정 전 조회·복원 | 수정 후 조회·복원 | 수정 후 사진과 일정 연결 |
|---|---|---|---|
| 50ms 뒤 | 각각 3/3 | 각각 3/3 | 일치 |
| 800ms 뒤, 중간 정리 실행 | 각각 0/3 | 각각 3/3 | 일치 |
| 800ms 뒤, 편집으로 정리 보류 | 각각 3/3 | 각각 3/3 | 일치 |
| 상위 우선 | 각각 3/3 | 각각 3/3 | 일치 |
| 후처리 반복 요청 | 각각 0/3 | 각각 3/3 | 일치 |
| 하위 저장 뒤 재실행 | 각각 0/3 | 각각 3/3 | 일치 |

위 표는 두 시뮬레이터에서 같은 결과다. 원본 우선·후처리 반복·재시작은 105 재현에 추가한 조건이다. 공개된 운영 데이터의 복구 건수나 CloudKit 서버 전송 시간은 측정하지 않았다. 백업에는 아직 확인되지 않은 연결을 누락한 채 성공하는 경로가 없어야 한다. 지연된 상위 기록이 계속 도착하지 않으면 내보내기를 중단하는 것이 의도한 안전 동작이다.

최종 추가 검사에서 원본 사본 3종의 논리적 중복, 편집 시 숨겨진 메모 항목 유지, 기존 JSON 병합과 미저장 초안 보존을 검증했다. 공통 회귀 273개 통과·14개 선택 검사 건너뜀(`01-final.log`)와 추가 단독 검사 12개(`01-pending.log`)는 범위가 일부 겹친다. iPhone 14 Pro의 26.5와 27.2에서 각각 Release 8개 테스트가 통과했다. `01-complete-*.xcresult`와 `01-comparison.json`에 전후 결과를 남겼다. iOS와 macOS Debug 앱 빌드도 성공했다. 기존 Watch delegate 사용 중단 경고, macOS 아이콘 미지정 자산, 일정 창 SwiftData import 경고와 메모 테스트의 약한 참조 경고를 별도로 확인했다.

화면 검사는 `PlanBaseLaunchUITests/testRelatedRecoveryReviewsAndRestoresOnlySelection`로 진행했다. 첫 검사에서 스위치 행 가운데를 눌러도 선택 수가 0으로 남았다. 확인 표시와 선택 상태를 제공하는 전체 행 버튼으로 고쳐 iPhone 14 Pro에서 재실행했다. 두 후보 표시 → 한 개 선택 → 사용자 확인 → 미선택 한 개 유지 → 기록 복귀가 통과했다(`01-screen-retry.xcresult`). 수정한 행의 macOS 빌드도 통과했다. 실제 사용자의 자료로는 검사나 복구를 실행하지 않았다.

## 02 iPhone 14 Pro 동기화 후 응답

빌드 102·103의 관찰된 5건은 응답 시간 초과 종료였다. 분석 대상은 해당 위험을 높이는 메인 스레드 정지 시간이다. 이 시험은 종료 원인을 특정하거나 실제 기기에서의 재발률을 측정하지 않는다.

- 기준 소스 `4cc1d01`을 `git archive`로 별도 디렉터리에 풀고 현재 소스와 같은 시험을 실행했다. iPhone 14 Pro 시뮬레이터 iOS 27.2 (24B8117), Apple M1 Max, Release, 로컬 SQLite, 매 규모의 완료 작업과 활성 완료 기록을 1대1로 구성했다. 실제 일반·활동 조정기의 250ms 및 2초 예약을 유지했다. 20ms 주기로 메인 액터를 확인하고 요청 시작부터 두 단계 종료까지 가장 긴 간격을 측정했다. 오름차순, 내림차순, 1,000→20→3,000→5,000→500 순서별로 각 규모를 4회 연속 실행했다. 표의 편차는 12회 모집단 표준편차다. 간격에는 의도한 20ms도 포함한다.
- 종전에는 일반 정리와 활동 보완이 메인 액터에서 실행되고 발행자가 저장과 가져오기 완료를 따로 수신하며 앱 루트도 위젯 갱신을 요청했다. `CloudKitImportReconciliationCoordinator`, `TaskActivityImportCoordinator`, `ImportReconciliationWorker`로 대기와 실행을 분리했다. `DataIntegrityService`, `DataIntegrityReconciliation`, `TaskActivityBackfillService`에서 단계·첨부·배치 취소를 확인한다. 105의 완료 기록 조회와 중복 방지, 같은 가져오기의 중복 검사 생략, 성공한 사진 디코딩 결과 재사용을 유지한다.
- 외부 컨텍스트 저장 직후 화면의 기존 객체가 계속 오래된 값을 가리키는 실패를 재현했다. 수정 중 해당 객체의 한 필드만 다시 저장해도 다른 기기의 최신 제목과 수정일이 손실됐다(`02-latest.log`). 재저장 경로를 제거했다. 변경된 영구 식별자만 받아 등록된 행을 200개씩 갱신한다. 미저장 편집은 갱신 대상에서 뺀다. 다른 저장과 새 가져오기, 입력 보류, 취소, 실패 후 재시도도 `shared/Tests/ImportWorkerTests.swift`에서 검증한다.
- `MobileAppRootView`, `CalendarWidgetSnapshotPublisher`에서 입력 중 발행을 보류하고 정리 결과·저장·테마 갱신을 합친다. 중간에 취소되면 최신 요청과 강제 갱신 표시를 유지한다. 앱이 비활성일 때 이미 수신한 저장에 대한 갱신 시도는 남긴다.

| 작업·완료 각각 | 105 중앙값 / 최대 / 표준편차 (ms) | 수정 후 중앙값 / 최대 / 표준편차 (ms) | 중앙값 감소 | 수정 후 순서별 중앙값 (ms) |
|---:|---:|---:|---:|---:|
| 20 | 31.95 / 37.43 / 2.37 | 31.47 / 32.34 / 2.39 | 1.5% | 28.29 / 31.62 / 31.56 |
| 500 | 109.52 / 124.03 / 8.90 | 31.72 / 34.04 / 3.21 | 71.0% | 25.84 / 32.14 / 32.75 |
| 1,000 | 169.87 / 184.81 / 9.99 | 31.85 / 33.88 / 2.72 | 81.3% | 26.61 / 32.92 / 32.08 |
| 3,000 | 443.45 / 468.36 / 12.41 | 30.79 / 41.21 / 3.96 | 93.1% | 26.48 / 32.59 / 30.79 |
| 5,000 | 740.00 / 782.20 / 24.06 | 31.14 / 32.45 / 0.76 | 95.8% | 30.64 / 31.14 / 31.45 |

- 당초 105 점검의 중앙값은 30·99·170·459·788ms, 최악은 3.61초였다. 이번 동일 코드 재측정에서 3.61초는 재현되지 않았다. 이번 전후 각 60회에서 완료 활동 추가 0, 오류 0, 일반 완료 알림 회차당 1, 저장된 작업·활동 수와 활성 건수 일치, 최종 재정리 변경 0이다. 두 실행 모두 발열 상태는 전부 정상(0)이었다. 호스트의 1분 평균 부하 지표 최솟값·중앙값·최댓값은 전 2.67·3.54·7.60, 후 5.84·14.32·44.60이다. 물리적 부하는 동일하지 않았다. `02-{before,after}-*.load.json`에 시점별 값이 있다.
- 5천 건에서 일반 단계와 뒤따른 활동 단계의 메인 스레드 CPU 시간 중앙값은 각각 725.1→2.5ms와 452.2→6.5ms다. 두 단계가 모두 끝날 때까지 경과 시간은 2.46→2.50초였다. 백그라운드에서 계산하는 동안 입력과 화면 갱신이 가능해졌다. 20건의 중앙값 차이는 작다.
- 별도 부하로 3천 건에 서로 다른 가상 사진 36장(33,234,336바이트)을 더했다. 갱신 알림에서 실제 보드 조회와 별도 컨텍스트의 위젯 스냅샷 생성·파일 쓰기를 수행했다. 3회 최장 간격은 585.07·479.11·492.80→34.66·32.13·30.39ms다. 보드 조회 1.23~3.60→1.16~3.49ms, 위젯 3.01~6.23→2.87~6.56ms다. 이 값에는 OS 위젯 표시 시간과 네트워크 전송 시간이 들어가지 않는다.
- `scripts/benchmarks/ImportResponsiveness.swift`, `ImportOverlap.swift`가 전후 공통 시험이다. `02-{before,after}-summary.json`, `02-comparison.txt`, `02-overlap-{before,after}.log`와 여섯 순서별 xcresult에 근거가 있다. 위 수치는 02 수정 시점이다. 최종 소스의 결과는 최종 검증에서 따로 기록한다.
- `swift test --filter 'ImportWorker|[Ii]mportCoordinator|watchdog|DeferredRelationshipTests|[Ii]ntegrity|[Bb]ackfill|[Pp]rogressEvent|[Aa]ctivityImport|[Ww]idget|[Pp]ersistence|[Cc]loudKit|[Aa]ttachment'`에서 261개 통과, 선택 검사 7개 건너뜀. 206개 등록 행 중 미저장 제목 하나를 보존했고, 일반 검사 도중 활동 대기가 끝나도 검사 중복과 취소 후 실행이 없었다. macOS Debug 빌드 성공. 기존 일정 창 SwiftData import 경고는 04에서 확인한다.
- 최초 혼합 앱·화면 검사에서 XCTest가 프로세스 시작 이후 준비 신호를 받지 못해 4분 뒤 중단했다(`02-widget-input`). `PlanBaseMobileApp`의 Debug 전용 메모리 저장소와 공유 위젯 쓰기 차단을 호스트 테스트에도 적용했다. 시뮬레이터 재시작 후 분리한 `xcodebuild test -scheme PlanBase-iOS`의 `PlanBaseMobileTests/MobileTextInputActivityTests` 10개와 `PlanBaseMobileTests/PlanBaseWidgetSnapshotIntegrationTests` 14개가 모두 통과했다(`02-hosted`). 시험 시작 지연의 단일 원인은 확정하지 못했다.
- `PlanBaseLaunchUITests/PlanBaseTypingSyncUITests` 3개 모두 통과(`02-typing.xcresult`). 한글 입력 중 로컬 가져오기 3건을 수신해 완료 처리가 0건으로 보류되고, 입력을 끝내면 1건으로 합쳐진다. 새로 추가한 테스트는 입력 중 홈으로 나갔다 복귀하여 초안과 저장 1건을 검사한다. 날짜를 바꿔 새 날짜에 저장하고 다시 조회하는 검사도 성공했다.
- iPhone 14 Pro 시뮬레이터 iOS 26.5·27.2 Release에서 `DeferredRelationshipTests`와 `ImportWorkerTests`를 격리한 패키지로 각각 16개 통과했다(`02-iphone26`, `02-iphone27`). 01의 여섯 도착 순서와 백업 복원을 작업자 분리 뒤 재검증했다. `git diff --check`도 통과했다. 이 패키지는 AppIntents 의존성 없이 테스트 메타데이터 추출을 생략했다는 Xcode 경고가 있다. 실제 잠금·해제, 발열·메모리 압박, 운영 CloudKit 통신, 실기기 응답 시간 초과 재발 여부는 미검증이다.

## 03 대용량 백업과 복원

- 수정 전 macOS Release 로컬 저장소에 1,600×1,200픽셀의 서로 다른 PNG를 하루 한 장씩 생성했다. 36장 207,623,016바이트(198.0MiB)는 저장까지 3.25초, 37장 213,390,322바이트(203.5MiB)는 2.19초 뒤 `packageTooLarge`로 실패했다. 모두 메인 스레드에서 처리됐다. 실패 때도 원본 37장이 남았다. 근거는 `03-repro.swift`, `03-before-runtime.log`다.
- 기존 `BackupPackageCodec.makeContents`는 모든 사진을 메모리 사전에 모아 검증한 뒤 200MiB를 초과하면 거부했다. 기존 API의 거부 조건은 유지한다. 양쪽 앱은 `BackupTransferService`가 전용 ModelContext로 내보내고, `BackupArchive`가 원본을 자르지 않고 순서대로 각 200MiB 이하로 나눠 한 개의 `.easytaskbackup`에 담는다. 사진이 기준 이하인 일반 백업은 기존 패키지 V10 구조다. 전체 묶음의 목록·파일명·순번·백업 식별자와 SHA-256, 정렬·참조·이미지 디코딩을 검사한다. 한 조각만 따로 가져올 수 없다. 암호화하지 않은 파일의 체크섬은 전송 오류를 확인하는 용도다.
- `BackupPackageCodec`, `BackupPackageMerge`, `BackupPackageMergeValidation`, `BackupPackageParentLookup`, `BackupPackageRecordMerge*`, `BackupCodec`, `DiaryAttachmentService`, `DataIntegrity*`에서 기존 검증과 수렴 규칙을 두 처리 경로가 공유한다. 파일 검증 후 병합에서 읽은 사진도 다시 검증한다. 작업자는 전달받은 모델 컨테이너에서 만든 자신의 컨텍스트만 사용한다. 내보내기용 정리는 저장하지 않고 폐기한다. 출력은 같은 볼륨의 임시 패키지를 다시 검증한 뒤 한 번에 교체한다. 복원은 새 저장·취소를 확인한 뒤 한 번만 저장한다.
- `BackupExportOptionsView`, iOS·macOS의 `ArchiveView`와 `MobileBackupService`, `BackupService`에서 사진 예상 용량, 200MiB 초과분, 원본 분할과 사진 제외 선택, 중단을 제공한다. 사진 제외는 회고 본문을 유지한다. 손상된 사진이 있는 경우 원본 포함은 중단하고 명시적 사진 제외만 허용한다.
- `swift test --filter BackupTransferTests`에서 5장을 3개 묶음으로 나눠 회고 안의 상대 순서까지 확인했다. 누락·중복·손상·다른 묶음·바뀐 순번·심볼릭 링크·사진·목록·기록 변조 9가지와 쓰기/저장 공간 부족, 검증/교체/저장 취소, 새 편집과 다른 컨텍스트 저장 7가지를 시험했다. 공간 부족은 실제 디스크를 채우지 않고 해당 쓰기와 저장 지점에서 저장 공간 부족 오류를 발생시켰다. 기존 파일·대상 데이터·알림에 부분 반영이 없었다. 지원 버전별 패키지 V2~V10 및 JSON V1·V2를 가상 파일로 생성해 새 경로로 읽었다. 별도의 이전 형식 회귀 검사도 유지했다.
- 첫 iOS UI 검사에서 시스템 파일 선택기가 결과보다 먼저 창을 닫아 원본 포함 안내가 사라졌다(`03-exports`). SwiftUI 시트 닫힘과 실제 파일 선택 결과를 분리했다. iPhone 14 Pro 27.2에서 내보내기 → 로컬 파일 선택 → 병합, 양 방향 취소와 기록 복귀 2개가 통과했다(`03-exports2`). 공유 폴더의 사용자 문서는 사용하지 않았다.

| 사진 조건 | 원본 바이트 | 예상 초과분 | 실제 저장 묶음 | 복원·확인 |
|---|---:|---:|---:|---|
| 36장 | 207,623,016 | 0 | 1 | 기존 V10 읽기 통과 |
| 37장 | 213,390,322 | 3,675,122 | 2 | 37/37 SHA-256·UUID·회고·순서 일치, 2차 병합 추가 0 |
| 200MiB 직전 | 209,715,199 | 0 | 1 | 기록·사진 전수 재검증 |
| 정확히 200MiB | 209,715,200 | 0 | 1 | 기록·사진 전수 재검증 |
| 200MiB 초과 | 209,715,201 | 1 | 2 | 기록·사진 전수 재검증 |
| 37장 사진 제외 | 0 | 0 | 1 | 회고 본문 37건 유지, 소스 원본 37장 유지 |

- `scripts/benchmarks/BenchmarkPNG.swift`와 `BackupVolume.swift`를 별도 Release 패키지에서 실행했다. 경계는 마지막 PNG에 정상적인 보조 청크와 CRC를 넣어 1바이트씩 바꿨다. macOS 시험 첫 컴파일에서 테스트 매크로 내부 `try`를 보완했다. `03-actual2.log`의 최초 통과 후 메타데이터와 사진 읽기를 분리했다. 일반 백업 읽기 대조군은 현재 측정 맨 끝에서만 실행한다. iOS 26.5 시뮬레이터(`03-volume26`)는 이 분리 전에도 사진 37장 복원과 모든 경계를 통과했다.
- macOS Release에서 분리 전후 36장 내보내기 시점의 프로세스 최고 상주 메모리 증가분은 31.8→7.7MiB였다. 분리 후 `03-memory.log`에서 37장 내보내기 0.51초, 최초 복원 0.41초, 재병합 0.50초다. 20ms 간격으로 확인한 최장 응답 간격은 27.1·99.3·25.1ms다. 최초 복원에서 RSS 최고치는 약 200MiB 증가했고 같은 구간의 `phys_footprint` 관측 증가분은 0.69MiB였다. 재병합은 24.8MiB였다. RSS는 파일 매핑을 포함하며 표본 사이의 최대값은 확인할 수 없다. 단일 트랜잭션의 저장 비용은 남아 있다. 가용 용량이 작은 실제 기기와 수 GB 자료의 한계는 별도 검증 대상이다.
- 공통 관련 검사 213개 통과·6개 건너뜀(`03-metadata`), 지원 버전별 테스트를 포함한 보강 검사 23개 통과·2개 건너뜀(`03-compat`, 일부 중복). UI 실행 후 같은 시뮬레이터로 돌아간 첫 앱 내부 재검사가 XCTest 준비 전 멈춰 중단했다. 앱은 대기 중이었고 테스트 모듈 로드가 확인되지 않았다. 재부팅 후 앱 내부 백업 검사 8개가 성공했다(`03-hosted-isolated`). 사진 제외 안내와 파일 생성 전 취소 UI도 통과했다(`03-opt-out`).
- iOS 27.2 첫 대용량 실행에서 9개가 통과했으나 `03-volume27`의 두 번째 병합 때 `phys_footprint`가 202.7MiB 증가했다. 최초 저장된 이미지의 무결성 검사와 원본 비교가 같은 컨텍스트에 바이트를 보관하는 구간을 찾아, 병합에서도 이미 저장된 원본을 한 장씩 읽도록 했다. 현재 트랜잭션에 새로 추가·수정한 행은 저장 전 원본을 그대로 검증하며 이전 검사값을 폐기한다. 새 원본으로 교체하는 시점의 저장 실패·롤백·재시도와 화면의 기존 객체 갱신도 통과했다(`03-replace-photo` 9개, 별도 회귀 `03-capped` 136개 통과·4개 건너뜀).
- 개선 뒤 동일한 27.2 Release에서 10/10 통과(`03-repeat27`). 37장 내보내기 0.486초, 최초 복원 0.402초, 재병합 0.428초다. 20ms 응답 검사의 회차별 최장 간격은 각각 26.3·86.6·25.2ms였다. 재병합 중 표본의 물리 메모리 증가량은 202.72→5.52MiB로 줄었다. 내보내기는 5.52MiB, 최초 복원은 0.11MiB였다. 프로세스 최고 RSS는 최초 복원 후 429.1MiB이며 실제 기기에서 허용되는 메모리 한도를 보장하는 값은 아니다. 최종 macOS 빌드와 `git diff --check`가 통과했다. `03-volume-evidence.json`에 시험별 원자료를 보관했다.

## 04 일정 동시 편집

- 빌드 105와 같은 순서로 일정 이름·기간·메모를 읽고, 다른 경로가 메모와 두 날짜를 바꾼 뒤 첫 화면에서 제목만 변경했다. 같은 컨텍스트와 다른 컨텍스트 모두 제목 저장 시 3개 값이 초기값으로 돌아갔다. 중복 정리로 비활성화된 원본도 변경되고 성공을 반환했다. 테스트 초기 구성에서 저장 컨테이너 수명을 유지하지 않아 중단된 실행을 제외하고, 이를 바로잡은 수정 전 검사에서 8개 불일치를 재현했다(`04-before.swift`, `04-repro.log`).
- iOS `MobileCalendarDaySheet`·`MobileEventEditorSheet`, macOS `CalendarView`·`DesktopCalendarDayInspector`·`DesktopEventEditorSheets`가 값으로 편집 원본을 보관한다. Mac에서는 표시 월 밖으로 이동하거나 대표가 교체돼도 초안이 들어 있는 시트를 유지하도록 실시간 조회에 따른 교체를 없앴다. 두 플랫폼에서 `CalendarEventEditing`이 활성 대표와 SwiftData 행을 다시 조회하고 저장 후에도 대표와 내용을 확인한다. `CalendarEventRules.update`도 비활성 행 변경을 거부한다.
- 이름·기간·메모·색상을 최초값, 입력값, 저장된 최신값으로 비교한다. 기간은 두 날짜와 키를 한 번에 저장한다. 서로 다른 항목은 합치고 같은 변경은 중복 쓰기를 생략한다. 충돌 시 `CalendarEventConflictView`에서 최신 내용을 확인하거나 초안을 독립 일정으로 저장할 수 있다. 변경된 원본 삭제 시 작업 연결은 유지한다. 변경 없는 원본만 삭제와 연결 해제를 한 명령에서 처리한다.
- 검사 중 물리 ID까지 같은 두 활성 행을 대표 교체로 분류하던 경우도 별도로 구분했다. `swift test --filter CalendarEventEditingTests` 7/7 통과. 삭제, 비활성, 교체, 정리 전 복수 대표, 같은 물리 ID로 새 행, 동일 물리 ID 중복, 저장 알림 직후 대표 변경까지 확인했다. 회귀 명령 `swift test --filter 'Calendar|Event|PersistenceCommand|BoundedQuery|DataIntegrity|DeferredRelationship|ImportWorker|BackupTransfer'`는 최종 2개 검사 추가 전 197개 통과, 선택 성능 검사 3개 건너뜀으로 집계했다.
- macOS Debug 앱 빌드 통과. iPhone 14 Pro iOS 27.2에서 `PlanBaseLaunchUITests`의 `testCalendarConflictPreservesDraftAndSavesIndependentCopy`, `testCalendarDuplicateSaveFailureKeepsDraftAndRetries`, `testCalendarExistingEventEditPersistsAfterReopening` 3/3 통과. 별도 저장자가 제목을 변경하면 편집기에서 최신값과 초안을 동시에 볼 수 있고 복제 뒤 두 일정이 표시됐다. 이때 iOS에서 편집기 입력 중 크기 경고가 시스템 로그에 3회 관측돼 09번 확인 범위에 포함했다(`04-frame.log`).
- iPhone 14 Pro 시뮬레이터 Release의 공통 검사에서 iOS 26.5 일정·지연 도착 15개가 통과했다(`04-mobile`). 파일 검사를 더한 일정 전용 8개는 26.5와 27.2에서 모두 통과했다(`04-check26`, `04-check27`). 서로 다른 로컬 저장 컨텍스트에서 제목과 날짜·메모·색상을 변경하고 독립 사본을 추가해 실제 백업 파일로 두 번 복원했다. 일정 2건과 원본에 연결된 작업 1건이 유지됐다. 이는 각 기기에서 수신한 변경을 기준으로 한 시험이다. 오프라인 두 기기가 아직 서로의 변경을 받지 못한 사이의 서버 충돌과 Mac 창 직접 입력은 별도 확인 대상이다.
- `swift test -c release --filter 'CalendarEventEditingTests|calendarEventUpdate|CalendarEventReuse'`에서 실제 선택된 `CalendarEventEditingTests` 8/8 통과. `GoalMemoCooperativeQueryTests`의 기존 weak 변수 경고는 08번에서 확인한다. 앱·시뮬레이터·공통 검사 결과는 `04-evidence.json`에 정리했다.
- 기록 정정. Swift Testing의 마지막 `Test run with` 수에는 선택 실행 조건으로 건너뛴 검사도 포함됐다. 01~04의 선별 실행 로그를 개별 통과·건너뜀 기준으로 다시 세고 본문과 `01-04-counts.json`에 반영했다. 예를 들어 04는 전체 선택 200개 중 통과 197개·건너뜀 3개였다. 별도 수행한 핵심 재현, 화면, 대량 자료 측정 결과는 그대로다.
- 04에서 건너뛴 달력 성능 시험을 켜자 3개 중 월별 집계 비교가 6가지 조건에서 실패했다(`04-extra`). 동기화 중의 중복 행까지 모두 세던 옛 알고리즘과 현재의 논리 대표별 집계가 달랐다. `GoalCalendarPerformanceTests.swift`에 원래 물리 행 계산과 중복 자료를 보존하고 별도로 최신 행을 고른 비교군을 만들었다. 날짜별 조회와 앱이 쓰는 `CalendarMonthCountProjection`이 각각 이 비교군과 일치하고 원래 물리 행 수와는 다름을 검증한다. 두 달의 35·42칸과 30·200·1,000개 조합에서 전부 일치했다. 월별 검사와 일반 집계 검사 8개를 재실행해 모두 통과했다(`04-extra-fixed`). 서로 다른 계산 방법의 시간 차이는 앱 자체의 변경 전후 성능으로 집계하지 않았다.
- `PLANBASE_GOAL_CALENDAR_PERFORMANCE=1 PLANBASE_GOAL_CALENDAR_TEMPLATE_PERFORMANCE=1 PLANBASE_GOAL_CALENDAR_COUNT_PERFORMANCE=1 PLANBASE_GOAL_CALENDAR_COUNT_MODE=reference swift test --no-parallel --filter 'goalCalendar(OriginalCellLoop|MonthAndTimeline|TemplatePreview)Performance'`로 3개 모두 확인했다. 최종 Debug 일정 검사 8/8과 `git diff --check` 통과.

## 05 백업 암호화와 공유 주의

- 기존 경로에 합성 메모·사진 이름·PNG를 넣고 모든 파일의 바이트를 조사했다. 일반·분할 양쪽에서 3종 모두 직접 읽혔다(`05-before.swift`, `05-before.log`). 기존 체크섬은 무결성 검사에 쓰이며 기밀성을 제공하지 않는다. iOS는 파일을 선택하기 전, Mac은 내용을 확인하기 전에 집중 세션을 종료하던 것도 확인했다.
- `BackupExportOptionsView`에 포함 범위, 공유 시 읽기 위험, 지원 버전과 비밀번호 분실 시 복구 불가를 표시한다. 일반 백업은 이전과 같이 선택할 수 있다. 보호를 켜면 8자 이상, NFC 기준 UTF-8 1,024바이트 이내로 두 번 입력한다. iOS `MobileBackupService`·`MobileArchiveView`, Mac `BackupService`에서 보안 입력란과 재시도·취소를 제공한다. 앱은 암호와 복구 키를 저장하지 않는다. 보호하더라도 파일 수와 크기, 묶음 구조는 드러난다.
- `BackupProtection`·`BackupArchive`·`BackupPackageCodec`에서 16바이트 난수 salt마다 CommonCrypto PBKDF2-HMAC-SHA256 600,000회로 256비트 키를 유도한다. 파일마다 새 nonce와 상대 경로·헤더를 인증하는 AES-GCM을 사용한다. [Apple CryptoKit](https://developer.apple.com/documentation/cryptokit/aes/gcm)과 [OWASP의 PBKDF2 기준](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html#pbkdf2)을 참고했다. 실제 형식은 [아키텍처 문서](../../ARCHITECTURE.md#비밀번호가-있는-백업)에 기재했다. 보호하지 않은 패키지 V2~V10과 JSON V1·V2 읽기를 유지했다.
- `BackupTransferService`와 `FocusSessionService`는 모든 파일의 인증과 검증, 타이머 변경 확인 후에 가져온 자료와 종료 기록을 한 번에 저장한다. 성공한 뒤 같은 타이머만 지운다. `BackupProtectionTests`는 한글 정규화, 잘못된 비밀번호, 9개 파일 각각의 변조, 같은 크기 사진 맞바꾸기, 잘린 헤더·다른 형식으로의 교체, 취소, 재시도, 중복 병합, 진행 중인 집중·휴식과 세션 변경을 검증한다. 암호화 뒤에는 합성 표식 3개 모두 노출되지 않았고 잘못된 입력과 손상 파일에서 기존 저장 내역·타이머·변경 알림 수가 유지됐다.
- `MobileBackupServiceTests`에서 최초로 파일 보호 등급이 비어 있었다. 별도의 `.completeFileProtection` 대조 파일도 이 속성을 반환하지 않았다. 이를 확인하는 독립 검사만 해당 시뮬레이터에서 건너뛰며 실제 기기에서는 대조 파일 및 출력 파일의 보호 등급을 모두 검사한다. 앱 내부 9개 통과·1개 건너뜀(`05-host2`). 기기 잠금 시 접근 차단과 외부 파일 제공자의 실제 권한은 실기기 확인 대상이다.
- iPhone 14 Pro 27.2 화면에서 설정 행 가운데를 눌러도 켜지지 않던 동작을 전체 행 선택으로 바꾸고, 키보드에 가린 확인란은 다음 버튼과 포커스 이동을 연결했다. `testProtectedBackupRequiresMatchingPasswordAndRetriesWithoutReselectingFile`에서 파일 저장 → 재선택 → 잘못된 비밀번호 안내 → 같은 파일로 재시도 → 병합이 통과했다. 보안 입력 4회는 모두 가려져 기록됐다. 이 화면에서 크기 경고 1회가 확인돼 09번에 포함했다(`05-ui3`).
- `scripts/benchmarks/BackupExchange.swift`와 `BackupVolume.swift`로 Mac과 iPhone 14 Pro 26.5 시뮬레이터가 서로 다른 사진을 만들고 실제 파일을 반대 플랫폼에서 열었다. 1장과 37장(약 203.5MiB) × 일반·암호화 × 양방향 8가지에서 메모와 모든 원본의 SHA-256, UUID, 부모, 상대 순서가 일치했다. 별도의 Python hashlib·cryptography 검증도 양쪽의 암호화 파일 90개를 모두 인증하고 사진 76개를 대조했다. 4개 패키지의 salt와 각 패키지 내 nonce가 서로 달랐다. 검사 로그에는 합성 비밀번호·메모·사진 이름이 없었다.
- 암호화 대용량 복원 시 SwiftData가 저장 전까지 복호화한 모든 사진을 메모리에 보관하는 현상을 발견했다. 암호화 첨부 합계가 사진 한 장의 한도(20MiB)를 넘을 때에만 `BackupPhotoStorage`·`BackupPackageRecordMerge+TaskAndReview`가 새로 삽입하거나 바꾼 원본을 읽기 전용으로 메모리 매핑한다. 앱 임시 폴더의 빈 파일을 소유자 전용으로 만들고 iOS 파일 보호를 요청한다. 파일 이름을 지운 뒤 연결 수가 0임을 확인하고서만 원본을 쓴다. 경로로 다시 열 수 있는 평문 사본은 만들지 않는다. 저장 또는 롤백 후 매핑이 해제되면 운영체제가 공간을 회수한다. 이때 기기 저장 공간은 추가로 필요하다.

| 암호화한 37장 복원 | 작업 중 물리 메모리 증가량 | 복원 시간 | 최장 응답 간격 | 최종 측정 시 최고 RSS |
|---|---|---|---|---|
| Mac → iOS 26.5 Release | 204.78 → 9.39 MiB | 0.768 → 0.834초 | 143.8 → 116.7ms | 390.98 MiB |
| iOS → Mac Debug | 199.39 → 0.23 MiB | 0.618 → 0.709초 | 86.0 → 118.7ms | 269.97 MiB |

메모리는 작업 시작 시점과 주기적으로 관측한 최고 `phys_footprint`의 차이다. RSS는 매핑도 포함한다. 위 시간은 각 실행 1회의 관측치다. 두 환경에서 메모리를 절약하는 대신 전체 복원이 약 0.07~0.09초 더 걸렸다. 시뮬레이터가 실제 iPhone의 메모리 한도나 잠금 동작을 보장하지 않는다. 전후 비교 원본은 `05-cross-ios`, `05-cross-in`, `05-mapped-ios`, `05-mapped-in`, `05-sealed.json`이다.

- 처음으로 대량 병렬 검사를 돌렸을 때 800ms 간격 사례에서 상위 기록이 오기 전에 정리 완료 콜백이 도착하지 않았다(`05-regression`). 동일 시험을 분리하자 도착 순서 6개가 모두 통과했다. `DeferredRelationshipTests`의 여섯 시나리오가 같은 메인 액터와 타이머를 경합하지 않도록 이 묶음만 직렬화했다. 50ms·800ms 대기와 중간 정리 필수 조건을 유지했다. `PLANBASE_MEASURE_DELIVERY=1 swift test --filter 'Backup|Focus|DiaryAttachment|DeferredRelationshipTests|CalendarEventEditingTests|DataSafety|SchemaMigration'`의 병렬 실행을 세 번 반복해 매번 174개 통과·선택 2개 건너뜀. 800ms 간격 시험에서 첫 완료는 각각 269·267·256ms였다. `--no-parallel` 대조군도 통과했다. 마이그레이션 검사의 Core Data 경고는 08번에서 원인을 분리한다.
- `PLANBASE_BACKUP_MERGE_PERFORMANCE=1 PLANBASE_GOAL_BACKUP_PERFORMANCE=1 swift test --no-parallel --filter 'goalBackupExportPerformance|backupMergeOptimizationPerformance'`로 선택 검사 2개 통과. 1만 작업 내보내기 준비의 Debug 중앙값은 5.97초였다. Mac Debug 앱과 Watch 시뮬레이터 빌드, iOS 26.5 Release 격리 패키지 19개 통과. 기존 앱의 `ITSAppUsesNonExemptEncryption` 선언과 배포 설정은 변경하지 않았다. 새 빌드 제출 전 배포 지역과 백업 암호화를 포함해 [Apple의 암호화 사용 신고 절차](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/)를 재확인한다.
- `05-plain`에서 기존 일반 패키지 내보내기·읽기, 사진 제외 설명, 두 방향 취소 3/3 통과했다. `05-evidence.json`에서 검사별 선택 수와 통과·건너뜀, 인증 건수, 전후 메모리 차이를 확인할 수 있다. `git diff --check` 통과.

## 06 동기화 로그에 남는 개인 정보

- 105 점검의 중첩 오류에 상세 오류 배열, CloudKit 부분 오류, 중복 오류와 임의 도메인을 추가했다. 수정 전 `swift test --filter CloudKitLogPrivacyTests`에서 가상 문구·UUID·경로·원인·복구 제안의 비노출 검사 5개가 실패했다(`06-before.log`). 이벤트 ID와 합쳐진 전체 문자열이 공개 출력에 전달되던 경로다.
- `CloudKitErrorDescription.swift`와 `CloudKitSyncService.swift`에서 이벤트 종류와 허용 목록의 오류 도메인, 숫자 코드만 남기고 중복을 제거했다. 알 수 없는 도메인은 Other로 기록한다. 최대 12종을 표시하며 안내는 전체 원인을 계속 조사한다. 기존 시스템 지연 검사에서 로그의 원문을 요구하던 한 조건을 정확한 코드 문자열 비교로 바꾸고, 화면에서 지연·용량 부족·미분류 오류를 안내하는 검사도 유지했다. [Apple 로그 공개 범위](https://developer.apple.com/documentation/os/oslogprivacy)를 참고했다.
- `CloudKit*ConvergenceProbe.swift`, `PlanBaseContainerFactory`, 앱 시작·위젯·Watch 연동·Live Activity·알림 처리의 오류 출력을 점검했다. 공개 로그에 오류 원문, 경로, 작업 ID와 진단 토큰을 넣지 않는다. Debug 진단의 전체 반환값은 메모리에 유지하며 출력에는 상태만 담는다. `scripts/run-cloudkit-convergence.sh`의 결과 해석은 별도로 추출해 성공·실패 4가지 통과, 원문 0건을 확인했다(`06-probe-parser.json`). 기기 설치와 실제 동기화는 실행하지 않았다.
- 공통 회귀 검사 `swift test --filter 'CloudKit|cloudKit|LegacyStore|legacyStore|Companion|companion|ImportWorker|DeferredRelationship'`에서 82개 통과, 실패·건너뜀 0개(`06-regression.log`). 500건을 초과하는 부분 오류의 크기 제한과 용량 부족 안내도 확인했다.
- iPhone 14 Pro iOS 27.2 시뮬레이터에서 격리된 공통 패키지를 Release로 빌드해 동일한 로거 경로를 4개 검사로 확인했다(`06-release.log`). `xcrun simctl spawn "$SIM" log stream`과 `log show` 양쪽에 CKErrorDomain(2)·Other(77)·NSURLErrorDomain(-1001)·CKErrorDomain(25)와 진단 상태가 남았다. 식별자·원문 검출 0건(`06-stream.json`, `06-release-public.json`). 시험용 번들의 App Intents 메타데이터 추출 생략 안내가 있다. 검증 범위는 앱이 생성하는 로그이며 시스템 내부 출력과 운영 기기의 원격 수집 환경은 미검증이다.
- 단순 포함과 완전 일치의 중복 검사를 정리한 뒤 지연·개인 정보 검사 7개가 다시 통과했다. iOS·macOS·watchOS Debug 빌드와 git diff --check 통과. Watch의 기존 delegate 사용 중단 경고는 08에서 다룬다.

## 07 작업 저장과 알림 예약 결과 구분

- `mobile/Tests/TaskNotificationSchedulerTests.swift`의 가상 센터로 미래 알림을 거절하고, 재예약한 다음 제목·시각 교체를 거절했다. 수정 전 작업의 최신 제목·시각은 저장됐지만 대기 목록은 각각 0건·구 예약 1건이었다. 권한 거부를 포함해 호출자에게 전달되는 결과가 없어서 세 조건 모두 실패했다(`07-before-host.log`).
- 원인은 예약 예외를 출력만 하고 호출자에게 빈 결과를 반환하던 구조다. `TaskNotificationScheduler.swift`가 최신 저장 상태를 조회하고 [동일 식별자 교체 규칙](https://developer.apple.com/documentation/usernotifications/unnotificationrequest/identifier)에 따라 예약한 뒤, 한 묶음마다 실제 대기 목록을 다시 읽는다. 구형 식별자도 새 예약 확인 전에는 유지하고, 진행 중 완료로 취소된 건은 되살리지 않는다. 중첩 호출은 마지막 결과를 기다린다.
- `ReminderStatusView.swift`를 앱 타깃에 등록하고 `MobileAppRootView`와 `MobileBoardTaskList`에서 미예약, 기존 알림 잔존, 권한 거부와 권한 요청 필요 상태를 구분한다. 재시도는 작업을 다시 저장하지 않는다. 사용자 요청을 통해서만 권한 창을 띄우며 권한을 꺼 둔 기기에는 설정 이동을 제공한다. 기기별 예약 상태는 동기화 대상에서 제외했다.
- `swift test --filter 'TaskReminder|taskReminder|TaskLifecycle|taskLifecycle|FocusNotification|focusNotification|[Rr]eminder|TaskEditing|FocusSession|TaskRules'`에서 31개 통과. 모의 센터와 집중 알림을 포함한 앱 내부 검사 8개, 추가 경합 조건 포함 11개가 차례로 통과했다. `07-before.log`의 디버깅 재시작 요청에 따른 시험 프로세스 종료와 `07-check.log`의 XCTest 미연결은 테스트 시작 전 실패였다. 전용 시뮬레이터에 새로 설치해 재실행했다.
- `mobile/Tests/PlanBaseLaunchUITests.swift`에서 폼 아래의 미생성 행을 찾기 위해 위로 스크롤하게 고쳤다. 첫 3건은 탐색 단계에서 실패했고 이후 세 화면 모두 통과했다(`07-ui2.xcresult`). 이때 캡처에 날짜 헤더와 안내가 겹치는 문제가 있어 두 배너의 레이아웃을 조정했다.
- 기존 시스템 알림 UI 검사가 Live Activity의 동일한 제목만으로 통과한 사실을 캡처에서 확인했다. 실제 배너의 본문과 독립된 제목을 모두 요구하도록 수정했다. iOS 26.5의 깨끗한 iPhone 14 Pro 시뮬레이터에서 허용, 예약 1건, 홈 화면의 제목·본문 표시까지 통과했다(`07-delivered26.xcresult`, `07-allow26-system.log`). 실제 센터 검사는 기존 전용 Debug 설정의 5초 트리거를 사용했다. 일반 달력 예약의 날짜·제목·기한은 모의 센터의 실제 UNCalendarNotificationTrigger로 검증했다.
- iOS 27.2에서 동일한 설정 버튼 두 개를 구분하지 못해 상세 버튼에 별도 접근성 식별자를 지정했다. 권한 거부 뒤 작업을 다시 열어 시각 유지, 설명, 설정 앱 진입을 확인했다(`07-denied2.xcresult`). 이 환경은 설정 첫 화면으로 이동하므로 직접 찾는 순서도 표시한다. `07-delivered2/4/5`에서는 시스템 설정 조회 응답을 받지 못해 초기 검사에 실패했다. `07-delivered3`에서는 권한을 허용했지만 SpringBoard가 로컬 클라이언트 부재로 요청 두 번을 거절했다. 대기 0건, 앱의 예약 실패·재시도 안내를 확인했다. 시뮬레이터 환경 근거로 실기기 전달 실패를 단정할 수 없다.
- 위 실패를 근거로 작업 저장과 권한 조회를 분리했다. 작업을 저장한 직후 편집기를 닫고 권한 조회 중에는 별도 진행 상태를 표시한다. 시스템 설정 조회만 5초로 제한하며, 응답이 없을 때 거부로 간주해 기존 알림을 지우지 않는다. 사용자 선택을 기다리는 권한 창은 시간 제한을 두지 않는다. 저장 직후 응답 지연, 지연 뒤 재시도, 권한 상태 변경, 구형 예약, 동시 편집과 집중 알림까지 포함한 최종 앱 내부 검사 14개 통과(`07-scheduler4.log`).
- iOS 27.2의 7개 UI 회귀 검사에서 5개가 통과했다(`07-flow`). 실패한 두 녹화에서 이월 검사는 실행 인수가 누락돼 데모 작업만 표시됐고, 지난 알림 검사는 직전 완료 작업의 실행 취소 안내가 다음 버튼을 가렸다. 전용 데이터가 준비됐는지 검사하고 안내가 닫힌 뒤 실제 상태 변화를 기다리게 수정했다. 단독 재현(`07-al1`)에서는 이월 1건 경고와 취소를 확인했다. iOS 26.5에서는 이월, 미래 알림과 재시도 뒤 완료·재개·삭제까지 세 검사 모두 통과했다(`07-alert26`). 수정한 배너도 날짜와 겹치지 않았다.
- iOS 27.2 재시작 전후 모두 세션의 설정 조회만 기록되고 응답이 없었다(`07-delivered6/7`). 권한 미확정과 서비스 장애를 구분하는 추가 검사에서 장애 때도 권한 요청으로 넘어가던 문제를 재현했다(`07-unavailable-before`, 1개 검사에서 2개 단언 실패). 최초 대조 결과에서 권한이 필요한 미결정 상태가 확인될 때만 권한 요청을 시작한다. 나머지는 요청 없이 결과를 표시한다. 앱 내부·일반 화면 검사에서 운영체제의 권한을 건드리지 않도록 실제 작업 알림 권한 요청과 예약도 전용 화면 검사에 한정했다.
- `07-a8`에서 이월 데이터 검사를 포함해 8건이 통과했다. 유일한 실패는 15초간 유효한 실행 취소를 10초만 기다린 검사로, 앱의 실행 취소 시간은 그대로 두고 접근성 요소가 사라지는 시점을 검사한다. `07-after-unavailable`에서 추가한 권한 상태 검사를 포함한 14건이 통과했다.
- 같은 서비스가 처리하는 집중 알림의 설정 확인 앞에 대기·전달 목록 요청이 있었다. 응답 불가 상태에서 두 건을 호출한 실패(`07-before-focus`)를 재현하고 설정 조회를 먼저 하도록 순서를 조정했다. `07-after-focus`에서는 15건 모두 통과, 응답이 없는 동안 추가 목록 조회는 0회이고 기존 예약을 보존한다.
- iOS 26.5의 새 시뮬레이터에서 수정 후 시스템 배너 제목과 본문을 다시 확인했다(`07-system26b`, 1/1). 시스템이 07시 08분 17.935초에 예약 1건을 회신하고 22.947초에 발화 후 0건이 됐다. 같은 제목의 Live Activity와 알림 배너가 동시에 있는 모습도 구분했다.
- `07-board-final` iOS 27.2에서 보드 9건 모두 통과했다. 미예약·구 예약 잔존·권한 거부·권한 조회 실패 안내와 카드, 재시도 후 새 요청 한 건, 저장 내용 다시 열기, 완료 0건·재개 1건·삭제 0건, 과거 알림 기록과 미래 알림 확인·취소, 이월 및 스크롤을 확인했다. 서울→뉴욕 변경을 시험용 센터와 시스템 시간대 변경 알림으로 모의한 후 동일한 예약이 하나만 남았다. 앱 내부 검사는 런던 전환과 실제 UNCalendarNotificationTrigger의 다음 발화 시각도 대조했다. 기기의 시간대 설정은 변경하지 않았다.
- `07-focus-final` iOS 26.5에서 집중 UI 1건 통과. 앱의 시작·정지·재개·종료·휴식·종료 조작을 거쳐 실제 스케줄러가 모의 센터에 보낸 유효한 단일 요청이 집중 → 없음 → 집중 → 없음 → 휴식 → 없음으로 바뀌었다. 작업 상세에서 키보드 표시 중 크기 경고 1건은 09에 포함한다.
- iOS 27.2에서도 홈 배너 제목과 본문까지 최종 통과했다. 설치·재시동 직후에는 설정 응답이 늦었다(`07-system27b`). 격리된 앱으로 설정 조회의 실제 응답을 대기하니 요청부터 19.76초 만에 응답이 왔다(`07-warm-stream.log`). 다음 앱 실행에서 일반 사용자와 같은 권한 창을 거쳐 허용, 07시 13분 03.790초 대기 1건, 08.798초 발화 후 대기 0건을 확인했다(`07-warm27.xcresult` 및 `07-warm27-system.log`). 시스템이 준비되는 시간, 잠금·집중 모드·워치 전달·실제 기기의 전달 지연은 이 결과로 보장할 수 없다.
- 마지막 Debug 화면 계측 변경 후 `07-host-last` 15/15, `07-replace-last` iOS 26.5의 예약 교체 실패·재시도·시간대 변경 1/1, `git diff --check` 통과. `07-summary.json`은 재현 실패와 최종 성공을 구분한다. 실행 대상은 `PlanBaseMobileTests/TaskNotificationSchedulerTests`와 `FocusIntentNotificationTests`, `PlanBaseLaunchUITests/PlanBaseLaunchUITests`의 알림·이월·집중 검사다. 권한 감사는 별도 시뮬레이터로 분리한다.

## 08 자동 회귀 검사

- 변경 전 `scripts/verify-platform-builds.sh`는 SwiftPM Debug·Release와 iOS·Mac 빌드 및 내장 Watch·위젯을 확인했다. 별도 Watch scheme, iOS 앱 내부 검사, 화면 검사, 대량 데이터 계측을 호출하지 않았다(`08-gate-before.txt`). 별도 Watch Debug·Release 빌드와 번들 검사도 기본 명령에 추가하고, 새 [검사 절차](../../STABILITY_CHECKS.md)에 `scripts/verify-stability.py`의 용도별 실행법을 기록했다.
- `scripts/benchmarks/`의 Swift 파일은 테스트할 공통 소스만 복사한 별도 패키지에서 실행한다. 성능 비교 기준은 Git archive로 가져온 `4cc1d01`이다. 앱 내부와 화면은 실제 Xcode test bundle로 실행한다. 테스트 선택 누락·예상하지 못한 건너뜀·빈 로그·화면 크기 경고를 성공으로 처리하지 않는다. 시뮬레이터와 저장소는 실행할 때마다 새로 만든다.
- `SchemaMigrationTests`에 V1 및 버전 정보 없는 구형 저장소의 재개방 후 건수·인스턴스 ID 검증을 추가했다. 단일 고유 저장소에서 기존 코드와 현재 코드 모두 마이그레이션 중 CoreData의 다른 클라이언트 완료 경고가 8회씩 발생했다. 4개 직렬 검사에서 32회를 확인했다. 재개방 정합성은 통과했고, 경고는 로그에 보존했다. 배포된 스키마를 변경하지 않았다.
- Watch delegate의 구형 API, 약한 참조를 검사하는 `GoalMemoCooperativeQueryTests`, `PlanBaseLaunchUITests`의 액터 경고를 정리했다. `actool`로 앱 아이콘 카탈로그의 대상을 하나씩 대조해 macOS의 미지정 항목 경고가 공용 Watch 이미지 항목에서 발생함을 확인했다. Watch 대상 리소스를 분리해 `project.pbxproj`에 연결했다. 세 플랫폼의 컴파일된 에셋과 아이콘이 이전과 바이트 단위로 일치했다(`08-actool.log`, `08-compare-assets.log`).

### 페어링 검사에서 새로 발견한 결함

1. `08-link2`에서 iPhone 14 Pro와 Watch SE 3세대를 연결한 직후 동반 앱 등록이 늦어졌다. 오류 7018을 처리하는 Watch 앱이 `EXC_BREAKPOINT`로 종료됐다. `08-watch-assertion.json`에서 작업 큐, `_dispatch_assert_queue_fail`, Swift의 액터 검사와 `WatchCompanionController.flush`를 확인했다. iPhone의 응답 시간 초과 보고와 다른 종료다. Watch의 응답·오류 클로저를 모두 `@Sendable`로 선언하고 값만 메인 액터에서 처리했다. 이후 같은 오류에도 프로세스가 유지됐다.
2. `08-link3`은 대기열 0 → 1 → 0 → 0, 승인 영수증 1개에 성공했지만 iPhone 칸반 사진에는 작업이 0개였다. `08-watch-board-before.log`에서 별도 쓰기 컨텍스트가 화면에 전달한 변경 횟수도 0회였다. `WatchCompanionService`와 `WatchCompanionBridge`가 저장을 마치면 수정 중인 행을 제외한 등록 객체를 갱신하고 작업 변경을 한 번 전달하게 했다. 승인 재전송과 빈 요청은 추가 갱신을 만들지 않는다. `WatchCompanionTests` 12개가 통과했다.
3. `08-link4`에서 오류 7018을 두 차례 견디고 위젯과 수신 확인은 통과했지만 열린 보드가 여전히 비어 있었다. AppKit과 UIKit에 실제 화면을 올리니 `modelContainer`가 시작 단계의 화면용 컨텍스트를 기본 컨텍스트로 덮고 있었다. `08-context-before.log`의 식별 검사 2개, `08-ios-context-before.log`의 식별·갱신 검사 3개가 실패했다. `VisibleDataRefresh.swift`의 `planBaseStartupContext`로 iOS와 Mac 기본 창·집중 창의 적용 순서를 통일했다. 수정 후 `08-context-after` Mac 10개, `08-ios-context-after` 앱 내부 62개 통과, 파일 보호 속성 확인 1개 조건부 건너뜀, 실패 0개다.
4. `08-link5`에서 수정한 앱을 새 iOS·watchOS 27.2 기기 쌍에 설치했다. 동반 앱 확인 지연 2회에 각각 종료 없이 프로세스 유지, 확인 지연 뒤 다시 열기, 오늘 목록 수신, 오프라인 등록, 재연결·수신·재실행을 통과했다. 저장 대기 건수는 0 → 1 → 0 → 0, iPhone 승인 1건, 위젯 1건, 열린 iPhone 보드가 0건에서 1건으로 갱신됐다. `08-link5/watch-screens.log`에 iPhone·Watch 화면 4장의 실제 표시를 기록했다. 설치 대기 중 재실행은 시험 도구의 동작이다. 실제 watchOS 10, 무선 단절, 백그라운드 사용자 정보 전송, 정상 계정의 독립 CloudKit은 별도 실기기 인수 대상이다.

### 명령 재실행과 검증 한계

- `swift test --no-parallel --filter 'DeferredRelationshipTests|ImportWorkerTests|BackupTransferTests|BackupProtectionTests|CloudKitLogPrivacyTests|CalendarEventEditingTests|watchCompanion|PersistenceViewRevision|PlanBaseStartup'` 61개 통과(`08-shared.log`). UI 컨텍스트 수정 후의 검사다.
- `./scripts/verify-stability.py desktop`은 새 임시 패키지에서 10개 통과(`.local/stability-pg4gz2ho`). `./scripts/verify-stability.py data --runtime 27.2`도 iPhone 14 Pro Release 57개 통과(`.local/stability-wmgg1uqd`). 실시간·저장 로그 모두 동기화 진단 코드와 결과 표식이 있고 가상 원문은 0건이었다. UI 테스트 및 패키지 테스트 타깃에서 App Intents 의존성이 없어 메타데이터 추출을 생략한다는 Xcode 경고는 기록에 남겼다.
- 초기 검사 때 Simulator 창 조작이 불가능해 XCTest와 설정을 확인했다. 격리한 26.5·27.2의 설정에서 터치·AssistiveTouch 항목을 찾지 못했다(`08-lock1~3`). 이후 시뮬레이터의 측면 버튼으로 두 버전의 잠금·복귀를 별도 검증했다. 아래의 추가 검사에 홈 이동과 구분해 기록했다.
- 같은 선별 회귀 검사에 시작 처리·알림·Watch 위젯을 추가한 `swift test -c release --no-parallel --filter 'DeferredRelationshipTests|ImportWorkerTests|BackupTransferTests|BackupProtectionTests|CloudKitLogPrivacyTests|CalendarEventEditingTests|watchCompanion|PersistenceViewRevision|PlanBaseStartup|PlanBaseBootstrapTests|TaskNotification|TaskReminderTests|WatchWidgetSnapshot'`은 77개 통과·실패 0개·건너뜀 0개였다(`08-release-related.log`).
- 로그의 일부를 변경해 검사 도구 자체도 시험했다. 최초에는 완료 수 10이 1로 인식됐고 800ms 조건을 빼도 메서드명만 같으면 통과했다(`08-parser-boundary-before.log`). 필드 값·중복과 도착 조건 6개를 확인하도록 수정했다. 누락·중복 도착, 잘못된 완료 수, 숨은 실패와 예상 밖 건너뜀 등 음성 대조 10건 전부 거부했다(`08-script-check2.json`). 실제 기록 120회와 앱 내부 62건, 조건부 건너뜀 1건, iPad의 경고 원본 10건도 재집계했다. Watch와 연동한 iPhone도 따로 런타임 경고를 수집한다.
- 105 소스의 스키마·이관·호환 상수·Info.plist·권한 등 31개 파일 해시와 16개 빌드 구성의 식별자·버전·최소 OS 등이 동일했다(`08-compat.json`). `git diff --check`와 신규 파일 공백 검사를 통과했다. 이때 빌드 입력·시험 지원 파일 485개 중 29개가 Git 미추적 파일이다(`08-runner-after.json`). 빌드 번호는 105 그대로다.
- 이 단계에서 `scripts/verify-stability.py`의 세 기기별 화면 검사를 같은 Debug 빌드로 실행하고 원본 로그, xcresult, 런타임 로그를 대조했다(`08-ui-summary.json`). iPhone 14 Pro 26개·iPad A16 5개·iPhone SE 3세대 3개, 총 34개 기능 검사 통과, 실패·건너뜀 0개다. 한글 초안 입력 중 이벤트 3건을 받고 보류한 뒤 실제 Home → 복귀 → 입력 종료 후 한 번만 처리했다. 날짜 변경 후 한 번만 추가됐다. 백업·복구, 일정 충돌과 저장 실패, 알림, 메모 재실행, iPad 다섯 화면 회전도 확인했다.
- **09 수정 전 화면 품질 검사는 실패**했다. 순서대로 XCTest 경고 7·4·3건, 앱 로그의 실제 크기 오류 27·10·13건이다. 같은 사건을 합산하지 않는다. 각 호출 기록을 보관했고 최종 검증은 두 경로 모두 0건을 요구한다. `08-phone1`, `08-pad1`, `08-small1`이 비교 기준이다. 검사 도구에서 `simctl spawn`의 UID 501 조회 안내와 시뮬레이터 프레임워크의 중복 클래스 안내가 출력됐다. 테스트를 중단하지 않았으며 원본 로그에 보존했다.

## 09 새 글 메모의 화면 크기 경고

- `mobile/Tests/PlanBaseLaunchUITests.swift`의 `testMemoPreservesEditsAcrossTabsAndBackgroundReturn`을 iPhone 14 Pro iOS 27.2에서 단독 실행했다. `09-before.log`에서 글 메모 생성 선택 후 14.08~15.24초 사이에 경고가 나왔고, 기능 검사는 통과했다. XCTest가 표시한 한 건과 달리 해당 실행에서 앱은 4건을 남겼다.
- `log show --backtrace`의 이미지 UUID·오프셋을 동일한 시뮬레이터의 격리 앱에서 LLDB로 확인하고 `atos`로 대조했다. 08에서 발생한 50건, 단독 실행 4건 모두 SwiftUI `InputAccessoryBar.body`에서 `_FrameLayout.init(width:height:alignment:)`로 들어간 경로다(`09-images.log`, `09-symbols.log`). 템플릿 검색·작성, 저장한 작업, 이모지 편집의 추가 4개 검사에서 5건도 동일했다(`09-extra-before`). 음수 또는 비유한 크기의 정확한 수치와 축은 로그에 없다.
- 글 메모의 `ToolbarItemGroup(placement: .keyboard)` 한 곳만 제거한 대조군(`09-control.patch`)에서 원래의 입력·백그라운드·탭 복귀 검사가 그대로 통과하고 경고가 4→0건이 됐다(`09-no-text-toolbar`). 프레임 계산을 SwiftUI의 키보드 도구 막대에 맡기던 경로가 원인이다. 다른 화면의 크기 계산이나 실행 시간 제한에 의한 종료와 연결할 근거는 없다.
- `shared/Core/Components/KeyboardActions.swift`에서 입력 뷰는 유지하고 포커스가 있는 동안 필요한 높이만 하단에 확보하도록 변경했다. [Apple의 safeAreaInset 설명](https://developer.apple.com/documentation/swiftui/view/safeareainset%28edge%3Aalignment%3Aspacing%3Acontent%3A%29-4s51l)과 [FocusState의 하위 입력 포커스 규칙](https://developer.apple.com/documentation/swiftui/focusstate)을 참고했다. `MobileMemoView`의 글·체크리스트, `MobileTaskDetailSheet`, `MobileEventEditorSheet`, `MobileReviewComposerSheet`, `BackupExportOptionsView`, `SavedTaskEditorSheet`, `TemplateLibraryView`, `TemplateRoutineEditor`, `ActivityHeatmapThemeEditor`의 iOS 경로 10곳이다. 키보드 닫기, 비밀번호 확인 칸 이동과 기존 접근성 식별자를 유지한다.
- `09-controls.json`에서 원래의 오류 59건이 모두 동일한 네 개 상위 프레임에 해당하는지 대조했다. 반복 실행을 합친 수치이며 장애 사용자 수가 아니다. `09-post1`에서 iPhone 14 Pro 기본 복귀와 최대 접근성 글씨 키보드 토글 검사 2/2, `09-small2`에서 SE 3세대의 체크리스트·빈 초안·백그라운드·큰 글씨 4/4 통과. XCTest 경고와 앱 로그의 크기 경고는 각각 0건이다. 새 검사 `testNewTextMemoLargeTypeKeepsKeyboardActionsReachable`은 키보드 두 번 표시·닫기, 버튼이 키보드에 가리지 않는 위치·높이 44pt 이상, 입력 내용 보존과 탭 복귀 후 재열기를 검증한다.
- SE 3세대의 최대 글씨에서 편집 전 안내가 말줄임표로 잘리는 현상도 캡처했다(`09-small2/typing-text.png`). `MobileMemoView`에서 높이에 따라 두 문장·제목 규칙·짧은 안내를 선택하고 제목 규칙을 접근성 힌트로도 제공했다. 일반·큰 글씨에서 원래 글 내용을 축소하지 않는다.
- `swift test --no-parallel --filter '[Mm]emo|[Tt]emplate|[Cc]alendarEvent|[Dd]ailyReview|[Ss]avedTask|[Tt]heme|BackupProtection|[Tt]askEditing'`은 239개 통과·선택 진단 12개 건너뜀·실패 0개였다(`09-shared.log`). 권한 오류 513 로그 4건은 읽기 전용 저장소에서 사전 저장 실패와 작업 롤백을 확인한 검사 두 개에 대응한다.
- 안내 조정 뒤 `09-small3`에서 SE 3세대 4개 재통과, 실제 화면에서 제목 안내·저장 상태·키보드 버튼이 분리돼 표시됐다(`small.xcresult`의 `memo-AX5-empty-keyboard`). `09-pad2`의 iPad A16 6개도 통과했다. 회고·보드·일정·집중 회전, 실패한 메모 저장 재시도와 회전, 큰 열→작은 열→큰 열에서 이어쓰기·메모 1건 유지까지 포함한다. 두 기기에서 XCTest 경고·앱 크기 오류·건너뜀 모두 0건이다.
- `09-more1`에서 iPhone 연관 화면 8개 중 7개 통과, 템플릿 저장 실패 재시도 검사 1개가 중간에 실패했다. 크기 오류는 없었지만 작업 제목에서 키보드를 닫을 버튼도 사라졌다(`09-template-last.png`). 검색 칸과 달리 SwiftUI List 전체의 포커스만으로는 개별 행의 편집을 감지하지 못했다. `TemplateRoutineEditor`에서 이름과 각 행의 제목·메모·체크리스트·예상 시간·태그를 `draft.id`와 필드 종류로 구분했다. `swift test --no-parallel --filter '[Tt]emplate|[Ss]avedTask'`에서 51개 통과·선택 2개 건너뜀(`09-template-shared`). 기존 화면 검사에 이름·제목·예상 시간 숫자 패드의 닫기와 초안 보존을 추가했다.
- 추가 실행 `09-post26`에서 iOS 26.5 iPhone 14 Pro의 기본 메모 복귀·최대 글씨 키보드 검사 2/2 통과·경고 0건. iOS 27.2의 `09-template2`는 첫 검사의 화면 조작을 끝내고 XCTest가 종료 보고서를 기다리는 중 3분 제한을 넘겼다. 도구 표본은 `XCTCrashLogTracker.waitForPendingCrashlogs()`, 앱 표본은 일반 메인 루프 대기였다(`09-teardown-{52890,52986}.log`). 수집한 위젯 종료 요청은 시험 앱 재설치 시점의 `installcoordinationd`였다. 이 로그로 기기 충돌을 단정하지 않는다. 같은 바이너리를 새 시뮬레이터에 단독으로 설치한 `09-template3`에서 해당 검사 47.2초 통과. 다음 최종 인수 명령은 기기별로 직렬 실행한다.
- 템플릿 입력 후 숫자 키보드를 닫고 예상 시간 25분을 유지한 뒤, 추가 정보 접기에서 우선순위 메뉴가 잘못 열려 저장을 막았다. 같은 바이너리 `09-template2`·`09-template3`에서 모두 재현했다. 터치 좌표(196.5, 454.8)는 접기 버튼(세로 445.8~463.8) 안이었고 메뉴(612.3~646.6)에서 떨어져 있었다(`09-disclosure.json`, 두 녹화와 `09-fresh-estimate.png`). `TemplateRoutineEditor`에서 목록의 기본 선택기 대신 iOS 메뉴 스타일과 독립된 버튼 모양을 적용하고, 접기 레이블에 44pt 영역을 지정했다. 접기와 다시 펼치기, 예상 시간 유지와 실제 우선순위 선택을 따로 검사한다. 공통 51개 재통과·선택 2개 건너뜀(`09-template-priority`).
- 최종 수정 뒤 iPhone 14 Pro iOS 27.2에서 템플릿 만들기·편집·버리기·적용 43.8초, 입력과 저장 실패 후 복구 39.2초로 2/2 통과했다. 25분 입력, 접기, 재열기, 우선순위 높음 선택과 다시 접기를 연속 확인했다. 실패·건너뜀·크기 경고는 모두 0건이다(`09-template4.xcresult`, `09-template4-runtime.json`, 실행별 비교 `09-all-summary.json`). 전체 앱 회귀 명령은 `./scripts/verify-stability.py apps --runtime 27.2`이다.

## 추가 검증과 수정 이력

### 실행 기준

- Xcode 27.2(27B52), Apple Swift 6.4.2, macOS 27.0.1, Apple M1 Max. 기기 시험은 새로 만든 시뮬레이터만 사용했다. 소스 비교 대상은 `4cc1d01`이며 현재 Git 기준점은 `3ec9c11`이다.
- 첫 전체 검증 직전 `git diff --check`, `git diff --cached --quiet`, 미추적 소스와 스크립트의 공백 검사, `4cc1d01` 대비 호환성 파일 31개와 빌드 구성 16개의 비교가 통과했다. 빌드·시험 입력 486개 중 새 파일 30개를 포함해 파일별 SHA-256을 저장했다(`final-source.json`). 문서는 이 개수에서 제외한다.
- 수정한 확인 도구에 실제 성공 로그와 함께 일부러 잘못 구성한 로그를 넣었다. 09번의 iPad 열 전환 누락을 추가해 11가지 누락·중복·실패·예상 밖 건너뜀을 모두 탐지했다(`final-script-check.json`). iOS 앱의 실행 결과와 단순 콘솔 출력을 구분하고 실제 앱 로그의 경고 횟수는 XCTest의 합쳐진 동일 경고와 더하지 않는다.
- 첫 실행에서 Mac 대상이 여러 개라는 Xcode 경고가 발생했다. `xcodebuild -showBuildSettings`로 자동·범용·호스트 아키텍처 지정과 두 구성을 비교했다(`final-mac-settings-*`). 이 Mac에서는 자동 선택 시 Debug가 arm64, Release가 arm64와 x86_64였다. 범용 대상을 지정하면 양쪽 모두 두 아키텍처가 포함된다. 기존 arm64 위젯으로 `lipo -verify_arch`를 한 번에 하나씩 실행해 arm64 성공, x86_64 누락을 확인했다.
- 첫 `./scripts/verify-platform-builds.sh` 종료 코드 0. 공통 Debug 939개 중 통과 897·선택 42, Release 902개 중 통과 892·선택 10, 두 구성 모두 실패 0. iOS 내장 Watch 포함, 별도 Watch, macOS 각 두 구성의 빌드·번들·개인정보 보호 매니페스트 검사가 모두 통과했다(`final-platform.log`, `final-gate.json`).
- 양 구성에서 읽기 전용 저장소 검사 6개와 이관 관련 45개를 직렬로 다시 실행했다. 모두 통과했다. 저장 권한 오류 513은 저장 실패를 유도한 5개에서 총 7회로, 각 전체 실행의 7회와 일치했다. CoreData 이관 경고는 V1 저장소 8건, 버전 없는 구형 저장소 8건, 중복 삽입 순서를 반대로 해 두 번 여는 검사 16건으로 각 전체 실행의 32회와 일치했다(`final-notices.json`). 새 저장소로 재개방한 뒤의 내용과 ID 검사를 통과했다. 실행 명령은 두 구성에서 `swift test -c <debug 또는 release> --no-parallel --filter '[a-zA-Z]+ReadOnly(Pending|Clean|Final|Engine|PreSave)'` 및 `--filter '[vV]ersioned[VSC]|compatibleV5Store|[eE]xistingUnversionedStore|initialDesktopStore|appFactoryOpensPreviousDefault|migratedDuplicate|[mM]igration'`이다.

### 선택 진단에서 확인한 미저장 값 보존

- 첫 선택 Debug 검사에서 `goalBackfillPendingTaskFetchIsolation`이 두 조건에서 실패했다. 빌드 105 원본과 같은 파일(블롭 `b689cf01`)이며 [이전 분석의 대조군](OPTIMIZATION_2026_10_02_RESULTS.md)과 일치했다. 저장되지 않은 완료일·상태·비활성 표시가 있는 컨텍스트에서 `includePendingChanges=false`로 모델을 직접 불러오면 저장소의 값이 편집 중인 객체를 덮었다. `processPendingChanges()`를 먼저 호출해도 발생했다. 기본 조회, 앱의 실제 보완 작업과 별도 컨텍스트 대조군은 통과했다.
- `TaskActivityBackfillService`가 기존에 사용하던 별도 조회 경로를 `SavedTaskPages`로 분리해 실제 보완과 회귀 검사가 같은 동작을 호출하게 했다. 매 페이지마다 미저장 여부를 다시 확인한다. 저장된 행 수와 ID, 원래 값 보존, 추가·수정·삭제 대기 ID, 별도 조회자의 깨끗한 상태, 다음 페이지가 비었는지 확인한다. 해당 보호 검사를 기본 Debug에 포함했다. `TaskActivityService`의 식별자 읽기는 별도 저장 컨텍스트를 쓰고, 완료 사전 조회는 미저장 변경이 없을 때만 수행한다. 일정 조회도 별도 컨텍스트와 명령의 사전 저장을 확인했다.
- `PLANBASE_GOAL_BACKFILL_PENDING_REGRESSION=1 swift test --no-parallel --filter goalBackfillPending`. 동일 앱 코드와 격리한 임시 패키지에서 105의 원본 테스트 파일로는 2개 통과·1개 실패(불일치 2건), 앱 조회 경로로는 3개 통과·0개 실패였다. 기본 99개, 저장본 100개, 대기 처리 후 저장본 100개의 물리 ID가 대조군과 각각 완전히 일치했다. 원래 보완 검사인 99개 조회·5개 추가·총 105개와 보류 항목의 변경 전후 값 비교를 유지했다. **SwiftData 직접 호출의 동작은 여전히 재현된다.** 앱에서 해당 호출을 피하도록 한 경로의 보존 결과만 통과로 판단한다. 근거는 `final-task-pending-before.swift`, `final-task-pending-raw.log`, `final-task-pending-ids.log`, `final-task-pending-pages.json`이다.

### 선택 필기 검사 실행기

- 첫 선택 검사 42개에서 23개가 통과하고 위의 미저장 값 대조군 1개가 실패한 뒤, 필기 검사를 시작할 때 SwiftPM 시험 프로세스가 중단됐다. 나머지 17개는 실행되지 않았다. `final-pencil-crash.json`은 해당 시험 프로세스의 종료 정보와 호출 경로만 담고 있다. `swiftpm-testing-helper`의 SIGTRAP은 `PKReplicaManager` → 환경설정의 번들 ID 처리 → `CFEqual` 경로였다. 프로세스에 번들 ID가 없던 경우다.
- 동일 테스트 바이너리를 임시 전용 ID와 분리한 환경설정으로 실행했을 때 2.76초 만에 통과했다(`final-pencil-2`). `GoalMemoDrawingPerformanceTests.swift`에서 번들 ID가 없는 Mac SwiftPM에 한해 이미 컴파일한 필기 검사 하나를 전용 ID로 호출한다. 기기 앱이나 서명 설정을 변경하지 않는다. 자식 프로세스의 번들 ID와 종료 코드, 3가지 크기 × 5가지 연산의 출력 수를 확인한다.
- 첫 명령의 `-j3` 인수를 `-j 3`으로 바로잡고 재실행했다. 시스템 임시 위치에서는 검사에 성공해도 macOS의 번들 접근 안내가 출력됐고 중간 경로 대조군에서는 실행 파일을 찾지 못했다. 실행 위치를 실제 테스트 번들 옆의 임시 디렉터리로 정한 후 `PLANBASE_GOAL_MEMO_DRAWING_PERFORMANCE=1 swift test --no-parallel --filter goalMemoDrawingPerformance`를 격리된 공통 패키지에서 두 번 실행했다. 2.96초·2.97초, 각 15개 측정과 원본·내용·비트맵 일치 검증 통과. 권한 경고·건너뜀 0건과 임시 폴더 정리를 확인했다(`final-pencil-direct4`, `final-pencil-direct5`).
- 중단 뒤 실행하지 못했던 선택 검사 17개는 기존 바이너리로 이어서 실행해 모두 통과했다(515.257초). 첫 실행 23개와 미저장 값·필기 재검사, 나머지 17개의 결과를 이름으로 대조해 최초 선택 42개 전체를 분할 실행으로 확인했다(`final-optional-rest.log`, `final-optional-coverage.json`). 첫 실행의 실패와 중단은 위에 따로 기록했다.

### 02 추가 검증 · 하루 활동 화면 갱신

- 첫 선택 진단의 `goalArchiveRefreshPerformance`에서 작업 1만 개와 진행 이력 10만 개를 다시 계산하는 시간이 길었다. 입력을 막는 구간을 구분하기 위해 iPhone 14 Pro 시뮬레이터 iOS 27.2 Release에서 별도로 측정했다. 앞의 동기화 후처리 60회 비교와 분리한 결과다.
- 실제 `ArchiveQuerySession.apply`와 `refreshIfNeeded`, 고정한 30일, 메모리 저장소를 사용한다. 각 크기에서 첫 로드 1회, 작업 수정·범위를 모르는 변경 알림·회고만 수정은 각각 3회씩 실행한다. 저장과 알림은 측정 전에 끝낸다. 메인 액터를 20ms마다 확인하고 화면 데이터 준비 완료를 관찰할 때까지 걸린 시간, 가장 긴 응답 간격과 해당 스레드의 CPU 시간을 기록한다. 진행 이력 묶음에서는 작업당 진행·중지 5쌍과 추가 전환을, 완료 기록 묶음에서는 각 작업의 활성 완료 기록 하나와 메모 수정을 검증한다.
- 수정 전 작업 5,000개와 진행 이력 5만 개로 별도 계측한 시간의 중앙값은 이전 형식 완료 데이터 조회 89.08ms, 작업 조회·대표 선택 166.99+25.90ms, 정렬을 포함한 날짜별 목록 구성 48.73ms였다. 이 구간이 입력을 받지 않고 이어졌다. 별도 실행 주체에서도 같은 기간의 진행 이력 후보를 읽고(639.66ms) 전체 이력을 다시 읽었다(1,220.14ms). 7번은 이력을 다시 읽었고 회고만 바꾼 3번은 기존 색인을 사용했다(`archive-timing/timings.json`).
- `DailyActivityQueryService.swift`에서 처음 읽은 진행 이력을 재사용하고 구간 시작보다 앞선 이력이 필요하면 추가로 읽는다. 날짜 계산과 정렬에는 값 타입만 전달한다. 작업·집중 기록을 100개 ID씩 처리하고 검색어가 없을 때 체크리스트는 조회하지 않는다. 이미 활성 완료 기록을 확인한 작업은 중복 조회를 생략한다. 다른 날에만 완료 기록이 있는 경우도 보완 대상에서 제외한다. `BoundedQueryService+Archive.swift`에서 조회 조건과 대표 선정을 공유한다. 첫 시도에서 Swift가 두 개의 긴 조건식을 컴파일하지 못해 저장소에서 거르는 조건과 이전 날짜 규칙을 분리했다.
- `DailyActivityTests.swift`에 305개 작업의 범위 이전에 시작한 진행 시간·대표 교체·체크리스트 검색 순서, 512개 작업의 완료일·시각·보관일·계획일 우선순위, 300개를 읽는 도중 저장된 삭제 한 건을 감지하고 재조회해 299개를 확인하는 검사를 추가했다. `swift test --no-parallel --filter '[Dd]ailyActivity|[Aa]rchive|[Pp]rogress|[Ff]ocus|[Ii]mportWorker|[Bb]ackfill|[Cc]hecklist'` 최종 189개 통과·7개 선택 검사 건너뜀(`archive-final-check.log`). 조회 도중 변경 2개 검사는 추가로 8회 연속 모두 통과했다(`archive-race-test-*.log`).

범위를 특정하지 않은 변경 알림 뒤의 전후 비교다. 단위는 ms다. 각 3회의 중앙값과 가장 긴 한 회차를 구분한다. 응답 간격에는 확인 주기 20ms가 포함된다.

| 조건 | 작업 수 | 최장 응답 간격 중앙값 | 최장 응답 간격 최댓값 | 갱신 완료 시간 중앙값 | 메인 스레드 CPU 시간 중앙값 |
|---|---:|---:|---:|---:|---:|
| 진행 이력 | 1,000 | 75.62 → 40.02 | 79.88 → 56.25 | 521.47 → 406.55 | 95.71 → 54.01 |
| 진행 이력 | 5,000 | 346.01 → 33.91 | 350.56 → 35.29 | 2,487.95 → 1,843.68 | 487.55 → 282.17 |
| 진행 이력 | 10,000 | 763.84 → 34.23 | 765.81 → 41.25 | 5,071.28 → 3,544.96 | 1,058.14 → 542.04 |
| 완료 기록 | 1,000 | 153.60 → 30.12 | 153.68 → 30.14 | 183.73 → 95.78 | 153.54 → 78.99 |
| 완료 기록 | 5,000 | 740.95 → 33.02 | 746.12 → 36.10 | 900.96 → 594.29 | 870.77 → 544.17 |
| 완료 기록 | 10,000 | 1,522.96 → 43.59 | 1,543.98 → 43.98 | 2,034.59 → 1,537.78 | 2,005.48 → 1,455.34 |

진행 이력과 완료 기록을 각각 30회씩 전후 비교했다. 60쌍의 SHA-256이 모두 같았다. 날짜와 순서, 작업·회고의 식별자 및 내용, 완료·진행·집중 시간, 검색·열기 상태를 확인했다. 열 상태 값은 전 회차 0이었다. 1만 작업과 10만 진행 이력의 갱신 완료에는 여전히 약 3.54초가 걸린다. 입력 가능 시점과 모든 목록이 준비되는 시점은 다르다. 첫 조회·작업 변경·회고만 수정한 결과도 각각 `archive-after/comparison.json`과 `archive-done-after/comparison.json`에 기록했다.

동일 조건을 다시 실행하려면 저장소에서 아래처럼 실행한다. 아래 시험 전용 스크립트는 근거 폴더의 격리된 패키지만 변경하며 원래 측정값을 덮어쓰지 않는다. 비교 대상 서비스 두 파일은 처음 상태인 `3ec9c11`과 동일한지를 검사했다.

```sh
export S="$PWD/.local/planbase-stability-riTIRX"
label=$(date +%Y%m%d-%H%M%S)
python3 "$S/archive-probe.py" "progress-$label"
python3 "$S/archive-compare.py" "progress-$label" archive-before
PB_COMPLETED=1 python3 "$S/archive-probe.py" "completion-$label"
python3 "$S/archive-compare.py" "completion-$label" archive-done-before
```

작업 1,000개와 이력 1만 개의 첫 조회 한 번은 최장 간격이 85.93→113.93ms로 늘었다. `python3 "$S/archive-pairs.py" "first-$label"`로 각 버전의 빌드 확인용 한 번씩을 따로 보관하고 새 시뮬레이터 6대에서 버전을 번갈아 먼저 실행했다. 각 기기의 10개 결과가 전후 동일했다. 기기별 첫 조회 응답 간격은 아래와 같다.

| 먼저 실행한 버전 | 전후 최장 응답 간격 중앙값 | 수정 전 → 수정 후, 각 한 쌍(ms) |
|---|---:|---|
| 수정 전 | 148.29 → 31.04ms | 148.29 → 30.76, 322.65 → 31.04, 115.70 → 33.47 |
| 수정 후 | 115.04 → 40.57ms | 89.46 → 56.62, 132.54 → 40.57, 115.04 → 40.47 |

전체 6쌍의 중앙값은 124.12→36.97ms, 최댓값은 322.65→56.62ms, 모집단 표준편차는 77.55→8.92ms였다. 6대 모두 수정 후 짧아졌으나 처음 관측한 단일 증가의 원인은 확정하지 않았다. 반복 생성·부팅 중 호스트의 1분 부하 평균은 각 실행 시작 시 전 151.68·262.97·319.18, 후 201.13·265.81·302.48(최소·중앙·최대)로 높았고 열 상태는 전부 0이었다. 실제 iPhone의 절대 시간으로 해석할 수 없다. 근거는 `archive-pairs/summary.json`, 준비 2회와 비교 12회의 XCTest 기록 및 `archive-pairs-audit.json`이다.

### 08 추가 검증 · 기록 탭 오류 안내와 중복 조회

- iPhone 14 Pro iOS 27.2에서 하루 활동·작업 이력·회고·완료 취소 화면 11개 중 10개 통과, 1개 실패, 건너뜀 0개, 앱 크기 경고 0건이었다(`final-hist/history.xcresult`). `testDailyActivityLoadFailureCanRetryWithoutShowingEmptyState`에서 첫 조회를 의도적으로 실패시킨 뒤 10초 동안 ‘다시 시도’가 나타나지 않았다. 당시 녹화와 화면 요소에는 자동으로 다시 불러온 정상 목록이 표시됐다(`final-hist-before-retry.png`).
- `MobileArchiveView`의 첫 요청과 화면 활성화 알림이 같은 필터·데이터를 연달아 요청한다. `ArchiveQuerySession.refreshIfNeeded`는 첫 조회 중에도 다시 읽고, 실패한 직후에는 안내를 지우고 다시 조회할 수 있었다. `GoalArchiveCacheValidityTests.swift`에서 진행 중인 실제 조회를 잠시 보류하거나 처음 한 번만 실패시키는 두 검사를 추가했다. `swift test --no-parallel --filter goalArchiveCacheDuplicateAppearance` 수정 전 2개 실패·3건 불일치(`archive-retry-old.log`).
- `ArchiveQuerySession.swift`에서 중복된 첫 요청이 진행 중인 조회를 취소하거나 오류 안내를 지우는 것을 막았다. 명시적 재시도와 새 저장·날짜·필터·미저장 변경, 취소 후 재진입은 다시 읽는다. 앞의 공통 회귀 명령으로 수정 후 191개 통과·선택 7개 건너뜀(`archive-retry-check.log`). `scripts/verify-stability.py`의 `data`에 하루 활동과 조회 동시 변경·캐시 검사, `iphone`에 재시도와 검색·날짜 이동을 포함했다.
- 같은 11개를 처음부터 재실행해 **11개 통과·실패 0·건너뜀 0**(350.20초)이다. 오류 화면에는 ‘하루 기록을 불러오지 못했습니다. 다시 시도해 주세요.’와 ‘다시 시도’ 버튼이 있었으며, 빈 기록 또는 추가 페이지 버튼은 없었다. 10.23초에 재시도를 눌러 작업 내용을 확인했다. 통합 로그의 앱 실행 경고와 XCTest의 크기 경고는 0건이다(`final-hist2/history.xcresult`, `final-hist2/history-media/803FF.png`, `final-hist2/history-runtime.json`). 시뮬레이터 로그 수집 명령의 호스트 UID 이름 조회 메시지는 앱 실행 로그와 구분했다.

### 08·09 추가 검증 · 보드의 입력칸과 작업 안내

iPhone 14 Pro iOS 27.2에서 편집 관련 12개를 더 실행했다. 처음 9개 통과, 3개 실패, 건너뜀 0개, 두 종류의 크기 경고 모두 0건이었다(`final-edit/editing.xcresult`). 화면 녹화와 접근성 요소를 대조해 다음을 구분했다.

- `testChecklistDraftSaveCancelAndProgressChip`에서 키보드 쪽으로 내리던 제스처가 편집창 닫기를 시도했다. 변경사항 폐기 확인창이 순서 변경을 막았다. 실제 키보드 닫기 버튼으로 닫힘을 확인한 뒤 정렬·저장·수정 취소를 재검사했다. 이때 별도로 ‘진행을 시작했어요’ 안내가 두 번째 항목을 가려 토글해도 미완료로 남는 현상을 발견했다(`final-edit2/826ED-0.3-small.png`).
- `testSavedTaskShortcutLargeTextPickerAndDuplicateValidation`에서 최대 글씨로 ‘/’ 입력 후 첫 후보가 키보드 아래에 있어 42회 스크롤로도 선택할 수 없었다. `MobileBoardHeaderControls.swift`와 `MobileBoardView.swift`에서 최대 글씨로 포커스를 얻거나 후보가 처음 보이면 입력 영역이 위로 오도록 했다. 글자마다 이동하지 않는다. 일반·최대 글씨, 정확히 일치하는 입력, 중복 입력어 거부 검사가 통과했다(`final-edit2` 2개 통과, 위 토글 1개 실패).
- `testUXConsecutiveCompletionTargetsAndKeyboard`에서 두 번째 상태 메뉴의 터치 지점 y=664.33pt가 첫 안내의 437~757pt 안에 있었다(`final-edit/overlap.json`). `MobileBoardView.swift`에서 버튼이 있는 안내를 목록과 분리해 실제 스크롤 영역을 줄였다. 버튼이 없는 안내는 기존처럼 터치를 통과시킨다. 실행 취소 대상과 15초 유효기간을 바꾸지 않았다.
- 중간 재검사 `final-edit3`은 iPhone 14 Pro 4개 통과·실패 및 건너뜀 0개(197.88초)였다. 정렬·저장 후 1/2가 편집 취소 후에도 유지되고, 이동한 다음 나머지를 완료하면 2/2이며 부모는 ‘진행 중’이었다. 일반·최대 글씨 완료 취소, 중단·재개 후 완료 취소 시 기록 확인, 연속 완료 직후 마지막 작업 취소와 한글 입력을 검사했다. 단, 탭 터치 지점이 -1, -1인 로그가 있어 실제 ‘메모’ 탐색 막대와 돌아온 보드도 확인하도록 검사를 강화했다.
- SE 3세대 최댓값에서 입력어는 통과했다. 연속 완료는 기본 스와이프가 상단 막대에서 시작해 취소 시간 초과로 실패했다(`final-edit3se`). 보드 안에서 드래그하자 15초 내에 취소할 수 있었다. 다만 키보드 닫기 후 XCTest가 애니메이션 종료 신호를 기다리며 3분 제한을 넘겼다(`final-edit4se`). 같은 시점의 검사 실행기에서는 `waitForQuiescence`, 앱의 메인 스레드 표본 684개 중 680개에서는 이벤트 대기가 확인됐다. 강제 종료로 분류하지 않았다. 이때 키보드가 열린 화면에서 입력칸 윗부분이 잘린 것을 발견했다(`final-edit4se/editing-media/B304A.png`). 탐색 막대 하단 74pt에 오차 1pt를 허용해도 입력칸 상단이 43.5pt여서 추가한 검사가 실패했다(`final-edit5se`).
- 시간 초과 당시 전체 명령은 실패했으나 XCTest가 실행기를 다시 시작한 후 ‘0 tests, 0 failures’를 출력했다. `.xcresult`에는 1건 실패, 스크립트의 실패 목록은 비어 있었다. `scripts/verify-stability.py`에서 시간 초과도 검사별 실패로 집계하고 같은 메서드의 중복 실패는 세지 않는다. 기존 로그에서 시간 초과를 성공 요약과 합친 경우와 같은 실패를 두 번 표시한 경우를 포함해 음성 대조 13개 모두 거부했다(`runner-control-before.log`, `runner-controls.json`).
- `MobileBoardComponents.swift`와 `MobileBoardView.swift`에서 입력에 필요한 세로 공간을 먼저 남기고, 남은 높이에 맞춰 버튼이 있는 안내를 배치했다. 큰 글씨와 44pt 이상 조작 영역, 전체 접근성 문구를 유지했다. 키보드를 대화식으로 닫는 검사에서는 시작·끝 지점과 속도를 보드에 맞춰 지정했다. 시험 시간 제한·취소 시간은 그대로다. `final-edit6se`에서 실제 메모 화면 진입과 한글 초안 보존이 통과했다. 안내에 날짜만 보이던 부분은 두 줄로 조정했다.
- SE 최종 재검사 `final-edit7se` 2개 통과(148.06초), 실패·건너뜀·크기 경고 0건. 최대 글씨와 키보드 조건에서 입력칸 상단은 43.5→94.5pt로 개선돼 탐색 막대 하단 74pt와 분리됐다. 입력칸 하단은 159.5pt, 안내 상단은 198.09pt였다. ‘완료 보기’와 ‘실행 취소’는 각각 147×44pt였으며 겹치지 않았다. 사진은 `final-edit7se/editing-media/B8EFC.png`, 위치는 같은 폴더의 `02315` 첨부를 참고한다. 긴 문구·제목은 줄임 표시되고 전체 문구는 접근성 레이블에 남는다. VoiceOver로 실제 음성을 듣는 검사는 하지 않았다.
- iPhone 14 Pro 같은 12개를 재실행해 12개 통과, 실패·건너뜀·크기 경고 0건, 584.45초였다(`final-edit7/editing.xcresult`). 입력칸 상단 133.33pt, 탐색 막대 하단 113pt, 안내 상단 302.67pt, 두 버튼 각각 147×44pt였다. `final-edit7/editing-media/27902.png`와 `E2A79` 첨부를 대조했다. 일정 추가 실패 후 제목·메모와 3일 기간 모두 유지됐다(`4B8C5.png`). 이어서 저장 후 메모 원문까지 대조하는 단언을 추가했다. 변경 후 명령은 `./scripts/verify-stability.py iphone small`이다. 다른 편집 검사까지 재실행할 때는 근거 폴더의 `final-extra.py`에 새 실행 이름과 `editing`을 준다.

### 08 추가 검증 · 성능 시험 데이터와 메모 검색

- iPhone 14 Pro 27.2에서 회고·메모 등 11개 중 10개 통과, 1개 실패, 건너뜀과 크기 경고 0건(`final-rec`). 합성 사진을 선택해 저장·다시 열기·전체 화면·삭제 취소·삭제 후 글 보존까지 통과했다. `testMemoCooperativeQueryChangesAndTabReturnKeepUnsavedDraft`는 ‘성능 메모 199’를 찾지 못했다(`final-rec/C4832-0.85-small.png`).
- XCTest는 시작 후 5.23초에 준비용 앱을 종료했다. 해당 시험에서 새로 만든 시뮬레이터의 전용 `ResponsivenessFixtures/v1.store`만 읽기 전용으로 집계했다. 작업 750개, 진행 이력 1,500개, 메모·일정·템플릿 0개였다(`final-rec/fixture-counts.txt`). 처음에 250개씩 작업을 저장하다 중단됐고 두 번째 시작 때는 작업이 이미 있어 준비를 끝냈다고 판단했다.
- `shared/Tests/ResponsivenessPerformanceTests.swift`에 저장 횟수와 별도 컨텍스트 재진입 검사를 추가했다. `swift test --filter responsivenessFixtureCommitsAllFamiliesTogetherAndReopens`에서 실제 저장은 13회였다(`fixture-atomic-before2.log`). `ResponsivenessPreviewFixtures.swift`에서 시험 자료를 한 번의 저장 명령으로 준비한다. 새 합성 작업에 한해 `SeedService.swift`의 기존 완료 활동 생성 함수를 재사용하며 배포 앱의 완료 동작은 바꾸지 않았다. UI 검사도 첫 준비가 끝난 후 다시 시작한다.
- `swift test --no-parallel --filter 'responsivenessFixtureCommits|[Ss]eed|[Dd]emoData|[Dd]iscoveryPreview'` 8개 통과(`fixture-atomic-after.log`). 1회 저장 후 작업 3,000개, 진행 이력 6,000개, 서로 다른 작업의 유효한 완료 활동 2,760개, 메모 200개, 일정 180개, 템플릿·항목 각 1,000개가 있었다. 기존에 중단된 옛 시험 파일은 복구하거나 덮어쓰지 않는다. 이 진단은 새 시뮬레이터에서 실행한다.
- 재검사 `final-rec2/records.xcresult`에서 11개 통과, 실패·건너뜀·크기 경고 0건, 417.91초였다. 준비 후 로컬 저장소를 별도로 읽어 작업 3,000개, 진행 이력 6,000개, 템플릿 1,000개, 일정 180개, 메모 200개를 대조했다(`final-rec2/fixture-counts.txt`). 검색어 A→B→A, 탭 복귀, 저장 실패 시 초안 유지, 다시 저장 후 한 건만 존재, 합성 초안만 삭제까지 81.64초에 통과했다. 화면은 `final-rec2/records-media`의 `7E9F1.png`, `8DA8F.png`, `9C59B.png`, `6EFBF.png`에 있다. `iphone` 명령에 메모 검색과 회고 사진 저장·재열기·삭제 검사를 추가했다.

### 08·09 추가 검증 · iPad 열 전환과 키보드

- `final-tab`은 6개 통과, 1개 기기 조건 건너뜀으로 전체 명령 실패다. `testAdaptiveLargestTextCalendarAndArchiveRemainUsable`이 iPhone 전용이어서 iPhone 검사 묶음으로 옮기고 iPad의 상태 유지와 큰 글씨 단일 열 검사를 추가했다. `final-tab2`는 7개 통과·1개 실패·건너뜀 0개다. 두 번 모두 앱과 XCTest 크기 경고는 0건이었다.
- 첫 실행에서 체크리스트 검사 끝과 다음 검사 준비 때 회전 대기 중 XCTest가 애니메이션 종료 신호를 두 번 받지 못했다. 재실행에서 `testAdaptiveChecklistKeepsInputAcrossColumnChanges`는 좁은 열로 전환한 직후 글자를 더 입력하는 동작 앞뒤에 각 60초씩 대기한 후 3분 제한에 걸렸다. `final-tab2/during-runner.sample`의 표본 756개는 `_waitForQuiescenceAsPreEvent`에서 대기했다. `during-app.sample`은 메인 스레드 763개 중 757개가 이벤트 대기였으며 `while-waiting.png`에는 추가 글자가 반영돼 있었다.
- 빌드 입력 파일 486개의 해시를 확인해 별도 복사한 뒤 전환 시점과 키보드·입력 대상 변화를 측정했다. 기본 동작 3회와 포커스 직접 해제 한 줄만 뺀 조건 3회에서 모두 글자를 계속 쓸 수 있었다. 두 조건 모두 편집 중 전환 6회 중 6회씩 키보드 숨김과 표시가 생겼다. 전환부터 다시 표시까지 각각 708~938ms, 724~791ms였다. 명시적으로 키보드를 닫은 뒤 열을 바꿨을 때는 각 6회 모두 다시 열리지 않았다(`padtrace1/metrics.json`, `padtrace2/metrics.json`). 이 비교에서 자동화 시간 초과 자체의 원인을 확정하지 못했다. 제품 포커스 코드 변경은 적용하지 않았다.
- `mobile/Tests/PlanBaseLaunchUITests.swift`에서 ‘넓은 열 → 좁은 열 → 넓은 열’ 중 실제 입력칸 너비, 기존 값, 키보드와 닫기 버튼의 복귀를 확인하고 추가 포커스 탭 없이 한글을 이어 쓴다. 키보드를 닫은 뒤 두 번 더 전환해 그대로 닫혀 있는지 확인한다. 기존 입력 내용 단언과 3분 제한은 유지했다.
- `final-tab3/tablet.xcresult`에서 iPad A16 27.2 8개 전부 통과, 실패·건너뜀·화면 크기 경고·애니메이션 종료 신호 대기 메시지 모두 0건(274.09초). 이전 시간 초과 검사는 37.788초에 통과했다. 재발 가능성까지 배제하지 않았다. `ipad` 명령에 보드 상태, 최대 글씨 단일 열, 체크리스트 열 전환을 추가했다.

### 02·09 추가 검증 · 메모 첫 조회 오류에서 화면 멈춤

- iPhone 14 Pro 27.2의 보충 UI 검사 `final-more/more.xcresult`에서 13개 중 11개 통과, 2개 실패, 건너뜀과 잘못된 프레임 크기 경고 0건이었다. 최대 글씨에서 메모 첫 조회가 실패했을 때와 회고를 본 뒤 가로에서 세로로 전환했을 때였다.
- `testMemoInitialLoadFailureShowsRetryInsteadOfEmptyList`에서 메모 탭을 누른 뒤 60초간 앱 유휴 응답이 없었다. 합성 자료를 쓰는 시험 앱의 실행 139~154초에 RSS가 6,016,000→6,482,768KiB(마지막 약 6.18GiB), CPU가 99.0→98.5%였다. 추가 증가를 막으려고 해당 시험 앱만 종료했다. XCTest는 180초 초과로 기록했다. `final-more/memo-usage-*.txt`, `memo-app*.sample`, `manual-stop`과 녹화 D4BD0을 보관했다.
- 당시 두 번째 표본은 메인 스레드 904개 중 904개가 Core Animation의 화면 배치·표시 안에 있었고 739개는 SwiftUI 호스팅 뷰의 배치, 444개는 항목 목록 업데이트 검사, 378개는 이름으로 이미지를 불러오는 경로를 포함했다. 초기 ‘메모 없음’ 화면에서 오류 안내로 전환하자 화면이 그려지지 않았다. 이 현상과 09의 키보드 크기 경고, 102·103의 실기기 응답 시간 초과 사이 인과관계는 확인되지 않았다.
- 별도 소스 복사본에서 UI 자동화 없이 탭을 열고 메인 큐에 100ms마다 신호를 남겼다. `memo1`의 최대 글씨 4회(기본 전환·애니메이션·재실행·다른 테마) 모두 조회 한 번 후 오류 뷰의 등장 알림부터 신호가 끊겼다. 기본 글씨의 조회 실패와 최대 글씨의 정상 조회는 모두 유지됐다. 이후 진단 실행에는 메모리와 마지막 신호 시각을 이용해 멈춤을 조기 종료하는 제한을 두었다.
- `memo2`에서 오류 제목 축약, 높이 고정 해제, 탐색 막대 안쪽 제목은 단독으로 효과가 없었다. 오류 기호를 빼거나 스크롤 화면으로 바꾸면 정상 표시됐고, 기존 오류 안내를 그대로 둔 상태에서 조회 전 로딩을 표시해도 정상 동작했다. `memo3`에서 목록이 나타난 후의 조회 실패, 재시도, 검색어 설정·삭제도 응답이 유지됐다.
- `mobile/App/Features/Memo/MobileMemoView.swift`에서 첫 조회 세션이 만들어지기 전을 로딩으로 처리했다. 초기 레이아웃 중 서로 다른 두 `ContentUnavailableView`가 연속 표시되던 조건을 제거했다. 결과가 실제로 비었을 때의 만들기 버튼과 오류 안내·재시도, 접근성 글씨 크기는 그대로다.
- 실제 화면 검증은 `memo4/more.xcresult`에서 4개 통과, 실패·건너뜀·크기 경고 0건이었다. 첫 조회 오류에서 다시 시도하고, 새 메모 작성·탭 전환·돌아와 원문 확인까지 37.205초였다. 앱이 뜬 뒤 다시 실행된 프로세스의 RSS 관측 최댓값은 510,336KiB(498.38MiB)였다. 최초 멈춤은 154초까지, 이 검사는 37초까지 관측한 값이므로 동일 시간 메모리 절감률로 환산하지 않았다. 일반 메모에서의 새 글 키보드 열기·닫기, 빈 목록과 검색어 지우기, 읽지 못한 메모의 편집 차단과 원문 보존도 확인했다. `memo4/more-media/5FE4B.png`는 첫 조회 오류 안내다.

| iPhone 14 Pro 시뮬레이터 | 빌드 105 소스에서 초기 멈춤 | 수정 후 같은 조건 | 수정 후 전환 효과·재실행·밝은 테마 | 오류 화면 등장 후 메인 큐 신호 수(전 → 후) |
|---|---:|---:|---:|---|
| iOS 26.5 | 2/2 | 0/2 | 0/3 | 0 → 51~53 |
| iOS 27.2 | 2/2 | 0/2 | 0/3 | 0 → 37~38 |

iOS 두 버전의 기본 글씨 조회 실패, 최대 글씨 조회 성공 대조군은 전후 모두 정상이었다. 소스는 `git archive 4cc1d01`과 수정본의 별도 사본으로 준비했다. 100ms마다 메인 큐 응답을 관찰하고 실행 후 약 6.5초 시점까지 측정했다. 중간에 응답이 끊긴 경우 조기 종료했다. 모두 Debug 전용의 최초 1회 오류 조건이며, 운영 환경에서의 발생 빈도와 실기기 재발 여부는 알 수 없다. 비교 원자료는 `memo105-ios{26,27}`, `memo5-ios{26,27}`, `memo-comparison.json`에 있다. `python3 "$S/memo-compare.py" memo105-ios27 memo1 memo5-ios27 memo105-ios26 memo5-ios26`으로 집계한다. 앱에 계측용 탭 전환과 응답 기록 코드는 넣지 않았다. 현재 소스는 `./scripts/verify-stability.py iphone small`에 첫 조회 오류 검사가 포함된다.

### 01·09 추가 검증 · 원본을 다시 읽기 전 저장 안내

- 기존 메모의 체크리스트·이전 필기 읽기가 실패했을 때 편집은 막혔지만, 오류와 ‘자동 저장됨’이 함께 표시됐다(`memo4/more-media/BF62A.png`). 최대 글씨에서는 문구가 두 번 나와 재시도 버튼이 화면 밖으로 밀렸다. `memo6`에서 기존 UI 검사에 잘못된 성공 표시가 없는지 대조하는 단언을 추가한 뒤 기본·최대 글씨 모두 실패했다(`69DC3.png`, `7F72D.png`).
- `shared/Core/Services/MemoEditorSession.swift`는 저장 결과 자체를 유지하고 읽기 실패 중 화면에 표시할 상태만 비운다. `mobile/App/Features/Memo/MobileMemoView.swift`와 `desktop/App/Features/Memo/MemoView.swift`는 이때 성공 안내와 동작할 수 없는 저장 재시도를 숨긴다. 조회 오류 문구는 한 번만 보여 주고 읽기 재시도와 별도 사본 복구는 유지한다. `shared/Tests/MemoTests.swift`에서 저장 실패, 재조회 실패, 조회 복구, 저장 재시도 순서도 확인했다. 조회 실패 중에는 원본과 초안이 각각 유지되고 저장 호출은 늘지 않았다.
- `swift test --no-parallel --filter '[Mm]emo'`로 84개 통과, 선택 진단 10개 건너뜀, 실패 0건(`memo-all2.log`). 변경한 테스트의 가변 변수 캡처 경고는 메인 액터의 읽기 오류 제어 객체로 바꾸어 제거했다. Mac arm64 Debug 서명 없는 빌드와 iOS 테스트용 빌드에 경고·오류가 없었다(`memo7-desktop.log`, `memo7-build.log`). Mac 창에서 직접 조작하는 검사는 별도다.
- `memo7/more.xcresult`에서 iPhone 14 Pro 27.2의 7개 검사가 236.6초에 통과했다. 실패·건너뜀·런타임 경고 0건이다. 본문 조회 실패 중 고정·삭제·편집 차단, 저장 표시 없음, 재시도 후 원문과 저장 상태, 실패한 초안 재시도·새 메모로 복구·폐기 확인을 대조했다. 기본·최대 글씨 오류 화면은 `memo7/more-media/FEAB6.png`와 `0A757.png`다. 최대 글씨의 첫 목록 조회 실패와 재시도도 다시 통과했다(`57FB7.png`).

### 09 추가 검증 · 작은 화면, 최대 글씨와 복구 버튼

- iPhone SE 3세대 27.2에서 조회와 키보드 관련 3개 검사는 통과했으나(`memo7se`) 저장 원본 오류 화면의 재시도 버튼 하단이 일부 잘렸다(`B08EE.png`). 접근성 활성화 지점은 노출돼 탭이 되는 상태였다. 26.5에서도 재현됐다(`memo8se/more-media/0FA29.png`). 26.5의 저장 실패 검사는 키보드를 올렸을 때 입력칸 높이가 90.5pt로 줄어 100pt 초과 기준에서 실패했다.
- 27.2에서 위치 단언을 추가한 별도 소스 복사본으로 두 실패를 다시 확인했다. 재시도 버튼은 y 354~428.5pt, 복구 버튼은 y 414~488.5pt여서 14.5pt 겹쳤다. 편집칸 높이는 89.5pt였다. `memo9se/more-media/2B8DE*.txt`와 `memo9se/more.log`에 있다.
- 조회 오류 제목에서 버튼과 중복된 재시도 문구를 줄였다. 접근성 글씨로 입력 중 저장이 실패하면 별도 복구 패널이 편집칸과 남은 높이를 나눠 쓰던 대신 상태 줄의 ‘복구’ 메뉴로 사본 만들기·텍스트 복사·초안 폐기를 모두 제공한다. 키보드를 닫으면 기존 버튼을 표시한다. `mobile/Tests/PlanBaseLaunchUITests.swift`에 두 영역의 간격, 입력칸·터치 영역 높이, 오류 상태·키보드 닫기와의 겹침, 메뉴 세 항목, 복구 취소 후 초안 보존 검사를 추가했다.

| iPhone SE 3세대 | 저장 실패 중 편집칸 높이(pt) | 재시도 하단과 사본 복구 상단 사이(pt) | 복구 메뉴 하단과 키보드 닫기 상단 사이(pt) | 검사 결과 |
|---|---:|---:|---:|---|
| iOS 26.5 | 90.5 → 189.0 | 47.5 | 10.5 | 3개 통과, 108.34초 |
| iOS 27.2 | 89.5 → 187.0 | 50.5 | 11.5 | 3개 통과, 142.77초 |

`memo10se26`과 `memo10se`에 재검사 결과를 남겼다. 두 버전 모두 실패·건너뜀·크기 경고가 없었다. 27.2에서는 복구 메뉴 높이가 51.5pt였다. 26.5의 `EA9F6.png`·`B1F0F.png`, 27.2의 `804C2.png`·`BE55E.png`와 위치 기록을 대조했다. 사용자 클립보드를 건드리지 않기 위해 텍스트 복사는 활성화 여부까지 확인했다.

iPhone 14 Pro 27.2의 `memo10phone`에서 7개를 모두 재검사했다. 250.52초에 통과했고 실패·건너뜀·크기 경고는 없었다. 최대 글씨의 편집칸은 265pt, 복구 메뉴는 74.67×51.33pt로 키보드 닫기 버튼과 11.67pt 간격이 있었다. 읽기 재시도와 복구 버튼 간격은 기본 글씨 249.67pt·최대 글씨 82pt였다. `python3 "$S/memo-positions.py" memo10se memo10se26 memo10phone`은 XCTest 첨부 좌표와 위 세 결과 묶음의 통과 수·경고를 확인한다(`memo-positions.json`).

최대 글씨와 메모 200개도 겹쳐 시험했다. `PLANBASE_GOAL_MEMO_RETRY_AX5=1`을 XCTest 실행기 환경에 추가한 `testMemoCooperativeQueryChangesAndTabReturnKeepUnsavedDraft`가 87.723초에 통과했다. 검색어 A→B→A, 다른 탭 왕복, 두 번의 저장 실패와 키보드 닫기, 초안 보존, 재시도 후 한 건만 저장, 원문 재조회와 새로 만든 합성 메모만 삭제까지 확인했다. 런타임 경고 0건이고 근거는 `final-memoax/records.xcresult`, `records-media/949EE.png`, `6235C.png`, `0CE7B.png`다.

### 08·09 추가 검증 · 큰 글씨에서 회고를 읽고 화면 회전

- 추가 회귀 13개 중 11개가 통과했고 메모 첫 조회와 회고 화면 전환이 실패했다(`final-more/more.log`). 메모는 앞서 기록한 화면 멈춤과 같은 조건이다. 회고는 iPhone 14 Pro 27.2에서 최대 글씨로 목록 스크롤 → 가로로 전체 읽기 → 뒤로 → 세로 전환 순서로 다시 실패했다(`review-rotate1`).
- 같은 앱의 검사 복사본에서 세로 전환 후 0.25~2.42초 동안 ‘회고’ 버튼의 접근성 터치 가능 상태를 추적했다. 위치가 안정된 뒤에도 여섯 번 모두 불가였고 선택기 양옆으로 본문이 비쳤다(`review-rotate2/more-media/46696.png`). 버튼 가운데를 좌표로 직접 누르면 실제 메뉴는 열렸다(`review3`). 일반 터치도 전부 막힌다고 볼 근거는 없다.
- 상단 여백에 겹쳐 놓은 선택기의 배경만 넓히면 글자 겹침이 사라져도 터치 가능 판정은 0/6이었다(`review4`). `MobileArchiveView.swift`와 `MobileReviewDiscoveryView.swift`가 같은 상단 선택 영역을 사용하고 스크롤 본문은 그 아래에서 시작하도록 분리했다. 이때 6/6이었고 본문이 비치지 않았다(`review5`). 가로로 높이가 좁으면 기존처럼 선택기도 함께 스크롤한다.
- `PlanBaseLaunchUITests/testUXLargestTextLandscapeCanOpenReview`는 화면 회전 완료 후 터치 가능 상태와 상단·본문의 좌표가 겹치지 않는지 확인한다. 좌표 탭을 쓰지 않고 실제 메뉴·필터를 열고, 검색 중 다시 회전해 ‘작은 진전’ 뒤에 ‘을’을 이어 쓴다. 복사본 43.81초, 작업 트리로 재빌드한 새 기기 49.05초에 통과했다. 크기 경고는 0건이었다(`review6`, `review-rotate7/more-media/E1BBA.png`·`973A7.png`). `./scripts/verify-stability.py iphone`에 이 검사와 회고·활동 검색 분리, 읽던 위치 복원 검사를 넣었다.
- iOS 26.5에서도 회고 메뉴·입력 검사(44.77초)와 글씨 3단계 × 두 방향의 회고·활동 전환(78.87초)이 통과했다. `review-rotate26`의 첨부 화면 16개, 경고 0건이다. 기존 추가 13개를 다시 실행했을 때 메모와 회전은 통과했고 다른 스크롤 복원 검사가 실패했다(`final-more2`, 12개 통과·1개 실패·건너뜀 없음).

### 08·09 추가 검증 · 회고 위치 복원

25일 전 회고의 제목이 하단 탭 바로 위에 있는 상태에서 활동 기록으로 전환하고 돌아오면 같은 날짜가 존재해도 누를 수 없었다. `final-more2/more-media/72E2B.png`와 화면 녹화 `E3720*.mp4`에서 제목이 탭에 가려졌다. 새 상단 영역으로 세로 화면의 표시 범위가 바뀌면서, 첫 카드의 날짜만 저장하고 일부를 지나쳐 읽은 거리는 버리던 문제가 드러났다. 이전 13개 검사에서는 버튼이 화면 가운데에 있었다.

| iPhone 14 Pro 27.2에서의 비교 | 전환 전 제목 위쪽(pt) | 복귀 후(pt) | 탭 상단(pt) | 탭 복귀 후 터치 |
|---|---:|---:|---:|---|
| 날짜만 저장, 재현 `scroll1` | 719.00 | 772.00 | 769 | 불가 |
| 날짜만 저장, 경계 대조군 `scroll4` | 706.67 | 772.00 | 769 | 불가 |
| 상대 위치도 저장, 같은 시작점 `scroll3` | 706.67 | 706.67 | 769 | 가능 |
| 수정 후 추가 위치 `scroll2`·`scroll5` | 348.00 / 698.33 | 348.00 / 698.33 | 769 | 모두 가능 |

- `MobileArchiveView`가 카드의 날짜와 상대 위치를 보관한다. `MobileReviewDiscoveryView`에서 현재 화면과 카드의 크기를 확인해 두 영역의 같은 지점이 겹치도록 위치를 계산한다. 스크롤 중에 상위 화면 전체를 갱신하지 않는다. `shared/Core/Components/ReviewDiscoveryViews.swift`는 계산 가능한 위치가 없거나 기존 호출이면 날짜 복원을 유지한다.
- `testDiscoveryReviewScrollSurvivesPaneSwitch`의 iPhone 조건은 하단 탭 경계 위 32pt 이내에 버튼을 두고 전환한다. 제목이 다시 터치 가능해야 하고 탭에 걸리지 않아야 한다. 이전 허용 오차 250pt를 iPhone에서 2pt로 줄였다. iPad는 기존 검사 조건을 유지한다. 같은 기기에서 제목이 65.33pt 밀렸던 대조군과 비교했다. 별도 실험 기록은 `scroll-measurements.json`, `scroll{1~5}.log`, `scroll{1~5}-media/`에 있다.
- 실제 작업 트리 빌드에서 다시 확인했다. 26.5의 검색 분리·스크롤 복원·최대 글씨 회전 3개가 113.45초에 통과했다(`scroll6`). 27.2는 같은 추가 13개 모두 483.18초에 통과했다(`final-more3`). 하단 근처 제목 중심의 전환 전후 위치는 각각 740.83→740.83pt, 720.83→720.83pt였다. iPad A16 27.2에서 검색 분리와 위치 복원 2개도 78.11초에 통과했다(`scrollpad`). 세 묶음 모두 실패·건너뜀·크기 경고 0건이다. `python3 "$S/scroll-check.py" scroll6 final-more3 scrollpad`로 원본 좌표 첨부와 XCTest 결과를 대조했다.

### 03·08 추가 검증 · 파일 앱에서 손상 안내와 재시도

격리된 iPhone 14 Pro와 iPad A16 27.2에서 `testBackupExportAndImportCompleteOnLocalDevice` → `testCorruptedBackupShowsFailureAndReturnsToRecords` → 첫 검사 재실행 순으로 확인했다. 각 기기에서 방금 내보낸 로컬 합성 패키지만 대상으로 했다. 원래 목록의 SHA-256을 기록하고 시험 중에만 잘못된 JSON으로 교체했다. 안내를 닫은 뒤 기록 메뉴가 다시 활성화됐고, 원래 바이트를 복원한 뒤 같은 이름의 파일 대치와 재병합이 성공했다. 화면 검사와 별도로 기존 저장소가 바뀌지 않는지는 03의 공통 병합 검사에서 확인한다.

| 27.2 시뮬레이터 | 정상 내보내기·가져오기 | 손상 안내와 기록 복귀 | 정상 파일 재시도 | 실패·건너뜀·크기 경고 |
|---|---:|---:|---:|---|
| iPhone 14 Pro | 50.33초 | 25.38초 | 43.07초 | 0·0·0 |
| iPad A16 | 56.86초 | 29.01초 | 44.86초 | 0·0·0 |

격리된 별도 실행 기록은 `final-corrupt-phone`과 `final-corrupt-pad`다. `corrupt-media/A63BF.png`와 `corrupt-media/3366B.png`에서 실제 한국어 손상 안내를 확인했다. 이 추가 진단은 새로 만든 기기 로컬 파일 제공자의 저장 방식에 의존한다. 일반 회귀 명령에서 파일 제공자 저장소를 직접 수정하지 않는다. 03의 자동 오류 검사는 `swift test --filter BackupTransferTests`와 `./scripts/verify-stability.py data`로 재실행한다.

### 08·09 추가 검증 · iPadOS의 실제 창 너비와 두 앱 배치

- `testAdaptiveMemoDraftSurvivesWindowResizeAndTiling`의 독립 실행이 26.5·27.2에서 모두 실패했다. 1180×820pt → 375×743pt까지 메모 이어 쓰기는 성공했다. 두 앱을 배치할 때 26.5에는 설정 창이 없었고 27.2에서는 설정 앱이 실행 중이지 않다는 오류가 났다. 화면은 `final-window/tablet-media/E2BB0.png`와 `final-window27/tablet-media/E285C.png`에 있다.
- 메모 검사가 설정 앱을 전체 화면 상태로 띄운 뒤 바로 PlanBase를 실행했다. `mobile/Tests/PlanBaseLaunchUITests.swift`에서 다른 창 검사와 같은 `prepareAdaptiveWindowingApp`을 사용해 설정을 먼저 작은 창으로 열었다. 두 창이 각각 320~600pt에서 서로 겹치지 않고 양쪽을 조작할 수 있어야 한다는 조건과 메모 검증은 유지했다.
- 두 버전 모두 1180×820pt → 375×743pt → 나란히 585×820pt 두 개로 실제 창 배치가 확인됐다. 폭 변경 뒤와 두 앱 배치 뒤에 각각 한글 한 줄을 덧붙이고 다시 열어 전체 세 줄과 메모 한 건만 있는지 확인했다. 26.5는 65.43초(`final-window2/tablet-media/7BA29.png`), 27.2는 69.86초(`final-window272/tablet-media/0E7CB.png`)로 실패·건너뜀·크기 경고가 없었다. 키보드를 닫고 모서리를 드래그한 검사다. `./scripts/verify-stability.py ipad`에 이 검사와 회고 검색·위치 복원 2개를 포함했다.

### 08·09 추가 검증 · 한국어 VoiceOver로 새 메모 열기

- iPhone 14 Pro iOS 27.2 시뮬레이터에서 `PLANBASE_VOICEOVER_UI_AUDIT=1`로 `testAdaptiveVoiceOverCanNavigateAndActivateMemo`를 실행했다. 첫 시도의 앞으로 이동이 PlanBase와 시스템 설정 앱 모두에서 `AXVoiceOverAutomationErrorDomain` 코드 3으로 실패했다(`final-voice/more.log`). 서비스 활성화 뒤에도 발생했고 최초 실패 원인은 확정하지 못했다.
- 시험기를 다시 기동한 뒤 같은 빌드와 검사로 1회 통과했다(127.676초). [Apple의 XCUIVoiceOverService](https://developer.apple.com/documentation/xcuiautomation/xcuivoiceoverservice)로 화면 항목을 차례로 이동하고 ‘새 메모’와 ‘글 메모’를 선택해 ‘메모 내용 텍스트 필드 편집 중입니다’와 첫 줄 안내가 나오는 것까지 확인했다. 검사 서비스의 안내 텍스트와 편집 초점을 대조했다. 실제 기기의 스피커 출력과 사용자의 청취 경험은 미검증이다. 이동 기록 9개와 화면은 `final-voice-warm-media/`에 있다.

### 02·08 추가 검증 · 입력 중 화면 잠금과 복귀

- `verified-source.json`에 기록한 소스 486개를 별도 폴더에 복사했다. 복사본의 UI 테스트에만 `lock-diagnostic.swift` 검사를 추가했다. 한글 ‘잠금 복귀 초안’을 입력하고 동기화 요청 3건 모두가 대기한 상태에서 시뮬레이터 측면 버튼을 눌렀다. 잠금 화면과 시스템 기록의 `lockUIFromSource:LockButton` 시각을 확인한 다음 깨워 앱으로 돌아갔다. 입력값을 대조하고 줄바꿈으로 저장했다. 원본 앱에 시험용 잠금 기능을 추가하지 않았다.

| iPhone 14 Pro 시뮬레이터 | 백그라운드 체류 | 준비부터 저장까지 앱 프로세스 관측 | 초안 일치 | 저장된 작업 | 요청 → 후처리 |
|---|---:|---|---|---:|---:|
| iOS 26.5 | 16.07초 | 108회 모두 동일 | 일치 | 1건 | 3 → 1회 |
| iOS 27.2 | 22.07초 | 59회 모두 동일 | 일치 | 1건 | 3 → 1회 |

- `lock-active26`, `lock-active27`의 XCTest 결과, 시각별 프로세스, 잠금 이벤트, 저장 전후 화면을 대조했다. 두 검사 모두 실패·건너뜀·화면 크기 오류가 없었다. `python3 "$S/verify-extra-evidence.py"`로 위 검사와 VoiceOver 성공 실행의 원본 결과를 재집계했다(`verified-more.json`, `S`는 전용 증거 폴더의 절대 경로). 이 두 번의 복귀 중 종료가 없었다. 실제 기기의 장시간 정지, 파일 보호, 저전력·메모리 압박 시 종료 재발 여부는 별도 확인이 필요하다.

### 03·08 추가 검증 · 사진 파일 변경과 경계값 복원

- Mac에서 격리한 일반 백업의 합성 PNG 5,767,306바이트를 검증한 뒤 저장 직전 `beforeCommit`에서 선택한 파일의 마지막 한 바이트만 바꿨다. 원본 파일이 달라진 것을 확인하고 새 컨텍스트로 저장된 사진을 다시 조회했다. 검증 시점의 원본 SHA-256, 저장된 값, 저장본에서 다시 계산한 값이 모두 같았다. `swift test --package-path "$S/photo-integrity" --no-parallel --filter backupSourceSnapshot` 1개 통과(`photo-integrity-initial.log`). 이 Mac의 로컬 파일에서 1회 확인한 결과다. 외부 파일 제공자의 동시 변경·중단은 별도 시험 대상이다.
- 기존 37장 분할본은 실제 저장소에 두 번 병합했다. 36장과 200MiB 경계 세 파일은 내보내면서 내부에서 다시 열어 검증했다. 여기에 각각의 파일을 새 디스크 저장소로 복원하고 검증하는 검사를 더했다. 합성 PNG 마지막 한 장의 바이트를 바꿀 때마다 원본에서 SHA-256을 다시 계산했다. 36장과 200MiB 기준 −1·0·+1바이트의 네 가지 복원에서 각각 36·37·37·37장의 사진, 회고, 논리·물리 ID, 연결, 순서, 날짜, 원본 해시가 일치했다. 사진 제외 파일을 37장이 있는 저장소에 병합한 뒤 원본 37장도 모두 유지됐다(`extra-boundary.log`).
- 기존 자동 검사에는 새로운 복원 다섯 조건을 하나씩 뺀 로그가 모두 통과했다. `scripts/benchmarks/BackupVolume.swift`와 `scripts/verify-stability.py backup`에 실제 복원·비교와 항목별 결과 확인을 추가했다. 변경 후 대조 검사에서 정상 기록은 통과했고 새 조건 5개와 기존 2개를 하나씩 뺀 7개 기록을 모두 거부했다(`controls-boundary-before.log`, `controls-boundary-after.log`). 화면과 데이터 검사에서 실패·시간 초과 등을 누락시킨 13개 대조 기록도 모두 거부했다(`runner-after-boundary.json`).

### 플랫폼 재검사

- `git diff --check`와 `./scripts/verify-platform-builds.sh`를 13시 46분 43초부터 14시 04분 03초까지 실행했다(2026년 12월 17일, 한국 시각). 공통 Debug 946개 중 905개 통과·41개 선택, Release 908개 중 898개 통과·10개 선택, 실패 0개다. 권한 오류 513은 각 7회, 이관 경고는 각 32회로 앞서 개별 실행한 재현 결과와 일치했다.
- iOS, 독립 Watch, macOS 두 구성 모두 성공했다. iOS에 포함된 Watch, 각 앱의 위젯·컴플리케이션과 개인정보 보호 매니페스트를 확인했다. Mac 앱과 위젯은 두 구성에서 arm64와 x86_64 모두 지원한다. 범용 대상의 OS 버전이 비었다는 Xcode 내부 진단이 6줄 있었고 빌드의 `warning:`과 `error:`는 없었다. 결과 파일은 `verified-platform.log`, `verified-gate.json`이다.
- 실행 전후 빌드·시험 입력 486개 해시가 일치했다(`verified-source.json`, `verified-post-build.json`). 직후 앞서 확인한 백업 시험 파일 두 개만 갱신했다(`bench-source.json`). 실제 앱과 패키지 코드는 그대로다.

### 기본 검사에서 건너뛴 공통 진단 전체 실행

| SwiftPM | 기본 통과 | 기본에서 건너뜀 | 별도 실행 통과 | 최종 확인 | 실패·미실행 |
|---|---:|---:|---:|---:|---:|
| Debug | 905 | 41 | 41 | 946 | 0 |
| Release | 898 | 10 | 10 | 908 | 0 |

- `python3 "$S/run-selected-diagnostics.py" verified`로 조건부 검사 이름을 추출했다. `verified-optional-{debug,release}.json`의 환경 변수와 이름 필터로 `swift test -c <구성> -j 6 --no-parallel --filter <필터>`를 각각 실행했다. 검사 시간은 빌드 제외 1,437.504초와 224.000초다. `python3 "$S/audit-platform.py" verified`로 기본 건너뜀과 개별 성공 이름을 대조한 결과 추가·누락·중복 0개였다. 인수별 여러 사례는 해당 메서드 1개로 집계했다. 두 구성에 공통인 검사를 합쳐 고유 기능 수로 계산하지 않는다.
- 앞서 중단됐던 필기 검사는 다른 검사들과 함께 실행한 상태에서 3.290초 만에 15개 측정 전부 통과했다. 사진 0·20·100장 무결성 검사 결과의 해시는 이전 실행과 일치했다. `goalMemoPendingIdentifiersIncludedOffsetControl`은 SwiftData가 미저장 변경을 포함한 식별자 정렬을 지원하는지 관찰하는 대조군이다. 두 구성 모두 100·512개 단위에서 `sortingPendingChangesWithIdentifiers`를 반환했다. 앱에서 사용하는 저장본 조회와 미저장 편집 보존 검사는 양쪽에서 통과했다.
- Mac Debug의 하루 활동 추가 측정에서 자료 2종과 변경 시나리오 5종의 개별 결과 175개가 수정 전과 모두 일치했다. 작업 1만 개·진행 이력 10만 개에서 작업 변경 후 갱신 완료 시간의 중앙값은 5,886.54→3,606.44ms, 회고만 변경했을 때는 1,248.21→715.17ms였다(각 5회, `verified-debug-archive.json`). 전체 갱신 완료까지 걸리는 시간이 여전히 길다. 메인 액터가 응답하지 않은 시간은 아래의 iPhone 측정에서 따로 확인한다.

### iOS·watchOS 27.2와 Mac 통합 검사

`./scripts/verify-stability.py data apps system --runtime 27.2`를 한 번에 실행했다. 8단계가 모두 끝났고 총 3,805초가 걸렸다. `.local/stability-t7v2_il3/summary.json`과 원본 로그, 결과 묶음 7개를 대조했다(`final-primary-audit.json`). 아래 숫자는 각 환경에서 실행한 메서드 수다. 여러 기기에서 반복한 항목이 있다.

| 대상 | 통과 | 실패 | 건너뜀 | 대조한 내용 |
|---|---:|---:|---:|---|
| iPhone 14 Pro Release 데이터 | 92 | 0 | 0 | 도착 순서 6종, 복원·선택 복구, 일정, 백업 인증·무결성, 가져오기 중 편집, 활동 조회와 Watch 명령 |
| iPhone 14 Pro Debug 앱 내부 | 62 | 0 | 1 | 입력, 백업, 알림, 집중, 위젯, Live Activity, 앱 시작 컨텍스트 |
| iPhone 14 Pro 화면 | 52 | 0 | 0 | 한글 입력 중 동기화 3건, 복귀·날짜 이동, 사진, 백업, 알림, 메모, 오류 후 복구 |
| iPad A16 화면 | 12 | 0 | 0 | 키보드와 열 전환, 회전, 실제 창 크기 변경, 두 앱 나란히 배치 |
| iPhone SE 3세대 화면 | 9 | 0 | 0 | 최대 글씨, 새 글, 키보드, 오류 안내, 폐기 확인과 초안 |
| Mac 편집기와 공통 저장 | 10 | 0 | 0 | 일정 충돌, 병합, 복제와 창의 컨텍스트, AppKit에 배치한 화면 |
| 실제 시뮬레이터 알림 센터 | 2 | 0 | 0 | 허용 후 홈 배너 제목·본문, 거부 후 작업 보존과 설정 이동 |
| 합계 | **239** | **0** | **1** | Watch·개인정보 로그 검증은 아래에 별도 기록 |

- 화면 검사 73개에서 `Invalid frame dimension`은 XCTest 0건, 시스템에 기록된 앱 이벤트 0건이다. `testMemoPreservesEditsAcrossTabsAndBackgroundReturn`은 35.758초 만에 통과했다. 앱 내부, 세 기기 화면, 알림 허용·거부, 연동한 iPhone과 Watch의 런타임 문제 파일 8개가 모두 비어 있었다.
- 실시간·저장 로그는 두 경로에서 각각 기대한 코드와 결과를 모두 찾았고 합성 민감 문구는 0건이었다. 새 기기의 첫 알림 설정 조회는 15시 31분 39.676초부터 15시 32분 29.873초까지 50.197초 걸렸다. 사용자 권한을 요청하기 전 시험 환경을 준비한 시간이다. 앱 내부 알림 시험에서는 센터의 저장 실패를 유도한 `NSCocoaErrorDomain(512)` 9건이 남았다.
- 독립 대조 파일조차 iOS 시뮬레이터가 보호 등급을 반환하지 않아 `testExportedFilesUseCompleteProtectionWhenStorageReportsIt` 한 개를 건너뛰었다. 빌드에서 테스트용 두 번들의 App Intents 메타데이터 추출 생략 안내가 있었다. 시뮬레이터의 UID 501 조회 및 시스템 접근성 클래스 중복 안내도 원본에 남겼다.
- Watch SE 3세대 40mm 시뮬레이터는 동반 앱 등록 전 오류 7018을 두 번 받았다. 각각 기존 프로세스 생존을 확인하고 등록을 다시 확인했다. 빈 목록 → 전송 대기 → 재연결 → 재실행의 대기 명령은 0→1→0→0건이었다. 수신 확인 ID 한 건과 실제 iPhone 보드 및 위젯 한 건이 일치했다. 독립 실행 화면을 포함한 화면 4개도 별도로 판독했다(`watch-screens.log`). 네트워크 차단은 시험 모드로 구현했고 재연결 후에는 페어링된 시뮬레이터 사이의 실제 전경 메시지를 사용했다.

### 09 추가 대조 · 시스템 키보드가 출력하는 메시지

- 27.2 앱 내부 검사에서 8개 입력 검사에 `UIKBRenderingLog` 메시지 3,985건이 나왔다. `UIKBDynamicRenderFactory`의 가로·세로 크기 등급, 한 손 입력 방향, 높이, 키보드 폭에 관한 5가지였다. 전후 회차에도 같은 종류가 보였다.
- SwiftUI·SwiftData·PlanBase를 사용하지 않고 빈 창에 UIKit 입력칸 두 개만 넣은 대조 앱을 만들었다. 새 시뮬레이터에서 첫 칸에 입력 초점을 준 뒤 다음 칸으로 옮기고 키보드를 내렸다. 모든 단계에서 실제 초점을 확인했다. iOS 27.2에서도 위 5개 문구가 각각 219건, 총 1,095건 출력됐다. 발신 모듈은 모두 `UIKitCore`였다. iOS 26.5에서는 같은 실행 파일로 0건이었다. 양쪽 모두 화면 크기 오류와 런타임 문제는 0건이었다.
- 이 출력은 일반 UIKit 입력만으로 재현된다. 앱 안내를 숨기거나 시스템 로거를 끄지 않았다. 서로 다른 검사에 사용한 입력 동작 횟수가 다르므로 두 건수를 성능 차이로 해석하지 않는다. 대조 앱 코드와 실행·대조 기록은 `uikit-control/Focus.swift`, `run.py`, `comparison.json`이다.

### 01·03·05·06 중간 대조 · 도착 순서와 백업 교환

- `./scripts/verify-stability.py data backup --runtime 26.5`의 데이터 92개와 백업 5개가 모두 통과했다(`.local/stability-cn544lmd/`). iOS 27.2와 마찬가지로 여섯 도착 조건, 실시간·저장 로그의 진단 표식 두 종류와 가상 민감 문구 0건을 확인했다. `./scripts/verify-stability.py backup --runtime 27.2`에서도 5개 모두 통과했다(`.local/stability-wxtss2_b/`). 두 명령에서 실패와 건너뜀은 없었다.
- 각 백업 검사에서 Mac Debug 작성·읽기 3개, iOS Release 시험 2개를 실행했다. 사진 36장 207,623,016바이트, 37장 213,390,322바이트로 예상 용량과 실제 원본 용량이 일치했다. 37장은 3,675,122바이트를 초과해 묶음 두 개로 저장했다. 새 디스크 저장소에서 복원과 재병합 모두 37장이었다. 양쪽에서 209,715,199·209,715,200·209,715,201바이트 파일은 각각 묶음 1·1·2개로 복원되고 사진 제외 병합 뒤에도 기존 37장이 유지됐다.
- iOS→Mac과 Mac→iOS 각각 사진 1장·37장 × 일반·암호화를 확인했다. OS 버전마다 8/8의 파일을 새 저장소로 복원해 메모·사진 원본 SHA-256·날짜와 연결·순서를 확인했다. 세 명령의 최상위 텍스트 로그와 JSON 39개에서 시험용 고정 입력 4종의 원문은 0건이었다. 27.2의 무작위 비밀번호를 사용하는 UI 검사에서 보안 필드 입력 네 번은 모두 가려졌다. 별도 결과는 `final-{primary,legacy,volume}-private.json`이다.

| iPhone 14 Pro Release, 37장 | 경과 시간(초) | 최장 메인 액터 간격(ms) | 관측 물리 메모리 증가(MiB) |
|---|---:|---:|---:|
| iOS 26.5 일반 내보내기 | 0.468 | 30.12 | 5.53 |
| iOS 26.5 최초 복원 | 0.389 | 92.76 | 0.13 |
| iOS 26.5 재병합 | 0.411 | 30.14 | 5.53 |
| iOS 26.5 Mac 암호화 파일 복원 | 0.741 | 82.62 | 5.59 |
| iOS 27.2 일반 내보내기 | 0.472 | 30.14 | 5.52 |
| iOS 27.2 최초 복원 | 0.385 | 78.56 | 0.13 |
| iOS 27.2 재병합 | 0.411 | 30.14 | 5.53 |
| iOS 27.2 Mac 암호화 파일 복원 | 0.667 | 91.55 | 11.05 |

각 구간 한 번씩의 관측치다. 시작 시점 대비 `phys_footprint` 증가를 20ms 간격으로 표본 추출했다. 파일 매핑을 포함한 프로세스 최고 RSS는 최초 복원까지 26.5에서 395.42MiB, 27.2에서 428.03MiB였다. 첫 복원은 한 트랜잭션에서 저장할 때 메인 액터 간격이 늘어날 수 있다. 실제 저장 공간·메모리가 부족한 기기에서 가능한 최대 용량을 뜻하지 않는다. 원자료 대조 결과는 `final-legacy-volume.json`과 `final-volume-volume.json`이다.

### 02 중간 성능 비교 · iPhone 14 Pro, iOS 27.2 Release

`./scripts/verify-stability.py performance --runtime 27.2`를 단독 실행했다. 같은 시뮬레이터에서 `4cc1d01`과 수정본에 동일한 시험을 적용했다. 새 로컬 저장소에 완료 작업과 활성 완료 기록을 아래 수량씩 채우고, 실제 가져오기 후처리 두 단계를 호출했다. 매 20ms마다 메인 액터가 다시 실행되는 간격을 확인해 각 회차의 최장 간격을 구했다. 오름차순·내림차순·혼합순으로 각각 4회씩, 규모당 12회, 수정 전후 각각 60회다.

| 작업·완료 기록 각각 | 105 중앙값 | 수정 후 중앙값 | 105 최댓값 | 수정 후 최댓값 | 모집단 표준편차 전→후 | 중앙값 감소율 |
|---:|---:|---:|---:|---:|---:|---:|
| 20 | 30.88 | 30.51 | 42.94 | 32.99 | 4.42→0.75 | 1.2% |
| 500 | 107.10 | 30.63 | 115.91 | 48.29 | 14.00→4.89 | 71.4% |
| 1,000 | 161.42 | 30.51 | 182.49 | 31.33 | 11.03→0.37 | 81.1% |
| 3,000 | 431.15 | 30.37 | 449.85 | 35.46 | 10.31→1.58 | 93.0% |
| 5,000 | 741.26 | 30.40 | 755.00 | 31.60 | 9.85→0.46 | 95.9% |

간격과 표준편차는 ms다. 20개는 관측 주기 부근이라 소량에서의 개선을 단정하지 않는다. 500개부터는 세 순서 모두에서 지연이 줄었다. 5,000개에서 순서별 중앙값은 746.47→30.46, 746.97→30.40, 731.75→30.65ms였다.

- 5,000개에서 일반 무결성 검사와 완료 기록 단계의 메인 스레드 CPU 시간 중앙값은 각각 729.26→1.39ms, 451.14→4.65ms였다. 대기를 포함한 전체 후처리 종료 중앙값은 2.455→2.460초였다. 메인 액터가 다시 응답하기까지의 간격이 짧아졌고 전체 후처리가 끝나는 시각은 비슷했다.
- 3,000개에 사진 36장(33,234,336바이트)을 추가하고 보드 조회와 위젯 스냅샷 생성·쓰기를 겹친 3회의 최장 간격은 545.14·417.25·446.98→30.48·30.24·30.28ms였다. 보드 조회 범위는 0.94~2.98→1.04~3.01ms, 위젯은 2.47~5.81→2.93~6.14ms다. 운영체제가 위젯을 그리는 시간은 포함하지 않았다.
- 완료 기록 추가 0건, 일반 완료 알림 회당 1회, 오류 0건이었다. 각 규모의 마지막 무결성 검사에서 추가 변경이 없었다. 열 상태는 모든 회차에서 정상(0)이었다. 호스트 1분 평균 부하 최솟값·중앙값·최댓값은 11.35·35.05·104.37→2.04·3.59·5.71로 차이가 있었다. 빌드 105를 점검할 때 본 3.61초 지연은 이 측정에서 재현되지 않았다.
- 근거는 `.local/stability-obsukrwe/`의 실행 순서별 로그·부하 표본·결과 묶음 8개와 `comparison.json`이다. `python3 "$S/audit-perf.py" final-bench`와 `python3 "$S/audit-cli.py" final-bench`가 원본 시각, 순서, 개수, 오류 상태, 통계, 열 상태와 Xcode 결과를 다시 대조했다. `final-bench-measurements.json`에 정리했다.

#### 실행 순서와 부하 대조

첫 시험에서 수정본을 실행했을 때 호스트 부하가 더 낮았다. 이 차이가 결론을 좌우하는지 확인하려고 별도 시뮬레이터에서 수정본을 먼저 실행하고 빌드 105를 나중에 실행했다. 시험 실행기 복사본에서 저장소 경로 지정과 두 버전의 순서만 변경했다. 입력 크기 순서, 측정 코드와 통과 기준은 동일하다.

| 작업·완료 기록 각각 | 105 중앙값 / 최대 / 표준편차(ms) | 수정 후 중앙값 / 최대 / 표준편차(ms) |
|---:|---:|---:|
| 20 | 31.98 / 46.48 / 5.39 | 30.54 / 32.44 / 0.61 |
| 500 | 102.46 / 114.96 / 15.06 | 30.38 / 30.88 / 0.20 |
| 1,000 | 160.55 / 170.04 / 10.30 | 30.37 / 34.15 / 1.05 |
| 3,000 | 420.01 / 439.53 / 12.26 | 30.42 / 30.63 / 0.13 |
| 5,000 | 727.84 / 773.26 / 16.96 | 30.32 / 36.53 / 1.71 |

호스트 1분 평균 부하 최솟값·중앙값·최댓값은 105에서 1.50·1.96·4.36, 수정본에서 7.65·20.65·74.49였다. 열 상태는 모두 정상이었다. 수정본에서 더 높은 부하가 관측된 조건에서도 5천 건의 응답 간격 중앙값은 95.8% 줄었다. 사진·보드·위젯을 겹친 3회도 545.94·466.31·455.49→30.45·30.55·31.23ms였다. 두 실행의 모든 회차에서 완료 알림·오류·추가 완료 기록과 원본 수 검사를 통과했다. 재현 명령은 저장소 루트에서 `python3 "$S/reverse-check.py" performance --runtime 27.2`이며, 원본은 `.local/stability-0eroo6mw/`와 `final-reverse-measurements.json`이다.

#### iOS 26.5에서 다시 측정

`./scripts/verify-stability.py performance --runtime 26.5`의 전후 60회씩을 추가 확인했다. 다른 OS와 시간 평균을 합치지 않았다.

| 작업·완료 기록 각각 | 105 중앙값 / 최대 / 표준편차(ms) | 수정 후 중앙값 / 최대 / 표준편차(ms) |
|---:|---:|---:|
| 20 | 36.27 / 41.24 / 3.76 | 30.47 / 31.46 / 0.44 |
| 500 | 79.88 / 102.73 / 9.44 | 30.50 / 31.28 / 0.28 |
| 1,000 | 137.68 / 149.59 / 14.24 | 30.39 / 33.28 / 0.82 |
| 3,000 | 340.10 / 353.13 / 10.04 | 30.32 / 31.01 / 0.21 |
| 5,000 | 583.91 / 609.07 / 12.97 | 30.38 / 34.06 / 1.03 |

- 호스트 1분 평균 부하 최솟값·중앙값·최댓값은 4.72·12.30·41.88→1.62·2.76·5.94였다. 열 상태는 모두 정상(0)이었다. 5천 건에서 전체 처리 완료 시간 중앙값은 2.465→2.491초였다. 사진·보드·위젯 동시 갱신의 최장 응답 간격은 460.10·369.71·389.70→30.55·30.67·30.28ms였다(`.local/stability-eahrd896/`, `final-bench26-measurements.json`).
- 세 차례 전후 비교에서 기본 측정 360회와 동시 갱신 18회의 결과를 별도로 확인했다. 5천 건 조건의 최장 응답 간격 중앙값 감소율은 27.2에서 95.9%, 실행 순서 반전 시 95.8%, 26.5에서 94.8%였다. 이 비율을 실제 종료 발생률 감소로 환산할 수 없다.

#### 하루 활동 화면 재측정

같은 iPhone 14 Pro iOS 27.2 Release에서 활동 목록의 첫 조회와 변경을 다시 실행했다. 전후 입력 해시와 결과 60쌍을 비교했다. 완료 기록과 진행 이력 각 30쌍의 날짜, 식별자, 정렬, 내용과 시간 집계가 모두 일치했다. 열 상태는 모든 측정에서 정상이었다. 아래는 변경 범위가 지정되지 않은 알림 직후 갱신 3회씩의 중앙값이다. 응답 간격은 각 회차의 최장값을 모았다.

| 데이터 | 작업 수 | 메인 액터 응답 간격 전→후(ms) | 전체 목록 준비 전→후(ms) |
|---|---:|---:|---:|
| 완료 기록 1천 건 | 1,000 | 153.60 → 30.12 | 183.73 → 95.10 |
| 완료 기록 5천 건 | 5,000 | 740.95 → 29.42 | 900.96 → 588.63 |
| 완료 기록 1만 건 | 10,000 | 1,522.96 → 40.96 | 2,034.59 → 1,528.39 |
| 진행 이력 1만 건 | 1,000 | 75.62 → 37.54 | 521.47 → 450.84 |
| 진행 이력 5만 건 | 5,000 | 346.01 → 30.50 | 2,487.95 → 1,866.17 |
| 진행 이력 10만 건 | 10,000 | 763.84 → 35.14 | 5,071.28 → 3,537.00 |

첫 조회·작업 변경·회고만 변경한 결과와 각 조건 최댓값은 `archive-final-done/comparison.json`, `archive-final/comparison.json`에 보관했다. 가장 큰 자료에서 입력 사이의 최장 간격이 줄어도 전체 활동 목록 갱신은 3.54초 가까이 걸릴 수 있다.

### 01 추가 대조 · 중복 수신 후 사용자가 하위 항목만 직접 삭제한 경우

- 기존 삭제 검사는 상위 작업·메모도 삭제했고, 중복 수신 검사는 활성 사본을 유지했다. 이번에는 상위 기록을 유지하고 수정 시각이 같은 하위 사본을 두 개씩 받은 뒤, 사용자가 항목만 직접 지웠다. 중복 정리 직후 복구 후보는 0개였다. 활성 항목을 지운 직후에는 원래 중복이었던 사본 3개가 전부 후보로 바뀌었다. 자동 복구는 없었다(`swift test --filter deletingLastVisibleCopy`, `explicit-repro.log`).
- 활성 사본이 사라지면 같은 논리 ID가 하나만 남는다. 이때 비활성화 시각도 원래 수정 시각과 같아 과거 연결 정리로 숨겨졌을 가능성이 있는 기록으로 분류됐다. `DataIntegrityReconciliation.swift`, `TaskEditingService.swift`, `TaskChecklistService.swift`, `MemoContentService.swift`, `DiaryAttachmentService.swift`를 수정했다. 명시적 삭제와 같은 저장 명령에서 상위 기록과 항목 ID가 같은 기존 비활성 사본의 정리 시각만 갱신한다. 두 시각의 차이가 1ms 미만이면 수정 시각에서 2ms 뒤로 표시한다. 원본, 수정 시각, 물리 ID, 다른 기록은 보존한다. 사진 조회는 제거한 ID와 해당 회고로 제한했다.
- `DeferredRelationshipTests.swift`에서 저장 직전 취소와 롤백, 같은 제목의 다른 후보 1개 유지, 실제 삭제·가져오기 후처리·시작 정리를 다시 실행했다. 기존 사본 3개의 수동 복구 후보는 3→0개였다. 직접 적용 거절, 비활성 원본과 SHA-256 유지, 백업에서 삭제한 3개 제외까지 확인했다. 이전 버전에서 이미 활성 사본이 사라졌거나 삭제 당시 이 기기에 없던 기록은 사유를 확정할 수 없다.
- `swift test -c debug -j 6 --no-parallel --filter 'DeferredRelationshipTests|[Dd]ataIntegrity|[Dd]ataSafety|[Bb]ackup|[Tt]askEditing|[Cc]hecklist|[Dd]iaryAttachment|[Mm]emo|[Dd]ailyReview|[Ii]mportWorker|[Pp]ersistenceCommand'`로 사진 조회 제한 전후 모두 254개 통과·선택 12개 건너뜀·실패 0개였다(`explicit-regression.log`, `explicit-verified.log`). 수정 후 소스와 검사 입력 486개의 목록은 `explicit-source.json`이다. 아래에서 해당 소스로 전체 검사를 다시 수행했다.

### 03·05·08 추가 대조 · iOS 26.5의 파일 선택과 암호화 복원 안내

- `./scripts/verify-stability.py data apps system backup --runtime 26.5`의 첫 실행에서 Release 데이터 93개 통과, 앱 내부 62개 통과와 파일 보호 1개 건너뜀을 확인했다. iPhone 화면은 48개 통과·4개 실패·건너뜀 0개로 명령이 중단됐다. 파일 경로, 창을 끌어 닫은 뒤의 처리 상태, 체크리스트 토글, 이전 필기였다. 당시 결과는 `.local/stability-tocujjll/`에 보관했다. 이 명령의 나머지 단계는 재실행과 구분한다.
- 같은 증상을 새 시뮬레이터에서 다시 확인했다. 로컬 파일 제공자의 내보낸 합성 백업과 내부 파일은 정상이었다. 26.5의 가져오기 화면은 ‘최근 항목 없음’으로 열렸다(`picker26-repro/more-media/0B621-final.png`). `PlanBaseLaunchUITests.swift`의 일반·암호화·손상 파일 선택을 통일했다. 최근 항목에서 찾지 못하면 실제 사용 경로인 ‘둘러보기’에서 기기 로컬 위치를 확인한다. 파일을 찾고 열었는지, 병합 안내와 결과가 맞는지 계속 검사한다.
- 26.5에서 내보내기 창을 아래로 끌어 닫자 기록 화면의 ‘백업 처리 중’ 표시가 풀리지 않았다(`2E704-final.png`). 격리한 앱 복사본에 창과 파일 선택 결과의 순서만 기록했다. 26.5와 27.2 모두 정상 선택은 SwiftUI의 창 바인딩이 비워진 뒤 0~1ms 내에 전달됐다. 27.2의 취소 버튼은 취소 콜백이 왔지만 26.5의 내보내기 창 끌어 닫기는 결과 없이 선택기와 처리 객체가 해제됐다(`p26trace/events.log`, `p27trace/events.log`, `picker-lifecycle.json`).
- `MobileBackupService.swift`에서 결과 처리 함수를 한 번만 사용한다. [문서 선택기가 약하게 참조하는 처리 객체](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller/delegate)가 결과 없이 사라질 때만 메인 액터에 취소를 전달한다. 창 바인딩 변경만으로 선택을 취소하지 않는다. `MobileBackupServiceTests.swift`에 결과 없는 해제·청소, 이어서 가져오기, 선택 뒤 중복 취소를 추가했다. 수정 전 62개 통과·새 검사 2개 실패·1개 건너뜀에서 수정 후 64개 통과·실패 0개·파일 보호 1개 건너뜀이 됐다(`picker26-hosted-repro`, `picker26-hosted-fixed`).
- 26.5에서 일반 내보내기와 가져오기 44.43초, 양방향 취소 29.02초로 통과했다. 이어 실행한 암호화 복원의 비밀번호 오류 후 재시도에서 20초가 지나도 완료 안내가 보이지 않았다(`picker26-fixed/tail.png`). 별도 복사본에서도 재현했다. 저장 성공은 확인됐으나 비밀번호 창의 종료보다 618ms 일찍 알림이 생성됐다. `MobileArchiveView.swift`에서 창이 닫힐 때까지 성공·실패 안내를 보관하고 다른 백업을 시작할 수 없게 했다. 이후 같은 기종과 OS에서 결과는 창 닫힘보다 502ms 먼저 도착했지만 알림은 닫힘 7ms 뒤 생성됐다. 잘못된 비밀번호, 파일 재선택 없이 재입력, 성공 안내와 메뉴 복귀까지 통과했다(`unlock26-trace`, `unlock26-trace-verified`, `unlock-timeline.json`). 앱에는 진단용 기록을 추가하지 않았다.
- 진단용 코드를 포함하지 않은 본 앱으로 새 iPhone 14 Pro 26.5 시뮬레이터에서 같은 세 흐름을 연달아 검사했다. 일반 내보내기·복원 40.98초, 양방향 취소 29.09초, 암호화 비밀번호 재입력·복원 60.00초로 3개 통과·실패 0개·건너뜀 0개였다(`picker26-verified/more.xcresult`).
- 26.5에서도 기기 로컬에 내보낸 합성 파일의 `manifest.json`을 손상시켰다. 내보내기·가져오기, 손상 파일 거절과 오류 안내·기록 복귀, 원본 바이트 복구 후 재시도까지 3개 통과·실패 0개·건너뜀 0개였다. `post-corrupt26/summary.json`에 SHA-256 변화와 원본 일치, 세 `.xcresult`를 남겼다.

### 08 추가 대조 · 상태 필터 선택 뒤 체크리스트 오조작

- 26.5 전수 실행 중 재현한 뒤 별도 iPhone 14 Pro에서도 같은 검사가 실패했다(`check26-repro`). 체크리스트 초안 저장·편집 취소 후 1/2가 유지됐다. ‘진행 중’으로 옮기고 직접 필터를 전환한 뒤 두 번째 항목을 누르자 첫 실행은 목록이 접혔고 두 번째는 미완료로 남았다. 상태 버튼과 항목 터치 차이는 각각 8.62초, 8.56초였다. XCTest 이벤트 두 건 모두 손가락 중심은 (196.5, 518.67)pt였다(`checklist-taps.json`).
- 녹화에서 아래쪽 ‘진행 중 보기’가 직접 같은 상태를 선택한 뒤에도 남았다. 8초 타이머가 끝나면서 스크롤 영역이 커지자 항목이 손가락 아래에서 이동했다. `PlanBaseLaunchUITests.swift`에 필터 전환 직전 이동 버튼 사용 가능, 전환 직후 버튼 제거를 추가했다. 변경 전 새 검사도 실패했다(`check26-before`). 진행률과 상위 상태, 체크리스트 접기 검사도 유지했다.
- `MobileBoardView.swift`에서 사용자가 직접 해당 상태로 이동하고 그 날짜의 보드에 대상 활성 작업이 있을 때만 이동 안내를 닫고 해당 카드를 강조한다. 다른 날짜의 이동과 완료 실행 취소가 남은 경우엔 안내를 유지한다. 15초 제한은 그대로다. 별도 완료 필터 검사에서 실행 취소가 계속 눌리는지도 확인한다.
- 수정 후 상태 이동 39.06초, 직접 필터 선택 40.62초, 체크 항목 터치 47.51초로 비슷한 시간대에도 2/2 완료와 상위 작업 ‘진행 중’ 유지, 정상 접기까지 1개 통과했다(`check26-direct`).
- iPhone 14 Pro 26.5의 7개(239.66초), 27.2의 같은 7개(296.91초), iPad A16 27.2의 4개(160.26초)가 모두 통과했다. 실패·건너뜀·크기 경고 0건이었다(`check26-regress`, `check27-regress`, `check27-lanes`). 체크리스트별 접기·상태 이동, 현재·지난 날짜의 목적지와 실행 취소, 최대 글씨와 연속 완료, 키보드 입력, 스크롤 중 오조작, 열 전환 후 입력 유지까지 확인했다. `scripts/verify-stability.py iphone`에 독립 체크리스트와 완료 필터의 실행 취소 확인을 포함하고 `docs/STABILITY_CHECKS.md`를 갱신했다.

### 08·09 추가 대조 · 글을 고친 직후 이전 필기로 전환

- iPhone 14 Pro 26.5에서 기존 복합 메모를 열어 글을 추가하고 자동 저장이 끝나기 전에 ‘이전 필기’를 한 번 눌렀다. `ready26`과 새 기기의 `legacy26-repro`에서 모두 5초 후에도 글 화면에 남았다. 처음 터치 지점은 (316.5, 139)pt, 실제 ‘이전 필기’ 버튼 경계는 x=256~377pt, y=123~155pt였다. 버튼 중앙을 눌렀으며 글은 자동 저장됐지만 필기 미리보기가 열리지 않았다.
- 진단용 복사본에만 입력·자동 저장·선택값의 순서를 기록했다. 원래 600ms 저장 지연을 둔 26.5는 누른 뒤 30ms에 저장 시작, 79ms에 저장 완료, 86ms에 편집 화면 갱신, 100ms에 기존 ‘텍스트’ 값으로 선택을 전달했다. 다른 타이밍의 26.5에서도 같은 이전 값이 들어왔고 27.2에서는 ‘이전 필기’가 들어왔다. 복사본의 저장 지연을 2,200ms로 바꿔 누르는 도중 갱신하지 않는 대조에서는 26.5도 바로 전환됐다(`legacy26-timed`, `legacy26-trace`, `legacy27-trace`, `legacy26-after-touch`).
- `MobileMemoView.swift`에서 편집 방식 선택기를 별도 뷰에 두어 저장 상태 변경만으로 선택기를 다시 만들지 않게 했다. 편집 방식이 실제로 바뀔 때 키보드와 체크리스트 포커스를 갱신한다. 기존 자동 저장 주기, 접근성 글씨의 메뉴와 기본 글씨의 구간 선택 방식을 유지했다. `legacy26-isolated`에서는 누른 뒤 75~123ms에 자동 저장, 130ms에 편집 화면 갱신, 137ms에 ‘이전 필기’로 정상 변경됐다. 본 앱에는 진단용 리스너와 로그를 넣지 않았다. 순서와 결과는 `legacy-control-events.json`으로 대조했다.
- `MemoTests.swift`에 실제 PencilKit 표본으로 저장 직전과 직후에 화면을 전환하는 두 조건을 추가했다. 새 컨텍스트에서 글·완료 상태·마지막 선택 방식과 필기 한 건의 물리 ID·수정 시각·원본 바이트가 일치했다. 세부 검사 3개 통과(`legacy-drawing-direct.log`). `swift test -c debug -j 5 --no-parallel --filter '[Mm]emo|[Dd]rawing|[Cc]hecklist'`는 104개 통과, 별도 진단 10개 건너뜀, 실패 0개였다(`legacy-memo-shared.log`).
- 진단 없는 앱에서 26.5·27.2 각각 iPhone 14 Pro 3개, SE 3세대 2개, iPad A16 3개로 16개가 통과했다(`legacy{26,27}-{plain,se,pad}`). 선택 상태·키보드 닫기·재실행 후 완료·읽기 전용 검사에 더해 큰 글씨 메뉴 전환과 iPad 열 전환을 확인했다. 단, 아래와 같이 SE의 실제 이미지 가시성은 이 단계의 검사만으로 보장되지 않았다.

### 09 추가 대조 · SE에서 이전 필기 영역 확보

- 원본이 저장돼 있고 화면 검사에서 이미지도 찾았으나, 두 iOS의 SE 최대 글씨 캡처에 선이 없었다. `MobileMemoLegacyDrawingPreview`의 제목과 줄바꿈 설명이 미리보기 공간을 차지했다. `testMemoCompositeModeMenuKeepsTextAndDrawingWithLargeText`에 실제 화면에서 이미지에 닿는지, 위치와 높이가 충분한지 검사를 추가하자 수정 전 실패했다(`memose26-hidden`). 그림의 보고 영역이 세로 496~623pt였는데 읽기 전용 표시가 504pt부터 시작했다.
- `MobileMemoView.swift`의 `ViewThatFits`로 168pt를 확보할 수 있을 때 설명을 포함한다. 좁으면 제목을 남기고 더 좁으면 필기를 우선한다. 기존 읽기 전용 상태와 스크롤을 유지하고 ‘보기만 할 수 있어요’라는 접근성 힌트를 추가했다. 렌더링은 기존처럼 한 곳에서만 수행한다.
- 수정 후 SE에서 그림은 282~409pt, 읽기 전용 표시는 473.5~576pt였다(`memose26-check`). XCTest의 원래 해상도 캡처에서 화면 높이 30~75% 구간의 파란 합성 필기 선을 포함하는 픽셀 열을 셌다. 두 OS 모두 SE는 0→560열(전체 750열), 14 Pro는 887→887열(1,178열), iPad는 1,360→1,360열(1,640열)이었다. 이는 실제 화면 표시 비교로, 원본 보존은 별도 바이트 대조로 확인했다(`legacy-preview-verified.json`).
- 보강한 검사로 iPhone 14 Pro·SE 3세대·iPad A16에서 26.5와 27.2 두 버전 합계 16개 통과, 실패·건너뜀·크기 경고 0개였다(`ink{26,27}-{plain,se,pad}`). `scripts/verify-stability.py small`과 `ipad`에 큰 글씨 필기 영역과 열 전환 시 복합 메모 보존 검사를 포함했다. 이 시점의 빌드·검사 입력 486개는 `memo-post-stability.json`이다.

### 08 추가 대조 · iPad에서 창 너비 변경과 보드 스크롤

- 27.2의 추가 iPad 대조 `post-wide`는 5개 중 보드·집중 타이머 두 창, 좁은 실제 창의 일정 줄바꿈과 저장한 작업 편집 3개가 통과했다. 열 전환 후 보고 있던 작업과, 다른 앱과 나란히 배치했다가 넓힌 뒤 기록 검색어를 검사하는 두 흐름에서 실패했다.
- 작업 열 개를 넣고 여덟 번째 카드까지 내린 상태에서 1,180pt의 세 열을 390pt 단일 열로 줄였다. 별도 진단 복사본에서 창 너비가 바뀌기 직전에 목록 높이가 1,868→1,326→1,895pt로 달라졌다. 스크롤 위치는 976.5→582.5pt가 됐고, 편집 버튼 상단이 482.5→903.5pt로 밀렸다. 다시 넓혀도 876.5pt로 높이 820pt의 화면 밖이었다(`board27-observe`).
- 첫 비교안으로 `MobileBoardView.swift`와 `MobileBoardTaskList.swift`에서 [SwiftUI의 스크롤 위치 바인딩](https://developer.apple.com/documentation/swiftui/view/scrollposition%28id%3Aanchor%3A%29)을 이용해 선택한 상태 열의 중앙 작업 ID를 추적해 봤다. 다른 상태 열과 숨은 목록은 위치 추적에서 뺐다. 진단 복사본에서 너비 변경 전·후·재확장 시 버튼 상단은 470→497→573pt로 모두 조작 가능했다. 좁힐 때 이동은 421→27pt, 다시 넓힐 때 처음과의 차이는 394→103pt였다(`board27-anchor`, `board-column-shift.json`).
- 첫 비교안의 진단 코드를 뺀 앱에서 기존 `testAdaptiveBoardKeepsScrolledTaskAndOpenDetailDraft`의 조작 가능·200pt 미만 조건을 유지했다. 26.5(68.79초)·27.2(93.34초)에서 2개 통과. 상세 초안 회전·이어 쓰기·키보드 닫기·저장·재열기까지 확인했다(`panel{26,27}-hold`). `scripts/verify-stability.py ipad`에 포함했다.

- 두 번째 비교안은 바깥쪽에 개수가 정해진 입력 영역과 열만 `VStack`으로 측정했다. 실제 작업 행은 계속 각 열의 `LazyVStack`으로 표시한다. 바깥쪽까지 지연 배치했을 때의 일시적인 높이 축소가 사라졌다. 높이는 1,867.5→1,924.5→1,894.5pt로 바뀌고 스크롤 위치는 977pt로 유지됐다. 버튼은 482→509→482pt였다(`board27-eager`). 좁힐 때 27pt로 동일하고 복귀할 때 차이가 0pt여서 이 안을 채택했다. 첫 비교안의 작업 ID 추적은 최종 코드에 넣지 않았다.
- iPhone 14 Pro에서 첫 비교안과 원래 동작을 대조하니 둘 다 같은 7개 중 3개 통과·4개 실패였다(`panel27-regress`, `panel27-control`). 첫 실패는 가로 화면의 ‘저장한 작업’이 탐색 막대 안쪽에 걸렸는데도 검사기가 누를 수 있다고 판단한 경우였다. 버튼 y=12.7~56.7pt, 탐색 막대 y=24~78pt였다. 검사 중단으로 방향 복귀가 생략돼 뒤의 큰 글씨 입력어, 연속 완료, 세로 스크롤 검사까지 가로로 실행됐다.
- `PlanBaseLaunchUITests.swift`에서 버튼 전체가 탐색 막대 아래에 오도록 스크롤한 뒤 누른다. 중간 실패 때도 화면 방향을 복원하도록 XCTest 종료 처리를 보강했다. 별도 복사본에 앞의 실패 조건을 그대로 두고 종료 처리만 넣자 해당 실패가 기록된 직후 세로로 복원됐고 뒤의 스크롤 검사도 통과했다(`panel27-rotation`).
- 최종 배치 방식에서 최초 가로 검사 1개(`extent27-landscape`), iPad 27.2의 너비·스크롤·체크 항목·빠른 입력·큰 글씨 5개와 26.5의 위치·빠른 입력 2개(`extent{27,26}-board`), iPhone 14 Pro 27.2의 같은 연속 검사 7개와 26.5의 4개(`extent{27,26}-regress`) 모두 통과했다. 합계 19개 통과, 실패·건너뜀·크기 경고 0개다. 가로 검사에서 ‘저장한 작업’이 완전히 보이는 화면과 목록이 열린 화면을 모두 확보했고, 가로 8.01초→세로 복귀 18.71초를 확인했다.

### 08 추가 대조 · 두 앱을 나란히 배치한 뒤 기록 검색 유지

- iPad A16 27.2에서 캘린더 초안 저장 → 기록에서 ‘완료 작업’ 선택·‘영어’ 검색 → 이전 날 보기 → 설정과 나란히 배치 → 전체 창으로 복귀 순서로 두 번 모두 검색창을 찾지 못했다(`post-wide`, `pane27-repro`). 선택한 날짜와 ‘집중해서 책 읽기’ 항목은 두 번 다 유지됐다.
- 진단 복사본에서는 전체 너비로 돌아간 지 3초 후에도 검색창이 없을 때만 ‘사이드바 보기’를 눌렀다. 원래 검색어 ‘영어’와 ‘완료 작업’ 필터가 모두 유지됐다(`pane-wide-trace/tablet-media/211E1.png`, `A7C73.png`). 실제로 기록이 삭제되거나 검색 조건이 초기화된 사례는 아니다.
- [SwiftUI의 열 표시 설정](https://developer.apple.com/documentation/swiftui/navigationsplitview)은 한 열로 접힌 동안 적용되지 않는다. 진단용 `events.log`에서 585→1,180pt 복귀 시 두 열을 요청한 직후 12ms 안에 표시 상태가 다시 상세 한 열로 바뀌었다. 캘린더는 이어서 두 열로 바뀌었고, 기록은 사용자가 직접 목록을 열기까지 한 열에 머물렀다.
- 화면 갱신 중 즉시 두 열을 요청하던 코드를 뺀 대조군도 검색창이 끝내 나타나지 않았다(`pane-system`). 진단 복사본에서 갱신이 끝난 뒤 메인 큐에서 한 번 요청했을 때는 통과했다(`pane-next`). `MobileUIComponents.swift`의 `MobileAdaptiveSplitView`에서 넓은 배치로 바뀔 때만 이 요청을 보낸다. 같은 너비에서 사용자가 직접 목록을 숨기거나 여는 선택에는 개입하지 않는다.
- `PlanBaseLaunchUITests.swift`에서 원래 검색어·필터·날짜 조건에 양쪽 열의 조작 가능 여부와 좌우 분리 여부를 더했다. `scripts/verify-stability.py ipad`에 실제 창 전환과 시험용 너비 조절을 모두 넣었다. iPadOS 26.5의 두 앱 전환은 100.705초(`pane26-check/tablet-media/18EE5.png`), 27.2는 111.601초(`pane27-check/tablet-media/7412D.png`)에 통과했다. 각 버전에서 위 두 검사와 회고 수정·탐색까지 합해 총 6개 통과, 실패·건너뜀·크기 경고 0개다.
- 최종 배치에서 `post-wide`의 5개 이름을 그대로 대조했다. 두 창에서 보드·집중 유지, 작업 위치·상세 초안, 일정·기록 유지, 좁은 창의 일정 줄바꿈, 저장한 작업 편집 순서로 3/5→5/5 통과했다(`post-wide-final`, 387.88초, 실패·건너뜀·크기 경고 0개).

### 08 추가 대조 · 회고 작성 화면의 사진 선택 버튼

- iPhone 14 Pro 27.2에서 추가 검사 8개 중 7개가 통과했다(`post-phone`). 보드에서 회고를 열고 ‘이미지 추가’를 찾는 검사만 실패했다. 빌드 105와 현재의 `MobileReviewComposerSheet.swift`에서 버튼명은 ‘사진 추가’다. 실패 당시 화면 계층에도 ‘사진 추가’ 버튼이 y=979pt, 높이 44pt로 기록됐다(`post-phone/more-media/C1F5C….txt`).
- `PlanBaseLaunchUITests.swift`의 직접 진입 검사에서 기존 사진 선택 검사들과 같이 ‘사진 추가’를 찾고, 스크롤해 실제로 조작할 수 있는지와 활성 상태를 확인한다. `scripts/verify-stability.py iphone`의 사진 선택 취소와 저장·재열기·삭제 검사에 이 진입 검사를 더했다. 앱의 버튼명과 사진 동작은 유지했다.
- 같은 8개에 사진을 고르다 취소하는 검사와 저장·재열기·사진만 삭제하는 검사를 추가했다. 27.2는 10/10(584.88초), 26.5는 회고 관련 3/3(123.75초) 통과했다. 실패·건너뜀·크기 경고 0개다. `post-phone-final/more-media/905AE.png`와 `review26-final/more-media/F2CD9.png`는 스크롤 뒤 버튼, `post-phone-final/more-media/F5AD2….txt`는 큰 글씨에서 긴 회고 열람 결과다. 회고 본문 5,477.7pt의 끝과 사진 세 장, 템플릿의 마지막 8번째 작업까지 확인했다. 목록에서 다음 회고까지 느린 스와이프 2회, 다음 템플릿까지 1회였다.

### 02·08 화면 성능 보조 측정 · iPhone 14 Pro, iOS 27.2

- `4cc1d01`의 452개 빌드 입력을 별도 폴더에 풀고 Git 원본과 대조했다. 기존 작업 트리는 그대로 두었다. `PlanBaseResponsivenessTests`·`PlanBaseGoalLatencyUITests`·`PlanBaseResponsivenessTraceTests` 구간은 원본과 같은 바이트다.
- [기존 화면 측정 절차](RESPONSIVENESS_OPTIMIZATION.md)에 맞춰 최적화한 Release에 시험 자료 로딩용 `SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG ENABLE_TESTABILITY=YES`를 설정했다. 실제 배포용 Release와 아래의 메인 액터 간격 측정은 이 진단 빌드와 구분한다. 비교 대상 모두 arm64로 실행했고 기기 서명·운영 서비스를 쓰지 않았다.
- 수정본과 105 순으로 각각 새 시뮬레이터를 만들어 실행했다. `python3 "$S/ui-release-probe.py" <새 결과명> <current 또는 105> navigation`이 `xcodebuild build-for-testing`, `test-without-building`과 `scripts/summarize-responsiveness-metrics.py`를 실행한다. 각 실행 명령은 `*-command.json`으로 남겼다. 105와 수정본 각각 10개 통과(937.31초·944.49초), 실패·건너뜀·크기 경고 0개였다. 두 로컬 저장소에서 작업 3,000개, 진행 기록 6,000개, 완료 활동 2,760개, 저장한 작업·항목 각 1,000개, 메모 200개, 일정 180개를 대조했다. `ux-105-nav`와 `ux-now-nav`의 실측값 60종이 모두 서로 대응했다(`nav-verified.json`).
- 표는 105 → 수정본이다. 첫 줄은 XCTest의 첫 응답 프레임 지표이고 나머지는 자동 조작, 앱 대기 및 접근성 조회가 들어간 전체 구간이다. 5·10회 측정의 95백분위는 최댓값이다. 개별 터치에 대한 100ms 응답 목표나 실기기 종료율은 이 검사로 판단할 수 없다.

| 동작 | 버전별 횟수 | 중앙값(초) | 95백분위(초) | 중앙값 변화 |
|---|---:|---:|---:|---:|
| 준비된 저장소에서 실행해 첫 응답 프레임 표시 | 5 | 3.103 → 3.145 | 3.128 → 3.202 | +1.36% |
| 실행해 보드의 지정 항목 표시 | 5 | 6.869 → 6.905 | 6.938 → 6.950 | +0.51% |
| 기록 탭 첫 내용 표시 | 5 | 4.883 → 4.919 | 4.894 → 4.974 | +0.75% |
| 캘린더 첫 내용 표시 | 5 | 3.535 → 3.549 | 3.544 → 3.571 | +0.38% |
| 메모 첫 내용 표시 | 5 | 3.606 → 3.568 | 3.625 → 3.623 | -1.06% |
| 네 탭을 차례로 선택 | 10 | 9.955 → 9.937 | 9.968 → 9.966 | -0.18% |
| 네 탭을 돌며 지정한 내용을 확인 | 10 | 16.150 → 16.196 | 16.229 → 16.268 | +0.29% |
| 보드에서 위·아래 한 번씩 스크롤 | 10 | 5.470 → 5.423 | 5.816 → 5.671 | -0.86% |
| 입력어 제안과 지우기 | 5 | 2.510 → 2.456 | 2.567 → 2.464 | -2.15% |
| 작업 상세 열기·취소, 집중 열기·닫기 | 5 | 7.018 → 6.573 | 7.067 → 7.033 | -6.34% |

보드 스크롤 중 드래그·감속 구간은 중앙값 2.366→2.350초, 95백분위 2.450→2.368초였다. 작업 상세와 집중 진입은 중앙값이 6.34% 줄었지만 95백분위 변화는 0.034초에 그쳤다. 첫 실행·기록·캘린더는 일부 시간이 늘었다. 첫 기록·캘린더·메모의 앱 CPU 시간 중앙값도 각각 3.23%, 3.67%, 2.60% 늘었다. 캘린더 첫 표시의 물리 메모리 최고치 중앙값은 61,688→63,425kB였다. 반면 탭마다 내용을 확인하는 반복 전환에서는 84,855→84,708kB였다. 빌드 직후 호스트 1분 부하는 105에서 55.38, 수정본에서 78.22였고 검사 직후 각각 1.91, 2.08이었다. 표본 수가 작고 부하도 달라 모든 화면이 빨라졌다고 볼 근거는 없다.

#### 입력·삭제 시간 시험에서 105의 자료 준비 중단 재현

- `PlanBaseGoalLatencyUITests` 네 개를 별도 기기에서 시작했다. 105 원본은 3개 통과, 입력어 1개 실패였다(`ux-105-ops`). 새 기기에 첫 자료를 넣는 도중 시험이 앱을 종료했다. 가상 자료 전용 SQLite에 읽기 전용으로 접속해 작업 750개, 진행 이력 1,500개, 완료 활동 510개, 메모·일정·저장한 작업·항목 각각 0개를 확인했다(`observed-1797509029942650000.json`). 105가 작업 250개씩 저장하다가 재실행 시 기존 작업이 있으면 초기화를 끝내는 경로가 앞서 메모 검사에서와 동일하게 재현됐다. 입력어 `/perf12`의 버튼이 없었다. 이 실행에서 통과한 3개 측정값도 전부 비교에서 제외했다.
- 수정본의 자료 준비는 앞서 한 번에 저장하도록 바꿨다. 추가로 `mobile/Tests/PlanBaseLaunchUITests.swift`의 `prepareFixture()`도 첫 화면 입력란을 확인한 뒤에만 앱을 종료하고 다시 연다. 재실행 후 실제 시험 작업 확인 조건을 유지했다. 기존 105 코드의 별도 복사본에도 **측정 구간에 들어가기 전 같은 대기 한 줄과 설명 두 줄만** 검사 파일에 적용했다. 나머지 451개 파일은 원본과 동일하다(`ux-105-full/preparation.json`). 앱과 자료 생성 코드를 포함한 105의 제품 코드는 유지했다. 이 전처리 외에 두 버전의 시간 측정 코드에는 차이가 없다.
- 재현은 이 폴더의 `ui-release-initial.py`와 `ui-release-probe.py`로 구분한다. 재검사는 `python3 "$S/ui-release-probe.py" <새 결과명> <105 또는 current> transaction`으로 실행한다. 현재 소스만 다시 측정할 때에는 [별도의 화면 측정 명령](../../STABILITY_CHECKS.md#화면-전환과-입력삭제-시간-측정)도 쓸 수 있다.
- 새 기기에서 105는 4개(1,234.00초), 수정본은 4개(1,226.90초)가 모두 통과했다. 두 실행 모두 실패·건너뜀·크기 경고 0개, 준비한 7종의 건수 전부 일치다. 결과는 `ux-105-full`, `ux-now-full`, 비교는 `ops-verified.json`이다. 첫 실행과 XCTest의 준비 측정은 뺐다. 저장한 입력어와 일반 작업을 추가한 뒤 한 건만 생겼는지 확인하고 시험에서 만든 작업만 삭제했다. 삭제 대기 시간에는 사전 생성과 메뉴 조작을 넣지 않았다. 두 실행의 호스트 1분 부하는 시작 시 86.85와 40.54, 종료 시 2.20과 2.14였다.

| 동작 | 버전별 횟수 | 중앙값(ms) | 95백분위(ms) | 중앙값 변화 |
|---|---:|---:|---:|---:|
| 다시 실행해 입력란 활성화 | 10 | 5801.92 → 5840.25 | 5838.05 → 5885.66 | +0.66% |
| 다시 실행해 보드 작업 확인 | 10 | 7017.98 → 7052.59 | 7065.57 → 7100.24 | +0.49% |
| 신규 작업 제출 → 한 건 표시 | 20 | 1835.40 → 1824.31 | 1849.65 → 1865.45 | -0.60% |
| 저장한 입력어 제출 → 한 건 표시 | 20 | 1952.29 → 1976.92 | 1966.05 → 1999.79 | +1.26% |
| 삭제 확인 → 해당 작업 사라짐 | 20 | 1937.17 → 1883.36 | 1982.60 → 1993.97 | -2.78% |

신규 추가·삭제 중앙값은 각각 11.09ms·53.81ms 줄었지만 95백분위는 모두 늘었다. 입력어 제출 중앙값은 24.63ms 늘었다. 시작 시점 부하와 화면 자동화 대기가 포함돼 작은 차이로 앱 자체의 우열을 판단하기 어렵다. 별도 `interactions` 실행에서 캘린더·기록·메모·칸반을 세 바퀴 돌며 내용을 확인하고 스크롤 다섯 쌍, 상세, 집중, 다른 화면으로 이동 후 복귀와 입력어 확인까지 1개 통과했다(`ux-now-flow`, 125.94초, 실패·건너뜀·크기 경고 0개). 이 실행은 Instruments의 프레임 기록을 수집하지 않았다.

### 07·08 추가 대조 · 알림 재개 직후 작업 삭제 메뉴

- 첫 26.5 통합 재검사(`ship26`, `.local/stability-8jei968f/`)에서 데이터 93개, 앱 내부 64개, iPhone 화면 53개가 통과했다. iPhone 54개 중 하나가 실패해 다음 묶음으로 넘어가지 않았다. 잠금 중 파일 보호는 비교용 파일의 등급을 시스템이 알려주지 않아 1개 건너뛰었다. 이 중간 실행은 최종 합계에 넣지 않는다.
- `testNewReminderFailureKeepsTaskAndRetries`에서 새 예약 실패 후 재시도, 작업 완료와 재개에 따른 예약 수 0→1→0→1을 확인했다. 할 일 필터로 돌아가 작업 메뉴의 ‘작업 삭제’를 누르자 확인창이 뜨지 않았다. `ship26-iphone-case`의 `888C8….mp4`, `F85EB…`의 터치와 `ship26-iphone-failed/6F3DB….txt`의 단추 좌표를 대조했다. 터치 위치는 (236, 418.33)pt로 버튼 중앙이었고 작업 메뉴는 열린 채 남았다. 작업도 예약도 지워지지 않았다.
- 상태 필터를 직접 선택해 해당 카드로 이동한 뒤 약 3초 동안 파란 테두리를 그린다. 처음 재현한 세 번 중 강조 종료 전에 삭제 요청이 도착한 두 번은 통과했고 3.035초에 강조가 먼저 끝난 한 번은 요청 자체가 들어오지 않았다(`deletion26-orig`). 갱신 지점을 기록한 진단 복사본에서 기존 값 전달 방식으로 대조하니 세 번 모두 강조 종료 후 0~1ms에 보드, 3ms에 메뉴가 다시 계산됐다. 세 번 모두 삭제 요청이 들어오지 않았고 5초를 기다려도 확인창이 없었다(`delete26-whole`).
- `MobileBoardView.swift`는 ID의 바인딩만 전달하고 `MobileBoardTaskList.swift`의 `MobileTaskHighlight`가 테두리를 그릴 때 읽는다. 강조와 스크롤, 3초 종료, 삭제 확인과 실행 취소 규칙은 유지했다. 새 방식의 진단 복사본은 강조 종료와 삭제 요청 사이에 테두리만 다시 계산됐다. 67·85·85·84ms 뒤에 요청이 정상 도착해 4/4 통과했다(`delete26-isolate`, `time-removal.py`, 각 실행의 `-trace.json`). 진단용 출력은 시험 복사본에만 넣었다.
- `PlanBaseLaunchUITests.swift`에서 작업 메뉴 선택 전에는 새 대기나 재시도를 넣지 않았다. 한 번만 누른 뒤 확인창에서 제목과 유지 중인 예약 1개를 검사하고 삭제를 확정해야 작업이 사라지고 예약이 0개가 되는지 확인했다. 원래 실패는 필터 선택 36.94초 → 작업 삭제 40.04초였다. 진단을 제거한 수정본은 26.5에서 37.14→40.24초로 똑같이 3.10초 차이, 27.2는 39.01→42.51초였다.
- 26.5와 27.2에서 각각 체크리스트 저장·취소·항목 선택, 작업 삭제 취소·확정, 상태 이동과 완료 실행 취소, 신규 예약 실패·재시도·완료·재개·삭제까지 4개씩 통과했다(`remove26-check` 158.46초·`remove27-check` 193.04초, 실패·건너뜀·크기 경고 0개). `scripts/verify-stability.py iphone`에 삭제 취소·확정을 넣었다.

### 02·07·08 보드 강조 변경 후 화면 성능 재측정

같은 105 원본과 카드 강조 수정 후의 소스를 대조했다. 측정 앱은 iPhone 14 Pro의 iOS 27.2 시뮬레이터에서 Release 최적화와 합성 데이터 전용 기능을 사용했다. 원래 화면 이동 검사 10개는 두 버전의 소스 구간과 결과 이름이 일치했다. 수정본에서 10개 통과(931.26초), 실패·건너뜀·크기 경고 0개였다. 새 자료의 7종 건수와 시각·CPU·메모리 등 60개 지표를 대조했다(`ux-105-nav`, `ux-ready-nav`, `nav-ready.json`). 가장 최근 보드 동작 기준은 아래 표다.

| 동작 | 버전별 횟수 | 중앙값(초) | 95백분위(초) | 중앙값 변화 |
|---|---:|---:|---:|---:|
| 준비된 저장소에서 실행해 첫 응답 프레임 표시 | 5 | 3.103 → 3.142 | 3.128 → 3.201 | +1.25% |
| 실행해 보드의 지정 항목 표시 | 5 | 6.869 → 6.922 | 6.938 → 7.020 | +0.77% |
| 기록 탭 첫 내용 표시 | 5 | 4.883 → 4.879 | 4.894 → 4.896 | -0.07% |
| 캘린더 첫 내용 표시 | 5 | 3.535 → 3.561 | 3.544 → 3.584 | +0.71% |
| 메모 첫 내용 표시 | 5 | 3.606 → 3.581 | 3.625 → 3.586 | -0.70% |
| 네 탭을 차례로 선택 | 10 | 9.955 → 9.972 | 9.968 → 10.046 | +0.18% |
| 네 탭을 돌며 지정한 내용을 확인 | 10 | 16.150 → 16.165 | 16.229 → 16.255 | +0.09% |
| 보드에서 위·아래 한 번씩 스크롤 | 10 | 5.470 → 5.326 | 5.816 → 5.931 | -2.64% |
| 입력어 제안과 지우기 | 5 | 2.510 → 2.442 | 2.567 → 2.462 | -2.73% |
| 작업 상세 열기·취소, 집중 열기·닫기 | 5 | 7.018 → 6.559 | 7.067 → 7.100 | -6.54% |

스크롤의 시간 중앙값은 줄었지만 95백분위는 0.115초 늘었다. 드래그·감속 자체의 중앙값은 2.366→2.350초, 95백분위는 2.450→2.367초였다. 같은 구간의 앱 CPU 시간 중앙값은 1.202→1.112초이고, 물리 메모리 최고치 중앙값은 51,670→54,054kB였다. 측정 시작과 종료 시 호스트 1분 부하는 수정본에서 88.57과 2.10이었다. 화면 조작 시간 전체가 줄었거나 실기기의 메모리 압박이 완전히 해소됐다고 단정할 수 없다.

작업 변경·재실행 4개도 다시 통과했다(`ux-105-full`, `ux-ready-full`, `ops-ready.json`). 수정본은 1,225.16초, 시작과 종료 시 호스트 1분 부하 48.29·1.58, 실패·건너뜀·크기 경고 0개였다. 최종 보드 수정 이후의 반복 측정값은 아래와 같다.

| 동작 | 버전별 횟수 | 중앙값(ms) | 95백분위(ms) | 중앙값 변화 |
|---|---:|---:|---:|---:|
| 다시 실행해 입력란 활성화 | 10 | 5801.92 → 5888.13 | 5838.05 → 5936.18 | +1.49% |
| 다시 실행해 보드 작업 확인 | 10 | 7017.98 → 7110.12 | 7065.57 → 7184.70 | +1.31% |
| 신규 작업 제출 → 한 건 표시 | 20 | 1835.40 → 1831.37 | 1849.65 → 1865.69 | -0.22% |
| 저장한 입력어 제출 → 한 건 표시 | 20 | 1952.29 → 1965.52 | 1966.05 → 1996.66 | +0.68% |
| 삭제 확인 → 해당 작업 사라짐 | 20 | 1937.17 → 1877.63 | 1982.60 → 1977.72 | -3.07% |

`ux-ready-flow`의 반복 탭·스크롤·상세·집중·다른 앱 전환 후 복귀·입력어 검사도 1개 통과(125.13초)했다. 세 실행 모두 앱 관련 입력 474개가 최종 빌드 입력과 일치했다. 총 15개 통과, 실패·건너뜀·크기 경고 0개다. 단말 내부의 순수 처리 시간은 다음 Release의 별도 측정에서 다룬다.

## 마지막 소스 검증

### 공통 테스트와 플랫폼 빌드

한국 시간 2026년 12월 18일 06시 34분부터 07시 23분까지 실행했다. `git diff --check`, `git diff --cached --quiet`, `./scripts/verify-platform-builds.sh`와 결과 대조가 모두 성공했다. 실행 도구 자체 검사 6개와 플랫폼 빌드 6개가 모두 통과했고 종료 코드는 0이었다. 공통 Swift 테스트는 두 구성 합계 1,857개가 통과했다. 기본 검사에서 제외된 조건부 진단은 따로 실행했다.

| 검사 | 기본 통과 | 기본 건너뜀 | 별도 통과 | 실패 | 최종 통과 |
|---|---:|---:|---:|---:|---:|
| 공통 Debug | 907 | 41 | 41 | 0 | 948/948 |
| 공통 Release | 899 | 10 | 10 | 0 | 909/909 |

- `python3 "$S/run-selected-diagnostics.py" checked`로 기본 실행에서 건너뛴 이름만 다시 뽑아 필요한 환경 변수를 켜고 직렬 실행했다. 기본·추가 로그에서 메서드와 매개변수별 개수를 함께 확인했다. 빠진 항목·추가로 섞인 항목·실패가 없었다. Debug 추가 검사는 1,544.947초, Release는 239.868초였다. 이 검사들은 26.5의 화면 검사와 별도 빌드 공간에서 동시에 실행해 기능과 회귀 여부를 판정했다. 아래 응답 시간 비교는 앞서 별도로 측정했다.
- 두 구성 모두 iOS와 내장 Watch 앱, 별도 watchOS와 컴플리케이션, macOS와 위젯의 실행 파일·번들·개인정보 보호 매니페스트를 확인했다. Mac 앱과 위젯은 모두 arm64와 x86_64였다. Intel 하드웨어에서 실행하지 않았다.
- Xcode 공통 빌드 대상의 OS 버전 정보가 비어 있다는 도구 메시지는 6회였다. 플랫폼 빌드 로그에서 컴파일 오류·경고는 0건이다. 공통 테스트에는 각 구성에서 이관 메시지 32건·읽기 전용 저장 실패(513) 7건이 있었다. 앞서 이관·저장 실패를 따로 유도해 센 횟수와 일치했다.
- `checked-platform.log`, `checked-optional-{debug,release}.{json,log}`, `checked-gate.json`을 보관했다. `python3 "$S/audit-platform.py" checked`로 재집계할 수 있다. 빌드와 검사 관련 파일 487개의 내용은 시작 전, 빌드 후, 추가 진단 후 모두 같았다(`acx-ready.json`, SHA-256 `8dfacf2c5d784c37703b3a4411d685405bc446e003a3361a368bde03b7b8b6fe`).

### 동기화 후 응답 최종 비교

빌드 105의 `4cc1d01`과 마지막 소스의 공통 패키지를 같은 iPhone 14 Pro 시뮬레이터의 Release로 시험했다. 실제 동기화 후처리를 격리된 자료에서 실행했다. 측정 대상은 20ms 주기로 메인 액터를 호출했을 때 **각 회차에서 가장 긴 응답 간격**이다. 표의 단위는 ms다. 작업과 유효한 완료 활동을 같은 건수로 맞췄다. 수치의 왼쪽은 105, 오른쪽은 수정본이다.

```sh
./scripts/verify-stability.py performance --runtime 27.2
./scripts/verify-stability.py performance --runtime 26.5
```

각 OS에서 규모당 3개 순서 × 4회로 버전당 60회, 추가 동시 처리 3회다. 합계 시간 측정 240회와 동시 처리 12회에 걸쳐 중복 완료 활동 생성 0건, 일반 완료 알림 회당 1회, 처리 오류 0건이었다. 각 규모의 무결성 재검사에서 추가 변경이 없었다. 열 상태 코드 0은 정상이다. 각 실행의 통과 여부와 표의 계산은 `audit-perf.py`, `audit-cli.py`, `bench-stats.py`로 별도 확인했다.

#### iOS 26.5 · iPhone 14 Pro

| 작업·완료 활동 각 건수 | 중앙값 전 → 후 | 최댓값 전 → 후 | 모집단 표준편차 전 → 후 | 중앙값 변화 |
|---:|---:|---:|---:|---:|
| 20 | 31.90 → 30.53 | 37.32 → 34.93 | 2.78 → 1.26 | -4.29% |
| 500 | 84.06 → 30.49 | 103.20 → 33.77 | 9.01 → 1.05 | -63.73% |
| 1,000 | 134.60 → 30.49 | 151.67 → 31.64 | 11.22 → 0.44 | -77.35% |
| 3,000 | 331.07 → 30.27 | 356.27 → 30.94 | 8.97 → 0.21 | -90.86% |
| 5,000 | 592.74 → 30.37 | 621.34 → 34.43 | 14.03 → 1.15 | -94.88% |

- 모든 규모에서 세 순서의 중앙값이 각각 낮아졌다. 5,000건의 오름차순·내림차순·혼합순 중앙값은 599.08→30.37 / 576.69→30.25 / 592.74→30.56ms다.
- 5,000건에서 무결성 검사와 완료 활동 처리의 메인 스레드 CPU 시간 중앙값은 각각 571.610 → 1.390ms와 465.860 → 4.880ms다. 대기를 포함한 전체 후처리 종료 중앙값은 2.468 → 2.497초다.
- 3,000건에 사진 36장과 보드·위젯 작업을 겹쳤을 때 회차별 최장 간격은 483.93·366.04·405.20 → 30.38·30.49·30.25ms다. 보드 조회는 1.06~1.84 → 1.11~1.85ms, 위젯 자료 생성·쓰기는 2.61~4.82 → 3.04~4.48ms였다.
- 호스트 1분 평균 부하의 최소·중앙·최대는 6.04·17.66·61.96 → 1.72·2.59·5.44, 양쪽의 열 상태는 모두 0이었다. 원본은 `.local/stability-6q464ss6/`, 재계산 결과는 `ship-bench26-measurements.json`이다.

#### iOS 27.2 · iPhone 14 Pro

| 작업·완료 활동 각 건수 | 중앙값 전 → 후 | 최댓값 전 → 후 | 모집단 표준편차 전 → 후 | 중앙값 변화 |
|---:|---:|---:|---:|---:|
| 20 | 33.10 → 30.37 | 49.82 → 31.17 | 5.36 → 0.25 | -8.25% |
| 500 | 100.33 → 30.44 | 121.18 → 33.13 | 9.35 → 0.98 | -69.66% |
| 1,000 | 158.26 → 30.39 | 185.21 → 32.70 | 11.94 → 0.67 | -80.80% |
| 3,000 | 422.70 → 30.41 | 444.74 → 32.31 | 12.30 → 0.57 | -92.81% |
| 5,000 | 725.77 → 30.31 | 755.58 → 34.71 | 17.15 → 1.21 | -95.82% |

- 모든 규모에서 세 순서의 중앙값이 각각 낮아졌다. 5,000건의 오름차순·내림차순·혼합순 중앙값은 727.27→30.42 / 742.02→30.26 / 707.10→30.33ms다.
- 5,000건에서 무결성 검사와 완료 활동 처리의 메인 스레드 CPU 시간 중앙값은 각각 712.830 → 1.370ms와 445.250 → 4.530ms다. 대기를 포함한 전체 후처리 종료 중앙값은 2.452 → 2.470초다.
- 3,000건에 사진 36장과 보드·위젯 작업을 겹쳤을 때 회차별 최장 간격은 529.47·450.76·457.93 → 30.39·30.25·31.16ms다. 보드 조회는 0.96~2.95 → 1.03~3.16ms, 위젯 자료 생성·쓰기는 2.57~5.84 → 2.84~5.88ms였다.
- 호스트 1분 평균 부하의 최소·중앙·최대는 9.03·26.14·94.60 → 1.32·2.20·4.96, 양쪽의 열 상태는 모두 0이었다. 원본은 `.local/stability-a1_8jwd8/`, 재계산 결과는 `ship-bench-measurements.json`이다.

20건은 관측 주기와 가까워 소량 데이터에서도 속도가 향상됐다고 단정하지 않는다. 500~5,000건에서는 두 OS와 세 실행 순서 모두 최대 지연의 중앙값이 줄었다. 호스트 부하가 105 쪽에서 높았던 점, 앞선 27.2의 순서를 뒤집은 검사에서도 지연 감소가 유지된 점을 함께 읽어야 한다. 5,000건에서 전체 처리 완료까지는 오히려 약 18~29ms 더 걸렸다. 앱이 작업을 처리하는 동안 메인 액터가 더 자주 응답할 수 있게 된 것이 주요 효과다. 이 결과로 실기기 강제 종료 재발 여부는 판정할 수 없다.

### iOS·iPadOS 26.5 검사 중 일시 중단과 재실행

`./scripts/verify-stability.py data apps system backup --runtime 26.5`의 첫 실행은 **실패**했다. `.local/stability-iypkvwn9/`에서 데이터 93개, 앱 내부 64개(파일 보호 1개 건너뜀), iPhone 화면 55개가 끝났다. `xcresulttool get test-results summary`로 세 묶음의 통과·실패·건너뜀과 메서드를 대조했다. iPad의 첫 검사는 통과했고 두 번째 `testAdaptiveArchiveSelectionSurvivesColumnCollapse`는 3분 시간 초과였다. 실행기와 `ipad.xcresult`의 실패 수가 각각 1이다. 이 iPad 시도에서는 통과한 첫 검사도 최종 집계에서 제외한다.

- `PlanBaseLaunchUITests.swift`의 `app.launch()`에서 XCTest가 기다리고 있었다. 직전 앱 프로세스를 종료한 뒤 새 앱이 시작되지 않았다. 화면에는 iPad 홈이 보였다. 같은 가상 기기의 `CoreSimulatorBridge` 메인 스레드는 1초 동안 146개 표본 모두 받아쓰기 가능 여부 변경과 키보드 갱신을 처리했다. 별도 화면 캡처도 지연됐다. 앱 내부 기록 조회와 열 전환에 진입하기 전에 발생한 시뮬레이터 실행 문제로 분류했다. 받아쓰기 상태 변경이 반복된 근본 원인은 확인하지 못했다.
- 근거는 `release26-sample-26156.txt`, `release26-sample-26413.txt`, `release26-ipad-progress.png`, `release26-audit.json`의 실패 판정과 `ipad.log`다. 시간 초과 기록 후 이 실행이 만든 iPad만 종료했다. 이후 Xcode가 출력한 기기 상태 오류와 종료된 기기의 로그 조회 실패(149)는 이 조치에 따른 것이다. 해당 시도의 앱 로그 검사는 판정하지 않았다.
- 완료한 세 묶음과 남은 여섯 묶음의 소스는 동일하다. 앱 코드, 시간 제한, 검증 조건을 바꾸지 않고 `./scripts/verify-stability.py ipad small desktop system backup --runtime 26.5`로 새 가상 기기에서 iPad 첫 검사부터 다시 시작했다(`.local/stability-g0gu9upl/`).

### 08·09 추가 결함 · iPad에서 두 앱을 쓴 뒤 체크리스트 키보드 소실

- 새 기기에서 앞서 중단된 기록 탭 검사는 22.650초에 통과했다. 그러나 iPad 전체는 15개 통과·1개 실패·건너뜀 0개여서 `.local/stability-g0gu9upl/`도 **실패**다. 9번째 `testAdaptiveChecklistKeepsInputAcrossColumnChanges`에서 ‘작성 중인 항목’을 입력하고 테스트 영역을 좁혔다. 입력칸 폭은 650→230pt로 바뀌고 글자, 커서와 완료 버튼이 살아 있었지만 키보드가 보이지 않았다. `resume26-ipad-case/`의 녹화 `43EC3…`와 접근성 트리 `39919…`, `99E3C…`에 키보드 높이가 0pt로 남아 있었다. 5초 동안 기존 검사 조건을 만족하지 못했다.
- 먼저 별도 iPadOS 26.5 가상 기기에서 같은 한글 입력과 축소·확대를 두 번 반복했다. 편집 중 전환 네 번 모두 키보드 높이가 364pt로 복원됐다. ‘완료’로 닫은 뒤 전환 네 번에서는 다시 열리지 않았다(`checkkeyboard26/`).
- 같은 OS에서 `testAdaptiveCalendarAndArchiveRetainStateBesideAnotherApp`으로 설정 앱과 나란히 배치하고 `testAdaptiveCalendarPreservesEventDraftAndDaySelection`으로 회전한 뒤 실행했다. 세 번 모두 축소·확대에서 문제가 재현됐다(`checkseq26/`). 진단용 사본은 중간 실패를 모아 마지막에 검사해 글자와 키보드를 별도로 확인했다. 자동화가 보낸 글자는 추가됐지만 여섯 번 모두 화면 키보드가 사라졌다.
- 열이 바뀔 때 기존 입력의 숨김 완료 한 번, 새 입력의 표시 예정 한 번 뒤에 표시 완료가 오지 않았다. 별도 숨김 예고 없이 64.1~91.8ms 만에 숨김 완료가 다시 도착했다. 입력 대상은 그대로였다. `keyboard-comparison.py`와 각 폴더의 `keyboard-report.json`으로 확인했다. [Apple의 키보드 숨김 완료 알림](https://developer.apple.com/documentation/uikit/uiresponder/keyboarddidhidenotification)과 [입력 대상과 키 윈도우의 관계](https://developer.apple.com/documentation/uikit/uiresponder/becomefirstresponder%28%29)를 참고했다. 과거 27.2 기본 실행의 전환에서는 재현되지 않은 조건이다.

#### 원인 분리와 수정

- `compared26/`에서 같은 창 배치와 회전 2건을 마치고 여섯 가지 조건을 비교했다. 기존 처리, 명시적인 포커스 해제 생략, 0.5초 지연, 복원 생략, 숨김 알림 뒤 한 번 더 복원은 모두 실패했다. 글자를 보내기 전에 사용자가 입력칸을 직접 누른 경우만 통과했다. `hold-first/`에서는 앱의 열 전환 로직을 거치지 않는 SwiftUI 기본 입력칸으로 재현했다. 외장 입력 장치가 감지된 시뮬레이터에서 포커스가 있어도 키보드 높이는 0pt였고, 손으로 입력칸을 누르는 동작 후 364pt였다. 기본 입력칸과 실험용 화면 검사 7개가 통과했다.
- 실패했던 `.local/stability-g0gu9upl/ipad.log`에서 앞선 검사 종료 직전 100.38초에 시스템의 ‘키보드 가리기’를 누른 기록을 찾았다. `manualhide26/run1.log`에서는 새 기기에서 창 배치 없이 이 버튼만 누르고 앱을 다시 열었다. 다음 체크리스트에서 포커스가 생겼지만 첫 입력 **전부터** 키보드가 보이지 않았다. 이때 XCTest가 글자를 보내면 키보드가 잠깐 나타나 초기 상태를 놓칠 수 있었다.
- 이 분리 실험은 1개 통과·3개 실패다. 그중 키보드 표시 확인 없이 탭 직후 글자를 보내는 시도는 XCTest가 앱의 유휴 상태를 기다리다가 3분 제한에 걸렸다. 표본은 `manualhide26/during-38156.sample`과 `during-38347.sample`에 보관했다. 해당 시점의 앱 메인 스레드는 유휴 상태였다. 검사기가 재시작한 뒤의 실패를 포함해 이 실험을 성공 횟수에 넣지 않았다.
- 원인은 앞선 화면 검사를 정리하며 키보드 표시 설정까지 바꾼 것이다. `mobile/Tests/PlanBaseLaunchUITests.swift`에서 두 앱 검사 종료 시 창을 복구하고 시험용 앱만 종료한다. 사용자의 키보드 설정을 앱에서 강제로 바꾸거나 지연을 늘리는 실험은 채택하지 않았다. 기존 검사는 입력 전과 열 수를 바꾼 직후에 키보드가 실제로 창과 겹쳐 보이는지 확인한다. `testAdaptiveChecklistResumesAfterHidingSystemKeyboard`는 사용자가 직접 숨기고 입력칸을 눌러 키보드를 다시 연 뒤부터 같은 검사를 수행한다. 둘 다 열 전환 뒤 입력칸을 다시 누르지 않고 이어 쓰고, 완료 후에는 같은 전환을 해도 키보드가 열리지 않아야 한다.
- `scripts/verify-stability.py`에서 iPad 필수 검사를 16개에서 17개로 늘렸다. 검사 누락·오류·시간 초과·예상 밖의 건너뜀·측정 오류 등을 넣은 로그 19가지와 대용량 복원 확인이 빠진 7가지가 모두 거부됐다(`final-controls.json`, `final-volume-controls.json`).
- iPadOS 26.5에서 기존 실패 순서와 직접 숨기기까지 4개 통과·실패 및 건너뜀 0개, 231.87초였다(`setupverify26/`). 기존 체크리스트 검사는 33.742초, 직접 숨긴 뒤 입력을 다시 시작하는 검사는 37.041초였다. 앱 로그와 테스트 결과 양쪽에서 화면 크기 경고는 0건이다.
- iPadOS 27.2에서도 동일한 순서 4개 통과·실패 및 건너뜀 0개, 277.76초였다(`setupverify27/`). 두 체크리스트 검사는 각각 38.538초, 43.625초였다. `xcresult`의 검사 수와 앱 로그의 크기 경고 0건을 대조했다.
- `matrix-ready.json`, `ship-bench-post.json`, `ship-bench26-post.json`과 수정 뒤 `checked-ready.json`을 대조했다. 486개 중 484개가 바이트 단위로 동일했다. 바뀐 두 파일은 화면 검사와 실행 스크립트다. 스크립트에서 iPad 검사 이름 한 줄을 제외하면 측정 당시의 SHA-256과 같았다(`bench-input-check.json`). 위 Release 성능 비교에 쓴 앱·공통 코드, 시험 데이터, 측정 코드와 실행 조건은 그대로다.
- 같은 두 앱 배치 종료 절차를 쓰는 보드·집중 모드와 좁은 캘린더도 따로 실행했다. `testAdaptiveBoardAndFocusRetainStateBesideAnotherApp`과 `testCalendarWrappingInActualNarrowIPadWindow`는 26.5에서 2개 통과(145.85초, `setupaux26/`), 27.2에서 2개 통과(175.54초, `setupaux27/`)였다. 두 실행 모두 실패·건너뜀·크기 경고는 없었다. 다음 통합 검사와 수치를 합산하지 않는다.

### 08 추가 결함 · Watch 첫 연결에서 앱 등록 정보가 늦는 경우

`./scripts/verify-stability.py data apps system backup --runtime 26.5`를 새 가상 기기로 처음부터 다시 실행했다. `.local/stability-s8f25di2/`는 **Watch에서 중단돼 실행 전체가 실패**했다. 이전에 문제가 있던 iPad는 17건 모두 통과했다. 기록 선택은 21.469초, 체크리스트 입력과 키보드 재표시는 각각 32.940초와 37.030초였다. 완료한 일곱 묶음은 251건 통과, 실패 0건, 조건부 건너뜀 1건이다. `checked26-audit.json`의 `passed`는 거짓이다. Watch와 백업은 이 시도에서 통과한 것으로 세지 않는다.

- Watch SE 2세대 가상 기기는 03시 20분 18.781초에 세션 활성화를 요청했다. 12ms 뒤 시스템 서비스 `wcd`에서 해당 번들의 앱 정보 조회 실패를 기록했다. 실행 중인 Watch 앱에 해당하는 연결의 통신 ID가 비어 있었다. 같은 시각 iPhone 쪽도 상대 앱 설치 여부를 ‘아니요’로 보고했다. 30초 동안 첫 목록과 활성화 응답, 설치 지연 오류 7018이 모두 오지 않았다. 앱이 종료되지 않았고 첫 목록을 기다리는 화면이 남아 있었다. `PlanBaseWatch-pair.log`, `PlanBase-pair.log`, `watch-failure.png`가 근거다. 세션과 앱 상태의 구분은 [Apple의 WCSessionDelegate 설명](https://developer.apple.com/documentation/watchconnectivity/wcsessiondelegate)을 참고했다.
- 새 기기 쌍에서 같은 앱으로 재실행했다(`watchfresh26/`). 03시 23분 12.449초에 ‘iOS 앱 설치 안 됨’, 03시 24분 18.198초에 ‘설치됨’을 기록했다. 그사이 7018 두 건에서 앱이 살아 있었고, 세 번째 실행에 첫 목록이 도착했다. 이후 대기열, 재연결, 영수증 한 건, 보드와 위젯, 독립 모드가 통과했다. 최초 시도와 같은 앱 정보 누락이 이 실행에서 반복되지는 않았다. 시스템 등록 지연을 구분하는 검사 도구를 고쳤고 이 관측만으로 실제 Watch 앱의 동작을 바꾸지는 않았다.
- 기존 실행기는 7018만 인식했다. 실패 로그와 대조군 18개 중 최초 실패 조건 하나를 판별하지 못했다. `scripts/verify-stability.py`는 이제 활성화 요청 뒤 응답이 없고 같은 번들의 앱 정보 조회 실패와 해당 프로세스에 할당되지 않은 통신 ID가 함께 기록됐을 때도 설치 지연으로 분류한다. 재실행 직전 기존 프로세스가 살아 있어야 한다. 첫 실행 포함 최대 4회, 회당 30초, 실제 목록·영수증·화면 검사는 그대로다.
- 로그 판정 18/18(`watch-log-before.json`, `watch-log-after.json`), 최초 응답 처리 경로에 과거 로그를 재생한 대조 8/8(`watch-replay.json`)을 확인했다. 주입한 앱 종료, 재실행 직전 종료, 무응답, 다른 프로세스의 오류는 첫 시도에서 실패했다. 계속 등록되지 않으면 4회·가상 시간 120초에 실패한다. 합성 코드 70180도 7018로 인식하던 부분은 숫자 전체를 비교하도록 수정했다(`code-prefix-control.log`). 처음 수정한 도구의 실제 가상 기기 쌍 `watchfixed26/`에서는 7018 두 건 뒤 첫 목록과 전송·화면 검사가 통과했다.
- `scripts/tests/test_verify_stability.py`의 오프라인 검사 5건은 설치 지연과 일반 무응답, 다른 프로세스의 오류, 여섯 도착 조건 중 누락·중복, 측정 완료 횟수, 실행기 재시작 뒤 숨은 시간 초과와 메서드 누락을 구분한다. `python3 -B scripts/tests/test_verify_stability.py -v`에서 5건 통과했고 플랫폼 기본 명령에도 연결했다. 이 다섯 건은 Swift 테스트에 더하지 않는다.

#### Watch 재실행 직후 시작 화면을 읽은 경우

- `./scripts/verify-stability.py watch backup --runtime 26.5`의 `.local/stability-cf1afq2g/`는 **화면 판독 실패**다. 이번에는 실제 새 기기 쌍에서 처음의 앱 정보 누락과 7018이 차례로 발생했다. 두 실행에서 프로세스가 살아 있음을 확인하고 첫 목록을 받았다. 대기열 0→1→0→0, 승인된 명령 한 건, 위젯과 iPhone 보드 한 건이 맞았다. 재실행 뒤 영수증을 받은 상태에서 화면 판독에 실패해 `completed`는 비었고 백업도 실행되지 않았다.
- `PlanBaseWatch-pair.log`에서 재실행한 프로세스가 03시 33분 09.862초에 세션을 초기화했다. 10.187초에 저장된 `watch-resumed.png`에는 **시작 아이콘만** 보였다. `watch-screens.log`와 여섯 장을 다시 판독한 `watch-scene-control-before.log`에서 이 사진의 인식 문자열만 비어 있었다. 자료가 갱신된 직후 바로 캡처해서 생긴 문제다.
- `scripts/verify-stability.py`에서 연동·독립 모드 모두 첫 화면에 있는 ‘빠른 추가’를 기준으로 검사할 장면을 정한다. 그동안 같은 실행이 유지되는지 캡처 전후로 확인한다. 처음 인식한 화면에서 대기 건수와 모드를 별도로 검증한다. 시작 장면은 원본으로 보존하며 최대 다섯 장에서 화면을 찾지 못하면 실패한다.
- `scene-replay.py`에서 저장된 실제 장면과 가상 상태를 조합해 Mac의 Vision으로 대조했다. 시작 화면 뒤 정상 화면은 두 번째 장에서 통과했다. 대기 표시가 남은 잘못된 화면과 도중 종료는 첫 장에서 각각 실패했다. 시작 화면만 다섯 번 보이면 실패했다. 네 가지 모두 예상한 결과였다(`scene-replay.json`). 이 재생 실험은 실시간 Watch 전송 검사를 대체하지 않는다.

### 보드 안내의 접근성 보완 전 통합 검사

```sh
./scripts/verify-stability.py data apps system backup --runtime 26.5
./scripts/verify-stability.py watch backup --runtime 26.5
./scripts/verify-stability.py data apps system backup --runtime 27.2
```

- 26.5의 첫 일곱 묶음은 `.local/stability-s8f25di2/`의 `completed`와 Xcode·SwiftPM의 원본 기록을 기준으로 했다. 첫 시도는 Watch 등록 오류로 실패했고, 첫 번째 Watch 재실행도 시작 화면 판독에서 실패했다. 두 실패를 위에 별도로 기록했다. 두 번째 명령을 새 기기로 다시 실행한 `.local/stability-lawxj373/`에서 Watch 검사 전체와 백업 5건이 통과했다. 26.5는 이 두 묶음의 재실행 결과와 먼저 완료된 일곱 묶음을 겹치지 않게 집계했다. 한 번에 성공한 실행으로 간주하지 않는다.
- Watch SE 2세대는 설치 직후 7018 세 건을 거쳐 목록을 받았다. `watch-independent-loading-0.png`에 시작 장면을 보존한 뒤 같은 실행에서 독립 화면을 확인했다. 네 화면, 전경 전송과 재연결, 위젯, 재실행 후 중복 방지까지 통과했다. 최초 오류를 발생시킨 26.5 Watch 앱과 재실행한 Watch 앱은 같은 소스다.
- `checked-ready.json`과 `capture-ready.json`의 변화는 검사 도구 세 파일이다. `scripts/tests/test_verify_stability.py`를 추가하고, `scripts/verify-platform-builds.sh`에 해당 검사를 연결했다. `scripts/verify-stability.py`는 추가한 설치 지연 판별 함수와 `Run.watch`를 제외한 구문 트리가 같다. 이 대조로 이전에 통과한 251건의 코드와 선택 조건, Xcode 프로젝트, 앱과 테스트가 유지됐음을 확인했다(`watch-source-check.py`, `final-source-check.json`). 이때의 소스는 487개 파일 기준 SHA-256 `33a109f3b4905bfff19da0c5829ba2e7b4b525dc93168145c5b3a22193ab8f5c`다. 앞의 두 성능 시험과 비교해 483개가 같은 내용이고, 변경·추가된 네 개는 이 세 파일과 iPad 화면 검사다.
- 27.2는 `.local/stability-f1kelp6q/`에서 아홉 묶음을 한 번에 통과했다(74분 54초). Watch SE 3세대는 7018 한 차례 뒤 첫 목록을 받았다. 26.5와 27.2 모두 독립 모드에서 시작 화면 한 장을 보존한 뒤 정상 화면을 읽었다. 전경 연결을 막았다가 다시 시작한 경우의 대기열은 0→1→0→0건이었다. 두 실행 모두 명령 ID와 일치하는 승인 한 건, iPhone 보드와 Watch 위젯 각각 한 건, 앱 재실행 후 같은 작업 한 건을 확인했다. 이 연동 검사는 아래 메서드 수에 더하지 않았다.

#### 접근성 보완 전 집계

두 버전에서 각각 256개 메서드가 통과했다. 이번 집계에 포함한 묶음에서 실패는 0개다. 버전마다 메서드 257개의 이름과 결과 및 매개변수별 세부 사례 74개(iOS 66개, Mac 8개)를 직접 대조했다. 세부 사례는 별도 통과 수로 더하지 않았다. Mac 검사는 각 실행에 포함된 같은 호스트에서의 반복 검사다. 두 개의 macOS 버전을 의미하지 않는다. 모든 앱 검사에서 XCTest의 화면 크기 경고와 앱 로그의 해당 이벤트는 각각 0건이었다.

이 시점의 검사 수는 데이터 93, 앱 내부 64, iPhone 55, iPad 17, SE 10, Mac 10, 시스템 알림 2, 백업 5건이다. 보드 안내를 추가로 수정한 뒤의 집계와 합산하지 않는다.

#### 경고와 건너뜀 해석

- 앱 내부의 `testExportedFilesUseCompleteProtectionWhenStorageReportsIt`는 OS마다 한 번씩 건너뛰었다. 시뮬레이터가 별도로 만든 `.completeFileProtection` 대조 파일에도 보호 등급을 반환하지 않았다. 암호화와 파일 내용 복원은 검증했고, iPhone 잠금 상태의 접근 차단은 실기기에서 확인해야 한다.
- 화면 검사 앱을 빌드할 때 `PlanBaseLaunchUITests`가 AppIntents에 의존하지 않아 메타데이터 추출을 생략한다는 Xcode 경고가 각 실행에 1회였다. 26.5 본 실행과 Watch 재실행, 27.2 본 실행의 `build-for-testing.log`를 확인했다. 해당 경고는 검사용 타깃에서 나왔다.
- 27.2 앱 내부 검사에는 `UIKBRenderingLog` 4,030건이 있었다. 빈 UIKit 입력칸 대조 앱의 1,095건과 종류 다섯 가지가 같다. 26.5는 양쪽 모두 0건이다. 당시의 문자열과 발생 주체를 `uikit-control/before-notice.json`에 남겼다. 이 메시지와 화면 크기 경고의 집계는 별개다.
- iPad에서 XCTest가 원격 요소의 접근성 계층을 가져오지 못해 무시했다는 메시지가 나왔다. 27.2의 470건은 모두 동일한 프로세스였다. 검사 중 실행 목록을 대조해 시스템의 `com.apple.DragUI.druid`로 확인했다. 26.5의 476건은 Xcode 세션 진단에 원격 요소로 기록됐다. 해당 번호는 앱의 표준 출력에 기록된 32개 실행 프로세스와 달랐다. 26.5의 서비스 이름은 확인하지 못했다. 근거는 `ipad27-ax-owner.json`, `ipad26-ax-owner.json` 및 두 `ipad.xcresult`다. 두 iPad의 검사 17건씩 모두 통과했지만 이 결과만으로 접근성 전체를 검증했다고 판단하지 않는다.

#### 백업 교환과 로그 확인

- 26.5와 27.2에서 각각 사진 36장 207,623,016바이트(한 부분), 37장 213,390,322바이트(두 부분, 3,675,122바이트 초과)를 Mac과 iPhone 양쪽에서 확인했다. 200MiB 기준 −1·0·+1바이트, 사진 제외 병합, 이전 형식 읽기, 37장 전체를 새 저장소에 복원하고 다시 병합하는 동작이 통과했다. 원본 SHA-256, 사진 순서, 상위 회고 연결을 대조했다.
- Mac→iPhone과 iPhone→Mac 양쪽에서 사진 1장·37장, 일반·비밀번호 보호 조합으로 매 실행 여덟 가지가 모두 일치했다. 앱 내부와 파일 교환에서 사용한 고정 시험 문자열 네 가지를 이 단계의 세 결과 폴더의 로그와 JSON 65개에서 검사했다. 일치 0건, 비밀번호 보안 입력은 각 버전 4회 모두 가림 처리됐다. 실시간·저장 로그에 동기화와 진단 경로의 확인 신호는 있고 가상 민감 문구는 없었다. 이 검사는 대상 문자열과 지정한 로그 범위에 한정된다.
- 아래는 각 실행의 iPhone 14 Pro 시뮬레이터에서 한 차례씩 재측정한 값이다. 시간은 세 단계 순서대로 내보내기·첫 복원·다시 병합이다. 마지막 두 열은 Mac의 암호화 분할본을 iPhone에서 복원하는 별도 측정이다. 메모리 증가량은 관측한 실행 중 메모리 최고값에서 시작 시점을 뺀 수치다. 순간 최대 사용량이나 실기기 절대 한도는 알 수 없다.

| iOS | 37장 처리 시간(초) | 처리 중 최장 응답 간격(ms) | Mac 암호화 37장 복원(초) | 암호화 복원 메모리 증가(MiB) |
|---|---:|---:|---:|---:|
| 26.5 | 0.468 · 0.385 · 0.412 | 30.15 · 100.88 · 30.14 | 0.761 | 9.70 |
| 27.2 | 0.468 · 0.392 · 0.407 | 30.16 · 105.03 · 30.20 | 0.748 | 11.03 |

- 파일을 매핑한 영역까지 포함하는 프로세스 최고 RSS는 37장 첫 복원 관측 시 395.53MiB와 428.11MiB였다. 사용자 단말에서의 여유 메모리와 대량 복원 중 종료 여부는 별도 확인해야 한다. 집계 근거는 `notice-baseline/final-matrix.json`, `notice-baseline/compare-cases.log`, `{checked26,capture26,checked27}-audit.json`, 같은 이름의 `-private.json`, `{capture26,checked27}-volume.json`이다.

### 07·08·09 추가 결함 · 오래된 완료 링크의 오류 구분

- 기존 통합 검사에 없던 `testStaleCompletionLinkShowsFailureFeedback`을 iPhone 14 Pro에서 실행했다. 비어 있는 시험 보드에 존재하지 않는 UUID로 `planbase://board?scope=today&action=confirm-completion&task=…`를 열었다. 26.5의 `extra26phone/`에서 다른 검사 5개는 통과했지만 이 검사는 실패했다. 27.2에서도 단독 검사 1개가 실패했다(`extra27phone/`). 두 버전 모두 ‘작업이 변경되어 완료하지 못했습니다’라는 문구가 맞고 화면의 표시는 빨간색이었다. 접근성 값은 예상한 ‘오류’ 대신 빈 문자열이었다.
- 빌드 105의 `4cc1d01`과 현재 구현을 대조했다. 작업을 찾지 못한 경로는 `.error`를 전달하고 있었다. `MobileBoardComponents.swift`의 `MobileStatusNotice`가 하위 요소를 묶으면서 문구만 등록해 상태를 누락했다. `MobileUIComponents.swift`의 `MobileNoticeTone`에 오류일 때 ‘오류’, 일반 안내·성공 때 빈 값인 기존 공통 배너의 규칙을 모았다. 보드와 공통 배너가 같은 값을 사용한다.
- 기존 실패 검사나 기대값을 바꾸지 않고 `scripts/verify-stability.py`의 iPhone 기본 검사에 추가했다. 26.5의 `notice26/`과 27.2의 `notice27/`에서 각각 1개씩 통과, 실패·건너뜀·크기 경고 0건이다. 오류 시 미래 알림 확인창이 표시되지 않고, 그 다음 새 작업의 정상 완료에는 작업명이 표시되며 오류 값이 비어 있음을 확인했다. 두 OS의 실패·성공 표시 화면도 대조했다. 이 검사는 접근성 트리의 값을 확인하며 실기기에서 VoiceOver가 읽는 순서는 별도 확인 대상이다.
- 보드의 오류 값을 수정한 단계에서 변경된 파일은 위 세 개다. `release-notice-proof.json`에는 빌드 105 비교 당시와 수정 뒤 `Package.swift`, `shared/`, `scripts/benchmarks/`의 해시가 같고 측정·집계 함수도 동일하다는 대조를 남겼다. 표의 성능 측정은 이 공통 패키지를 따로 빌드해 실행하므로 iOS 배너는 측정 경로에 포함되지 않는다.

### 08 추가 결함 · 가로 iPad의 일정 추가 동작 구분

- iPadOS 26.5에서 `testIPadUsesNativeWindowInPortraitAndLandscape`는 가로로 회전한 뒤 ‘일정 추가’ 버튼을 하나로 지정하지 못해 실패했다. 같은 실행의 빈 보드 세 열 정렬 검사는 통과했다(`noticeextra26pad/`, 통과 1개·실패 1개). 접근성 트리 `3AE51…`에서 월간 캘린더의 44×44pt 버튼과 날짜 상세의 650×52.5pt 행을 확인했다. 두 위치에서 일정을 추가할 수 있는 기존 UI는 유지했다.
- `mobile/Tests/PlanBaseLaunchUITests.swift`에서 두 버튼 모두 조작할 수 있고 영역이 겹치지 않는지 먼저 확인한다. 각 버튼에서 일정 추가 편집기와 제목 입력칸을 확인하고 취소한 뒤 편집기가 닫혔는지 검사한다. 기존의 세로·가로 창 크기, 네 탭, 기록 필터와 활동 요약, 새 메모 버튼 검사도 유지했다. `scripts/verify-stability.py` 기본 iPad 검사에 포함했다.
- `dual26pad/`에서 두 검사 통과(65.84초), `dual27pad/`에서도 두 검사 통과(94.15초). 두 버전 모두 첫 버튼, 취소, 두 번째 버튼, 취소가 각각 한 번씩 실행됐다. 실패·건너뜀·크기 경고 0건이다. 보강한 실행기로 로그 오류 대조 20가지, 용량 검증 누락 대조 7가지를 모두 거부했다(`dual-controls.json`, `dual-volume-controls.json`).

### 접근성 보완 후 재검증

`dual-ready.json`의 입력 487개에 대한 SHA-256은 `68732dac6ebda9948ff57e8fdab578500e78f431a93409aa9093067c92860bf5`다. 첫 통합 실행과 달라진 것은 보드·공통 배너 두 파일, iPad 전체 화면 검사 한 파일, iPhone·iPad 각 한 줄을 추가한 실행 목록이다. `dual-source-proof.json`에서 Release 비교에 쓰인 Swift 패키지와 계측 코드의 동일성을 확인했다.

#### Watch 설치 목록이 뒤늦게 갱신된 경우

- 12월 18일 05시 23분에 시작한 26.5 실행(`.local/stability-u32tf8_k/`)은 **Watch 연동에서 중단돼 실패**했다. 앞선 일곱 묶음의 253개가 통과했고 파일 보호 대조 1개를 건너뛰었다. 알림의 실제 배너와 권한 거부 시 설정 이동도 통과했다. 이 실행은 최종 집계에서 제외했다. 이후 백업 단계에는 진입하지 않았다.
- Watch 앱을 처음 열었을 때 시스템 서비스가 앱 정보를 받지 못했다. 두 번째로 연 시각은 06시 25분 16.973초다. 1ms 뒤 시스템 서비스가 연결을 받고 18.455초와 33.097초에 연동 앱 목록이 아직 일치하지 않는 오류(`ACXErrorDomain` 43)를 기록했다. 첫 화면에 iPhone에서 목록을 받으라는 안내가 나타났고 Watch 프로세스가 살아 있었지만 세션 활성화 응답은 없었다. `PlanBaseWatch-pair.log`와 `watch-failure.png`에 근거가 있다.
- 이전 실행과 달리 두 번째 실행에서는 새 클라이언트 ID를 발급하는 로그가 없어 검사 도구가 설치 지연을 구별하지 못했다. `scripts/tests/test_verify_stability.py`에 이 순서를 재현하자 변경 전 6개 중 1개가 실패했다. `scripts/verify-stability.py`에서 현재 프로세스가 세션 활성화를 요청한 뒤 같은 시스템 서비스가 같은 번들로 연결과 등록 목록 오류를 차례로 남기는 경우만 추가로 구분했다. 활성화 응답이 오거나 프로세스가 종료됐다면 이 조건으로 재실행하지 않는다. 최대 횟수와 전송·복귀 성공 조건은 유지했다.
- 수정 뒤 도구 자체 검사 6개가 모두 통과했다. 잘못된 PID·번들·코드·순서 등 9가지도 새 검사 안에서 걸러졌다. 저장한 로그의 판별 대조 18개, 실제 재시도 경로를 모의한 13개가 모두 일치했다. 세 종류의 등록 지연을 순서대로 거쳐 정상 응답하면 성공하고 4회 내내 등록되지 않거나 앱이 중간에 종료되면 실패한다. 기존의 잘못된 결과 20개와 용량 결과 누락 7개도 계속 차단했다. 근거는 `acx-baseline/before-test.log`, `acx-after.log`, `watch-log-after.json`, `watch-acx-replay.json`, `acx-controls.json`, `acx-volume-controls.json`에 남겼다.
- `acx-ready.json`의 487개 입력은 `dual-ready.json`과 비교해 위 Python 파일 2개만 바뀌었다. 실행기에서는 `watch_install_delay` 함수 밖의 Python 구문 트리가 같다. `acx-source-proof.json`에서 앞선 Release 측정에 사용한 공통 패키지와 측정 코드가 그대로임을 확인했다. 다음 두 통합 검사는 새 기기에서 첫 단계부터 다시 실행했다.

#### 최종 통합 검사 집계

```sh
./scripts/verify-stability.py data apps system backup --runtime 26.5
./scripts/verify-stability.py data apps system backup --runtime 27.2
```

- **26.5**는 `.local/stability-ue0uvk48/`에서 66분 32초 동안 중단 없이 아홉 단계를 완료했다. 총 258개 통과, 실패 0개, 조건부 건너뜀 1개다. 첫 Watch 실행에서 앱 등록 정보 조회가 지연됐다. 원래 프로세스가 살아 있는지 확인하고 다시 열어 첫 목록을 받았다. 재실행과 독립 모드에서 시작 화면을 각각 한 장 보관한 뒤 같은 프로세스에서 정상 화면을 확인했다. 이 기기 쌍에서는 등록 목록 오류 43이 재발하지 않았다. 해당 오류 자체는 실패 시점의 기록을 재생해 검증했다.
- **27.2 최초 실행** `.local/stability-c95_1gwt/`은 07시 34분에 시작해 **iPad에서 실패**했다. 데이터 93개, 앱 내부 64개(조건부 건너뜀 1개), iPhone 56개까지 세 묶음을 완료했다. iPad에서는 17개가 통과하고 `testAdaptiveChecklistResumesAfterHidingSystemKeyboard`가 3분 시간 제한에 걸렸다. Xcode가 실행기를 재시작했지만 해당 실패를 집계에서 놓치지 않았다. 실패한 묶음의 17개 통과를 최종 합계에 더하지 않는다.

##### iPad의 입력 처리와 자동 검사 대기 구분

1. 시스템 키보드의 ‘키보드 가리기’를 누른 뒤 입력칸을 눌러 다시 열었다. ‘작성 중인 항목’을 입력하고 시험용 화면을 좁혔다. 좁은 입력칸에 기존 값이 남았으며 키보드와 ‘완료’ 버튼의 위치 확인도 통과했다. 그러나 폭 전환 직후와 이어 쓰기 직전에 XCTest가 각각 약 60초간 앱의 애니메이션 완료 응답을 기다렸다. 이어 쓴 뒤 세 번째 대기에서 검사 시간이 만료됐다. 화면 크기 경고는 0개였다.
2. 같은 시뮬레이터의 앱 프로세스, Xcode 기록, 검사 녹화를 대조했다. 08시 24분 21.079초, 25분 23.306초, 26분 23.892초에 XCTest의 애니메이션 유휴 상태 확인 요청이 들어왔다. 세 차례 모두 메인 런 루프가 190ms 이내에 유휴 상태를 보고했지만 애니메이션 완료 응답은 돌아오지 않았다. 키보드 표시 완료 알림은 24분 21.573초였다. 26분 23.608~23.688초 사이에 공백을 포함해 여섯 글자를 받았고, 녹화에서 ‘작성 중인 항목 계속 작성’과 ‘자동 저장됨’을 확인했다. 이 실행으로 확인한 것은 자동화의 대기와 실제 입력 처리다. 원래 보고된 iPhone의 응답 시간 초과 종료로 분류하지 않았다.
3. `whole27-idle/idle-timing.json`, `whole27-ipad-case/`의 녹화와 종료 75초·5초 전 화면, `whole27-audit.json`에 근거를 보관했다. 별도 재현을 준비하다 동시에 부팅된 시뮬레이터 세 대와 컴파일로 호스트 부하가 커진 것을 확인했다. 이 시점은 최초 실패 뒤다. 새로 띄운 진단 한 건(`idle-unchanged27`)은 결과가 나오기 전에 중단하고 해당 가상 기기 삭제를 확인했다. 이 진단을 통과 건수에 넣지 않는다.
4. 별도 복사본(`idle-src/`)에서 시험용 폭 변경과 키보드 표시·숨김 알림을 기록하고, 한 번 열 때마다 입력 도중 좁히기와 넓히기를 네 차례씩 반복했다. 487개 입력 중 화면 계측을 붙인 시험용 너비 조절기와 반복 횟수를 늘린 화면 검사 두 파일만 다르다. 메모 편집기, 저장 방식과 포커스 처리는 동일하다. Xcode에서 세 차례 모두 통과했다(105.96초, 77.93초, 75.02초). 실행마다 다른 앱 프로세스에서 애니메이션 유휴 응답을 54개씩, 합계 162/162개 받았다.
5. `idle-control27/metrics.json`, `whole27-idle/control-result.json`과 앱 로그에서 편집 중 전환 24회 모두 키보드가 674.5~860.3ms 후 다시 표시됐고, 입력칸을 누르지 않고 글자를 이어 썼다. ‘완료’ 뒤 전환 6회에서 키보드가 다시 뜬 경우는 없었다. 대조 실행에서도 열을 바꿀 때 키보드가 잠시 사라졌다가 돌아왔다. 이 현상만으로 자동 검사 신호 누락을 설명할 수 없다. 앱이 멈추거나 편집 내용을 잃었다는 근거가 없어 제품 동작을 바꾸거나 애니메이션을 끄지 않았다. XCTest 내부에서 응답이 누락된 이유와 간헐적 대기 재발 가능성은 확정하지 못했다. 3분 제한과 입력·키보드·너비·저장 내용의 검사를 모두 유지했다.
6. 새 iPad에서 같은 두 검사를 다시 실행했다. 입력 중 열을 바꾸는 검사는 38.161초, 시스템 키보드를 숨기고 다시 연 뒤 열을 바꾸는 검사는 43.522초에 통과했다. 각 프로세스에서 글자 입력이 공백을 포함해 17회씩 기록됐고 애니메이션 완료 요청과 응답은 각각 27/27개, 31/31개로 일치했다(`whole27-idle/pad27clean-timing.json`). 로그에 완료 응답을 받지 못했다는 문구도 없었다.
7. 마지막으로 저장소 소스를 다시 빌드하고 별도 27.2 iPad에서 두 검사를 순서대로 3회 반복했다. **6개 모두 통과**했다. 기존 검사 42.494·37.581·38.103초, 키보드를 직접 숨기는 검사 46.054·44.609·44.283초였다. 서로 다른 앱 프로세스 6개가 각각 글자 17개를 입력받았다. 애니메이션 확인 요청 171개에 모두 응답했으며 검사 시간 초과·크기 경고는 0건이었다. `idle-final27/`의 Xcode 결과와 이벤트 시각, `repeat-confirmation.json`에 근거가 있다. 이 반복 횟수는 아래의 최종 통과 수에 더하지 않았다.

##### 두 버전의 최종 결과

중단 시점에 따라 다음 두 명령으로 27.2의 남은 묶음과 실패한 묶음을 각각 실행했다.

```sh
./scripts/verify-stability.py small desktop system backup --runtime 27.2
./scripts/verify-stability.py ipad --runtime 27.2
```

- `.local/stability-vourre_e/`에서 SE·Mac·권한 허용 및 거부·Watch·백업의 다섯 묶음을 통과했다(24분 7초). 별도 실행 중이던 앞선 iPad 검사와 일부 시간이 겹친다.
- `.local/stability-2no_j4aq/`에서 iPad 18개를 새 시뮬레이터로 단독 재실행해 전부 통과했다(기기 준비와 빌드를 포함해 15분 5초). 시간 초과 검사도 원래 목록과 같은 순서다.
- 27.2의 집계는 첫 실행(`.local/stability-c95_1gwt/`)에서 완료한 세 묶음 213개와 위의 27개, iPad 재검사 18개를 합한 값이다. 첫 실행부터 마지막 재검사까지 약 92분 34초가 걸렸다. 첫 시도의 실패는 위에 기록했다. 산출물 4곳의 실행 전후에 소스 487개의 SHA-256이 모두 일치했다.
- 두 OS에서 각각 259개의 검사 이름·결과와 매개변수별 세부 사례 74개(iOS 66개, Mac 8개)를 비교했다. Xcode 결과 트리와 SwiftPM 원본 로그가 모두 일치했다. 최종 집계에서 258개씩 통과, 실패는 각각 0개다. 두 열의 Mac 검사는 같은 Mac에서 반복했다. 세부 사례, Watch의 별도 검사, 아래의 교차 복원 횟수를 합계에 더하지 않았다.

| 검사 묶음 | 26.5 통과 | 27.2 통과 | 각 실행의 건너뜀 |
|---|---:|---:|---:|
| 데이터·저장·로그 | 93 | 93 | 0 |
| iOS 앱 내부 | 64 | 64 | 1 |
| iPhone 14 Pro 화면 | 56 | 56 | 0 |
| iPad A16 화면 | 18 | 18 | 0 |
| iPhone SE 3세대 화면 | 10 | 10 | 0 |
| macOS 화면·앱 진입 | 10 | 10 | 0 |
| 시스템 알림 허용 | 1 | 1 | 0 |
| 시스템 알림 거부 | 1 | 1 | 0 |
| Mac에서 파일 준비 | 2 | 2 | 0 |
| iOS 대용량 복원 및 교환 | 2 | 2 | 0 |
| Mac에서 반대편 파일 복원 | 1 | 1 | 0 |
| 합계 | 258 | 258 | 1 |

**파일 보호와 민감 정보**

- 두 OS 모두 앱 내부의 `testExportedFilesUseCompleteProtectionWhenStorageReportsIt`만 건너뛰었다. 독립적으로 만든 대조 파일에도 iOS 보호 등급이 보고되지 않았다. 이 결과로 기기 잠금 중 파일 접근이 차단된다고 판단할 수 없다.
- 합성 비밀번호 네 종류를 26.5의 로그·JSON 29개, 27.2의 37개에서 확인했다. 원문 일치는 0건이다. iPhone의 비밀번호 입력 기록은 각 4회 모두 가려졌다. 동기화와 진단용 확인 신호는 배포 구성의 실시간·저장 로그에 있었고 주입한 민감 문구는 없었다. 검사한 문자열과 파일 범위에 한정한 결과다.

**화면과 연동**

- 최종 집계에 반영한 각 OS의 XCTest 출력과 앱 런타임 로그 8개에서 화면 크기 경고는 0건이다. 애니메이션 완료 응답 누락 메시지도 최종 반영한 화면 검사와 알림 검사에서 0건이다. 시간 초과가 발생한 최초 27.2 iPad 묶음의 해당 메시지 2건은 별도로 보존했다.
- 27.2의 앱 내부 검사에서 `UIKBRenderingLog` 3,985건이 나왔다. 다섯 가지 메시지 모두 UIKit만 사용하는 대조 앱의 1,095건에서도 발생했다. 26.5는 둘 다 0건이다. 최종 iPad 화면 검사에서 원격 접근성 계층 조회 관련 메시지는 26.5에서 490건, 27.2에서 484건이었다. 두 경우 모두 해당 시점의 프로세스가 시스템의 `com.apple.DragUI.druid`임을 확인했다. 검사 앱 빌드 4회에 각각 한 번씩 나타난 경고는 UI 검사 타깃의 AppIntents 메타데이터 추출 생략이다.
- iPhone과 Watch 사이에서 연결을 한 번 차단했다. 연결 전·차단·재연결·재실행 때 대기 건수는 각각 0→1→0→0이었다. 두 OS 모두 오프라인 명령 ID와 일치하는 승인 1개, iPhone 보드와 Watch 위젯에서 작업 각 1개, 재실행 후에도 같은 목록을 확인했다. 네 장면의 화면 판독을 검증했다. 27.2 Watch SE 3세대는 설치 직후 오류 7018 한 번에서 종료되지 않았고, 독립 모드 전환 직후 시작 화면 한 장을 보존한 뒤 정상 표시를 확인했다. 26.5는 위의 SE 2세대 결과를 사용했다.
- 접근성 추가 조사에서는 두 OS 각각 오래된 완료 링크 1개, 관련 iPhone 화면 9개, iPad 일정 2개를 별도로 통과했다(`additional-mobile-final.json`). 이번 작업 전 기간에 `PlanBaseLaunchUITests.swift`의 메서드 187개 중 152개에서 통과 기록을 확인했다(`ui-inventory.json`). 이 값은 중간 소스에서의 검사도 포함한다. 최종 집계에 이들을 합산하지 않았다. 홈 화면 위젯 갤러리·일부 Live Activity, 테마·저장한 작업·템플릿 등 35개 화면 검사는 통과 기록이 없어 검증 범위에 포함하지 않는다.

**대용량 자료와 암호화 교환**

두 버전에서 36장 207,623,016바이트는 한 부분, 37장 213,390,322바이트는 두 부분으로 내보냈다. 초과량은 3,675,122바이트다. 200MiB 직전 1바이트·정확한 경계·초과 1바이트에서 각각 1·1·2부분을 확인했다. 새 저장소 복원과 반복 병합에서 37/37개 원본의 SHA-256·연결·순서가 일치했다. 사진 제외 병합과 이전 형식도 통과했다. Mac과 iPhone 간에는 단일·분할 × 일반·암호화 × 양방향으로 각 버전에서 8가지가 통과했다.

아래 수치는 iPhone 14 Pro 시뮬레이터에서 한 번씩 측정했다. 앞의 두 수치 열은 내보내기·첫 복원·반복 병합 순이다. 마지막 두 열은 Mac에서 만든 암호화 분할본을 iPhone에서 읽은 값이다. 프로세스 최고 RSS에는 파일 매핑 등이 포함된다. 복원 중 메모리 증가량은 해당 구간의 표본 최고치에서 시작 값을 뺀 값이다. 실기기에서 메모리가 부족할 때의 종료 여부는 별도로 확인해야 한다.

| iOS | 37장 처리 시간(초) | 최장 응답 간격(ms) | 첫 복원 때 관측한 최고 RSS(MiB) | 암호화 37장 복원(초) | 암호화 복원 중 메모리 증가(MiB) |
|---|---:|---:|---:|---:|---:|
| 26.5 | 0.467 · 0.386 · 0.411 | 30.13 · 86.81 · 30.19 | 395.44 | 0.746 | 6.22 |
| 27.2 | 0.468 · 0.390 · 0.408 | 30.16 · 103.14 · 30.17 | 428.83 | 0.688 | 11.03 |

검증 근거는 `final-matrix.json`, `compare-cases.log`, `joined-metrics.json`, `joined-observations.json`, `uikit-control/comparison.json`, 실행별 `-audit.json`·`-xcresult-tree.json`·`-private.json`, `whole26-volume.json`, `tail27-volume.json`이다. 작업 Mac에서 아래처럼 기존 증거를 다시 대조할 수 있다. 다른 Mac에서 새로 실행할 때는 [검사 절차](../../STABILITY_CHECKS.md)를 사용한다.

```sh
export S="$PWD/.local/planbase-stability-riTIRX"
python3 "$S/joined-matrix.py" whole26 whole27+pad27clean+tail27
python3 "$S/joined-results.py" whole26 whole27+pad27clean+tail27
python3 "$S/check-joined-logs.py"
python3 "$S/verify-complete.py" whole26
python3 "$S/verify-joined.py"
```

### 변경 파일 목록

커밋 전 작업 트리 기준으로 기존 파일 105개를 수정하고 33개를 새로 만들었다. 아래 번호는 맨 위의 01~09에 대응하며 한 파일이 여러 작업과 연관될 수 있다. 사용자가 작성한 목표 문서는 집계에서 제외했다.

<details>
<summary>138개 파일과 관련 작업 번호 보기</summary>

| 구분 | 파일 | 관련 작업 |
|---|---|---|
| 수정 | `PlanBase.xcodeproj/project.pbxproj` | 07 · 08 |
| 수정 | `README.md` | 문서 |
| 수정 | `desktop/App/AppRootView.swift` | 02 · 06 · 08 |
| 수정 | `desktop/App/Features/Archive/ArchiveView.swift` | 01 · 03 · 05 |
| 수정 | `desktop/App/Features/Calendar/CalendarView.swift` | 04 |
| 수정 | `desktop/App/Features/Calendar/DesktopCalendarDayInspector.swift` | 04 |
| 수정 | `desktop/App/Features/Calendar/DesktopEventEditorSheets.swift` | 04 |
| 수정 | `desktop/App/Features/Memo/MemoView.swift` | 01 · 09 |
| 수정 | `desktop/App/PlanBaseDesktopApp.swift` | 06 · 08 |
| 수정 | `desktop/App/Services/BackupService.swift` | 03 · 05 |
| 수정 | `docs/ARCHITECTURE.md` | 문서 |
| 수정 | `docs/CLOUDKIT_SYNC.md` | 문서 |
| 수정 | `docs/README.md` | 문서 |
| 신규 | `docs/STABILITY_CHECKS.md` | 문서 |
| 수정 | `docs/WATCHOS.md` | 문서 |
| 신규 | `docs/plans/active/PLANBASE_P0_P3_RESULTS.md` | 문서 |
| 수정 | `mobile/App/Features/Archive/MobileArchiveView.swift` | 01 · 03 · 05 · 09 |
| 수정 | `mobile/App/Features/Archive/MobileReviewDiscoveryView.swift` | 09 |
| 수정 | `mobile/App/Features/Board/MobileBoardComponents.swift` | 09 |
| 수정 | `mobile/App/Features/Board/MobileBoardHeaderControls.swift` | 09 |
| 수정 | `mobile/App/Features/Board/MobileBoardTaskList.swift` | 07 · 08 |
| 수정 | `mobile/App/Features/Board/MobileBoardView.swift` | 07 · 08 · 09 |
| 수정 | `mobile/App/Features/Board/MobileTaskDetailSheet.swift` | 07 · 09 |
| 수정 | `mobile/App/Features/Calendar/MobileCalendarDaySheet.swift` | 04 |
| 수정 | `mobile/App/Features/Calendar/MobileEventEditorSheet.swift` | 04 · 09 |
| 수정 | `mobile/App/Features/Memo/MobileMemoView.swift` | 01 · 02 · 09 |
| 수정 | `mobile/App/Features/Review/MobileReviewComposerSheet.swift` | 09 |
| 수정 | `mobile/App/Infrastructure/MobileBackupService.swift` | 03 · 05 |
| 수정 | `mobile/App/Infrastructure/MobileUIComponents.swift` | 07 · 08 · 09 |
| 수정 | `mobile/App/Infrastructure/PlanBaseTaskIntentRuntime.swift` | 06 |
| 신규 | `mobile/App/Infrastructure/ReminderStatusView.swift` | 07 |
| 수정 | `mobile/App/Infrastructure/TaskLiveActivityCoordinator.swift` | 06 |
| 수정 | `mobile/App/Infrastructure/TaskNotificationScheduler.swift` | 06 · 07 |
| 수정 | `mobile/App/Infrastructure/WatchCompanionBridge.swift` | 06 · 08 |
| 수정 | `mobile/App/MobileAppRootView.swift` | 02 · 06 · 07 · 08 |
| 수정 | `mobile/App/PlanBaseMobileApp.swift` | 02 · 06 · 07 · 08 |
| 수정 | `mobile/Tests/MobileBackupServiceTests.swift` | 03 · 05 |
| 수정 | `mobile/Tests/PlanBaseLaunchUITests.swift` | 01 · 02 · 03 · 04 · 05 · 07 · 08 · 09 |
| 수정 | `mobile/Tests/PlanBaseWidgetSnapshotIntegrationTests.swift` | 02 · 08 |
| 수정 | `mobile/Tests/TaskNotificationSchedulerTests.swift` | 07 |
| 신규 | `scripts/benchmarks/BackupExchange.swift` | 05 · 08 |
| 신규 | `scripts/benchmarks/BackupVolume.swift` | 03 · 08 |
| 신규 | `scripts/benchmarks/BenchmarkPNG.swift` | 03 · 05 · 08 |
| 신규 | `scripts/benchmarks/DesktopSmoke.swift` | 04 · 08 |
| 신규 | `scripts/benchmarks/ImportOverlap.swift` | 02 · 08 |
| 신규 | `scripts/benchmarks/ImportResponsiveness.swift` | 02 · 08 |
| 신규 | `scripts/benchmarks/WatchScreens.swift` | 08 |
| 수정 | `scripts/run-cloudkit-convergence.sh` | 06 |
| 신규 | `scripts/tests/test_verify_stability.py` | 08 |
| 수정 | `scripts/verify-platform-builds.sh` | 08 |
| 신규 | `scripts/verify-stability.py` | 08 |
| 수정 | `shared/Core/Components/ActivityHeatmapThemeEditor.swift` | 09 |
| 신규 | `shared/Core/Components/BackupExportOptionsView.swift` | 03 · 05 · 09 |
| 신규 | `shared/Core/Components/CalendarEventConflictView.swift` | 04 |
| 신규 | `shared/Core/Components/KeyboardActions.swift` | 09 |
| 신규 | `shared/Core/Components/RelatedDataRecoveryView.swift` | 01 |
| 수정 | `shared/Core/Components/ReviewDiscoveryViews.swift` | 09 |
| 수정 | `shared/Core/Components/SavedTaskEditorSheet.swift` | 09 |
| 수정 | `shared/Core/Components/TemplateLibraryView.swift` | 09 |
| 수정 | `shared/Core/Components/TemplateRoutineEditor.swift` | 09 |
| 수정 | `shared/Core/Components/VisibleDataRefresh.swift` | 08 |
| 수정 | `shared/Core/Persistence/PlanBaseContainerFactory.swift` | 06 |
| 수정 | `shared/Core/Services/ArchiveQuerySession.swift` | 02 · 08 |
| 신규 | `shared/Core/Services/BackupArchive.swift` | 03 · 05 |
| 수정 | `shared/Core/Services/BackupCodec.swift` | 01 · 03 |
| 수정 | `shared/Core/Services/BackupPackageCodec.swift` | 01 · 03 · 05 |
| 수정 | `shared/Core/Services/BackupPackageMerge.swift` | 03 |
| 수정 | `shared/Core/Services/BackupPackageMergeValidation.swift` | 03 |
| 수정 | `shared/Core/Services/BackupPackageModels.swift` | 01 · 03 |
| 수정 | `shared/Core/Services/BackupPackageParentLookup.swift` | 03 |
| 수정 | `shared/Core/Services/BackupPackageRecordMerge+TaskAndReview.swift` | 03 |
| 수정 | `shared/Core/Services/BackupPackageRecordMerge.swift` | 03 |
| 신규 | `shared/Core/Services/BackupPhotoStorage.swift` | 03 · 05 |
| 신규 | `shared/Core/Services/BackupProtection.swift` | 05 |
| 신규 | `shared/Core/Services/BackupTransferService.swift` | 03 · 05 |
| 수정 | `shared/Core/Services/BoundedQueryService+Archive.swift` | 02 |
| 신규 | `shared/Core/Services/CalendarEventEditing.swift` | 04 |
| 수정 | `shared/Core/Services/CalendarEventRules.swift` | 04 |
| 수정 | `shared/Core/Services/CloudKitActivityConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitChecklistConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitConflictConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitErrorDescription.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitFocusConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitImportReconciliationCoordinator.swift` | 02 |
| 수정 | `shared/Core/Services/CloudKitMediaConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitProgressConvergenceProbe.swift` | 06 |
| 수정 | `shared/Core/Services/CloudKitSyncService.swift` | 06 |
| 수정 | `shared/Core/Services/DailyActivityQueryService.swift` | 02 |
| 수정 | `shared/Core/Services/DataIntegrityReconciliation.swift` | 01 · 02 · 03 |
| 수정 | `shared/Core/Services/DataIntegrityService.swift` | 01 · 02 · 03 |
| 수정 | `shared/Core/Services/DiaryAttachmentService.swift` | 01 · 02 · 03 |
| 수정 | `shared/Core/Services/FocusSessionService.swift` | 05 |
| 신규 | `shared/Core/Services/ImportReconciliationWorker.swift` | 02 |
| 수정 | `shared/Core/Services/MemoContentService.swift` | 01 |
| 수정 | `shared/Core/Services/MemoEditorSession.swift` | 01 · 09 |
| 수정 | `shared/Core/Services/PersistenceCommandService.swift` | 01 · 02 |
| 신규 | `shared/Core/Services/RelatedDataRecovery.swift` | 01 |
| 수정 | `shared/Core/Services/ResponsivenessPreviewFixtures.swift` | 08 |
| 수정 | `shared/Core/Services/SeedService.swift` | 08 |
| 수정 | `shared/Core/Services/TaskActivityBackfillService.swift` | 02 |
| 수정 | `shared/Core/Services/TaskActivityImportCoordinator.swift` | 02 |
| 수정 | `shared/Core/Services/TaskChecklistService.swift` | 01 |
| 수정 | `shared/Core/Services/TaskEditingService.swift` | 01 |
| 수정 | `shared/Core/Services/WatchCompanionModels.swift` | 08 |
| 수정 | `shared/Core/Services/WatchCompanionService.swift` | 08 |
| 수정 | `shared/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json` | 08 |
| 신규 | `shared/Tests/BackupProtectionTests.swift` | 05 |
| 신규 | `shared/Tests/BackupTransferTests.swift` | 03 |
| 신규 | `shared/Tests/CalendarEventEditingTests.swift` | 04 |
| 수정 | `shared/Tests/CloudKitConfigurationTests.swift` | 06 |
| 신규 | `shared/Tests/CloudKitLogPrivacyTests.swift` | 06 |
| 수정 | `shared/Tests/DailyActivityTests.swift` | 02 |
| 수정 | `shared/Tests/DataIntegrityTests.swift` | 01 |
| 신규 | `shared/Tests/DeferredRelationshipTests.swift` | 01 |
| 수정 | `shared/Tests/GoalArchiveCacheValidityTests.swift` | 02 · 08 |
| 수정 | `shared/Tests/GoalAttachmentSingleInspectionTests.swift` | 02 |
| 수정 | `shared/Tests/GoalBackfillPendingRegressionTests.swift` | 02 · 08 |
| 수정 | `shared/Tests/GoalCalendarPerformanceTests.swift` | 04 |
| 수정 | `shared/Tests/GoalMemoCooperativeQueryTests.swift` | 08 |
| 수정 | `shared/Tests/GoalMemoDrawingPerformanceTests.swift` | 08 · 09 |
| 신규 | `shared/Tests/ImportWorkerTests.swift` | 02 |
| 수정 | `shared/Tests/MemoTests.swift` | 01 · 09 |
| 수정 | `shared/Tests/PlanBaseBootstrapTests.swift` | 01 |
| 수정 | `shared/Tests/ResponsivenessPerformanceTests.swift` | 08 |
| 수정 | `shared/Tests/SchemaMigrationTests.swift` | 08 |
| 수정 | `shared/Tests/TaskChecklistTests.swift` | 01 |
| 수정 | `shared/Tests/WatchCompanionTests.swift` | 08 |
| 수정 | `shared/WidgetSupport/CalendarWidgetSnapshotPublisher.swift` | 02 · 06 |
| 수정 | `watch/App/PlanBaseWatchApp.swift` | 06 · 08 |
| 수정 | `watch/App/WatchCompanionController.swift` | 08 |
| 수정 | `watch/App/WatchFocusView.swift` | 06 |
| 수정 | `watch/App/WatchRootView.swift` | 06 · 08 |
| 수정 | `watch/App/WatchTodayView.swift` | 06 · 08 |
| 신규 | `watch/Resources/Assets.xcassets/AccentColor.colorset/Contents.json` | 08 |
| 신규 | `watch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png` | 08 |
| 신규 | `watch/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json` | 08 |
| 신규 | `watch/Resources/Assets.xcassets/Contents.json` | 08 |

</details>

## 교체 빌드 준비

### 변경 요약

동기화 순서가 바뀌어도 회고 사진과 두 종류의 체크리스트, 일정 연결을 유지한다. 숨겨진 기록은 검토 후 선택한 항목만 복구한다. 가져오기 후 정리 작업을 분리하고 입력 중 중복 갱신을 줄였다. 사진 원본이 200MiB를 넘으면 백업 파일 안에서 나눠 담고, 사진 제외와 비밀번호 보호를 선택할 수 있다. 일정 편집 충돌 시 초안을 보존한다. 동기화 진단에서 개인 정보를 줄이고, 알림 예약 실패와 이전 알림 잔존을 안내한다. Watch 연동 중 응답 처리와 메모·템플릿의 키보드 조작도 수정했다. 큰 글씨로 메모를 열 때 첫 조회에서 오류가 나면 화면이 멈추던 조건을 없앴다. iPhone·iPad에서는 백업 창을 닫은 뒤 처리 중으로 남거나 복원 안내가 사라지는 문제와 체크리스트를 누를 때 카드가 밀리는 문제를 수정했다. 상태를 바꾼 뒤 카드 강조 표시가 끝나는 순간에도 작업 삭제 메뉴가 응답한다. 유효하지 않은 완료 링크의 실패 안내에도 화면 읽기용 오류 구분을 추가했다. 자동 저장 도중 이전 필기로 전환할 수 있고 작은 화면에서도 필기 내용을 볼 수 있다. iPad 창을 좁히고 넓힐 때 읽던 보드 카드의 위치와 기록 목록·검색 조건을 유지하도록 개선했다.

### 한국어 TestFlight 문안 초안 · iPhone, iPad, Apple Watch

> 여러 기기에서 기록을 동기화할 때 사진·체크리스트와 일정 연결이 누락될 수 있던 문제를 고쳤습니다. ‘기록’ 탭의 ‘기록 및 백업 메뉴’에서 ‘숨겨진 기록 복구’를 열면 복구 가능한 항목을 먼저 확인할 수 있습니다. 복구하면 다른 기기에도 반영되니 선택하기 전에 내용을 확인해 주세요.
>
> 기록이 많을 때 동기화 후 입력이 늦어지는 현상을 줄였습니다. 보드에서 작업 상태를 바꾼 뒤 ‘작업 삭제’를 눌러도 가끔 확인창이 뜨지 않던 문제를 고쳤습니다. 이미 바뀐 작업을 예전 링크에서 완료할 수 없을 때 화면 읽기 기능으로 오류를 구별할 수 있습니다. 큰 글씨로 메모를 열 때 첫 조회가 실패하면 화면이 멈추던 문제도 고쳤습니다. 작업을 입력하다가 다른 앱으로 이동한 뒤 돌아와 초안이 유지되는지, 메모를 작성할 때 큰 글씨에서도 키보드를 닫고 다시 열 수 있는지 확인해 주세요. 글을 고친 직후 ‘이전 필기’를 눌러도 필기가 보이는지 살펴봐 주세요.
>
> iPad에서는 다른 앱과 나란히 썼다가 창을 다시 넓혀 보세요. 읽던 작업이 화면 안에 남는지, 기록 탭의 검색어와 선택한 날짜가 함께 보이는지 확인해 주세요.
>
> 백업에 많은 사진을 담을 수 있고 ‘사진 제외’와 ‘비밀번호로 보호’를 선택할 수 있습니다. 비밀번호를 잊으면 복구할 수 없습니다. 암호화하거나 사진을 나눠 담은 백업은 지원 버전에서 파일 전체를 가져와야 합니다. 파일 선택을 취소한 뒤 다시 시작할 수 있는지, 암호화 백업의 비밀번호를 잘못 입력해도 같은 파일로 다시 시도할 수 있는지 확인해 주세요.
>
> 두 기기에서 같은 일정을 수정할 때의 충돌 안내, 작업 알림을 예약할 수 없을 때 ‘다시 시도’, Apple Watch에서 바꾼 상태가 연결 복구 후 한 번만 반영되는지도 확인해 주세요. 문제가 생기면 기종과 OS 버전, 발생 시각, 직전 동작을 알려 주세요. 백업 파일이나 비밀번호는 보내지 마세요.

### 한국어 TestFlight 문안 초안 · Mac

> 동기화 중 회고 사진·체크리스트와 일정 연결을 보존하도록 개선했습니다. ‘기록’의 ‘기록 및 백업 메뉴’에서 ‘숨겨진 기록 복구’를 열어 후보와 제외 사유를 확인할 수 있습니다. 선택한 복구 결과는 동기화를 사용하는 다른 기기에도 반영됩니다.
>
> iPhone과 Mac에서 같은 일정을 연 뒤 한쪽에서 날짜를 바꾸고, 다른 쪽에서 이름을 바꿔 두 변경이 모두 남는지 확인해 주세요. 같은 내용을 서로 다르게 편집했다면 최신 내용을 비교하거나 초안을 별도 일정으로 저장할 수 있습니다.
>
> 사진이 많은 백업을 지원하며 사진 제외와 비밀번호 보호도 선택할 수 있습니다. 암호화하거나 사진을 나눠 담은 백업은 지원 버전에서 파일 전체를 가져와야 합니다. 비밀번호를 잊으면 복구할 수 없습니다. 오류를 제보할 때는 발생 시각과 직전 동작을 알려 주시고 개인 기록, 백업 파일, 비밀번호는 보내지 마세요.

### 교체 전 확인할 사항

| 순서 | 확인 환경 | 판단할 내용 |
|---|---|---|
| 1 | 별도 iPhone 14 Pro 시험기 | 빌드 102·103에서 관측한 응답 시간 초과 종료가 재발하는지 확인한다. 한글 입력 중 가져오기, 화면 잠금·해제, 복귀와 날짜 변경, 저전력과 메모리 압박을 함께 시험하고 기기 종료 보고서를 대조한다. 최대 글씨로 메모 첫 조회가 실패했을 때의 응답·메모리와 재시도도 별도로 확인한다. 오래된 완료 링크의 실패와 다음 성공을 VoiceOver로 구분해 듣는지도 확인한다. |
| 2 | 격리한 개발용 CloudKit 계정과 시험 데이터 | 하위 자료 지연, 실제 삭제·중복, 기기별 미수신 상태에서 일정 동시 편집 후 수렴을 확인한다. 수동 복구를 승인할 때 다른 시험 기기에도 선택한 항목만 반영돼야 한다. 삭제된 일정 연결은 추정해 만들지 않는다. |
| 3 | 시험용 iPhone·Mac과 파일 제공자 | 잠금 중 iOS 파일 보호, 실제 저장 공간 부족·파일 선택 취소·기존 파일 대치, 대용량 복원 중 최대 메모리와 기존 사진·기록의 보존을 확인한다. Mac 창에서 일정 충돌과 복제, 파일 패널도 직접 확인한다. |
| 4 | 시험용 iPhone과 실제 Watch | 알림 권한 변경·시간대 이동 후 예약 상태를 확인한다. watchOS 10 연동 기기에서 연결 해제·재페어링·백그라운드 전송 후 한 번만 적용되는지, 11 이상 독립 모드에서 개발용 동기화를 확인한다. |
| 5 | 다음 제출 준비 | 백업 암호화가 추가됐다. iOS·Mac의 기존 `ITSAppUsesNonExemptEncryption=false` 값은 유지했다. 실제 제공 기능과 배포 지역을 기준으로 [Apple의 수출 규정 준수 안내](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/)에 따라 다시 판단하고 제출 전 필요한 답변과 문서를 준비한다. |
| 6 | 별도 요청 이후 | 미추적 파일과 타깃 등록을 포함한 소스 목록을 확인한다. 후속 빌드 번호를 정하고 서명·아카이브·설치·번들 검증을 마친 뒤 TestFlight와 심사 교체를 별도 진행한다. |

이 작업에서 소스 버전은 1.0 (105)로 유지했다. 사용자가 지정한 수동 출시 대기 대상 1.0 (102)에 대해 App Store Connect 조회·교체·심사 변경·공개 출시를 실행하지 않았다. 새 빌드 번호를 예약하거나 TestFlight 문안을 등록하지 않았다. Git 스테이징·커밋·푸시도 실행하지 않았다.
