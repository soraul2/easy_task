# 앱 테마

밝은 테마 10개와 다크 테마 5개를 제공한다.

- iPhone·iPad에서는 **메모 → 오른쪽 위 설정(톱니바퀴) → 테마 선택**을 누른다.
  활동 그래프의 색상과 이모지는 같은 메뉴의 **활동 그래프**에서 바로 바꿀 수 있다.
  설정 메뉴에는 iCloud 동기화 상태, 기기의 PlanBase 알림 설정, 앱 정보도 있다.
- Mac에서는 팔레트 버튼을 눌러 **테마 → 앱 색상**에서 선택한다.

## 겨울 테마

| 이름과 ID | 밝기 | 배경의 위·중간·아래 색 | 버튼 색 |
|---|---|---|---|
| First Snow · `firstSnow` | 밝은 테마 | `#FFFFFF` → `#D5ECFF` → `#F2E6F6` | `#17679D` |
| Pink Frost · `pinkFrost` | 밝은 테마 | `#FFFFFF` → `#FFD5E5` → `#F6DFF9` | `#B62560` |
| Polar Night · `polarNight` | 다크 테마 | `#0C1226` → `#262549` → `#0F3A40` | `#68D4C4` |

First Snow는 새 눈 위의 푸른 그림자와 연분홍 새벽빛을 담았다. Pink Frost는
눈 위에 비친 분홍빛이 라일락색으로 이어지고, 선택한 항목과 버튼에는 짙은 장밋빛을 쓴다.
Polar Night는 남색 밤하늘에 보랏빛과 청록빛을 더하고, 오로라를 닮은 민트색으로 동작을 강조한다.
세 테마는 PlanBase용으로 직접 배색했다. 앱과 테마 미리보기는 위에서 아래로,
시작 화면과 위젯은 왼쪽 위에서 오른쪽 아래로 같은 세 색을 잇는다.

iPhone·iPad의 Pink Frost 칸반에서는 일정 이름을 연분홍 바탕과 가는 장밋빛 선으로
감싼다. 분류색은 달력 아이콘에 표시한다. 큰 글자에서도 같은 색을 쓰고 긴 이름은
여러 줄로 표시한다. 캘린더와 위젯은 기존 일정 분류색을 유지한다.

## 인기 팔레트에서 추가한 테마

2026-10-03 추가한 아래 네 테마는 [TestFlight 1.0 (89)](releases/TESTFLIGHT_BUILD_89.md)로
iOS·macOS 업로드를 완료했다.

[Color Hunt Popular](https://colorhunt.co/palettes/popular)의 `Month`와 `All time`
목록을 2026-10-03 KST에 확인했다. 아래 순위는 당시 화면에서 좋아요 내림차순으로
표시된 위치이며, 기간별 순위와 좋아요는 이후 달라질 수 있다.

| 테마 ID / 표시 이름 | 모드·색감 | 원본 팔레트 | 확인 당시 인기 순위 |
|---|---|---|---|
| `oliveLinen` / Olive Linen | 라이트, 린넨 베이지·올리브 | [#EEEEEE · #EAE2D6 · #F7F2EB · #8B9A6E](https://colorhunt.co/palette/8b9a6ef7f2ebeae2d6eeeeee) | Month 1위, 좋아요 1,623 |
| `burgundyIvory` / Burgundy Ivory | 라이트, 아이보리·짙은 버건디 | [#D45060 · #FFF9F2 · #F3E6D5 · #800020](https://colorhunt.co/palette/800020f3e6d5fff9f2d45060) | Month 3위, 좋아요 1,517 |
| `forestGold` / Forest Gold | 다크, 깊은 숲색·골드 | [#E8DCC4 · #C49A45 · #2A6B5C · #123F36](https://colorhunt.co/palette/123f362a6b5cc49a45e8dcc4) | Month 14위, 좋아요 653 |
| `cocoaCopper` / Cocoa Copper | 다크, 코코아 브라운·코퍼 | [#7D5A50 · #B4846C · #E5B299 · #FCDEC0](https://colorhunt.co/palette/7d5a50b4846ce5b299fcdec0) | All time 19위, 좋아요 28,767 |

원본은 배색의 근거이며 UI 토큰 전체를 그대로 복사한 것은 아니다. Olive Linen은
밝은 베이지를 유지하고 올리브를 버튼·강조 글자에 맞게 짙게 조정했다. Burgundy Ivory는
원본의 아이보리·베이지·버건디를 직접 활용했다. Forest Gold와 Cocoa Copper는 원본의
숲색·갈색을 어둡게 확장하고 강조색을 밝게 조정해 다크 표면과 구분했다.

기존 파랑·주황·보라·분홍·민트·아쿠아 중심의 라이트 테마와 파랑·분홍 중심의 다크
테마에 비해 흙색, 올리브, 버건디, 숲색이 드러나도록 구성했다. 기존 테마 토큰은 유지한다.

## 적용 경로와 호환성

- 팔레트 기준은 `shared/Core/Theme/AppThemePreset.swift`다. 앱의 미리보기와 실제 화면은
  같은 토큰을 사용하며 시스템 밝기와 관계없이 테마가 정한 모드를 유지한다.
- iOS/iPadOS와 macOS 테마 선택기는 `AppThemePreset.all`에서 목록을 구성한다.
  기존 선택값·과거 ID 별칭·기본 테마는 변경하지 않는다.
- `ThemePreferenceStore`는 등록된 ID로 선택값과 활동 그래프 설정을 저장·동기화한다.
  구버전 앱은 새 ID를 모르면 기존 기본 테마로 해석한다.
- 두 앱 루트는 테마 변경 시 `refreshWidgetSnapshot(forceWrite: true)`를 호출한다.
  캘린더·플래너 위젯은 snapshot의 `themeID`로 같은 팔레트를 읽는다.
  시스템 단색·강조 렌더링에서는 기존 시스템 표시 규칙을 따른다.
- 캘린더 일정 분류색 6개와 완료 상태의 의미색은 유지한다. 활동 히트맵은 새 강조색을
  사용하며, iOS Live Activity는 시스템 표면의 밝기에 맞는 강조색을 사용한다.
- 영속 스키마·CloudKit 스키마·위젯 snapshot 버전은 변경하지 않는다.

## 검증

### 2026-12-18 [TestFlight 1.0 (108)](releases/TESTFLIGHT_BUILD_108.md)

- iPhone·iPad의 기록 화면에서 선택 막대와 목록을 하나의 배경으로 묶어 그라데이션이 이어지게 했다.
- iPhone 14 Pro 시뮬레이터에서 선택 막대 왼쪽 여백의 인접 픽셀을 비교했다.
  RGB 각 채널의 최대 변화량은 255 기준으로 First Snow 25 → 2, Pink Frost 32 → 1~2,
  Polar Night 40 → 2로 줄었다. 활동 기록과 회고 모두 확인했다.
- 빌드 108의 First Snow 화면에서 왼쪽과 오른쪽 여백의 여섯 지점을 다시 확인했다.
  두 탭 모두 최대 변화량이 1~2였다. 탭을 전환한 뒤 회고 제목의 세로 위치는 720.83pt로 같았다.

### 2026-12-18 [TestFlight 1.0 (107)](releases/TESTFLIGHT_BUILD_107.md)

- 밝은 테마 10개와 다크 테마 5개의 선택값 동기화를 메모리 저장소에서 검증했다.
  기본값에서 다른 14개 테마로 바꿀 때 위젯 데이터가 갱신되는지 확인했다.
- iPhone 14 Pro 시뮬레이터에서 15개 테마의 칸반 배경을 각 9개 지점에서 비교했다.
  Pink Frost의 일정 배경은 기존 회보라색 `#D8D3E5`에서 연분홍 `#FFE6F0`으로
  바뀌었다. 선은 `#E5B5CE`, 제목은 `#8D1E54`다. 제목의 명암비는 7.29:1,
  여섯 아이콘 색의 명암비는 4.5:1 이상이다. 다른 14개 테마의 일정 영역은
  수정 전 화면과 픽셀 단위로 일치했다.
- iPhone 14 Pro와 iPad (A16) 시뮬레이터에서 세 겨울 테마의 선택·재실행,
  칸반과 캘린더, Pink Frost의 큰 글자 일정을 확인했다.
- Mac에서 예시 데이터로 세 겨울 테마와 Blush Pink의 선택 카드·캘린더·플래너 위젯을
  렌더링했다. 일정 표시 수정 전후로 12개 결과가 일치했다.
  실제 기기 간 동기화와 홈 화면·데스크탑 위젯 갱신은 확인하지 않았다.

### 2026-12-18 First Snow와 Polar Night 추가 당시

- 공통 테스트는 14개 ID의 설정 저장·동기화를 메모리 저장소로 검증하고, 기본값에서
  다른 13개 테마로 바뀔 때 위젯 snapshot이 갱신되는지 확인했다.
- 기존 12개 팔레트와 기본값, 이전 ID 별칭 3개는 변경 전과 동일하다. 겨울 테마의
  배경 그라데이션 201개 지점과 카드·입력창 등에서 본문·보조 글자·강조 글자의
  대비는 4.5:1 이상이고, 활동 그래프의 오늘 외곽선은 3:1 이상이다.
- iPhone 14 Pro 시뮬레이터에서 14개 테마의 칸반과 큰 글자 선택 화면을 확인했다.
  iPhone 14 Pro와 iPad (A16) 시뮬레이터에서 `testWinterThemesCanBeSelectedAndReopened`로
  두 겨울 테마를 직접 선택하고 칸반·캘린더로 이동한 뒤 앱을 재실행해 선택이 유지되는지 확인했다.
- Mac은 SwiftUI로 테마 카드와 예시 데이터를 넣은 캘린더·플래너 위젯을 렌더링했다.
  실제 기기 간 iCloud 동기화와 홈 화면 위젯 갱신은 확인하지 않았다.
- `./scripts/verify-platform-builds.sh`로 iOS·macOS·watchOS 앱과 위젯의 Debug·Release
  빌드를 검증했다. 공통 테스트는 Debug 908개 통과·41개 건너뜀, Release 900개
  통과·10개 건너뜀으로 실패가 없었다.

### 2026-10-03 팔레트 확장

- 관련 공통 테스트 26개 통과. 모든 테마의 주요 텍스트·컨트롤 대비 4.5:1 이상,
  히트맵 외곽선 대비 3:1 이상을 확인했다. Forest Gold의 초기 외곽선 대비 미달은
  강조색을 조정한 뒤 재검증했다.
- 설정 동기화 테스트는 전체 12개 ID를 메모리 저장소로 검증했다. 위젯 snapshot
  저장·중복 쓰기 생략·테마 변경 감지는 기본 테마에서 다른 11개 ID로 전환해 확인했다.
- Xcode 26.6의 macOS Debug 앱·위젯 빌드와 iOS Debug 앱·위젯·내장 Watch 구성이 통과했다.
- iPhone 17 Pro / iOS 26.5의 `testKanbanEveryThemeVisuals` 1개 통과. 전체 12개 테마를
  실행해 화면 21장을 저장했고, 새 네 테마의 칸반 화면을 직접 검토했다.
- 실제 iCloud 왕복과 iPad·Mac의 수동 화면 확인은 이번 검증에 포함하지 않았다.
  이후 build 89 배포에서는 전체 플랫폼 Debug·Release 회귀와 Production 패키지 검증·업로드를 완료했다.

검증 로그와 화면은 `.local/theme-expansion-20261003/`에 저장했다.
