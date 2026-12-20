# 키보드 extension의 해제·누수 확인

VC·Coordinator·뷰가 해제되는지 확인하고 남은 객체의 보유자를 찾는 절차다.
키보드 표시·숨김 반복과 lldb 힙 집계는 `scripts/sim/`의 도구로 한다(`docs/agents/simulator-keyboard-check.md`).

## 키보드를 내렸다 올리며 `deinit` 횟수 세기

VC와 Coordinator는 `deinit`에 `logger.debug`를 남긴다. `.debug` 로그는 `log show`에 저장되지 않으므로 **미리** live stream을
띄운 뒤 키보드를 내렸다 올려 횟수를 센다. subsystem은 실제로 떠 있는 extension의 번들 ID다. `AppleKeyboards` 순서와 무관하게
Safari가 마지막에 쓴 키보드가 뜰 수 있으니 `pgrep -x HangeulKeyboard`(또는 `HangeulEnglishKeyboard`, `EnglishKeyboard`)로 먼저 확인한다.

```sh
xcrun simctl spawn <UDID> log stream --level debug \
  --predicate 'subsystem == "github.com-SNMac.SYKeyboard.HangeulEnglishKeyboard" AND eventMessage CONTAINS "deinit"' > deinit.log &
# 키보드를 N회 내렸다 올린 뒤. 로그 메시지의 "<타입명> deinit"을 세므로 VC·Coordinator·뷰가 모두 잡힌다
grep -oE "\] [A-Za-z]+ deinit" deinit.log | sort | uniq -c
```

VC와 Coordinator 4개의 횟수가 N으로 같아야 한다. VC 줄은 `BaseKeyboardViewController`가 아니라 실제 클래스 이름
(`HangeulEnglishKeyboardViewController` 등)으로 찍히므로, 카테고리 이름으로 거르면 VC가 빠진 채 Coordinator만 세게 된다.
VC의 수명주기 로그(`loadView`, `viewDidLoad`, `viewWillAppear`, `viewDidAppear`, `deinit`)는 메시지 끝에 `<주소>`가 붙으므로,
같은 VC의 생성과 해제를 주소로 짝지을 수 있다. `leaks <pid>`와 Instruments Leaks(`xctrace record --template Leaks --device <UDID> --attach …`)는
시뮬레이터 extension 프로세스에 붙지 않는다(2026-10-09: `Failed to get DYLD info for task`, `libmalloc hasn't been initialized`).
누수 0건 확인은 실기기 Instruments로 하고, 시뮬레이터에서는 위 `deinit` 횟수 일치를 근거로 적는다.
**`deinit` 횟수 일치는 VC·Coordinator·자판 뷰 단위 누수만 잡는다(#219).** VC가 정상 해제돼도 그 아래 버튼만 순환 참조로 남을 수 있고,
이때는 횟수가 모두 맞는다. 버튼·뷰에 클로저를 붙이는 변경은 `weak` 참조로 해제를 보는 테스트
(`BaseKeyboardViewControllerSymbolButtonReleaseTests`)로 확인한다. `leaks`와 달리 `xcrun lldb --batch -p <pid> -o … -o detach`는
시뮬레이터 extension 프로세스에 붙으므로(2026-12-20), 남은 객체의 보유자는 `command script import lldb.macosx.heap` 뒤
`ptr_refs <주소>`로 따라갈 수 있다. 키보드가 숨겨지면 프로세스가 일시 중단되어 표현식이 돌지 않으니 키보드를 띄워 둔 채 붙이고,
`objc_refs`는 Swift 클래스 이름(`SYKeyboardCore.SpaceButton`)을 받지 못한다.
단위 테스트에서 `UIWindow`에 올렸던 VC는 참조를 놓은 뒤 `RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))`를 돌려야 해제된다.

## 나타나기 전에 끊기는 경로(#216)

**키보드를 내리는 경로만으로는 부족하다. 나타나기 전에 끊기는 경로도 확인한다(#216).** 화면에 나타나기 전에 호스트와
연결이 끊긴 키보드 VC는, 루트 뷰(`view`)에 하위 뷰나 interaction이 붙어 있으면 UIKit이 해제하지 않는다(빈
`UIInputViewController`도 같음). 그래서 `BaseKeyboardViewController`의 루트 뷰는 XIB의 빈 `UIInputView`이고, `keyboardView`,
힌지 interaction(`UIHingeInteraction`), 전체 접근 안내는 첫 `viewWillAppear`의 `attachKeyboardViewIfNeeded()`에서 붙인다.
**`viewDidLoad` 등 첫 표시 전 경로에서 `view`에 뷰·interaction·제스처를 붙이지 않는다.** 루트를 코드로 만든 `UIInputView`로
바꾸면 붙인 뷰째 해제되지 않고(#39), 일반 `UIView`로 바꾸면 키보드가 뜨지 않는다.
확인은 메시지 작성 화면을 백그라운드에 둔 채 `sms:010`으로 다시 불러온 뒤, extension 로그의 UIKit `ViewServices` 줄
(`Received request to create view controller`, `Received request to prepare operator for disconnection`,
`Initiating deallocation for operator`)을 operator 주소로 짝지어 끊긴 VC가 모두 해제됐는지 본다. 이 줄은 Default 수준이라
`log show`에도 남는다. 힌지 interaction은 iOS 27.1 이상에서만 설치되므로 iOS 18.6만으로는 확인이 부족하다. iOS 27.x
시뮬레이터(앱과 키보드가 설정된 iPhone Duo 등)에서도 같은 확인을 한다.
