# App Store 첫 출시 준비

최초 준비일은 2026-12-03이며 마지막 확인일은 2026-12-18이다. 앱 Apple ID `6792667826`, 버전 `1.0`.
준비 자료와 실제 App Store Connect 등록·심사·공개 상태를 구분한다.
심사 제출·공개 상태와 소유자의 실기기 사용 수용, 독립 시험 결과를 구분한다.

## 최근 제출과 배포

12월 18일 13:58 KST에 iOS·macOS 1.0의 빌드 102를 106으로 교체해 심사에 제출했다.
14:00 KST에 두 플랫폼의 제출 내역과 `심사 대기 중` 표시, 수동 출시 설정을 확인했다.
이후 [빌드 107](../releases/TESTFLIGHT_BUILD_107.md)과 [빌드 108](../releases/TESTFLIGHT_BUILD_108.md)은 TestFlight에만 배포했다.
16:56 KST에 두 플랫폼에서 빌드 106의 `심사 대기 중` 표시와 수동 출시 설정을 다시 확인했다.

## 12월 3일 최초 제출

build 101은 iOS·macOS 업로드 성공과 Apple 처리 시작까지 확인했다.
공통 Debug 834통과·42skip / Release 829통과·10skip, 전체 플랫폼 빌드와
서명·Production 패키지 검사는 [배포 기록](../releases/TESTFLIGHT_BUILD_101.md)을 따른다.
iOS·Mac build 101은 이번 ASC 로그인 후 `제출 준비 완료`를 확인했다. 실제 설치는 미확인이다.

출시 준비 점검에서 앱 내부 개인정보처리방침·지원 진입점과 공개 정책·지원 URL이
없는 것을 확인했다. 이를 보완한 개발 소스는 build 101 바이너리에 포함되어 있지 않다.
이를 포함한 build 102의 고정 소스 565개는 17:33:42~17:45:18 KST 전체 게이트와
서명 archive 6개·로컬 Production 6개 번들 검사를 통과했다. 업로드 01의 Xcode 인증 오류는
소유자 로그인 후 해결했다. 업로드 02는 iOS 17:59:44·Mac 17:59:57 KST에 성공했고,
App Store Connect에서 양 플랫폼 102의 `제출 준비 완료`를 확인했다.
[build 102 배포 기록](../releases/TESTFLIGHT_BUILD_102.md)을 따른다.

소유자는 실제 사용 중인 기기 상태를 수용하고 추가 실기기 인수로 제출을 보류하지 않도록 했다.
양 플랫폼 초안 검증을 완료한 뒤 소유자의 명시적 제출 승인에 따라 18:13 KST 심사를 접수했다.
새로고침 후 iOS·Mac 1.0(102)의 `심사 대기 중`과 수동 출시 설정을 확인했다.

## 준비 현황

| 항목 | 확인 내용과 남은 일 |
|---|---|
| SDK·서명·호환성 | build 102 고정 소스 전체 게이트 exit 0, archive 6개·로컬 Production 6개 번들 검사 통과. Xcode 27.2·SDK 27.2, 기존 bundle/CloudKit/App Group·V11 유지. 로그인 후 양 플랫폼 업로드 02 성공·Apple 처리 완료, 업로드 로그 ITMS 경고 없음 |
| 아이콘·권한·외부 SDK | 아이콘 12항목 파일/치수, iOS·Watch 1024 이미지 RGB, 개인정보 manifest 사용 사유 확인. iOS는 사진 선택기·Mac은 파일 선택창 사용, 외부 SDK 의존성 없음. iOS 소스·build 101 Production의 `UILaunchScreen` 존재 확인 |
| 문의 정보 | 사용자 확인: `goxodn@naver.com`, 개인 운영. 공개 표시명은 `PlanBase 개인 개발자`이며 법적 실명 확인을 뜻하지 않음 |
| 개인정보·지원 웹 | [개인정보처리방침](https://soraul2.github.io/easy_task/privacy.html)·[지원](https://soraul2.github.io/easy_task/support.html) 공개 완료. HTTPS 200·연락처·상호 링크·로컬 원문 SHA 일치 확인. [사이트 소스](site/) |
| 앱 내부 안내 | iOS 테마 → 앱 정보, Mac 하단 정보 버튼. 개인정보 원문·지원·이메일과 오프라인 요약. 신규 iPhone UI 검사 기본/AX5 통과. Mac 격리 앱의 정보 시트 실제 화면 확인. 실기기 사용 상태는 소유자가 수용 |
| 스토어 문구 | [한국어 설명·심사 노트](APP_STORE_METADATA_KO.md), [기계 검사 원본](metadata-ko.json). 무료·한국 첫 출시, 앱 내 구입·구독·광고 없음. 양 플랫폼 ASC 저장 후 원문 일치 대조 |
| 스크린샷 | [iPhone 4장·iPad 1장·Watch 1장·Mac 3장](screenshots/README.md), 총 9장 육안·규격·무알파 검증 및 ASC 등록·새로고침 후 수량 확인 완료. 정상 합성 예시의 격리 Debug 화면이며 최종 Release 캡처와 구분 |
| App Store Connect | iOS·Mac 1.0에 소개·키워드·지원 URL·심사 노트·비공개 심사 연락처·저작권, 이름·부제·생산성 카테고리 저장. 무료·한국만 출시 설정. 양 플랫폼 build 102 선택·저장 후 새로고침 유지 확인 |
| 심사·공개 | 12월 3일 소유자 승인 후 iOS·Mac 1.0(102) 각각 심사 제출, 새로고침 후 `심사 대기 중` 확인. 두 플랫폼 수동 출시 설정과 App Privacy URL·미수집 게시 확인. 당시 심사 승인·공개 대기. 이후 변경은 위의 최근 제출과 배포에 기록. 약관 변경·동의는 실행하지 않음 |
| 연령·계정 규정 | 설문 저장·새로고침 후 Apple 계산 4+·대한민국 전체. 무료 앱 계약 활성화됨. 한국만 출시·EU 배포 계획 없음에 근거한 DSA 응답 저장. 소유자 확인에 따른 한국 BRN 없음·타사 콘텐츠 없음 응답 저장. 한국 연락처는 소유자 이메일 인증 후 활성화됐으며 새로고침 후 연락 이메일·BRN 없음·콘텐츠 권리 없음 유지 확인 |

## App Store Connect에서 채울 항목

1. iOS와 macOS 각각 버전 `1.0`에 build 102를 선택·저장하고 새로고침 유지까지 확인했다.
   개인정보 안내 추가 전 build 101과 새 소스의 검증 기록을 구분한다.
2. 한국어 이름·부제·설명·키워드·카테고리, 저작권자, 지원 URL을 등록한다.
   첫 출시에는 업데이트의 새로운 기능 설명과 단계적 업데이트 배포를 필수로 요구하지 않는다.
3. iPhone·13인치 iPad·Mac·Apple Watch의 실제 앱 스크린샷을 올린다. 앱 미리보기 영상은 선택이다.
   같은 플랫폼에서 필요한 슬롯은 실제 Media Manager의 요구도 함께 확인한다.
4. App Privacy의 공개 개인정보처리방침 URL과 데이터 미수집 응답은 소유자 확인·위임 후
   게시·새로고침 검증을 완료했다. privacy manifest 등록과 별도의 절차다.
5. 연령 등급·콘텐츠 권리·수출 규정·DSA 상태와 필요한 국가별 정보를 확인한다.
6. 심사 연락 담당자의 이름·이메일·국제 형식 전화번호를 입력한다. 공개 지원 이메일과
   심사용 비공개 연락처는 별개다. 앱 자체 로그인이 없으므로 테스트 계정은 요구하지 않는다.
   최종 심사 노트에는 확정한 사업 모델과 실제 시험 기기·OS, 지역별 기능 차이를 반영한다.
   시뮬레이터 검사와 실제 기기 검사를 구분하고 최종 후보의 화면·기능과 다시 대조한다.
7. 사용자 결정은 무료(`price=0`)·한국(`KOR`) 첫 출시이며 앱 내 구입·구독·광고는 없다.
   실제 ASC 가격·제공 국가가 이 결정과 같은지 확인한다. 계정 계약 상태·약관 동의,
   사업자 여부와 DSA의 trader 자기 판단은 계정 소유자가 확인한다.
8. 양 플랫폼 수동 공개를 유지한 채 초안 검증과 `Submit for Review` 접수를 완료했다.
   Apple 승인 후 플랫폼별 수동 공개를 진행한다.

접근성 Nutrition Label은 현재 공식 안내상 선택 사항이다. 기기별로 모든 주요 작업을
해당 보조 기능으로 완료할 수 있는지 평가한 뒤 지원 여부를 선언한다. 이번 한 화면의
큰 글자 검사나 기존 접근성 테스트만으로 전체 앱의 VoiceOver 지원을 확정해 게시하지 않는다.

## 개인정보·연령·수출 판단 근거

앱은 기기의 SwiftData와 개인 CloudKit을 사용하고 테마 설정은 iCloud KVS로 공유한다.
광고·추적·자체 서버 및 제3자 분석 SDK는 발견되지 않았다. 개인 CloudKit 데이터는
기본적으로 사용자만 접근할 수 있고 개발자 포털에서 내용을 볼 수 없다.
소유자는 별도 수집 서버 없이 개인 iCloud를 사용하며 타사 콘텐츠를 포함·표시·이용하지
않는다고 확인하고 개인정보 응답을 위임했다. 이 근거로 App Privacy의 데이터 미수집
응답을 게시했고 새로고침 후에도 게시 시각·미수집 표시가 유지됨을 확인했다. 사용자가
직접 보낸 지원 이메일의 처리는 정책에 별도로 명시했다. 콘텐츠 권리의 타사 콘텐츠 없음
응답도 최상단 저장 후 새로고침해 유지됨을 확인했다.

최종 개인정보·콘텐츠 권리 확인 증거는 `.local/app-store-launch-20261203/asc/`의
`privacy-published-verify-05-persisted.json`, `rights-final-verify-04-persisted.json`에 보존한다.
한국 연락처 활성화와 연락 이메일·BRN 없음 보존은 소유자가 인증을 완료한 뒤
`.local/asc/kr-contact-verified-20261203T085329Z.json`에서 확인했다. 비공개 연락처나
인증 코드는 공개 문서에 기록하지 않는다.

연령 질문은 현재 앱에 공개 피드·다른 사용자와의 메시지·광고·위치 공유·내장 자유 브라우징이
없는 사실을 기준으로 답한다. 개인 메모 작성은 Apple 설문의 광범위한 UGC 배포와 구분한다.
등급은 설문 결과를 사용하며 직접 `4+`로 확정하지 않는다. Kids 카테고리를 전제로 하지 않는다.

빌드 106도 `ITSAppUsesNonExemptEncryption=false`를 유지했다. CloudKit과 SHA-256 검증 외에
백업 비밀번호 보호에 Apple의 CommonCrypto(PBKDF2)와 CryptoKit(AES-GCM)을 사용한다.
별도의 암호 알고리즘 구현이나 외부 암호 라이브러리를 앱에 포함하지 않았다.
[Apple의 암호화 문서 제출 기준](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption)에서
운영체제가 제공하는 암호 기능만 사용하는 경우를 확인했다. 향후 구현이나 배포 지역이 달라지면 적용 범위를 다시 확인한다.
DSA trader 여부·국가별 규정·소유자 계약을 에이전트가 임의로 진술하지 않는다.

## 제출용 이미지 규격

2026-12-03 Apple 공식 표를 확인했다. 최소 1장, 기기 크기별 최대 10장,
JPEG/PNG, 알파·투명도 없음. 이 프로젝트에서 사용할 후보 규격은 다음과 같다.

| 대상 | 후보 규격 | 선정 기준 |
|---|---|---|
| iPhone | 1206×2622 세로 | Dynamic Island 중간 디스플레이. 실제 ASC 필수 슬롯 추가 요구도 확인 |
| 13인치 iPad | 2064×2752 세로 | universal iPad 앱이므로 필요 |
| Mac | 1440×900 또는 2880×1800 | 공식 16:10 규격. 개인 데스크톱이나 다른 앱을 촬영하지 않음 |
| Watch | 416×496 세로 | Series 10 46mm. 모든 현지화에서 같은 크기 유지 |

화면에는 정상적인 일상 예시를 사용한다. 오류 주입·테스트용 문구, 동기화 권한 실패 배너,
개인 계정과 개인 기록을 포함한 이미지는 제출용으로 분류하지 않는다.
기존 QA 이미지를 최신 출시 바이너리 캡처로 표기하지 않는다.
현재 SDK 27.1 이상 앱에 대한 iPhone Duo 스크린샷의 2027년 4월 예고 요건도
공식 표에 있으므로 그 이후 제출 시 다시 확인한다.

## 실기기 참고 점검

소유자는 실제 사용 중인 기기 상태를 수용했다. 아래 상세 항목은 독립 검증 결과가 없는
참고 점검 목록으로 유지하며 심사 제출을 보류하는 조건으로 사용하지 않는다.
시뮬레이터·서명 검사·과거 빌드 결과는 해당 범위의 검증 기록으로 보존한다.

- TestFlight 최종 빌드 실제 설치와 기존 데이터 업그레이드, 앱 정보 링크·문의 주소 확인.
- 같은 Apple 계정의 iPhone ↔ Mac에서 작업·체크리스트·일정·템플릿·빠른 입력어·회고 사진·메모·완료 활동·종료 집중 기록 왕복.
- 오프라인 양쪽 편집 후 재연결, 중복·삭제 전파·동시 편집 경고·메모 초안 복구와 사진 누락 확인.
- 사용자 선택 위치에 백업 내보내기 및 별도 안전한 환경에 병합 복원. 앱 삭제·계정 전환은 최신 백업 후 사용자가 명시적으로 실행.
- 실제 작업/집중 알림, 허용·거부, 잠금 화면과 백그라운드 동작 확인.
- Watch 10 연결 끊김·outbox 왕복과 Watch 11 이상 독립 동기화·알림·햅틱·집중 컴플리케이션.
- 위젯 갤러리·잠금 화면 세 형태·인증·deep link, CarPlay·Watch Smart Stack 제목 노출.
- iPhone·Mac 한글 조합 입력, 큰 글자·VoiceOver와 동작 줄이기. 기존 입력 체감 문제의 최종 인수.

개인 CloudKit·실제 기기 작업은 [CloudKit 운영 절차](../CLOUDKIT_SYNC.md)와
[Watch 출시 확인](../WATCHOS.md)을 따른다. 이번 준비 과정에서 운영 데이터를 자동 변경하거나
실제 앱을 삭제·재설치하지 않는다.

## 이번 준비의 검증 기록

공개 안내 사이트는 별도 `gh-pages` commit `cfc15ad4b1e25c9ebd65d3220eb04caad309f180`의
검토된 정적 사이트 파일 5개만으로 게시했다. Pages의 `built`, HTTPS 활성화, 네 파일의
HTTP 200·원문 SHA 일치와 두 정책·지원 페이지의 독립 대조를 확인했다.
모바일 320/390px·데스크톱 화면을 확인했으며 가로 넘침이 없다. 사이트에 자체 분석
스크립트가 없고 GitHub 호스팅의 방문 IP 처리도 정책에 명시했다.

스토어 문구는 이름 5자·부제 20자·홍보 86자·키워드 93 UTF-8 bytes,
iOS 설명 1146자·Mac 설명 952자, 영어 심사 노트 iOS 3149bytes·Mac 2884bytes로 한도 안이다. 무료·한국 첫 출시와 한국어 UI를
노트에 반영했으며 실제 기기·OS 시험 기록은 최종 인수 후 추가한다. 사용자가 확인한
저작권자와 심사 연락처를 ASC에 등록했으며 비공개 전화번호를 저장소 문서에 포함하지 않는다.

근거는 `.local/app-store-launch-20261203/`의 `site-publication.json`,
`public-site-verification.json`, `independent-site-review.json`, `asset-preflight.json`에 보존한다.
새 소스 553파일을 별도 snapshot으로 고정하고 Xcode 27.2(27B52)로 전체 게이트를 실행했다.
2026-12-03 16:56:27~17:11:29 KST, exit 0·snapshot 불변이다. Debug 834통과·42skip,
Release 829통과·10skip, iOS·macOS Debug/Release와 내장 Watch·위젯·privacy 검사를 통과했다.
새 앱 정보 UI는 iPhone 17e/iOS 27.2 Simulator에서 1개 검사(기본·AX5 두 조건)가 통과했다.
원문·지원·이메일 접근, 가로 영역, 닫은 후 테마·보드 초안 보존을 확인했으며 외부 링크나
이메일을 테스트에서 실행하지 않았다. 실제 브라우저 목적지는 앞의 HTTPS 검사로 따로 확인했다.

불완전한 캘린더 캡처를 추가 점검하려고 기존 AX5 캘린더·기록 검사를 실행했으나,
캘린더 진입 전 보드의 화면 밖 필터를 바로 누를 수 있다고 가정한 준비 단계에서 실패했다.
사용자처럼 보드 영역을 스크롤해 해당 필터에 접근하도록 검사만 보완했다.
앱 코드·공통 패키지 검사 입력은 전체 게이트와 동일하며, 후속 고정 snapshot의 차이는
해당 UI 테스트 파일 1개다. 첫 실패 결과를 보존한 뒤 후속 snapshot으로
2026-12-03 17:14:39~17:20:14 KST 재검사했고 exit 0·553파일 불변을 확인했다.
`testAppInformationLinksPreserveThemeAndBoardDraft`와
`testAdaptiveLargestTextCalendarAndArchiveRemainUsable`는 xcresult 직접 추출 결과
2통과·0실패·0skip이며 iPhone 17e/iOS 27.2(24B8117) Simulator 결과다.
앱 정보 검사는 기본·AX5 두 조건을 포함한다. 이를 Mac·Watch 또는 전체 앱의 실기기
접근성·성능 통과로 확대하지 않는다.

스크린샷은 합성 일상 예시를 사용한 격리 Debug 제품의 네이티브 원본이다. 검토 후
iPhone 4장·iPad 1장·Watch 오늘 요약 1장을 RGB PNG로 보존했고 원본과의 RGB 픽셀·크기
동일성과 파일 SHA를 확인했다. 불완전한 iPhone 캘린더 1장과 Watch 빈 화면은 제외했다.
Mac은 초기 `screen_locked` 시도 근거를 보존하고 잠금 해제 후 별도 bundle ID의 격리 앱에서
보드·캘린더·메모 1440×900 화면을 촬영했다. 투명 모서리가 있는 원본 PNG와 별도로
Orca의 JPEG 옵션으로 직접 촬영한 RGB 원본 3장을 사용한다. 리사이즈·합성은 하지 않았다.
Mac 앱 정보 시트 표시 증거도 로컬에 보존했다. 모두 최종 Release·실기기 인수와 구분한다.

빌드·UI 근거는 같은 로컬 폴더의 `validation-source-manifest.json`, `full-gate-status.json`,
`full-gate-test-summary.json`, `ios-ui-summary.json`, `calendar-ui-details.json`,
`followup-source-context.json`, `followup-ui-status.json`, `followup-ui.xcresult`,
`final-independent-review.json`에 보존한다. ASC 필드 저장과 스크린샷 등록 상태는
같은 폴더 `asc/`의 실제 UI 증거로 별도 확인하며, 연령·계정 규정 증거는 `.local/asc/`에
보존한다. 12월 3일 당시 심사 제출을 완료하고 Apple 승인과 수동 공개를 기다렸다.
이후 변경 내역은 아래 날짜별 기록과 위의 최근 제출과 배포를 따른다.

양 플랫폼 1.0의 build 102 선택·저장·새로고침 증거는
`.local/app-store-launch-20261203/asc/ios-build102-selected-summary-20261203.json`과
`.local/asc/mac-build102-selected-summary-20261203T090550Z.json`이다.
기존 수동 출시·연락처·심사 노트·스크린샷 보존을 확인했고, 저장 후 공개 문구와 비공개
연락처를 다시 대조한 결과는 `asc/metadata-after-build102-selected-summary.json`에 보존한다.
업로드 성공·Apple 처리 완료·소스 불변의 후속 독립 근거는 `.local/releases/build-102/`의
`post-upload-verification.json`·`post-upload-asc-ready-verification.json`이다.

심사 접수는 `.local/app-store-launch-20261203/asc/submission-actual-ios-summary-20261203.json`과
`.local/asc/mac-actual-submit-20261203-01-persisted-full-proof.json`에서 확인했다.
루트의 별도 App Review 목록 새로고침 증거 `asc/submission-actual-review-overview-root.json`에도
iOS·macOS 1.0 각각 1개 항목과 `심사 대기 중` 상태가 함께 표시된다.

웹 정책·지원의 기준 소스는 `docs/app-store/site/`, 실제 공개 소스는 별도 `gh-pages`다.
작업 브랜치 문서를 고치는 것만으로 공개 페이지가 갱신되지는 않는다. 정책 변경 때는
정적 사이트 파일만 검토해 공개 브랜치에 반영하고 HTTP·게시본 SHA를 다시 확인한다.

## 2026-12-15 후속 확인

App Store Connect 앱 목록에서 iOS·macOS 1.0이 모두 `개발자 출시 대기 중`으로
표시됨을 읽기 확인했다. iOS 배포 화면의 선택 빌드는 102이고 수동 출시 설정을 유지한다.
이번 확인에서는 macOS 배포 화면의 선택 빌드를 별도로 다시 열어 대조하지 않았다.

CarPlay·Dynamic Island 변경은 별도 [TestFlight 1.0(103)](../releases/TESTFLIGHT_BUILD_103.md)에
업로드했다. 승인된 App Store 빌드를 교체하거나 출시·출시 취소 버튼을 누르지 않았다.
공개 출시와 새 변경의 App Store 반영은 TestFlight 업로드와 별개다.

## 2026-12-16 후속 확인

초기 로딩을 개선한 [TestFlight 1.0 (104)](../releases/TESTFLIGHT_BUILD_104.md)를 업로드한 뒤
App Store Connect의 iOS·macOS 배포 화면을 각각 확인했다. 두 플랫폼 모두 1.0 (102)가
선택돼 있고 `개발자 출시 대기 중`과 수동 출시 설정을 유지한다. 심사 빌드 교체와 공개는 수행하지 않았다.

## 2026-12-17 후속 확인

동기화 후 응답 지연을 개선한 [TestFlight 1.0 (105)](../releases/TESTFLIGHT_BUILD_105.md)를 업로드했다.
두 플랫폼의 내부 그룹 연결과 한국어 테스트 내용 저장을 확인했다. App Store Connect의 iOS와 macOS 배포 화면에서
1.0 (102)가 선택돼 있고 `개발자 출시 대기 중`과 수동 출시 설정이 유지됨을 확인했다.
심사 빌드를 교체하거나 공개 출시하지 않았다.

## 2026-12-18 후속 확인

동기화 데이터 보존과 백업·편집 안정성을 개선한 [TestFlight 1.0 (106)](../releases/TESTFLIGHT_BUILD_106.md)을 업로드했다.
두 플랫폼 모두 기존 내부 그룹(2명)에서 `테스트 중`이며 한국어 안내를 저장했다.
빌드 106을 TestFlight에 올린 시점에는 두 플랫폼 모두 1.0 (102)가 수동 출시 대기 상태였다.
이후 102의 출시 대기를 취소하고 양 플랫폼에 106으로 심사를 다시 제출했다.
같은 날 [겨울 테마 3개를 포함한 빌드 107](../releases/TESTFLIGHT_BUILD_107.md)을 내부 그룹에 배포하고 한국어 테스트 안내를 확인했다.
[기록 화면 배경을 수정한 빌드 108](../releases/TESTFLIGHT_BUILD_108.md)도 같은 내부 그룹에 배포했다.
20:15:39 KST에 두 플랫폼의 심사 빌드 106과 수동 출시 설정을 다시 확인했다.

## Apple 공식 확인 자료

- [심사 가이드라인](https://developer.apple.com/app-store/review/guidelines/): 1.5 지원 연락처, 2.1 완성도, 2.3 정확한 소개, 5.1.1 개인정보처리방침·보관/삭제.
- [제출 순서](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app): 메타데이터·빌드 선택 후 심사 항목 추가와 실제 제출을 구분.
- [스크린샷 규격](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications): 플랫폼별 크기·필수 슬롯·알파 제한.
- [개인정보 등록](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) 및 [App Privacy 응답 정의](https://developer.apple.com/app-store/app-privacy-details/).
- [CloudKit private database](https://developer.apple.com/documentation/cloudkit/ckcontainer/privateclouddatabase): 사용자 소유·기본 접근 및 개발자 포털 비공개.
- [플랫폼 메타데이터](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information) 및 [심사 정보 준비](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/).
- [연령 설문 정의](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/) 및 [비면제 암호 선언](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption).
- [접근성 Nutrition Label](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels/) 및 [iOS 27 시작 화면 요건](https://developer.apple.com/documentation/technotes/tn3208-preparing-your-apps-launch-screen-to-meet-app-store-requirements).
- [DSA trader 확인](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements) 및 [계약 처리](https://developer.apple.com/help/app-store-connect/manage-agreements/sign-and-update-agreements/).
