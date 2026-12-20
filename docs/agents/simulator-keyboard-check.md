# 시뮬레이터에서 실제 키보드 확인

단위 테스트로 볼 수 없는 것을 시뮬레이터의 실제 키보드로 확인할 때 쓰는 `scripts/sim/` 도구의 사용법이다.
키보드를 띄웠다 내리기를 반복하고, 화면을 변경 전후로 비교하고, 확장 프로세스의 힙을 센다.

기준 기기는 iPhone 13 mini / iOS 18.6이고, 앱이 설치되어 있고 키보드가 추가되어 있어야 한다.
탭 자동화에는 `idb`와 `idb_companion`이 필요하다.

## 준비와 정리

```sh
scripts/sim/session.sh start     # 기기 부팅, 소프트웨어 키보드 표시, 테스트 페이지 서버, idb 연결
scripts/sim/session.sh status
scripts/sim/session.sh stop      # start가 바꾼 것만 되돌린다
```

- **확인이 끝나면 `stop`한다.** `start`는 시뮬레이터의 `AutomaticMinimizationEnabled`를 끈다. 이 값이 켜져 있으면 소프트웨어 키보드가
  숨겨져 키보드 VC가 만들어지기만 하고 나타나지 않는다. `stop`이 원래 값으로 되돌리고, 띄운 프로세스를 끝내고, `start`가 켠 기기면 종료한다.
- 값을 바꾼 뒤에도 키보드가 보이지 않으면 입력 앱을 다시 띄운다.
- 다른 기기는 `SIM_UDID`로 지정한다. 포트가 겹치면 `SIM_HTTP_PORT`(기본 8765), `SIM_IDB_PORT`(기본 10921)를 바꾼다.
- 설치된 키보드와 전체 접근 설정을 지우는 `xcrun simctl erase`는 쓰지 않는다.
- 테스트 페이지는 `scripts/sim/web/`에 있고 `xcrun simctl openurl <UDID> http://127.0.0.1:8765/<파일>`로 연다. 새 페이지도 여기에 둔다.
  `data:` URL은 `openurl`로 열리지 않는다.

## 키보드 표시·숨김 반복

```sh
scripts/sim/kb-cycle.sh 10               # 10회 띄웠다 내린다
scripts/sim/kb-cycle.sh 10 --keep-up     # 그 뒤 한 번 더 띄워 둔 채로 끝낸다
```

- Safari의 `kb-cycle.html`을 탭 한 번에 한 사이클씩 돌리고, 페이지가 남긴 기록으로 실제 표시·숨김 횟수를 센다.
  요청한 횟수와 다르면 실패한다. 알림이 화면을 가렸거나 탭이 빗나간 경우이므로 `xcrun simctl io <UDID> screenshot <파일>`로 화면을 본다.
- Safari에서 마지막에 쓴 키보드가 뜬다. 어느 확장이 떴는지는 `scripts/sim/session.sh status`로 본다.
- `deinit` 횟수를 세려면 반복 전에 log stream을 띄운다(`docs/agents/leak-check.md`).
- 탭 좌표는 iPhone 13 mini의 포인트다. 다른 기기는 `SIM_TAP_X`, `SIM_TAP_Y`로 바꾼다.

## 화면 전후 비교

```sh
xcrun simctl io <UDID> screenshot before/default.png      # 같은 이름으로 after/ 에도 찍는다
scripts/sim/shotcmp.py before after --from-y 1150         # 키보드 영역만 픽셀 비교
```

- **기준 빌드를 두 번 찍어 서로 비교한다.** 같은 빌드를 같은 순서로 찍어도 가장자리 1px 줄이 달라지는 캡처가 있다(2026-12-21, 파란 리턴 키).
  흔들리는 캡처를 먼저 가려내고, 바꾼 빌드의 캡처가 기준 두 벌 중 하나와 같은지로 판정한다.
- 입력창의 커서가 깜박이므로 화면 전체는 같은 상태에서도 다르다. `--from-y`로 키보드 영역만 본다(iPhone 13 mini 세로: 1150).
- 리턴 키 종류별 화면은 `return-keys.html`로 만든다. 위쪽 영역(포인트 187, 150)을 탭할 때마다 포커스가
  default → search → go → done → send → next 입력창으로 옮겨 가고, 키보드는 내려가지 않는다.
- `idb ui tap`의 좌표는 포인트이고 캡처는 픽셀이다(iPhone 13 mini: 1080x2340px, 포인트 = px × 0.3472).
  우리 키보드의 키는 `idb ui describe-all`에 나오지 않으므로 캡처에서 좌표를 구해 누른다.

## 힙 집계

```sh
scripts/sim/kb-cycle.sh 5 --keep-up && scripts/sim/heapsnap.sh out/h0.json
scripts/sim/kb-cycle.sh 5 --keep-up && scripts/sim/heapsnap.sh out/h1.json
scripts/sim/kb-cycle.sh 5 --keep-up && scripts/sim/heapsnap.sh out/h2.json
scripts/sim/heapdiff.py 6 out/h0.json out/h1.json out/h2.json
```

- `leaks`·`heap`·`vmmap`은 시뮬레이터의 확장 프로세스에 붙지 않아 lldb로 센다. **키보드가 떠 있어야 한다.** 숨겨지면 프로세스가
  일시 중단되어 표현식이 돌지 않으므로 `--keep-up` 뒤에 찍는다.
- `heapdiff.py`의 첫 인자는 스냅샷 사이에 키보드가 뜬 횟수다. `kb-cycle.sh`가 출력하는 `표시 N회`를 넣는다(`--keep-up`이면 횟수 + 1).
- 스냅샷은 셋 이상 찍고 매 구간 늘어난 것만 본다. 첫 `kb-cycle.sh`가 준비 운동이 되어 처음 한 번만 생기는 할당이 빠진다.
- 남은 객체의 보유자는 lldb에서 `heapaddrs <클래스 이름> <최대 개수> <파일>`로 주소를 얻어 `ptr_refs`로 따라간다
  (`scripts/sim/heapsnap.py` 머리말, `docs/agents/leak-check.md`).
- **매 구간 늘어난다고 모두 우리 누수는 아니다.** 키보드 VC 하나마다 아래가 남고 확장 프로세스가 끝나면 사라진다(2026-12-20 확인, #221).
  - `NSXPCConnection` 등: `requestSupplementaryLexicon()` 호출마다 TextInput이 lexicon 서버 연결을 새로 만들고 닫지 않는다.
    자동완성과 텍스트 대치를 둘 다 끄면 늘지 않는다. 호출을 줄이면 텍스트 대치와 연락처 이름이 늦게 반영되므로 그대로 둔다.
  - `_UITextDocumentInterface`, `_UIInputViewControllerState`, `TIDocumentState`, `TITextInputTraits`: UIKit이 VC마다 등록하고 풀지 않는다.
    빈 `UIInputViewController`에서도 같다.
  - 10240바이트 블록: objc weak 표가 커지면서 생기는 것으로, 같은 수의 5120바이트 블록이 줄어든다.
