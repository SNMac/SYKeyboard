# 시뮬레이터에서 실제 키보드 확인

단위 테스트로 볼 수 없는 것을 시뮬레이터의 실제 키보드로 확인할 때 쓰는 `scripts/sim/` 도구의 사용법이다.
키보드를 띄웠다 내리기를 반복하고, 화면을 변경 전후로 비교하고, 확장 프로세스의 힙을 세고, 반복 입력 중에 입력창이 콜백을 보내는 상황을 만들고,
크래시 리포트와 로그를 저장한다.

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
- 기준 기기를 건드리지 않고 확인하려면 복제해서 쓴다. 켜 둔 키보드, 마지막에 쓴 키보드, 전체 접근 안내를 닫은 상태가 따라온다.
  원본이 꺼져 있어야 복제된다. 다른 세션이 켜 둔 기기는 끄지 않는다.
  **복제한 뒤 앱을 다시 설치한다.** 복제본의 앱과 확장은 원본 기기 폴더의 실행 파일로 뜨고 데이터도 원본 폴더에 쓴다. 다시 설치하면
  앱·확장·App Group이 복제본으로 옮겨 온다. Safari의 캐시는 다시 설치해도 원본 폴더에 쌓인다(2026-12-22, iOS 18.6).

  ```sh
  export SIM_UDID=$(xcrun simctl clone "$(bash -c 'source scripts/sim/lib.sh; sim_default_udid')" "키보드 확인용")
  scripts/sim/session.sh start
  APP="$(mktemp -d)/SYKeyboard.app"
  cp -R "$(xcrun simctl get_app_container "$SIM_UDID" github.com-SNMac.SYKeyboard app)" "$APP" && xcrun simctl install "$SIM_UDID" "$APP"
  # 확인이 끝나면
  scripts/sim/session.sh stop && xcrun simctl delete "$SIM_UDID"
  ```
- 설치된 키보드와 전체 접근 설정을 지우는 `xcrun simctl erase`는 쓰지 않는다.
- 테스트 페이지는 `scripts/sim/web/`에 있고 `xcrun simctl openurl <UDID> http://127.0.0.1:8765/<파일>`로 연다. 새 페이지도 여기에 둔다.
  `data:` URL은 `openurl`로 열리지 않는다.

## SY키보드가 떴는지 확인

**입력창에 키보드가 떴다는 것만으로는 SY키보드를 측정했다고 할 수 없다.** 비밀번호 입력창에는 시스템 키보드가 뜨고, 확장이 느려지거나
망가지면 SY키보드를 골라 두어도 시스템 키보드가 대신 뜬다. 이때도 확장 프로세스는 살아 있고 VC도 만들어진다.

- `scripts/sim/`의 도구는 측정 전에 이것을 확인하고, 아니면 이유를 말하며 실패한다. 실패한 실행의 수치는 버린다.
- 새 스크립트를 만들 때는 `lib.sh`를 source하고 측정 전에 `sim_require_keyboard <UDID>`를 부른다. 나타난 횟수는 `sim_keyboard_shows`로 센다.

  ```sh
  bash -c 'source scripts/sim/lib.sh; sim_require_keyboard "$(sim_udid)"'      # 떠 있으면 "pid 이름", 아니면 이유와 종료 코드 1
  ```
- 근거는 우리 VC가 `viewDidAppear`에서 남기는 진단 로그와 UIKit의 연결 기록이다. 프로세스가 있는지, VC가 만들어졌는지로 대신하지 않는다.
- lldb는 `detach`로 끝낸다. lldb를 `kill`하면 확장이 멈춘 채 남는다. 멈췄거나 시스템 키보드만 뜨는 확장은 `kill -9 <pid>` 뒤 다시 띄운다.

## 키보드 표시·숨김 반복

```sh
scripts/sim/kb-cycle.sh 10               # 10회 띄웠다 내린다
scripts/sim/kb-cycle.sh 10 --keep-up     # 그 뒤 한 번 더 띄워 둔 채로 끝낸다
```

- Safari의 `kb-cycle.html`을 탭 한 번에 한 사이클씩 돌리고, 페이지가 남긴 기록으로 실제 표시·숨김 횟수를 센다.
  요청한 횟수와 다르면 실패한다. 알림이 화면을 가렸거나 탭이 빗나간 경우이므로 `xcrun simctl io <UDID> screenshot <파일>`로 화면을 본다.
- `SY키보드 N회`는 SY키보드가 다 나타난 횟수다. 표시 횟수보다 적으면 실패한다. 확장이 꺼져 있었으면 첫 1회는 봐준다(프로세스가 뜨는
  동안 끝난다).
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
- 늘어난 것이 무엇이고 누가 만드는지는 아래 `남은 블록과 호출 추적`으로 본다.
- **매 구간 늘어난다고 모두 우리 누수는 아니다.** 키보드 VC 하나마다 아래가 남고 확장 프로세스가 끝나면 사라진다(2026-12-20 확인, #221).
  - `NSXPCConnection` 등: `requestSupplementaryLexicon()` 호출마다 TextInput이 lexicon 서버 연결을 새로 만들고 닫지 않는다.
    자동완성과 텍스트 대치를 둘 다 끄면 늘지 않는다. 호출을 줄이면 텍스트 대치와 연락처 이름이 늦게 반영되므로 그대로 둔다.
  - `_UITextDocumentInterface`, `_UIInputViewControllerState`, `TIDocumentState`, `TITextInputTraits`: UIKit이 VC마다 등록하고 풀지 않는다.
    빈 `UIInputViewController`에서도 같다.
  - 10240바이트 블록: objc weak 표가 커지면서 생기는 것으로, 같은 수의 5120바이트 블록이 줄어든다.

## 남은 블록과 호출 추적

힙 집계에서 매 구간 늘어난 것이 어떤 블록이고 누가 만드는지 볼 때 쓴다. 모두 떠 있는 키보드 확장에 lldb를 붙이므로 `--keep-up` 뒤에 부른다.

```sh
scripts/sim/kb-cycle.sh 3 --keep-up && scripts/sim/probe.sh "heapdump out/a.tsv"
scripts/sim/kb-cycle.sh 3 --keep-up && scripts/sim/probe.sh "heapdump out/b.tsv"
scripts/sim/kb-cycle.sh 3 --keep-up && scripts/sim/probe.sh "heapdump out/c.tsv"
scripts/sim/dumpdiff.py 4 out/a.tsv out/b.tsv out/c.tsv --save out/kept NSXPCConnection
scripts/sim/probe.sh "objdesc out/kept.NSXPCConnection.txt out/xpc.txt"
scripts/sim/trace.sh 3 out/trace.txt '^-\[NSXPCConnection (init|dealloc)'
```

- `probe.sh "<명령>" …`은 lldb를 한 번 붙여 명령을 차례로 실행한다. 명령은 `scripts/sim/resprobe.py`와 `heapsnap.py`의 머리말에 있다.
- `dumpdiff.py`는 첫 두 덤프 사이에 생겨 셋째까지 남은 블록을 그룹(클래스 이름 또는 `size:<바이트>`)별로 센다.
  해제된 자리에 같은 종류가 다시 할당되면 남은 것으로 세어지므로, 기본으로는 `전체 개수`가 두 구간 모두 늘어난 그룹만 나온다.
  `--save <접두어> <그룹>`은 그 그룹의 주소 목록을 `<접두어>.<그룹>.txt`로 남긴다.
- 주소 목록이 있으면 아래로 무엇인지 가린다.
  - `objdesc <목록> <out.txt>`: 객체의 `-description`. `NSXPCConnection`은 상대 서비스 이름까지 적는다.
  - `oslogcats <목록|all> <out.tsv>`: `os_log` 객체의 subsystem·category. category에 주소가 든 것의 수를 함께 출력한다(#221).
  - `viewchain <뷰 클래스> <표본 수>`: 인스턴스마다 window 유무와 superview 사슬. 뷰 계층 밖에 남은 뷰를 센다(#219).
    Swift 클래스는 `SYKeyboardCore.SpaceButton`처럼 모듈 이름을 붙인다.
  - `sidetables`: objc weak 표의 항목 수와 용량.
- 보유자는 `ptr_refs`로 따라간다. 출력이 걸러지지 않게 `SIM_PROBE_VERBOSE=1`을 준다.

  ```sh
  SIM_PROBE_VERBOSE=1 scripts/sim/probe.sh "command script import lldb.macosx.heap" "ptr_refs 0x600003301220"
  ```

- `trace.sh <횟수> <out.txt> ['<패턴>' …]`은 표시·숨김을 반복하는 동안 중단점에 걸린 호출의 인자와 호출 스택을 시각과 함께 적는다.
  패턴은 `os_log_create`(subsystem·category를 적는다)이거나 함수 이름 정규식이고, 생략하면 `os_log_create`·XPC 연결·입력 매니저 등록·
  lexicon 요청을 본다. 중단점에 걸릴 때마다 프로세스가 잠깐 멈추므로 자주 불리는 함수는 걸지 않는다. arm64 Mac에서만 동작한다.
- **UIKit 메서드를 추적하면 `self`의 클래스를 보고 센다.** 확장 안의 UIKit 내부 VC도 같은 메서드를 부른다. `-[UIViewController viewWillDisappear:]`에는
  우리 VC와 `_UIViewServiceViewControllerOperator`가 함께 걸린다. 끝에 나오는 클래스별 횟수에서 우리 클래스의 줄만 근거로 쓴다.

## 진단 로그를 더하거나 바꿀 때

`KeyboardDiagnostics`에 남길 값을 더하기 전에 **실제 확장에서 그 값이 갈리는지 먼저 본다.** 늘 같은 값이면 크래시 리포트에서 아무것도 가려 주지
못한다. 단위 테스트는 값을 넣어 주는 대로 통과하므로 이것을 알려 주지 않는다(2026-12-22, 사라짐 로그에 넣으려던 호출 경로 구분은 테스트 29개를
통과했지만 실제 확장에서는 35번 모두 같은 값이었다).

1. 값을 넣은 Debug 빌드를 설치하고, 값이 갈릴 상황을 각각 만든다(표시·숨김, 빠른 전환, 호스트 앱 종료 등).
2. `scripts/sim/evidence.sh <폴더>`로 받은 `diagnostics.txt`에서 값마다 몇 줄인지 센다.
3. 값이 둘 이상 나왔을 때만 제안하거나 커밋한다. 하나뿐이면 넣지 않고 그 사실을 보고한다.

## 반복 입력 중 콜백

키를 길게 눌러 반복 입력이 도는 동안 입력창이 `textWillChange`/`textDidChange`를 보내는 상황을 만든다. 반복 타이머 틱이 콜백과 겹치는
경로(#218의 틱 미루기, #198의 반복 끊김)를 바꿀 때 쓴다.

```sh
scripts/sim/hold.sh none  --key 349,647                         # 기준값: 콜백 없이 삭제 키를 3초 누른다
scripts/sim/hold.sh noop  --key 349,647 --log out/noop.log      # 초당 300번 콜백. 확장 로그에서 미룬 틱 수를 센다
scripts/sim/hold.sh write --key 349,647 --log out/write.log     # 키보드가 쓸 때마다 콜백(#198의 입력창)
scripts/sim/hold.sh noop  --before 75,706 --key 318,529 --keep  # 자판을 바꾼 뒤 글자 키. 호스트 앱을 남겨 화면을 본다
```

- `hold.sh`는 호스트 앱(`scripts/sim/callback-host/main.swift`)을 빌드해 띄우고, 입력창의 글자 수를 누르기 전후로 읽는다.
  모드와 옵션은 스크립트 머리말에 있다. 글자 수가 그대로면 실패하고 그때의 화면을 남긴다.
- **콜백은 호스트 앱이 스스로 보낸다.** `idb`는 터치를 하나만 보낼 수 있어, 키를 누르고 있는 동안 입력창을 건드려 콜백을 만들 수 없다.
- `noop`·`head`는 키보드의 쓰기와 무관하게 콜백을 보내, 틱이 `textWillChange`와 `textDidChange` 사이에 걸려 미뤄지는 경우를 만든다.
  `write`는 키보드가 쓴 글자마다 콜백을 보내는 입력창이다. 미룸은 생기지 않고, 반복이 끊기지 않는지를 본다.
- **`none`의 글자 수와 비교한다.** 콜백을 보내도 바뀐 글자 수가 기준값과 비슷하고, `--log`의 `미룸`과 `미룬 틱 실행`이 같고
  `폐기`·`대기 상한 초과`가 0이어야 한다. iPhone 13 mini / iOS 18.6에서 3초에 50\~55자이고, `noop`의 미룸은 300Hz에서 20\~31회,
  20Hz에서 3회였다(2026-12-21, 한영 키보드의 삭제 키와 영문 글자 키).
- 예시의 좌표는 한영 키보드 기본 높이의 삭제 키(349,647), 한/A 전환 키(75,706), 둘째 줄 아홉째 글자 키(318,529)다.
  다른 키보드와 높이 설정에서는 캡처에서 구한다(`화면 전후 비교`의 포인트 환산). 다른 기기는 입력창 좌표 `--field`도 바꾼다.
- 뜨는 키보드는 그 기기에서 마지막에 쓴 키보드다. 출력 끝의 확장 이름으로 확인한다.
- **`--before`의 자판 전환은 토글이다.** 한영 키보드는 마지막 언어를 기억하므로 실행할 때마다 언어가 번갈아 바뀐다.
  어느 자판에서 눌렀는지는 `--keep`으로 남긴 화면에서 확인한다.
- **한글 글자 키는 반복 중에 콜백을 받으면 반복이 끝난다**(한영 키보드 `ㅐ`: 콜백 없이 51자, `noop` 300Hz에서 1자).
  1.4.0부터의 동작이고 회귀가 아니다(원인은 #223의 검증 절). 틱 미루기는 삭제 키, 영문 글자 키, 기호 자판의 키로 본다.

## 크래시 증거 저장

```sh
scripts/sim/evidence.sh out/crash-1                                    # 최근 1시간
scripts/sim/evidence.sh out/crash-1 --since "2026-12-22 21:00:00"
/usr/bin/log show out/crash-1/system.logarchive --predicate 'process == "HangeulKeyboard"'
```

- 크래시 리포트, 모든 프로세스의 로그, 확장의 진단 로그, 기기와 앱 버전을 한 폴더에 저장한다. 10분 기록이 130MB쯤이다.
- **로그는 거르지 않고 저장하고, 읽을 때 거른다.** 예외 문구는 크래시 리포트가 아니라 로그에만 남기도 하고, 어느 subsystem에 찍히는지는 미리
  알 수 없다. 기기를 지우면 되찾을 수 없다(2026-12-22, UIKit `ViewServices`로 걸러 모은 탓에 ExtensionFoundation 크래시의 예외 문구를 잃었다).
- `session.sh stop`은 그 세션에서 앱이나 확장이 죽었으면 `~/Library/Logs/sykeyboard-sim/<시각>/`에 스스로 저장한다. 저장하지 못하면 실패하므로,
  기기를 지울 때는 `session.sh stop && xcrun simctl delete "$SIM_UDID"`로 잇는다. 세션 없이 쓴 기기는 지우기 전에 `evidence.sh`를 부른다.
- `log`는 zsh 내장 명령이기도 하므로 `/usr/bin/log`로 부른다.
