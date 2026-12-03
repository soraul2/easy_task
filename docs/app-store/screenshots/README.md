# 한국어 스토어 스크린샷 후보

2026-12-03 개인정보 없는 격리 Simulator와 고유 bundle ID의 Mac Debug 복제 앱에서
실제 앱을 실행해 캡처한 후보 9장이다.
App Store Connect에 9장 업로드·저장하고 새로고침 후 플랫폼별 수량을 확인했다.
심사 수락·공개 출시는 확인하지 않았다.

| 대상 | 파일 | 실제 크기 |
|---|---|---|
| iPhone | [보드](iphone/01-board-1206x2622.png) | 1206×2622 |
| iPhone | [활동 기록](iphone/03-archive-1206x2622.png) | 1206×2622 |
| iPhone | [펼친 회고](iphone/04-review-1206x2622.png) | 1206×2622 |
| iPhone | [메모](iphone/05-memo-1206x2622.png) | 1206×2622 |
| iPad 13인치 | [세 열 보드](ipad/01-board-2064x2752.png) | 2064×2752 |
| Apple Watch | [오늘 요약](watch/01-today-416x496.png) | 416×496 |
| Mac | [보드](macos/01-board-1440x900.jpg) | 1440×900 |
| Mac | [캘린더](macos/02-calendar-1440x900.jpg) | 1440×900 |
| Mac | [메모](macos/03-memo-1440x900.jpg) | 1440×900 |

iPhone·iPad·Watch에 사용한 제품은 기존 기능 UI 검증용 Debug 사본이며
실제 앱 메타데이터는 `1.0 (100)`이다.
build 101 준비에서 기능 입력의 동일성을 확인한 제품을 사용했다. 이번 출시 준비에서
추가한 앱 정보 UI는 이 Simulator 제품에 포함하지 않았다.

Mac은 새 앱 정보 UI를 포함한 미커밋 출시 준비 소스 553개로 빌드한 Debug 제품이다.
기준 커밋은 `d68371743f12d60e2d15af48ce27e88f398e0f9f`이며, 메타데이터는 `1.0 (101)`이지만
기존에 TestFlight로 업로드한 build 101 바이너리는 아니다. 어느 후보도 최종 Release archive의
캡처로 표기하지 않으며, 제출 직전에 최종 후보와 화면이 같은지 다시 대조한다.
앱 정보 화면의 별도 확인 이미지는 `.local/`에만 보존하고 이 후보 9장에는 포함하지 않았다.

iPhone·iPad·Watch의 원본 RGBA PNG는 모든 알파 값이 255였다. 색상·크기·모든 RGB 픽셀을 유지해
알파 채널이 없는 RGB PNG 사본을 만들었으며 자르기·리샘플링·오버레이·AI 생성은 하지 않았다.
Mac 후보는 16:10의 실제 1440×900 앱 창만 Orca의 JPEG 옵션으로 직접 캡처한
RGB 원본이다. 둥근 창 모서리에 투명도가 있는 별도 PNG 원본도 `.local/`에 보존했다.
Mac 이미지에는 바탕화면이나 다른 앱이 없으며 자르기·리사이즈·합성·보정을 하지 않았다.
모든 파일의 SHA-256과 실제 크기는 [manifest.json](manifest.json)에 있다.
원본·실행 인자·고정 바이너리 해시·픽셀 대조와 시뮬레이터 정보는
`.local/app-store-launch-20261203/screenshots/provenance.json`에 보존한다.
후속 후보 판단은 `provenance-followup.json`, Watch의 실제 실행 인자·서명·메모리 격리·
원본/RGB 검증은 같은 폴더의 `watch-provenance.json`과 `watch-isolation-evidence.txt`에 있다.

Simulator 검토에서 불완전한 상태바·하단 탭이 보인 캘린더 캡처는 이 폴더에 포함하지 않았다.
빈 Watch 화면은 참고용으로만 남겼다. 새 Watch 후보는 메모리 예시 데이터의
오늘 요약(남음 2·완료 1·일정 1)을 보여 주며 오류·테스트 문구가 없다.
실제 프로세스에서 `--ui-testing`을 확인했고 계정 로그인이나 사용자 데이터 접근은 하지 않았다.
Mac의 보드·캘린더·메모 3장은 육안 검토를 마쳤다. 복제본은 권한·위젯 플러그인·문서 및 URL 연결·
이관 리소스를 제거했고 `--ui-testing` 메모리 예시 데이터만 사용했다. 모든 입력은 background로
전달됐으며 캡처 후 해당 복제 앱만 정상 종료했다. 격리·원본 보존·캡처 출처·종료 검증은
`.local/app-store-launch-20261203/macos-capture/capture-status.json`, 이미지별 원본 및 SHA 대조는
`.local/app-store-launch-20261203/screenshots/macos/capture-manifest.json`에 보존한다.

규격은 [Apple 공식 표](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)를
따른다. iPhone·iPad·Mac 후보와 Watch 후보 1장을 확보했으며,
실제 App Store Connect의 필수 슬롯과 이미지 수락 여부도 확인해야 한다.
