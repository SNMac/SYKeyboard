# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

이 문서는 이 저장소에서 Claude Code가 작업할 때 따라야 할 프로젝트별 지침이다. 변경 전후의 동작을 가능한 한 검증한다.

## 프로젝트 개요

- SY키보드는 iOS 16+용 한글/영문 커스텀 키보드 앱이다.
- 메인 앱(`SYKeyboard/`)은 SwiftUI 기반 설정/안내 화면이다.
- 키보드 확장(`Keyboards/HangeulKeyboard/`, `Keyboards/EnglishKeyboard/`, `Keyboards/HangeulEnglishKeyboard/`)은 UIKit 기반이다.
- 공통 키보드 UI와 입력 보조 기능은 `Modules/SYKeyboardCore/`에 있다.
- 한글 입력 조합 로직은 `Modules/HangeulKeyboardCore/Domain/`에 있으며, 나랏글/천지인/두벌식 Processor와 Automata 테스트가 중요하다.
- 영문 키보드 로직은 `Modules/EnglishKeyboardCore/`에 있다.
- 한영 통합 키보드 VC는 `Modules/HangeulEnglishKeyboardCore/`에 있으며 한글·영문 Core의 Adapter를 함께 쓴다.
- 공통 XIB, 색상, 리소스는 로컬 SPM 패키지 `SYKeyboardAssets/`에서 제공한다. Core 코드가 쓰는 로컬라이징
  문자열도 이 패키지의 `Localizable.xcstrings`에 두고 `SYKBDAssets.bundle`로 읽는다.
- 외부 의존성은 SPM으로 관리하며 Firebase, Google Mobile Ads, Meta mediation이 포함된다.

## 아키텍처

**세 개의 키보드 extension이 하나의 Base 컨트롤러를 공유한다.**

```
UIInputViewController
└── BaseKeyboardViewController          (SYKeyboardCore, ~1900줄, 입력 흐름의 중심)
    ├── HangeulKeyboardCoreViewController → HangeulKeyboardViewController
    ├── EnglishKeyboardCoreViewController → EnglishKeyboardViewController
    └── HangeulEnglishKeyboardCoreViewController → HangeulEnglishKeyboardViewController
```

`BaseKeyboardViewController`가 텍스트 프록시 조작, 제스처, 자동완성, undo/redo, 높이·한손 모드,
`textWillChange`/`textDidChange` 동기화를 전담한다. 각 하위 VC는 `open` 프로퍼티/메서드
(`primaryKeyboardView`, `primaryKeyboardViews`, `updateKeyboardType()`, `shouldDeferUndoRedoCommit`,
`smartQuoteRule` 등)를 오버라이드해 언어별 차이만 주입한다. **언어 공통 동작을 하위 VC에 복제하지 말고
Base에 두거나 Policy로 분리한다.**
후보 탭 처리·전송 기록·후보 삭제 확인은 `SuggestionSelectionCoordinator`, 클립보드 패널·pasteboard 동기화는
`ClipboardHistoryCoordinator`, 삭제 touchDown·반복 삭제·삭제 드래그·삭제 확정 파이프라인은 `TextDeletionCoordinator`,
undo/redo 기록·확정·적용은 `UndoRedoCoordinator`가 맡는다. 넷은 VC 계층 보조 타입이라 `Presentation/ViewController/Utils/`에 있고
VC를 `weak` Host 프로토콜(`SuggestionSelectionHost`, `ClipboardHistoryHost`, `TextDeletionHost`, `UndoRedoHost`)로 역참조하며,
프록시는 Host가 노출하는 `textDocument`만 쓴다. 삭제 파이프라인의 프록시 쓰기는 VC의 `open` 메서드(`deleteText`,
`deleteButtonPanDeleteText` 등)를 거치므로 하위 VC 오버라이드가 그대로 불린다.

**언어별 입력 로직은 Adapter를 통해 들어온다.**
`HangeulKeyboardInputAdapter` / `EnglishKeyboardInputAdapter`가 VC와 Domain 사이의 유일한 경계다.
한글 Adapter는 `HangeulProcessable`(나랏글/천지인/두벌식 Processor) → `HangeulAutomata` 순으로 위임하고,
`CompositionResult`(committed/composing/consumedCommittedCount) · `DeleteResult` · `SpaceInputResult`를 반환한다.
VC는 이 값만 보고 프록시를 갱신하므로, 조합 규칙 변경은 Processor/Automata에서 끝내야 한다.

**한영 통합 키보드는 어댑터 2개 + Coordinator 조합이다.**
`HangeulEnglishKeyboardCoreViewController`(`HangeulEnglishKeyboardCore`)가 두 Adapter를 함께 들고,
`HangeulEnglishKeyboardModeCoordinator`(+ `KeyboardLanguageModePolicy`)가 현재 언어 모드를 결정한다.
`primaryKeyboardView`는 모드에 따라 다른 Adapter의 뷰를 돌려주고, `primaryKeyboardViews`는 양쪽 전부를 돌려준다
(전환 버튼·레이아웃 갱신이 이 차이에 의존한다).
Core 모듈은 Firebase를 모르므로 시작 언어 판정 기록은 빈 `open` 훅 `languageModeDecisionDidResolve(requiresLatinInput:resolved:)`로
내보내고, extension의 `HangeulEnglishKeyboardViewController`가 오버라이드해 Crashlytics에 남긴다.

**분기 로직은 Policy로 뽑혀 있다.**
`Modules/SYKeyboardCore/Presentation/Utils/Policies/`의 `KeyboardHeightPolicy`,
`KeyboardGesturePolicy`, `KeyboardSmartInputPolicy`, `KeyboardPeriodShortcutPolicy`,
`CursorDragAccelerationPolicy`, `KeyboardSuggestionSelectionPolicy` 등은 UI 의존 없는 순수 타입이고
각각 대응하는 테스트가 있다. **새 규칙/임계값은 VC 안에 if로 넣지 말고 Policy에 추가하고 테스트한다.**

**자동완성은 `SuggestionController` 한 곳으로 모인다.**
`LexiconPredictiveTextEngine`(UILexicon), `TextCheckerPredictiveTextEngine`(UITextChecker),
`NGramPredictiveTextEngine`(학습형), `MathExpressionCompletionEvaluator`(수식)가
`PredictiveTextProvider`로 붙고 `SuggestionBarView`가 표시한다. 후보 탭은 `SuggestionSelectionCoordinator`가 받는다.

**뷰 계층**: `KeyboardView`(XIB, `SYKeyboardAssets` 번들에서 로드) 안에 `SuggestionBarView` +
primary/symbol/numeric/tenkey 레이아웃이 들어간다. 레이아웃은 `*KeyboardLayoutProvider` 프로토콜 구현체이며
`StandardKeyboardView` / `FourByFourKeyboardView` / `FourByFourPlusKeyboardView`를 베이스로 한다.

**저장소**: 앱과 3개 extension은 App Group(`DefaultValues.groupBundleID`) suite의 `UserDefaults`를
`UserDefaultsManager`로 공유한다. 모듈별 `UserDefaultsKeys+Extension` / `DefaultValues+Extension`으로 확장하며,
`SYKeyboardTests/Storage/UserDefaultsContractTests.swift`가 키 계약을 지킨다.
extension 프로세스 로컬 상태는 `KeyboardExtensionLocalStateStore`에 둔다.

**텍스트 프록시는 `textDocument`(`CachingTextDocumentProxy`)로만 읽고 쓴다.**
`textWillChange`/`textDidChange`는 `withReadCaching`으로 같은 값을 한 번만 읽고, 쓰기 메서드가 캐시를 비워
쓰기 뒤에는 새 값을 읽는다. 앞·뒤 문맥 스냅샷은 `textDocument.contextSnapshot`으로 읽는다. `textDocumentProxy.insertText` 등을 직접 부르면 그 쓰기는 캐시를 비우지 않는다.
하위 VC가 `textWillChange`/`textDidChange` 오버라이드에서 `super` 호출 뒤에 프록시를 읽으면 오버라이드 본문도
`withReadCaching`으로 감싼다.
`textDocumentProxy`라는 이름은 `BaseKeyboardViewController.swift`에서 `textDocument`를 만드는 한 줄에만 나온다.
`scripts/check-conventions.sh`가 커밋 전에 검사한다.

**`textWillChange` 반환과 `textDidChange` 진입 사이에는 텍스트 프록시를 읽지도 쓰지도 않는다(#218).**
UIKit이 그 사이에 XPC 스레드에서 잠금 없이 문서 상태를 교체해, 이때의 접근은 `_controllerState`에서 크래시한다.
두 콜백 안은 XPC 스레드가 메인 스레드를 기다리므로 안전하다. 반복 타이머 틱은 `TextDeletionCoordinator`가
`textDidChange` 끝으로 미룬다(`beginAwaitingTextDidChange()` → `deferRepeatTickIfAwaitingTextDidChange(for:)` →
`finishAwaitingTextDidChange()`, 삭제 드래그 가장자리 틱은 `handleEdgePan(to:)`(#226)). 프록시를 건드리는 타이머 경로를 새로 넣을 때는 같은 대기를 거치게 하고,
`textWillChange`가 오면 반복을 멈추는 방식으로 풀지 않는다. 키보드가 쓴 글자마다 콜백을 보내는 입력창에서 반복이 끊긴다(#198).

**`textWillChange`·`textDidChange`에서 `UIImage(systemName:)`을 부르지 않는다(#226).** UIKit의 fallback trait 전역이 해제된 객체를
가리킨 채 남아 있으면 이 조회가 크래시한다. 두 콜백에서 바뀌는 이미지는 버튼을 만들 때 준비해 둔다(`ReturnButton`, `SpaceButton`, `ShiftButton`, `SwitchButton`).

## 작업 원칙

- **기존 구조와 네이밍을 먼저 따른다. 불필요한 아키텍처 변경이나 대규모 이동은 하지 않는다.**
- 파일을 수정하기 전에 관련 파일과 인접 구현을 읽는다.
- **기존 키보드 기능, 입력 흐름, 버튼 이벤트 타이밍은 명시 요청 없이 바꾸지 않는다. 기능 추가나 버그 수정은 현재 동작을 보존하는 방식으로 먼저 설계하고, 기존 동작 변경이 꼭 필요하면 사용자에게 확인한다.**
- **롤백·복원 작업은 기준 커밋과 그 이전 이력에서 실제 동작을 확인하고, 요청된 범위만 복원한다. 이전부터 존재한 버그·제약이나 개선 가능성은 이번 변경으로 생긴 회귀와 구분하며, 사용자가 명시적으로 요청하지 않은 기존 동작 개선을 같은 작업에 포함하지 않는다.**
- 코드 리뷰에서 더 안전하거나 일관된 구현이 제안되어도 바로 수정하지 않는다. 먼저 해당 동작이 이번 diff에서 발생한 회귀인지 과거 커밋과 실제 재현으로 확인하고, 기존 동작이었다면 별도 변경으로 분리하거나 사용자에게 범위 확대를 확인한다.
- **한글 입력, 삭제, 조합 상태, 커서 이동, 스페이스/리턴 동작 변경은 회귀 위험이 높으므로 테스트를 추가하거나 기존 테스트를 실행한다.**
- 현재 확인된 환경에서 `UIInputViewController.selectionWillChange(_:)`와 `selectionDidChange(_:)`는 호출되는 경우를 관찰하지 못했다. 커서/selection 상태 동기화를 이 콜백에만 의존하지 않는다. iOS 자체 문제이거나 아직 확인하지 못한 호출 조건일 수 있으므로, 관련 동작을 변경할 때는 실제 입력 앱에서 다시 확인한다.
- 현재 확인된 환경에서 focus 중인 텍스트 필드 변경, 사용자의 텍스트 필드 탭, 커서 이동 시 `UIInputViewController.textWillChange(_:)`와 `textDidChange(_:)`가 호출된다. 외부 텍스트 컨텍스트 변경에 따른 `inputBuffer`, 자동완성 후보, undo/redo 상태 동기화는 이 콜백 경로를 함께 확인한다.
- 키보드 확장은 메모리/높이/입력 지연에 민감하다. 무거운 작업, 불필요한 비동기 체인, 빈번한 재생성은 피한다.
- 앱 설정과 키보드 확장은 `UserDefaultsManager`와 `DefaultValues`를 공유한다. 설정 키 변경 시 앱/확장/Core 양쪽 영향을 확인한다.
- Firebase, AdMob, entitlements, bundle identifier, provisioning, `GoogleService-Info.plist`, `Secrets.xcconfig` 관련 변경은 사용자가 명시적으로 요청한 경우에만 한다.
- 사용자가 만든 변경이 있을 수 있으므로 작업 전후 `git status --short`로 범위를 확인하고, 무관한 변경은 되돌리지 않는다.
- 리뷰·판별·상태 확인 요청은 `cherry-pick`, `merge`, `rebase`, `squash`,
  `reset`, 브랜치 전환, push, PR 생성 권한을 포함하지 않는다. 사용자가 명시한
  통합 순서와 브랜치/worktree 제약을 그대로 지키고, 다음 단계가 명시적으로
  요청되기 전에는 읽기 전용 확인에 머문다.
- 자동완성 후보 목록(`SuggestionBarView`)의 스크롤, 선택 방식, divider, 하이라이트, 가장자리 표시를 바꾸기 전에
  `docs/architecture/자동완성 로직.md`의 `10. SuggestionBar 표시 제어`를 읽는다. 터치 중재는 `UIScrollView` 기본 동작에 맡기고,
  선택 방식은 후보가 넘치는지(`isSuggestionAreaScrollable`) 하나로만 가른다.

## 작업 인프라

- 외부 라이브러리·프레임워크·Apple SDK의 API 사용법, 설정, 버전별 차이를 확인해야 할 때 Context7 MCP로 현재 문서와 권장 사용법을 확인한다.
- Context7 MCP가 응답하지 않거나 사용량 초과 등으로 사용할 수 없거나 필요한 정보를 찾지 못해도 작업을 중단하지 않는다. 우선 기존 지식을 바탕으로 계속 진행하고, 기존 지식만으로 해결하기 어려울 때 공식 문서를 확인한다. 최종 응답에는 Context7을 사용하지 못한 이유와, 대체 출처를 확인했다면 실제로 확인한 출처를 명시한다.
- 기계적으로 확인할 수 있는 규칙은 `scripts/check-conventions.sh`가 검사한다(프록시 직접 접근, `Logger` category, scheme `RemotePath`,
  마크다운 물결표). `.githooks/pre-commit`이 커밋마다 staged 변경을 검사하며, 클론마다 한 번 `git config core.hooksPath .githooks`로 켠다.
  브랜치 전체는 `scripts/check-conventions.sh --base origin/develop`으로 본다. 새 규칙을 기계적으로 확인할 수 있으면 이 문서에 확인 명령을
  적는 대신 그 스크립트에 검사를 더하고, 이 문서에는 규칙과 이유만 둔다.
- 이 문서가 저장소 에이전트 지침의 단일 기준이다. `.github/copilot-instructions.md`는 GitHub Copilot 코드 리뷰 지침이며 프로젝트 구조와 일반 개발 규칙은 이 문서를 참조하므로, 이 문서의 규칙을 바꾸면 해당 항목도 함께 확인한다.

## 이슈 관리

- 현재 작업 관리와 진행 추적은 Linear를 사용한다.
- 새 이슈 등록은 GitHub Issue에만 한다.
- Linear에는 GitHub Issue에서 파생된 작업 추적, 상태 관리, 연결 정보 정리에 집중한다.
- 새 이슈 생성을 요청받으면 기본 생성 위치를 GitHub Issue로 판단하고, Linear 이슈 생성은 사용자가 명시적으로 요청한 경우에만 한다.
- GitHub Issue는 `.github/ISSUE_TEMPLATE/feature-issue-template.md` 템플릿을 사용한다.

### Crashlytics 크래시 이슈

Crashlytics 크래시는 별도의 분류 봇이 Notion `SY키보드 크래시 트리아지` DB에 분석해 올리고 GitHub Issue를
만든다(본문 끝 `<!-- crashlytics-issue: ... -->` 주석). 봇의 reconcile 단계가 매일 이슈·PR 상태를 보고
Notion 행과 Crashlytics 이슈를 정리하므로, **사람이 할 일은 수정 PR 본문에 `Closes #번호`를 넣는 것뿐이다.**

- 수정 PR의 `## #️⃣ 연관된 이슈`에 `- Closes #180`처럼 쓰고 `develop`에 머지한다. 기본 브랜치가
  `develop`이라 머지하면 이슈가 자동으로 닫힌다. 크래시 수정 PR은 이슈를 끝내는 PR이므로 `PR 규칙`의 `Closes` 기준과 같다.
- 봇은 이슈를 닫은 PR의 merge commit을 Notion `수정 커밋`에 적고 행을 `게시됨` → `배포 대기`로 옮긴다.
  `develop`을 `main`에 머지하면(App Store 제출 시점) Crashlytics 이슈를 닫고 행을 `종료`로 옮긴다.
- PR 없이 커밋으로 바로 고쳤으면 Notion 행의 `수정 커밋`에 커밋 SHA만 적는다. 이후는 같다.
- **Notion 상태를 손으로 바꾸지 않는다.**
  - `배포 대기`로만 바꾸고 `수정 커밋`을 비우면 확인할 커밋이 없어 행이 멈춘다.
  - `종료`로 바꾸면 reconcile이 그 행을 더 보지 않아 Crashlytics 이슈가 열린 채 남는다. 열린 이슈는
    회귀로 표시되지 않아 같은 크래시가 다시 나도 재분석되지 않는다.
- `대기` 행의 근거 파일이 `분석 기준 커밋` 뒤에 바뀌면(`근거 코드 변경`에 값이 있는 행) `승인`해도 게시되지 않고 보류되며,
  다음 09:17 KST triage가 최신 `develop`으로 다시 분석하면서 `결정`이 비워진다. 그런 행은 재분석 결과를 본 뒤 결정한다.
  판정 규칙과 실행 일정은 봇 저장소(`SNMac/SYKeyboard-triage-bot`) README의 `운영`에 있다.

### Crashlytics 비치명 이벤트

진단 로그와 custom key는 크래시 리포트에 붙어서만 올라간다. 크래시 없이 지나간 이상 상태가 현장에서 일어나는지 보려면
`KeyboardDiagnostics.reportNonFatal(_:info:)`로 비치명 이벤트를 보낸다(첫 사례: #218의 `textDidChange` 대기 상한 초과).

- 가정이 깨졌거나 보호가 풀린 경우만 보낸다. 반복 틱 미룸 같은 정상 동작은 보내지 않는다.
- 이벤트는 종류(`NonFatalEvent.code`)마다 프로세스에서 한 번만 나간다. Crashlytics가 호출 스레드의 스택을 수집하고
  세션마다 최근 8개만 보관하기 때문이다. 이슈는 domain과 code로 묶이므로 배포한 `code`는 바꾸지 않고 새 종류는 새 `code`로 추가한다.
- 진단 로그와 같이 입력 텍스트, 그 일부, 정확한 길이를 넣지 않는다. 횟수와 시간은 `bucket`·`elapsedBucket` 구간으로 넣는다.
- **분류 봇은 `FATAL`만 가져온다.** 비치명 이슈는 Notion 행과 GitHub Issue로 넘어오지 않으므로 Crashlytics 콘솔에서 직접 본다.
- Crashlytics 건수를 조회할 때는 `issueErrorTypes`로 `FATAL`과 `NON_FATAL`을 나눠 센다. 거르지 않은 집계는 둘을 합친 수라 크래시 건수로 보고하지 않는다.

## Agent skills

### Issue tracker

GitHub Issues(`SNMac/SYKeyboard`)에 두고 `gh`로 다룬다. 새 이슈는 명시적 허락을 받은 뒤 템플릿에 맞춰 만든다. See `docs/agents/issue-tracker.md`.

### Triage labels

기본 역할 이름 5개(`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`)를 그대로 쓴다. See `docs/agents/triage-labels.md`.

### Domain docs

single-context(루트 `CONTEXT.md` + `docs/adr/`). See `docs/agents/domain.md`.

## 출시 기준점과 마이그레이션

- 버전·빌드번호는 `Common/Configs/Version.xcconfig`의 `VERSION`/`BUILD_NUMBER`다. 태그는 없다.
- App Store에 배포된 빌드는 아래뿐이다. `main`에 머지된 다른 빌드와 TestFlight 빌드는 App Store에
  나가지 않았다(예: 1.6.0 `202603121`~`202603125`).

  | 버전 | 빌드번호 |
  |---|---|
  | 1.6.0 | 202603151 |
  | 1.6.1 | 202603172 |
  | 1.6.2 | 202603173 |
  | 1.6.3 | 202603192 |
  | 1.7.0 | 202609303 |
  | 1.7.1 | 202610021 |
  | 1.7.2 | 202610131 |
  | 1.7.3 | 202610261 |
  | 1.7.4 | 202611291 |

- 저장소 키, 저장 형식, 학습 데이터의 의미를 바꿀 때는 **이 표의 빌드가 만든 데이터**를 기준으로
  마이그레이션 필요 여부를 판단한다. 마지막 배포 빌드 이후 `develop`에서 처음 생긴 데이터라면 영향은
  TestFlight 테스터뿐이다. 이 경우 마이그레이션 생략 여부를 사용자에게 확인하고 PR에 영향 범위를 적는다.
- 데이터가 어느 빌드부터 생겼는지는 도입 커밋을 찾은 뒤 그 시점의 빌드번호를 본다.

  ```sh
  git log --format='%h %ad %s' --date=short -S '<키 이름>' -- Modules | tail -1
  git show <커밋>:Common/Configs/Version.xcconfig | grep -E 'VERSION|BUILD_NUMBER'
  ```

  빌드번호가 여러 커밋에 걸쳐 재사용된 적이 있다. 1.6.0 `202603151`은 3/10 커밋에도 붙어 있지만
  배포된 것은 3/15 이후 빌드다. 예: TextChecker 학습 목록(`learnedWords`)은 3/12 `7b903d0a`부터 있어
  모든 App Store 사용자에게 있다.
- 새 버전을 App Store에 배포했다고 사용자가 알려 주면 이 표에 버전·빌드번호를 추가한다.

## PR 규칙

- PR 제목은 `Type/#이슈번호 제목` 형식을 사용한다. `Type`은 커밋 메시지 타입을 그대로 쓰되 첫 글자를 대문자로 한다.
  - `Feat/#46 한영 통합 키보드 추가`
  - `Fix/#44 NGram 단어 중복 저장 수정`
- PR 본문은 `.github/pull_request_template.md` 템플릿을 사용하고, 연관된 이슈·작업 내용·검증 항목을 채운다.
- 이미 올린 PR·이슈 본문은 통째로 다시 쓰지 않고 `scripts/gh-body-patch.py`로 바꿀 부분만 고친다. 웹에서 넣은 스크린샷 같은 내용이
  사라지지 않게 하려는 것이다. 이 도구가 바뀐 줄의 물결표와 본문을 받은 뒤의 다른 변경도 확인한다.
- 연관된 이슈는 이 PR로 이슈가 끝나면 `- Closes #번호`, 일부만 다루거나 참조만 하면 `- #번호`로 쓴다.
- PR을 올릴 때 연관된 이슈의 체크리스트에서 이 PR로 끝난 항목을 `scripts/gh-body-patch.py`로 체크한다.
- Crashlytics 크래시 이슈를 고치는 PR은 연관된 이슈에 `Closes #번호`를 쓴다(`이슈 관리` > `Crashlytics 크래시 이슈`).
- 스크린샷 항목은 화면이 바뀌는 작업에만 채운다. UI 변경이 없으면(로직·저장 형식·테스트·문서만 바뀐 경우)
  `## 📸 스크린샷` 섹션을 표까지 통째로 빼고 PR을 올린다. 빈 표나 `-`로 남기지 않는다.
- 검증 항목에는 실제 실행한 빌드/테스트 명령과 결과를 적고, 실행하지 못한 항목은 이유를 함께 남긴다.
- **PR을 만든 뒤 리뷰가 실제로 돌았는지 리뷰 본문으로 확인한다.** Copilot 리뷰는 할당량이 모자라면 리뷰하지 못했다는 한 줄만 남기므로,
  리뷰 건수만 보면 리뷰를 받은 것처럼 보인다(#223 등 2026-10\~12의 여러 PR이 그렇게 머지됐다). 돌지 않았으면 사용자에게 알리고
  로컬 `/code-review`로 대신할지 확인한다.

  ```sh
  gh pr view <번호> --json reviews --jq '.reviews[] | "\(.author.login): \(.body[0:80])"'
  ```
- **PR을 올리기 전과 머지하기 전에, 대상 브랜치 이력에서 의미가 있는 커밋만 남도록 브랜치를 정리한다.** PR은 merge commit으로
  합쳐져 브랜치의 커밋이 그대로 `develop` 이력이 되므로, 정리는 머지 전에 PR 브랜치에서 끝낸다.
  - 남기는 커밋: 그 자체로 한 가지 목적을 끝낸 변경. `fix`·`test`·`docs`로 나눈 커밋은 각각 남긴다.
  - 합치는 커밋: 리뷰 반영, 오타·누락 보완, 되돌린 시도, WIP. 고치는 대상 커밋에 합친다. 리뷰 중에 쌓인 보완 커밋도 머지 전에 다시 합친다.
  - 최신 `develop`은 머지 커밋으로 가져오지 않고 리베이스로 따라간다.
  - 보완은 `git commit --fixup=<대상 커밋>`으로 쌓고 아래처럼 합친다(`-i` 없이 동작한다). 브랜치가 더한 변경이 합치기 전후로 같아야 한다.

    ```sh
    BEFORE=$(git rev-parse HEAD)
    git rebase --autosquash origin/develop
    git log --oneline origin/develop..HEAD      # develop에 남을 커밋 목록
    # 브랜치가 더한 변경의 지문. 두 줄의 값이 같아야 한다(그사이 develop이 움직였어도 같다)
    git diff -U0 origin/develop..."$BEFORE" | git patch-id --stable
    git diff -U0 origin/develop...HEAD | git patch-id --stable
    git push --force-with-lease                  # 이미 올린 PR 브랜치일 때
    ```

    `-U0`을 빼면 주변 줄까지 지문에 들어가, `develop`이 근처 줄을 바꾼 것만으로 값이 달라진다.

## 코드 스타일

- Swift 5 프로젝트이며 Xcode 27.1 이상을 기준으로 한다. 현재 production 코드가
  iPhone Duo 힌지 API(`UIHingeInteraction`, `UIHinge.Status`) 등 iOS 27.1 SDK 심볼과
  `UIGlassEffect` 등 iOS 26 SDK 심볼을 직접 참조하므로, `#available`만으로
  그보다 낮은 Xcode SDK에서 컴파일되지 않는다. Xcode Cloud 워크플로도 27.1 이상을 쓴다.
  `SYKeyboardAssets` 패키지는 `swift-tools-version: 6.0`을 사용한다.
- deprecated API의 신규 사용은 지양하고, 현재 지원되는 권장 API를 우선한다. 기존 deprecated API를 수정할 때도 변경 범위와 호환성을 확인해 가능한 경우 권장 대체 API로 전환한다.
- 기존 스타일처럼 `// MARK: -` 섹션, 명확한 접근 제어, 짧은 한국어 주석을 유지한다.
- Swift, Foundation, UIKit, SwiftUI가 제공하는 표준 API를 우선 사용한다. 예를 들어 UIKit gesture의 위치/속도처럼 프레임워크가 직접 제공하는 값이 있으면 별도 프레임워크 import나 직접 계산보다 이를 먼저 검토한다.
- SwiftUI 설정 화면은 `@AppStorage(..., store: UserDefaultsManager.shared.storage)` 패턴을 따른다.
- UIKit 키보드 UI는 `BaseKeyboardViewController`, `ButtonStateController`, gesture controller, layout provider 프로토콜의 책임을 유지한다.
- 입력 로직은 UI에 섞지 말고 `HangeulProcessable`, `HangeulAutomata`, 각 Processor 쪽에 둔다.
- 로컬라이징 문자열은 가능한 한 String Catalog(`.xcstrings`)를 사용한다.
- 문자열 안에서 설정·버튼 이름을 인용할 때 한국어(원문 키)는 작은따옴표 `'이미지도 기록'`, 영어 값은
  둥근 큰따옴표 `“Include Images”`를 쓴다. 영어에 곧은따옴표(`'`, `"`)를 인용 용도로 쓰지 않는다.
- 새 설정값을 추가할 때는 관련 `UserDefaultsKeys`, `DefaultValues`, 앱 설정 화면, 키보드 런타임 반영 위치를 함께 확인한다.
- `BaseKeyboardViewController`에서 접착 코드를 뺄 때는 extension 파일 분리(`private` → `internal`)가 아니라 상태를 소유하는
  Coordinator + `weak` Host 프로토콜 방식(#184·#185)을 따른다. Host는 `weak var host`와 `guard let host`로만 쓰고
  `unowned`를 쓰지 않는다. VC의 `private` 메서드를 감싸는 Host 요구사항은 `refresh…`/`…LastEdit`/`interrupt…`처럼 VC 메서드와
  다른 이름으로 선언하고 같은 파일의 Host 채택 extension이 한 줄로 전달하며, VC 저장 프로퍼티를 `internal`로 올리지 않는다.
  Coordinator는 `textDocument`를 저장하지 않고 호출마다 `host.textDocument`로 읽고, 클로저·타이머 sink는 `[weak self]`로 캡처하며
  `deinit`에 로그를 남긴다. 새 Coordinator는 해제 테스트(참조를 놓은 뒤 `weak == nil`)를 함께 추가한다.
- 버튼에 `addAction`하는 `UIAction` 클로저가 그 버튼을 쓰면 `[weak button]`으로 캡처한다. 강하게 캡처하면 버튼 → 액션 → 클로저 → 버튼
  순환 참조가 되어, VC와 Coordinator가 해제돼도 그 버튼이 하위 뷰·제약·제스처째 남는다(#219). 버튼 종류(`button.type`)는 기호 자판
  전환으로 바뀌므로 등록 시점 값으로 캡처하지 않고 탭 시점에 읽는다.
- `Logger`·`OSSignposter`의 category에는 객체 주소처럼 인스턴스마다 달라지는 값을 넣지 않는다. 시스템이 subsystem·category 쌍마다
  `os_log` 객체를 만들어 프로세스가 끝날 때까지 보관하므로, 키보드를 띄울 때마다 새로 생기는 타입에서는 표시 횟수만큼 메모리가
  쌓인다(#221). category는 `String(describing: type(of: self))`나 고정 문자열로 두고, 인스턴스를 구분해야 하면
  `BaseKeyboardViewController`의 `instanceLogTag`처럼 로그 메시지에 넣는다.
  `scripts/check-conventions.sh`가 커밋 전에 검사한다.

## 주요 디렉터리

- `SYKeyboard/App/`: 앱 진입점, Firebase/AdMob 초기화.
- `SYKeyboard/Presentation/`: SwiftUI 설정, 안내, 미리보기 화면.
- `SYKeyboard/Storage/`: 앱 타깃의 UserDefaults 확장.
- `Keyboards/HangeulKeyboard/`: 한글 키보드 extension 진입점과 리소스.
- `Keyboards/EnglishKeyboard/`: 영문 키보드 extension 진입점과 리소스.
- `Keyboards/HangeulEnglishKeyboard/`: 한영 통합 키보드 extension 진입점과 리소스.
- `Modules/SYKeyboardCore/`: 공통 키보드 UI, 버튼, 제스처, 자동완성, 저장소 기본 타입.
  - `Presentation/Utils/Policies/`, `Presentation/Utils/Coordinators/`(`HangeulEnglishKeyboardModeCoordinator`): UI 의존 없는 순수 정책·모드 결정 타입.
  - `Presentation/ViewController/Bases/`: `BaseKeyboardViewController`만. `Presentation/ViewController/Utils/`: VC 계층 보조 타입
    (`SuggestionSelectionCoordinator`, `ClipboardHistoryCoordinator`, `TextDeletionCoordinator`, `UndoRedoCoordinator`, `CachingTextDocumentProxy`).
- `Modules/HangeulKeyboardCore/`: 한글 오토마타, 입력 Processor, 한글 키보드 View.
- `Modules/EnglishKeyboardCore/`: 영문 키보드 View와 저장소 확장.
- `Modules/HangeulEnglishKeyboardCore/`: 한영 통합 키보드 Core VC. 두 Core의 Adapter와 `SYKeyboardCore`의 `HangeulEnglishKeyboardModeCoordinator`를 조합한다.
- `Modules/HangeulKeyboardCore/Presentation/Input/`, `Modules/EnglishKeyboardCore/EnglishKeyboard/Presentation/Input/`: VC와 Domain의 경계인 InputAdapter.
- `SYKeyboardTests/`: Swift Testing 기반 한글 오토마타/Processor/조합 상태 시나리오/Policy/View/Controller 테스트.
  `Domain/`(조합 상태·자동완성·NGram), `Processor/`, `Utils/`(Policy·제스처 컨트롤러·Coordinator 단위 테스트와 가짜 Host),
  `View/`(키보드 뷰·레이아웃), `Controller/`(`BaseKeyboardViewController` 동작 고정·프록시 읽기 횟수·버튼 해제), `Storage/`,
  `Presentation/`(앱 타깃)으로 나뉜다.
- `SYKeyboardAssets/`: XIB와 색상 asset을 제공하는 로컬 SPM 패키지.
- `Common/Firebase/`: Debug/Release Firebase plist. 민감 설정 변경에 주의한다.
- `.claude/`: Claude Code 프로젝트 설정과 hook. `develop`·`main`에 커밋하거나 push하려는 Bash 명령은
  `.claude/hooks/confirm-protected-branch.py`가 진행 전에 확인을 묻는다(막지는 않는다).
- `scripts/`: 커밋 전 규칙 검사, 테스트 실행(`run-tests.py`)과 작업 보조 도구. `scripts/sim/`: 시뮬레이터에서 실제 키보드를 확인하는 도구.
  `.githooks/`: `core.hooksPath`로 켜는 git hook.
- `docs/architecture/`: 현재 아키텍처 설명.
- `docs/adr/`: 되돌리기 어렵고 코드만 봐서는 이유가 드러나지 않는 결정의 기록.
- `docs/agents/`: 에이전트 스킬(이슈 트래커·triage 라벨·도메인 문서) 설정과, 특정 상황에서만 읽는 절차 문서
  (환경 오류 `simulator-troubleshooting.md`, 해제·누수 확인 `leak-check.md`, 실제 키보드 확인 `simulator-keyboard-check.md`,
  테스트 기준 `test-standards.md`).

## 빌드와 테스트

변경 범위에 맞춰 아래 명령을 실행한다. 기본 검증 기준은 `iPhone 13 mini / iOS 18.6`이다. Xcode 27부터 iOS 16.0 시뮬레이터 런타임은 XCTest 로딩이 실패(`dyld: Symbol not found: _os_log_compare_enablement`, 테스트 러너 `Early unexpected exit`)하므로 테스트 대상으로 쓰지 않는다. 해당 런타임이 없는 로컬 환경에서는 가장 가까운 iOS 16+ 시뮬레이터로 조정하고 최종 응답에 실제 기기명과 OS 버전을 명시한다.

```sh
xcodebuild -list -project SYKeyboard.xcodeproj
```

```sh
xcodebuild test \
  -project SYKeyboard.xcodeproj \
  -scheme SYKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini,OS=18.6'
```

```sh
xcodebuild build \
  -project SYKeyboard.xcodeproj \
  -scheme HangeulKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini,OS=18.6'
```

```sh
xcodebuild build \
  -project SYKeyboard.xcodeproj \
  -scheme EnglishKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini,OS=18.6'
```

```sh
xcodebuild build \
  -project SYKeyboard.xcodeproj \
  -scheme HangeulEnglishKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini,OS=18.6'
```

공유 scheme은 `SYKeyboard`, `HangeulKeyboard`, `EnglishKeyboard`, `HangeulEnglishKeyboard` 4개다. `SYKeyboard`/키보드 extension scheme의 TestAction은 `SYKeyboardTests`를 포함한다.

특정 suite만 실행할 때는 `scripts/run-tests.py`를 쓴다. 결과를 로그가 아니라 결과 묶음에서 세어 개수와 실패 내용만 보여 준다.

```sh
scripts/run-tests.py NaratgeulProcessorTests HangeulAutomataTests
scripts/run-tests.py ReturnButtonImageTests --patch before-fix.patch   # 패치를 넣고 실행한 뒤 되돌린다
scripts/run-tests.py ReturnButtonImageTests --clone                    # 기준 기기를 복제해 실행하고 지운다
```

- suite 이름은 `@Suite(...)`의 표시 이름이 아니라 **타입 이름**을 쓴다. 함수 이름까지 붙이면 0개가 실행되는데,
  `xcodebuild`는 이때도 `** TEST SUCCEEDED **`를 찍는다. 이 도구는 고른 suite 중 하나라도 0개면 실패로 끝난다.
- 새 테스트가 수정 전 코드에서 실패하는지 볼 때는 파일을 직접 되돌리지 않고 `--patch`를 쓴다. 중간에 끊겨도 다음 실행이 되돌린다.
  종료 코드 1만 테스트 실패다. 3은 빌드 실패·시간 초과·0개 실행이라 "예상대로 실패했다"의 근거가 되지 않는다.
- 갓 복제한 기기에서는 앱 실행 직후 메인 스레드가 밀려 시간에 기대는 테스트가 실패할 수 있다. `--clone`에서만 실패하면 한 번 더 돌린다.
- `-only-testing`이나 code coverage 옵션을 쓴 뒤 extension scheme을 빌드할 때는 옵션을 반드시 비운다.
- **`Modules/`에 새 파일을 추가하면 `SYKeyboard.xcodeproj/project.pbxproj`를 함께 고쳐야 한다.**
  `Modules`는 `PBXFileSystemSynchronizedRootGroup`이지만 네 모듈 타깃이 한 폴더를 공유하므로
  타깃별 `membershipExceptions`가 실제 소속 목록 역할을 한다. 등록하지 않으면 같은 모듈 안에서도
  `cannot find ... in scope`로 컴파일이 실패한다. 새 파일 경로를 해당 모듈 타깃과 `SYKeyboard`
  타깃의 예외 목록에 알파벳 순서로 추가한다.
- `SYKeyboard/Resources/Configs/Secrets.xcconfig`는 gitignore 대상이고 앱 타깃의 Debug/Release xcconfig가
  `#include`한다. Xcode Cloud에서는 `ci_scripts/ci_post_clone.sh`가 환경변수로 생성한다.
  로컬에서 이 파일을 새로 만들거나 커밋하지 않는다.
- **`SYKeyboard.xcodeproj/xcshareddata/xcschemes/*.xcscheme`의 `RemotePath` 변경은 커밋하지 않는다.**
  keyboard extension scheme을 빌드하면 Xcode가 `RemotePath`의 호스트 앱 경로를 그 머신의
  시뮬레이터 런타임 절대 경로로 덮어쓴다. 사용자가 의도한 변경이 아니라 빌드 부수 효과이며,
  공유 scheme이라 커밋하면 다른 머신과 Xcode Cloud에서 깨진다. 예:

  ```diff
  - RemotePath = "/Applications/MobileSMS.app"
  + RemotePath = "/Library/Developer/CoreSimulator/Volumes/iOS_.../Applications/MobileSMS.app"
  ```

  빌드 후 `git status --short`에 `.xcscheme`이 보이면 내용을 확인하고 `RemotePath`만 바뀐
  경우 되돌린다. `git checkout -- SYKeyboard.xcodeproj/xcshareddata/xcschemes/<이름>.xcscheme`.
  이는 "무관한 변경은 되돌리지 않는다" 원칙의 예외다. 사용자 변경이 아니라 방금 실행한
  빌드가 만든 것이기 때문이다. `RemotePath` 외의 항목이 바뀌었다면 되돌리지 말고 사용자에게 알린다.
  `RemotePath`가 바뀐 scheme은 `scripts/check-conventions.sh`가 커밋을 막는다.

### 환경 오류와 코드 실패 구분

아래 증상은 **코드 실패로 기록하지 않는다.** `docs/agents/simulator-troubleshooting.md`에서 증상에 맞는 절을 따라 원인을 가리고,
같은 명령을 다시 실행한 결과를 검증 근거로 쓴다. 최종 응답에는 환경 실패와 실제 검증 결과를 구분해 적는다.

- 권한·샌드박스 오류: `CoreSimulatorService connection became invalid`, `Operation not permitted`,
  `error opening ... ModuleCache`, `cannot open ... ManifestLoading`, `.xcresult` 접근 또는 삭제 권한 오류
- `The test runner timed out while preparing to run tests.`: 붙여넣기 권한 알림에 테스트 호스트 앱이 멈춘 경우다
- 평소 수십 초에 끝나는 명령이 몇 분씩 진행되지 않음: 호스트 앱이 뜨지도 않고 매달린 경우다. 시뮬레이터 재부팅으로 풀고,
  설치된 키보드와 전체 접근 설정을 지우는 `erase`는 쓰지 않는다
- XcodeBuildMCP 세션 설정(`extraArgs`의 `-only-testing`·code coverage) 때문에 컴파일 전에 중단된 실행

서브에이전트에게 build/test를 맡길 때는 이 증상을 알려 두고, 몇 분씩 매달리면 기다리지 말고
보고하도록 지시한다. 서브에이전트는 시뮬레이터 화면을 볼 수 없어 스스로 구분하지 못한다.

### 키보드 extension의 해제·누수 확인

VC·Coordinator·뷰의 해제를 확인하거나 누수를 조사할 때는 `docs/agents/leak-check.md`를 따른다. `deinit` 횟수 세기,
나타나기 전에 끊기는 경로(#216)의 확인, lldb로 남은 객체의 보유자를 찾는 방법이 있다.
**`viewDidLoad` 등 첫 표시 전 경로에서 `view`에 뷰·interaction·제스처를 붙이지 않는다(#216).** 루트 뷰는 XIB의 빈 `UIInputView`로
두고, 하위 뷰와 interaction은 첫 `viewWillAppear`의 `attachKeyboardViewIfNeeded()`에서 붙인다. 이유는 같은 문서에 있다.

### 시뮬레이터에서 실제 키보드 확인

시뮬레이터의 실제 키보드로 확인할 때(크래시 재현·증거 저장, 확장 로그 확인, 진단 로그 추가, 표시·숨김 반복, 화면 전후 비교, 힙 집계·호출 추적,
반복 입력 중 콜백)는 `scripts/sim/`의 도구를 쓰고, 사용법은 `docs/agents/simulator-keyboard-check.md`를 따른다. `scripts/sim/session.sh start`로 준비하고, 끝나면 `stop`으로 되돌린다.

## 테스트 지침

기준은 `docs/agents/test-standards.md`에 있다. 아래 경우에 먼저 읽는다.

- 테스트를 추가·수정하거나 리뷰할 때. Swift Testing 사용, production 진입점 호출, 계층별 소유(`docs/adr/0003`),
  고정하지 않는 시각 속성, 테스트 이름과 범위가 있다.
- production 코드에 테스트를 위한 진입점이나 상태 노출을 넣으려 할 때.
- 화면·햅틱·사운드·host 앱 상호작용이 완료 조건인 작업을 끝낼 때.
- 한글 조합·삭제, 자동완성, 수식 evaluator, 수식 후보 action을 바꿀 때. 어떤 테스트로 무엇을 확인하는지가 있다.

## 커밋 메시지 규칙

- Udacity Git Commit Message Style을 따른다.
- 기본 형식은 `type: subject`다.
- 이슈 번호가 있는 작업은 기존 이력처럼 `type: #이슈번호 - subject` 형식을 우선 사용한다.
- subject는 한국어를 기본으로, 변경 내용을 명령형보다 결과 중심의 짧은 명사/서술구로 쓴다.
- 마침표를 붙이지 않는다.
- 너무 일반적인 `Update README.md` 같은 메시지는 피하고, 무엇이 바뀌었는지 드러내는 `docs: README에 자동완성 엔진 설명 반영`처럼 쓴다.
- 한 커밋에는 한 가지 목적의 변경만 담는다. 버전/빌드 번호 변경은 기능 변경과 분리하고 `chore`를 사용한다.
- **커밋은 하나하나가 컴파일된다(앱·키보드 확장·테스트 타깃 포함).** 어느 커밋에서든 `git bisect`와 커밋 단위 되돌리기가 되게 하려는 것이다.
  - 함께 바뀌어야 컴파일되는 것은 한 커밋에 담는다. `Modules/`의 새 파일과 `project.pbxproj` 등록, 이름·시그니처 변경과 그 호출부가 그렇다.
  - 테스트를 따로 커밋하면 그 테스트가 부르는 코드의 커밋 뒤에 둔다.
  - 브랜치 끝만 빌드해서는 중간 커밋이 깨진 것을 알 수 없다. 코드를 바꾸는 커밋이 둘 이상이거나 커밋을 나누고 순서를 바꿨으면
    커밋마다 빌드한다. 실패한 커밋에서 멈추고, 모두 통과하면 커밋 해시는 그대로다. `SYKeyboard` scheme이 세 확장과 테스트 타깃까지 빌드한다.

    ```sh
    BUILD="xcodebuild build-for-testing -project SYKeyboard.xcodeproj -scheme SYKeyboard -destination 'platform=iOS Simulator,name=iPhone 13 mini,OS=18.6'"
    git rebase --exec "$BUILD" origin/develop
    ```
- 주로 사용하는 타입:
  - `feat`: 새 기능, 동작 추가, 사용자 설정 추가
  - `fix`: 일반 버그 수정
  - `hotfix`: 긴급 수정이나 릴리스 직전/운영 영향 버그 수정
  - `refactor`: 동작 변경 없는 구조 개선
  - `docs`: README, 개발 문서, 주석 중심 변경
  - `chore`: 빌드 번호, 설정, 의존성, 유지보수 작업
  - `design`: UI 수치, 색상, 레이아웃 같은 시각 조정
  - `remove`: 불필요한 파일이나 코드 제거
  - `rename`: 파일명이나 심볼명 변경
- 예시:
  - `feat: #31 - 활성화 드래그 거리 값 조정`
  - `fix: #44 - NGram에서 단어가 중복되어 저장되는 현상 수정`
  - `hotfix: 높이 조절 로직 크래시 방지 코드 추가`
  - `docs: #44 - 문서에 변경된 자동완성 엔진 반영`
  - `chore: #31 - 버전 및 빌드 번호 변경`

## 변경 전 체크리스트

- 관련 모듈과 인접 테스트를 읽었는가?
- 변경 대상이 앱 설정, 키보드 extension, Core 모듈 중 어디까지 영향을 주는가?
- 현재 키보드 기능, 입력 흐름, 버튼 이벤트 타이밍을 유지하는가? 바뀐다면 사용자가 명시적으로 요청했거나 확인했는가?
- 롤백·복원 작업이라면 각 변경이 기준 커밋 이전 동작의 복원인지 확인했는가? 기존부터 존재한 동작 개선을 섞고 있지는 않은가?
- 코드 리뷰 지적을 반영하기 전에 이번 diff의 회귀인지, 과거에도 동일했던 동작인지 이력과 재현으로 구분했는가?
- 저장소 키, 기본값, 로컬라이징, 미리보기, 테스트가 함께 필요한가?
- 저장된 데이터의 형식이나 의미가 바뀐다면 App Store 배포 빌드(`출시 기준점과 마이그레이션`)가 만든 데이터에 마이그레이션이 필요한가?
- Firebase/AdMob/권한/번들 설정 같은 외부 영향 파일을 건드리고 있지는 않은가?
- **SPM 의존성을 추가했다면 `SYKeyboard/Resources/opensource_license.json`에 라이브러리명, 저작권 표기,
  라이선스 유형, 저장소 링크를 추가했는가?** 새 라이선스 유형이면 `licenses` 배열에 전문도 넣는다.
  전문은 해당 저장소의 `LICENSE`를 그대로 가져오고, 문단 안의 하드 줄바꿈만 풀어 넣는다.
  이 파일에는 버전을 적지 않으므로 의존성 버전 범프만으로는 갱신할 필요가 없다.

## 완료 전 체크리스트

- 요청한 산출물이 실제로 생성 또는 수정되었는가?
- 변경한 파일만 의도적으로 수정되었는가?
- 가능한 빌드/테스트/명령 검증을 실행했는가?
- 실행하지 못한 검증이 있다면 이유를 구체적으로 남겼는가?
- 남은 TODO, 불확실한 추정, 사용자 확인이 필요한 사항을 완료로 표현하지 않았는가?

## 문서 작성 규칙

- 문서는 한국어를 기본으로 하고, 명령/파일명/API 이름은 원문 그대로 쓴다.
- 원칙만 쓰지 말고 명령, 체크리스트, 예시 중 하나 이상을 포함한다.
- README, 한글 입력 로직 정리 문서, 자동완성 로직 정리 문서의 기존 설명과 충돌하지 않게 쓴다.
- 마크다운으로 쓰는 모든 글(저장소 문서, PR·이슈 본문 등)에서 범위를 물결표로 쓸 때는 `\~`로 이스케이프한다.
  GitHub 등 여러 마크다운 렌더러가 `~`로 감싼 부분을 취소선으로 바꾸므로, 한 문단에 `~`가 두 번 나오면 그 사이가
  취소선이 된다. 렌더러마다 다르게 보이지 않도록 GitHub에 올리지 않는 문서도 같은 규칙을 따른다.
  예: `약 11~13회, 약 25~30회`는 `13회, 약 25`에 취소선이 그어진다. `약 11\~13회`로 쓴다.
  백틱 코드 표기 안의 `~`는 그대로 둔다. 저장소 마크다운에 새로 쓴 줄은 `scripts/check-conventions.sh`가 검사한다.
