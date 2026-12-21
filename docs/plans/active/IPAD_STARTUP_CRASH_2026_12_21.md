# iPad 시작 충돌 — 2026-12-21

## 확인한 문제

iPad Pro 12.9형 5세대(iPad13,8), iPadOS 27.2 초기 베타 `24B5084k`에서
TestFlight 앱을 실행하면 로딩 중 종료됐다. 같은 날 받은 두 보고서를 구분한다.

| 실제 충돌 시각(KST) | 앱 | 종료 경로 |
|---|---|---|
| 11:19:58 | 1.0 (102) | TaskActivityIntegrityService → Date.>= |
| 11:30:21 | 1.0 (108) | FocusSessionIntegrityService.normalize → Date.>= |

108 보고서의 실행 파일 UUID `2D8A8DDF-05C7-3E73-878C-5104E81A2E6F`는
보관한 108 배포본과 일치한다. **108 업데이트 후에도 문제가 발생한 것이 확인됐다.**
102 보고서만으로 사용자가 업데이트하지 않았다고 판단할 수 없다.

두 보고서 모두 PC와 x16이 0이며 `CODESIGNING 2 Invalid Page`를 포함한다.
102 실행 파일의 해당 기계어는 OS 27.2 이상이면 Foundation.Date.>=의 weak import를 호출한다.
낮은 OS에서는 날짜의 timeIntervalSinceReferenceDate 값을 비교하는 fallback을 사용한다.
SDK는 Date.>= 및 Date.<=에 `@backDeployed(before: iOS 27.2, ...)`를 선언한다.
초기 베타가 27.2 버전 검사는 통과하면서 해당 심볼을 제공하지 않는 경우와 일치한다.
이 로그만으로 설치 파일 손상이나 사용자 데이터 손상을 결론내리지 않는다.

[Apple Developer Forums의 같은 날짜 비교 문제](https://developer.apple.com/forums/thread/856370)에서
Apple DTS는 정식 OS에서 재확인을 권고했고, 보고자는 27.2.1 갱신 후 해결됐다고 기록했다.
앱에서도 문제 함수에 대한 직접 의존을 제거한다.

## 수정

- 공통 서비스 35곳과 플랫폼 코드 8곳의 직접 Date >=/<= 연산을
  동일한 timeIntervalSinceReferenceDate 값 비교로 변경한다. SDK fallback과 같은 계산이다.
- 시작 시 집중 기록 검사, 활동 집계, 진행·집중 알림, 완료 취소, 백업 검증·병합,
  Watch 명령 검증과 위젯 표시를 포함한다.
- SQL로 번역되는 #Predicate의 날짜 비교 8곳은 유지한다.
- 저장 스키마·호환 식별자·저장 데이터와 CloudKit 설정은 변경하지 않는다.
- 기존에 저장된 정상·동일 시작/종료·역전된 집중 기록을 시작 준비 경로로 읽어
  정상 기록 보존과 역전 기록 비활성화, 반복 실행의 안정성을 검사한다.
- scripts/verify-date-runtime-symbols.py로 앱·위젯·내장 프레임워크·Debug dylib의
  새 Date.>=/<= 미정의 참조를 검사한다. 플랫폼 전체 검증 명령에 연결한다.

## 검증

- 시작 준비·집중·진행 관련 선택 검사 22개 통과.
- 검사 도구 자체 검사 6개 통과. 기존 108 실행 파일은 문제 심볼 두 개를 검출해 예상대로 실패했다.
- 공통 Debug 910개 통과·41개 건너뜀, Release 902개 통과·10개 건너뜀, 실패 0개.
- 서명하지 않은 실기기용 Release 빌드 통과. 앱·위젯·내장 Watch의 Mach-O 4개에서
  문제 심볼 두 개 모두에 대한 직접 참조가 없음을 검사했다.
- iPad Pro 12.9형 5세대, iOS 27.2 시뮬레이터 `24B8117`에서
  testIPadUsesNativeWindowInPortraitAndLandscape 1개 통과(44.91초), 실패·건너뜀·런타임 경고 0개.
  로딩 뒤 첫 화면, 회전, 캘린더·기록·메모 이동을 확인했다. 초기 베타 `24B5084k` 런타임 검사는 아니다.
- 전체 회귀 명령 `./scripts/verify-platform-builds.sh` exit 0.
  iOS·독립 Watch·macOS Debug/Release 빌드 6개 및 내장 번들·개인정보 보호 매니페스트 검사 통과.
  각 빌드의 실행 파일·Debug dylib·패키지 프레임워크 총 32개 Mach-O에서 문제 함수 참조가 없었다.
  macOS 앱과 위젯은 arm64·x86_64 모두 확인했다.

수정본을 [TestFlight 1.0 (109)](../../releases/TESTFLIGHT_BUILD_109.md)로 배포했다.
2026-12-21 13:10:28 KST에 iOS·Mac 모두 기존 내부 그룹 ‘지인’ 2명에서 테스트 중이며,
한국어 안내 저장과 재조회를 확인했다. 초기 베타 실기기에서 109 실행 결과는 확인 대기다.

원본 충돌 로그와 검사 출력은 Git에서 제외한
`.local/diagnostics/ipad-startup-20261221/` 및 `/tmp/PlanBaseIPadCrash-20261221/`에 보관한다.
