# PlanBase 안정성 회귀 검사

[항목별 검증 기록](plans/active/PLANBASE_P0_P3_RESULTS.md)과 함께 사용한다. 저장소 최상위에서 한 번에 한 명령을 실행한다. Apple Silicon Mac, Xcode와 해당 iOS·watchOS 시뮬레이터 런타임, Python 3.9 이상이 필요하다. 사용 가능한 런타임은 `xcrun simctl list runtimes`로 확인한다.

## 1. 기본 검사

```sh
git diff --check
./scripts/verify-platform-builds.sh
```

실행 도구 자체의 검사를 먼저 수행한다. 이 부분만 따로 실행하려면 `python3 -B scripts/tests/test_verify_stability.py`를 사용한다. 시뮬레이터 없이도 시간 초과, 검사 누락, 완료 중복과 Watch 등록 오류를 판별하는지 확인한다.

이어서 SwiftPM 공통 테스트와 iOS·macOS·watchOS 빌드를 Debug와 Release에서 실행한다. iOS 안에 들어간 Watch 앱과 별도 Watch scheme, 각 위젯 실행 파일·번들 ID, 개인정보 보호 매니페스트를 확인한다. 실제 기기 서명과 배포는 실행하지 않는다. Swift Testing의 전체 개수에는 조건부 건너뜀도 들어갈 수 있어 로그의 통과·건너뜀·실패를 따로 확인한다.

Mac은 범용 빌드 대상을 지정한다. 앱의 각 아키텍처를 위젯도 포함하는지 확인하고 결과를 출력한다. 실제 Intel 기기 실행 검사는 포함하지 않는다.

## 2. 격리된 앱과 데이터

```sh
./scripts/verify-stability.py data --runtime 26.5
./scripts/verify-stability.py data --runtime 27.2
./scripts/verify-stability.py apps
./scripts/verify-stability.py system
```

`--runtime` 기본값은 27.2이다. 각 명령은 `.local/stability-<임의값>/`에 결과를 남긴다. 마지막 `summary.json`의 `passed`와 `completed`, 건너뛴 검사, 원본 로그와 해당 `.xcresult`를 함께 읽는다. 새로 만든 기기만 사용하고 종료 시 정리한다. 예외로 프로세스가 강제 종료되면 `simulators.json`의 UUID와 기기 이름을 대조한다. 개인 기기나 기존 시뮬레이터를 초기화하지 않는다.

검사가 중단되면 해당 실행의 실패 기록을 그대로 보관한다. `completed`에 있는 묶음만 완료로 보고, 중단된 묶음은 첫 검사부터 다시 실행한다. 예를 들어 26.5에서 `data apps system backup`을 실행하다가 iPad가 멈췄다면 아래처럼 확인한다. `RESULT`는 명령이 출력한 해당 실행의 결과 경로다.

```sh
cat "$RESULT/summary.json"
xcrun xcresulttool get test-results summary --path "$RESULT/ipad.xcresult"
./scripts/verify-stability.py ipad small desktop system backup --runtime 26.5
```

시작 전후의 소스와 Xcode·런타임이 같고 `data`, `hosted`, `iphone`의 완료·로그 검사가 모두 확인됐을 때만 앞선 세 묶음과 재실행한 여섯 묶음을 합쳐 집계한다. 시간 초과 직후 실행기가 다시 시작하면서 표시한 0건 요약으로 실패 기록을 무시하지 않는다. 앱이나 검사 코드가 바뀌었다면 영향받은 검사도 다시 실행한다.

화면 크기 오류는 XCTest에 표시된 경고(`invalidFrames`)와 앱 로그에 발생한 이벤트(`runtimeFrameEvents`)를 분리해 확인한다. 동일한 사건이 양쪽에 잡히거나 경고 여러 건이 하나로 표시될 수 있어 두 값을 합산하지 않는다. `*-runtime.json`에 실제 이벤트 시각과 호출 기록을 보관한다.

| 명령 인수 | 내용 |
|---|---|
| `data` | iPhone 14 Pro Release에서 실제 가져오기 후처리의 6개 도착 조건·기록 복구, 별도 저장 작업과 취소, 하루 활동 조회 도중 변경·삭제, 백업 변조·오류, 일정 충돌, 로그, Watch 명령·책갈피·분류·이전 집중 기록을 검사한다. 비공개 함수 검사를 위해 테스트 가능 빌드를 사용한다. 격리 기기의 실시간·저장 로그에 예상 코드와 결과 표식이 모두 있어야 하며, 합성 민감 문구가 나오면 실패한다. |
| `apps` | 아래의 `hosted iphone ipad small desktop`을 차례로 실행한다. 각각 단독 실행도 가능하다. |
| `hosted` | iOS Debug 실제 앱 내부의 알림·백업·이전 집중 명령 차단·입력·위젯·Live Activity 검사 전체. 시뮬레이터 저장소가 파일 보호 속성을 제공하지 않으면 해당 검사만 사유와 함께 건너뛴다. |
| `iphone` | iPhone 14 Pro에서 복구, 이미지, 체크리스트, 입력 중 동기화·복귀, 일정 수정·충돌, 파일 선택·비밀번호, 알림 재시도와 이전 집중 기록 보존, 탭·메모 저장·재실행을 확인한다. 하루 활동 검색과 조회 실패 후 재시도, 회고·활동 전환 시 검색어와 읽던 위치 복원, 최대 글씨에서 회전 후 회고 메뉴 조작과 검색 중 이어 쓰기도 검사한다. 저장 실패·이전 필기, 책갈피 등록·해제·재등록, 분류 생성·일괄 변경, 원본 연결과 저장 실패 재시도, 작업 묶음·이모지 편집도 포함한다. |
| `ipad` | iPad A16의 보드·일정·메모·회고·저장한 작업 화면 회전과 분류·검색 유지, 회고 검색어와 읽던 위치 복원을 확인한다. 키보드를 유지한 메모 한 열·두 열 전환은 시험용 너비 조절기를 쓴다. 실제 창 배치 검사는 별도의 iPad에서 창 모서리를 끌어 폭을 줄인 뒤 설정 앱과 나란히 배치한다. 책갈피 상태와 작성 중인 보드·일정·메모 내용이 유지되는지 확인한다. |
| `small` | iPhone SE 3세대에서 작은 화면·큰 글씨·메모 전환을 확인한다. 두 iPhone 기종에서 최대 접근성 글씨로 글 메모 키보드를 두 번 열고 닫으며 버튼 위치와 44pt 이상의 높이, 저장·재열기를 검사한다. |
| `desktop` | macOS에서 실제 칸반 카드·상세·보관함, 분류된 작업 묶음의 보드·달력 목록, 일정 편집기, 충돌·내보내기·복구 화면을 AppKit으로 배치하고 별도 컨텍스트 수정과 복제를 확인한다. 실제 파일 패널이나 사용자 앱은 열지 않는다. |
| `system` | 아래의 `delivery watch`를 차례로 실행한다. 두 항목도 단독으로 실행할 수 있다. |
| `delivery` | 새 iPhone 2대에서 각각 알림 권한을 허용·거부한다. 최초 시스템 준비를 확인한 뒤 테스트용 짧은 알림의 제목·본문과 설정 이동을 검사한다. |
| `watch` | 새 iPhone과 Watch SE를 페어링하고 연동 모드를 강제한다. 첫 목록 수신, 오프라인 대기열, 재실행 후 전경 메시지 전송을 확인한다. 작업 추가와 책갈피 저장·해제·재등록 각각의 수신 확인은 한 번씩 남아야 한다. 작업 ID·상태·수정 시각, 원본과 항목 ID, 위젯 건수와 독립 모드도 확인한다. Mac의 Vision으로 시험 화면만 판독한다. |

새로 설치한 Watch 앱에서 첫 목록이 오지 않으면 해당 실행의 프로세스와 로그를 대조한다. 다음 세 가지 경우에만 시험용 앱을 다시 연다.

- 현재 Watch 프로세스가 설치 오류 7018을 받았다.
- 세션 활성화 응답 전에 WatchConnectivity 시스템 서비스가 해당 번들과 프로세스의 앱 정보를 찾지 못해 통신 ID를 지정하지 못했다.
- 현재 프로세스의 세션 활성화 요청 뒤 같은 시스템 서비스가 해당 번들의 연결을 받고, 상대편 앱 등록 정보가 아직 동기화되지 않았다는 오류(`ACXErrorDomain` 43)를 남겼다. 활성화 응답을 받은 경우나 이전 실행의 로그는 이 조건에서 제외한다.

재실행 직전까지 원래 프로세스가 살아 있어야 한다. 최초 실행을 포함해 최대 4회, 회당 30초다. 단순 무응답, 다른 오류, 앱 종료와 재시도 소진은 실패다. `summary.json`의 `tests.watch.registrationDelays`에 성공까지 확인한 사유가 남는다. 일시적인 오류가 있었더라도 이후의 전송·중복·화면 검사는 모두 통과해야 한다.

Watch가 목록을 저장한 시점에 화면에는 시작 아이콘이 남아 있을 수 있다. 같은 실행에서 ‘빠른 추가’가 보이는 첫 화면을 확보하고, 대기 건수와 모드를 따로 판독한다. 대기 표시는 사라질 때까지 반복해서 읽지 않는다. ‘빠른 추가’가 없는 장면은 `watch-*-loading-*.png`에 보존하며 다섯 번 모두 해당 제어를 찾지 못하거나 도중에 앱이 종료되면 실패한다.

보드의 날짜를 눌러 달력을 연 뒤 ‘내일’을 선택해도 ‘취소’를 누르면 날짜와 입력 중인 제목이 유지돼야 한다. 바로가기나 달력에서 고른 날짜로 ‘적용’을 누르면 보드의 날짜와 요일이 바뀐다. 작업 상세에서는 날짜 선택 뒤 ‘저장’을 눌러야 카드가 옮겨진다. 달력 일정과 기록 필터의 시작일·종료일이 뒤집히면 방금 선택한 날짜를 기준으로 맞춰지는지 확인한다.

이월함, 저장한 작업, 작업 묶음의 물음표를 눌러 도움말을 읽고 닫아도 기존 창의 선택 날짜와 항목 수가 유지돼야 한다. 달력에서 작업 묶음을 열 때는 여러 날짜에 배치하는 안내가 보인다. 작은 화면과 큰 글씨에서도 마지막 설명까지 스크롤할 수 있어야 한다.

작업 묶음 편집에서 ‘아침’을 빠른 입력어로 지정한다. 보드에서 다른 날짜를 고르고 ‘/아침’을 입력했을 때 후보에 해당 날짜와 작업 수가 표시되는지 확인한다. 입력을 확정하면 한 번에 묶음의 작업이 추가되어야 한다. 같은 날짜에 한 번 더 입력해도 같은 제목의 작업과 빈 배치는 생기지 않는다.

저장한 작업의 입력어를 묶음에도 지정하면 중복 안내가 보이고 작성한 내용이 그대로 남아야 한다. 다른 입력어로 바꿔 저장한 다음 기존 입력어가 여전히 작업 하나만 추가하는지 확인한다. 동기화로 같은 입력어가 여러 개 생긴 경우에는 항목을 직접 선택하기 전까지 추가하지 않는다.

iPhone과 iPad에서 기록 탭을 처음 열면 완료 활동 그래프가 바로 보여야 한다. iPhone에서는 직접 접은 뒤 다른 탭에 다녀와도 접힌 상태가 유지되고, 앱을 다시 실행하면 그래프가 펼쳐지는지 검사한다. 작업이 네 개인 날짜 카드는 세 개와 ‘작업 1개 더 보기’를 표시한다.
`small`과 `ipad`에서는 최대 접근성 글자 크기에서도 그래프를 바로 누를 수 있어야 한다. iPhone에서는 그래프 아래쪽이 하단 탭에 가리지 않는지도 검사한다.

iPhone 14 Pro에서 체크리스트 두 개를 따로 접고 펼친다. 작업을 진행 중으로 바꾼 다음 상태 필터로 직접 이동할 때 이동 안내가 닫히고 체크 항목만 완료되는지 검사한다. 완료 필터로 전환한 뒤에는 완료 실행 취소 버튼이 계속 눌려야 한다.

`iphone`과 `ipad`는 작업 묶음의 ‘업무 › 회의’ 지정, 상위·하위 필터, 선택한 분류에서 만들기, 보드 적용과 분류 검색을 검사한다.
`iphone`에서는 보드에서 만든 작업 묶음을 달력에서 같은 분류로 찾고, ‘이번에만 조정’에서는 원본의 분류를 편집할 수 없는지 확인한다.
`small`과 `ipad`에서는 다음 달로 이동해 ‘오늘’이 표시된 상태에서 ‘작업 묶음 배치’를 한 번 눌러 목록을 열고, 닫은 뒤에도 선택한 달이 유지되는지 확인한다.
`iphone`과 `small`에서는 두 작업 묶음이 모두 선택됐는지 확인하고 새 분류로 함께 옮긴다.
복사본만 미분류로 변경해도 원본의 분류가 유지되고, 저장한 작업의 분류 목록에 새 분야가 나타나는지 검사한다.
분류 삭제 검사는 해당 분류를 보고 있을 때 전체 목록으로 돌아오고 원래 작업 묶음과 항목이 미분류로 남는지 확인한다.

기본 `iphone` 검사에는 `testStaleCompletionLinkShowsFailureFeedback`도 포함된다. 빈 시험 보드에 존재하지 않는 작업의 완료 링크를 연다. 실패 안내 문구와 접근성 값 ‘오류’가 함께 제공되고 미래 알림 확인창이 열리지 않아야 한다. 이어서 새 작업을 만들어 정상적으로 완료하면 같은 안내 영역에 해당 작업명이 노출되고 오류 값은 비어 있어야 한다.

작업 삭제 확인창에서 취소하면 같은 작업이 남아야 한다. 알림 예약 재시도 후 작업을 완료하고 다시 열면 예약은 1개다. 할 일 필터로 돌아간 뒤 카드 테두리 강조가 끝나는 시점에 메뉴의 ‘작업 삭제’를 한 번 눌러 대상 제목과 남은 예약을 확인한다. 삭제를 확정해야 작업과 예약이 함께 사라진다.

iPad에서는 작업 열 개를 만들고 여덟 번째 작업까지 스크롤한다. 보드 너비를 390pt로 줄일 때 같은 카드를 바로 누를 수 있고 위치 차이가 200pt 미만인지 검사한다. 다시 넓힌 뒤 상세 화면에서 회전하고 초안을 이어 써서 저장한 다음 한 건만 있는지 확인한다.

전체 화면을 세로에서 가로로 회전한 뒤 달력의 월간 도구 막대와 날짜 상세에 각각 있는 ‘일정 추가’를 확인한다. 한 화면에서 두 버튼을 각각 조작할 수 있고 영역이 겹치지 않아야 한다. 두 진입점에서 각각 제목 입력칸을 확인하고 취소한 뒤 기록 필터·활동 요약과 새 메모 버튼을 확인한다.

달력에서 제목을 입력한 상태로 설정 앱과 나란히 배치해 일정을 한 번 저장한다. 기록 탭에서 ‘완료 작업’과 ‘영어’ 검색을 적용하고 이전 날의 기록을 선택한다. 한 열로 줄였다가 창을 채운 뒤 별도 버튼을 누르지 않아도 목록과 상세 화면이 모두 보이고 각 열을 조작할 수 있는지, 검색어와 필터가 유지되는지 확인한다.

전체 화면 회전 검사(`ipad.xcresult`)와 실제 두 앱 배치 검사(`ipad-windowing.xcresult`)는 서로 다른 일회용 시뮬레이터에서 실행한다. 두 앱 배치 후 세로로는 전체 화면이 열려도 가로로는 좁은 창이 복원될 수 있다. 전체 화면 검사의 크기 기준과 분할 창 양쪽의 터치 가능 여부를 각각 유지한다.

iPadOS는 시스템의 ‘키보드 가리기’ 선택을 다음 앱 실행까지 기억할 수 있다. 두 앱 배치 검사를 마칠 때는 창 크기를 되돌리고 시험 앱을 종료한다. 이때 시스템 키보드 버튼은 누르지 않는다. 체크리스트 검사 두 개가 아래 조건을 각각 확인한다.

- ‘항목 추가’ 직후 글자를 보내기 전에 실제로 화면 키보드가 창 안에 보여야 한다. 자동으로 입력한 글자가 남는지만 보면 숨은 키보드를 놓칠 수 있다.
- 별도 검사에서는 ‘키보드 가리기’를 누르고 키보드가 사라진 뒤 입력칸을 직접 눌러 다시 연다. 첫 글자를 보내기 전에 키보드가 보이는지 다시 확인한다.

두 검사 모두 창의 열 수를 줄였다가 복구하는 동안 입력칸을 다시 누르지 않는다. 각 전환에서 입력칸 너비, 초안, 완료 버튼과 키보드를 확인한 뒤 이어 쓴다. 앱의 완료 버튼을 누른 뒤에는 같은 전환을 반복해도 키보드가 다시 열리지 않아야 한다.

복합 메모에서 글을 고친 직후 자동 저장을 기다리지 않고 이전 필기를 연다. iPhone 14 Pro에서는 필기 선택과 키보드 닫힘, 앱을 다시 연 뒤 마지막 편집 방식과 수정한 내용을 확인한다. SE의 최대 글씨에서는 메뉴와 읽기 전용 안내 사이에 네 점으로 만든 필기가 실제로 보이는지 확인한다. 결과 묶음에 `memo-mode-drawing-frames`와 `memo-mode-menu-drawing-large-text`를 남긴다. iPad에서는 열을 바꿔도 새 체크 항목과 이전 필기가 유지되는지 검사한다.

작은 iPhone에서는 최대 글씨로 보드의 날짜가 한 줄에 들어가는지 확인한다. 빠른 입력 중에는 날짜와 입력어 관리 버튼이 보이고, 키보드를 닫거나 스크롤하지 않고도 첫 후보를 누를 수 있어야 한다. 저장한 작업과 작업 묶음의 날짜 안내가 목록을 가리지 않는지도 확인한다.

두 iPhone에서 최대 글씨로 중복 입력어 거부와 연속 완료·취소를 검사한다. 키보드를 열고 입력칸이 탐색 막대와 안내 사이에 보이는지, 두 버튼이 겹치지 않는지 확인한다. 키보드를 닫고 메모 탭의 탐색 막대를 확인한 뒤 칸반에 돌아와 초안을 다시 읽는다. 위치는 결과 묶음의 `ux-completion-positions`에서 대조할 수 있다.

같은 글씨 크기에서 메모 첫 조회를 한 번 실패시킨다. 오류 안내와 재시도 버튼이 나타나고 목록이 비었다는 안내는 성공한 다음에만 보이는지 확인한다. 새 글을 저장한 뒤 탭을 바꿔 돌아와 원문까지 대조한다. 두 iPhone에서 기존 메모 본문을 읽지 못했을 때 편집·삭제·고정이 막히고 저장 성공 안내가 숨겨지는지 검사한다. 다시 읽기에 성공하면 원문과 저장 상태가 함께 보여야 한다.

최대 글씨에서 본문 읽기 재시도와 사본 복구 버튼이 겹치지 않아야 한다. 저장 실패 시 편집칸 높이는 100pt를 넘어야 하며 키보드 위 복구 메뉴와 저장 실패 안내를 함께 볼 수 있어야 한다. 사본 만들기와 폐기를 각각 취소한 뒤 초안이 유지되는지, 폐기 확인 뒤에는 초안이 사라지는지 검사한다. 두 화면의 측정값은 `memo-load-retry-positions`와 `memo-draft-recovery-positions`에 남는다.

앱 내부·화면 검사는 구성한 테스트가 하나도 실행되지 않거나, 허용하지 않은 건너뜀이 생기거나, 시간 초과 또는 화면 크기 오류가 기록되면 실패한다. 실행기 재시작 시 마지막 요약에 빠진 시간 초과도 실패 목록에 포함한다. 화면 판독이 실패하면 같은 디렉터리의 원본 PNG와 `watch-screens.log`를 대조한다. 초기 구동 지연과 실제 앱 종료는 테스트 로그와 종료 보고서를 구분해 확인한다.

## 3. 장시간 측정

```sh
./scripts/verify-stability.py performance
./scripts/verify-stability.py backup --runtime 26.5
```

- `performance`는 Git 이력에 `4cc1d01`이 필요하다. 해당 공통 코드와 현재 공통 코드를 서로 다른 임시 패키지로 복사한다. 같은 iPhone 14 Pro Release에서 20·500·1,000·3,000·5,000쌍을 오름차순·내림차순·혼합순으로 각각 4회 실행한다. 전후 각 60회의 20ms 간격 메인 액터 관측치를 남긴다. 실행 중 다른 빌드나 부하 시험은 피한다.
- `before-summary.json`과 `after-summary.json`의 각 `maxMainGap`은 회차별 최장 간격의 최솟값·중앙값·최댓값·모집단 표준편차이며 단위는 ms다. `host1min`은 호스트 1분 부하 평균의 같은 통계다. 각 순서의 `.load.json`과 열 상태, `*-overlap.log`에서 사진 36장·보드·위젯을 겹친 추가 3회도 확인한다. 측정 자체의 성공과 실제 성능 개선 여부를 분리해 판단한다.
- `comparison.json`은 규모별 전후 통계와 각 실행 순서의 중앙값을 한곳에 묶는다. `medianChangePercent`가 음수면 지연이 줄어든 것이다. 각 `orderMedianMS` 수치 쌍은 105와 현재 소스 순서다.
- `backup`은 Mac과 iOS에서 서로 다른 PNG 36장·37장과 200MiB 기준 −1·0·+1바이트인 파일을 각각 빈 저장소에 복원한다. 37장 파일을 다시 병합해 중복이 없는지 검사하고, 사진 제외 파일을 병합한 뒤에도 원본 37장이 그대로여야 한다. 36장 파일은 구형 리더로도 확인한다. Mac과 iOS가 각자 만든 1장·37장 일반 및 암호화 파일을 반대편으로 옮긴다. 8개 조합의 SHA-256, 연결, 순서와 내용이 일치해야 한다. 각 복원에서 원본과 두 날짜별 카드의 ID, 지정 항목, ‘업무 › 회의’ 경로, 즐겨찾기와 입력어, 체크리스트, 저장 해제와 영구 삭제, 기존 집중 기록을 함께 대조한다. 임시 공간을 수 GB 사용하며 합성 패키지는 검사 후 정리한다.

### 화면 전환과 입력·삭제 시간 측정

아래는 현재 작업 트리의 추가 화면 검사다. 기본 검사의 메인 액터 지연과 따로 읽는다. `GROUP`을 `PlanBaseResponsivenessTests`로 두면 화면 전환·스크롤 10개, `PlanBaseGoalLatencyUITests`로 두면 준비된 저장소의 실행·작업 추가·저장한 입력어·삭제 4개를 측정한다. 한 번에 한 그룹만 새 기기에서 실행한다. 각 검사가 같은 날짜에 시작·종료하도록 자정은 피한다.

```sh
(
  set -eu
  GROUP=PlanBaseGoalLatencyUITests
  mkdir -p .local
  RESULT=$(mktemp -d "$PWD/.local/planbase-ui.XXXXXX")
  SIM=$(xcrun simctl create "PlanBase $(basename "$RESULT")" \
      com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro \
      com.apple.CoreSimulator.SimRuntime.iOS-27-2)
  test -n "$SIM"
  trap 'xcrun simctl shutdown "$SIM" >/dev/null 2>&1 || true; xcrun simctl delete "$SIM"' EXIT
  echo "$RESULT"
  xcodebuild -project PlanBase.xcodeproj -scheme PlanBase-iOS \
      -configuration Release -destination "platform=iOS Simulator,id=$SIM,arch=arm64" \
      -derivedDataPath "$RESULT/Build" -resultBundlePath "$RESULT/run.xcresult" \
      -parallel-testing-enabled NO -enableCodeCoverage NO -enablePerformanceTestsDiagnostics NO \
      -test-timeouts-enabled YES -default-test-execution-time-allowance 600 \
      -only-testing:"PlanBaseLaunchUITests/$GROUP" -jobs 5 \
      SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES \
      CODE_SIGNING_ALLOWED=NO test >"$RESULT/run.log" 2>&1
  python3 scripts/summarize-responsiveness-metrics.py "$RESULT/run.xcresult" "$RESULT/metrics.json"
)
```

최적화는 Release를 따르고 가상 자료를 불러올 때만 쓰는 시험 기능을 포함한다. 첫 실행에서 보드가 표시돼야 자료 3,000건을 준비한 앱을 종료하고 다시 열 수 있다. 실행 파일을 제출용으로 쓰지 않는다. 실행·입력·삭제의 `GOAL_LATENCY_RESULT`에는 첫 시행, 준비 시행을 뺀 반복값, 중앙값과 95백분위가 들어간다. XCTest 조작과 화면 조회 대기 시간도 포함한다. `run.log`와 결과 묶음에서 해당 그룹 전체 통과, 건너뜀과 실패 0건, 입력어 추가 뒤 정확히 한 행이 표시되는지 확인한다.

### 추가 데이터 보존 진단

```sh
PLANBASE_GOAL_BACKFILL_PENDING_REGRESSION=1 swift test --no-parallel --filter goalBackfillPending
PLANBASE_GOAL_MEMO_DRAWING_PERFORMANCE=1 swift test --no-parallel --filter goalMemoDrawingPerformance
swift test --no-parallel --filter 'dailyActivityBatchedHistory|dailyActivityFallbackUsesCompletionDate|dailyActivityDeletionDuringLegacyScan|goalDailyActivityRechecks'
PLANBASE_GOAL_ARCHIVE_REFRESH_PERFORMANCE=1 swift test --no-parallel --filter goalArchiveRefreshPerformance
```

첫 명령은 완료 기록 보완 전후에 미저장 완료일·상태·비활성 표시와 변경 대기 ID가 유지되는지 확인한다. 저장본 페이지 격리 검사는 기본 Debug에도 포함한다. 편집 중인 컨텍스트에서 저장본만 직접 조회하면 SwiftData가 미저장 필드를 바꿀 수 있다.

두 번째 명령은 macOS의 PencilKit으로 8·128·1,024획의 합성 필기를 검증한다. SwiftPM의 기본 실행기에 번들 ID가 없으면 해당 테스트가 빌드 결과 옆에 전용 ID로 실행기를 잠시 구성한다. 현재 컴파일된 필기 검사만 실행하고 성공 여부와 15개 측정값을 대조한 뒤 정리한다. 실제 PlanBase의 번들 ID나 필기는 쓰지 않는다.

세 번째 명령은 하루 활동 화면의 날짜·검색·중복 처리와 조회 도중 삭제·이동·비활성화 동작을 검사한다. 마지막 명령은 Mac Debug에서 진행 이력이 1만·10만 개인 목록의 갱신 완료 시간과 결과를 비교한다. iPhone Release의 메인 액터 응답 간격은 별도 측정값이다.

## 4. 별도 실기기 인수

아래 검사는 별도 승인을 받은 시험용 기기와 계정에서만 진행한다. 개인 데이터와 운영 CloudKit은 사용하지 않는다.

- iPhone 14 Pro에서 입력 중 가져오기 도착, 잠금, 복귀, 날짜 변경, 동시 저장, 저전력·메모리 압박 때의 반응과 새 종료 보고서를 대조한다.
- iOS에서 화면 잠금 중 백업 파일 보호, 실제 파일 제공자의 취소·저장 공간 부족, 알림 거부·재허용과 시간대 변경을 확인한다.
- Watch SE 1세대 watchOS 10과 iPhone의 실제 연결 해제·재페어링, 백그라운드 전송, 대기 명령이 1회만 반영되는지 확인한다. 시뮬레이터는 [백그라운드 사용자 정보 전송](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:))을 지원하지 않는다.
- 개발용 CloudKit 왕복은 [별도 진단 절차](CLOUDKIT_SYNC.md)와 [Watch 확인 절차](WATCHOS.md)를 따른다. 플랫폼 빌드 성공이나 시뮬레이터의 로컬 자료로 운영 동기화와 재발률을 판단하지 않는다.
