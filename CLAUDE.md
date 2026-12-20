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
확인: `grep -rn "textDocumentProxy" Modules Keyboards | grep -v -E ":[0-9]+:[[:space:]]*//"` 결과가
`BaseKeyboardViewController.swift`에서 `textDocument`를 만드는 한 줄뿐이어야 한다. 점(`.`) 접근만 찾으면
`(textDocumentProxy as AnyObject)`나 지역 변수에 담아 쓰는 경우를 놓친다.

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
- 자동완성 후보 목록은 `UIScrollView` 가로 스크롤이다. 터치 중재는
  `UIScrollView` 기본 동작(`delaysContentTouches = false`, `canCancelContentTouches`)에
  맡기고, `setScrollOffsetX` 같은 offset 직접 조작이나 거리 임계값 기반 제스처 중재를
  되살리지 않는다.
  **선택 방식은 후보가 넘치는지로 갈린다.** 넘쳐서 스크롤할 수 있으면 끄는 동작이
  스크롤이므로 시작한 후보에서 떼야만 선택하는 탭 전용이다. 넘치지 않으면(수식 3칸 포함)
  pan이 시작되지 않아 끌어도 스크롤되지 않으므로, 끌어서 고르던 기존 동작을 그대로 둔다.
  판단은 `SuggestionBarView.allowsDragSelectionForCurrentTouch`(터치가 시작될 때의
  `!isSuggestionAreaScrollable`) 하나뿐이고 후보 개수로 분기하지 않는다.
  **후보 영역은 후보가 3개보다 적어도 3칸으로 보인다.** divider는 버튼 개수가 아니라 열
  격자를 따라 그린다(`dividerCount(forSuggestionCount:)`). 빈 칸에 divider가 없으면 그
  자리를 눌렀을 때 앞 후보가 적용될 것처럼 보인다. 맨 앞·맨 뒤에는 그리지 않는다.
  **경계 divider는 인접한 후보가 하이라이트되면 지운다.** 어느 쪽 끝 후보를 누르고 있는지
  구분되게 하려는 것이다. 어느 divider를 지울지는 `SuggestionDividerPolicy.clearedDividers(...)`가
  정하고 뷰는 그 결과만 색으로 적용한다. 후보가 3칸을 채우지 못하면 마지막 후보는 오른쪽 끝
  divider와 인접하지 않으므로 경계 판정에 쓰지 않고(`suggestionCount >= visibleColumnCount`),
  스크롤로 뷰포트 밖에 나간 버튼은 뷰가 `isHighlightedSuggestionVisible: false`로 넘겨 걸러낸다.
  **`applyHighlights()`를 부르면 그 뒤에 `updateDividers()`도 부른다.** `applyHighlights()`가
  저장한 하이라이트 상태가 확정된 뒤여야 divider 색이 옳게 나온다. `updateSuggestions(currentWord:suggestions:)`를 포함해
  네 곳 모두 이 짝을 지킨다. 지금은 호출부가 `updateSuggestions` 직후 preview 갱신을 부르며
  색을 다시 계산하므로 깨진 화면이 보이지는 않지만, 그 순서에 기대지 않는다.
  **터치가 진행 중인 동안에는 preview 하이라이트를 숨긴다.** 탭 전용에서 시작한 후보를
  벗어나면 눌린 하이라이트가 사라지는데, 그때 preview가 드러나면 끌고 있는 동안 엉뚱한
  칸이 선택된 것처럼 보인다.
  **가장자리 표시는 두지 않는다.** iOS 26 기본 `UIScrollEdgeEffect`는 네 방향 모두
  `isHidden`으로 끈다. 스타일(`.automatic`/`.hard`/`.soft`)로는 달라지지 않고, 켜 두면
  좌우 효과가 후보를 덮어 글자가 뭉개진다. `CAGradientLayer` mask 페이드도 실기기 확인
  후 제거했다. 정위치에서는 페이드 영역에 글자가 없어 아무것도 알리지 못하고, 스크롤
  중에만 보이는 표시는 이미 스크롤 중인 사용자에게 정보가 되지 않기 때문이다.
  `SuggestionButtonView` **안의** 긴 텍스트는 여전히 스크롤하지 않는다. 두 줄·글자
  축소·중간 생략 동작을 유지한다.

## 작업 인프라

- 외부 라이브러리·프레임워크·Apple SDK의 API 사용법, 설정, 버전별 차이를 확인해야 할 때 Context7 MCP로 현재 문서와 권장 사용법을 확인한다.
- Context7 MCP가 응답하지 않거나 사용량 초과 등으로 사용할 수 없거나 필요한 정보를 찾지 못해도 작업을 중단하지 않는다. 우선 기존 지식을 바탕으로 계속 진행하고, 기존 지식만으로 해결하기 어려울 때 공식 문서를 확인한다. 최종 응답에는 Context7을 사용하지 못한 이유와, 대체 출처를 확인했다면 실제로 확인한 출처를 명시한다.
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
- 연관된 이슈는 이 PR로 이슈가 끝나면 `- Closes #번호`, 일부만 다루거나 참조만 하면 `- #번호`로 쓴다.
- Crashlytics 크래시 이슈를 고치는 PR은 연관된 이슈에 `Closes #번호`를 쓴다(`이슈 관리` > `Crashlytics 크래시 이슈`).
- 스크린샷 항목은 화면이 바뀌는 작업에만 채운다. UI 변경이 없으면(로직·저장 형식·테스트·문서만 바뀐 경우)
  `## 📸 스크린샷` 섹션을 표까지 통째로 빼고 PR을 올린다. 빈 표나 `-`로 남기지 않는다.
- 검증 항목에는 실제 실행한 빌드/테스트 명령과 결과를 적고, 실행하지 못한 항목은 이유를 함께 남긴다.
- **PR을 올리기 전과 머지하기 전에, 대상 브랜치 이력에서 의미가 있는 커밋만 남도록 브랜치를 정리한다.** PR은 merge commit으로
  합쳐져 브랜치의 커밋이 그대로 `develop` 이력이 되므로, 정리는 머지 전에 PR 브랜치에서 끝낸다.
  - 남기는 커밋: 그 자체로 한 가지 목적을 끝낸 변경. `fix`·`test`·`docs`로 나눈 커밋은 각각 남긴다.
  - 합치는 커밋: 리뷰 반영, 오타·누락 보완, 되돌린 시도, WIP. 고치는 대상 커밋에 합친다. 리뷰 중에 쌓인 보완 커밋도 머지 전에 다시 합친다.
  - 최신 `develop`은 머지 커밋으로 가져오지 않고 리베이스로 따라간다.
  - 보완은 `git commit --fixup=<대상 커밋>`으로 쌓고 아래처럼 합친다(`-i` 없이 동작한다). 합치기 전후의 내용이 같아야 한다.

    ```sh
    BEFORE=$(git rev-parse HEAD)
    git rebase --autosquash origin/develop
    git log --oneline origin/develop..HEAD      # develop에 남을 커밋 목록
    git diff "$BEFORE" HEAD                      # 리베이스로 따라온 develop 변경 말고는 비어 있어야 한다
    git push --force-with-lease                  # 이미 올린 PR 브랜치일 때
    ```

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
  확인: `grep -rnE "category:.*(toOpaque|ObjectIdentifier)" Modules Keyboards SYKeyboard` 결과가 없어야 한다.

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
- `docs/architecture/`: 현재 아키텍처 설명.
- `docs/adr/`: 되돌리기 어렵고 코드만 봐서는 이유가 드러나지 않는 결정의 기록.
- `docs/agents/`: 에이전트 스킬(이슈 트래커·triage 라벨·도메인 문서) 설정.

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

특정 suite나 단일 테스트만 실행:

```sh
xcodebuild test \
  -project SYKeyboard.xcodeproj \
  -scheme SYKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini,OS=18.6' \
  -only-testing:SYKeyboardTests/NaratgeulProcessorTests
```

- `-only-testing:SYKeyboardTests/<SuiteName>`으로 suite 단위로 좁힌다. suite 이름은 `@Suite(...)`의 표시 이름이 아니라
  **타입 이름**을 쓴다. `/<testFunctionName>`을 붙인 함수 단위 필터는 Swift Testing suite에서 0개가 실행됐다(2026-10-09,
  `** TEST SUCCEEDED **`만 찍히고 `Test case` 줄이 없음). 결과에 `Test case … passed` 줄이 있는지 확인한다.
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

### 환경 오류와 코드 실패 구분

샌드박스나 권한 제약이 있는 실행 환경에서는 Xcode/SwiftPM 캐시, CoreSimulator, 사용자 프로비저닝 프로파일, `~/Library/Developer/Xcode/DerivedData`, `~/Library/Caches`, `~/.cache/clang` 접근이 막힐 수 있다. 이 경우 프로젝트 코드 문제가 아니어도 `xcodebuild`가 아래와 같은 오류로 멈춘다.

- `CoreSimulatorService connection became invalid`
- `Operation not permitted`
- `error opening ... ModuleCache`
- `cannot open ... ManifestLoading`
- `.xcresult` 접근 또는 삭제 권한 오류

이 오류들은 저장소 설정만으로 해결할 수 있는 범위가 아니다. 위 패턴으로 실패하면 **코드 실패로 기록하지 않는다.** 샌드박스를 벗어난 실행 허용을 요청하거나, 사용자에게 프롬프트에서 `! <명령>`으로 직접 실행하도록 안내해 같은 명령을 다시 확인한다. 최종 응답에는 환경 실패 여부와 권한 있는 환경에서의 실제 검증 결과를 구분해서 기록한다.

#### 붙여넣기 권한 알림으로 테스트가 끝나지 않는 경우

테스트 호스트 앱 `SYKeyboard`는 활성화될 때 `synchronizeClipboardHistoryIfNeeded()` →
`ClipboardHistoryPasteboardSynchronizer.synchronizeIfNeeded(...)` → `UIPasteboard.general.string`을
읽는다. `changeCount`와 `hasStrings` 확인은 알림을 띄우지 않지만 `.string` 읽기는 띄운다.
따라서 클립보드 기록 설정이 켜져 있고 `changeCount`가 마지막 확인값과 다르면 iOS 16 붙여넣기 권한
알림이 뜬다. Mac과 시뮬레이터가 클립보드를 공유하므로 **Mac에서 무언가 복사한 뒤 처음 실행하는
테스트**에서 자주 발생한다.

알림에 응답하지 않으면 앱이 그 자리에서 멈추고 테스트 러너가 준비 단계에서 타임아웃한다. 컴파일
오류 없이 아래 형태로 실패한다.

- `The test runner timed out while preparing to run tests.` (`XCTHTestOperationCoordinatorErrorDomain Code=14`)
- 병렬 실행이면 시뮬레이터 클론마다 같은 오류가 반복되고, 실패 후 `simctl diagnose`가 최대 10분간 진단 로그를 수집한다
- 실패 원인은 `<xcresult>/Staging/1_Test/Diagnostics/.../scheduling.log`에서 확인한다

**코드 실패로 기록하지 않는다.** 시뮬레이터 화면을 직접 확인해 알림에 응답하고 같은 명령을 다시
실행한다. 화면을 볼 수 없는 실행 환경이라면 사용자에게 프롬프트에서 `! <명령>`으로 직접 실행하도록
안내한다. `-parallel-testing-enabled NO`를 쓰면 클론이 하나만 떠서 알림도 한 번만 뜬다.

같은 로그에 보이는 `[Sandbox] Could not enable Mach bootstrap, errno = 22`는 시뮬레이터에서 흔히
나오는 노이즈다. 이 줄만 보고 샌드박스 제약으로 단정하지 말고 위 `scheduling.log`와 실제 시뮬레이터
화면을 확인한다.

#### 키보드 extension의 해제·누수 확인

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

#### 호스트 앱이 뜨지도 않고 테스트가 매달리는 경우

위 붙여넣기 알림과 증상이 비슷하지만 원인이 다르다. **알림 없이** CoreSimulator/`testmanagerd`가
매달려 테스트 호스트 앱이 **실행조차 되지 않는다.** 평소 수십 초에 끝나는 명령이 몇 분씩 진행되지
않으면 이 경우를 의심한다.

구분하는 방법은 아래 순서다. 화면부터 본다.

```sh
xcrun simctl list devices booted
xcrun simctl io <UDID> screenshot /tmp/simshot.png   # 캡처해서 직접 확인
ps -eo etime,command | grep -E "xcodebuild test|testmanagerd" | grep -v grep
xcrun simctl spawn <UDID> launchctl list | grep -i sykeyboard
```

- **붙여넣기 알림 케이스**: 캡처에 권한 알림이 떠 있고 호스트 앱이 그 뒤에서 멈춰 있다
- **이 케이스**: 캡처가 **홈 화면**이고 `launchctl list`에 `SYKeyboard`가 **없다**.
  `testmanagerd`만 오래 살아 있고, 만들어진 `.xcresult`는 `Data` 디렉터리만 있고 결과가 비어 있다

**코드 실패로 기록하지 않는다.** 시뮬레이터를 재부팅하면 대개 풀린다. `erase`는 설치된 키보드
확장과 전체 접근 허용 설정을 날리므로 쓰지 않는다.

```sh
pkill -f "xcodebuild test -project SYKeyboard.xcodeproj"
xcrun simctl shutdown <UDID>
xcrun simctl boot <UDID>
```

재부팅 뒤 같은 명령을 다시 돌려 정상 시간 안에 끝나는지 먼저 확인하고, 그 결과를 검증 근거로
쓴다. 재부팅 후에도 매달리면 사용자에게 알리고 프롬프트에서 `! <명령>`으로 직접 실행하도록
안내한다.

서브에이전트에게 build/test를 맡길 때는 이 증상을 알려 두고, 몇 분씩 매달리면 기다리지 말고
보고하도록 지시한다. 서브에이전트는 시뮬레이터 화면을 볼 수 없어 스스로 구분하지 못한다.

XcodeBuildMCP를 사용하는 경우 첫 build/test 전에 `session_show_defaults`로 project, scheme, simulator, `extraArgs`를 확인한다. 테스트에서 사용한 code coverage나 `-only-testing` 옵션이 extension 빌드에 남을 수 있으므로 scheme을 전환할 때 `extraArgs`를 명시적으로 비우거나 다시 설정한다. 세션 설정 때문에 컴파일 전에 중단된 실행은 코드 실패로 기록하지 않고, 설정을 바로잡은 같은 명령의 결과를 검증 근거로 사용한다.

## 테스트 지침

- 테스트는 Swift Testing(`import Testing`, `@Suite`, `@Test`, `#expect`)을 사용한다.
- 한글 조합 변경 시 최소한 관련 Processor 테스트와 `HangeulAutomataTests`를 확인한다.
- 나랏글/천지인/두벌식은 동일한 기대 동작처럼 보여도 조합 상태와 스페이스 처리 규칙이 다를 수 있으므로 각각 검증한다.
- 삭제 로직은 `composing`, `committedTail`, 보호 상태, 겹받침/겹모음 분해를 함께 확인한다.
- UI 변경은 가능한 경우 빌드까지 확인하고, 키보드 extension은 실제 입력 앱에서 열리는 흐름까지 염두에 둔다.
- 커서 이동, focus 전환, 텍스트 필드 탭과 관련된 변경은 실제 입력 앱에서 `textWillChange(_:)`/`textDidChange(_:)` 호출과 내부 상태 동기화를 확인한다. `selectionWillChange(_:)`/`selectionDidChange(_:)` 호출을 전제로 검증을 생략하지 않는다.
- 테스트 개수와 통과 여부만으로 merge 가능성을 판정하지 않는다. 새 테스트는
  가능한 한 production 진입점을 호출하고 정확한 기대값을 검증한다. production
  코드를 호출하지 않는 helper 자체 검증, 구현을 복제한 simulator 검증,
  `!=`만 사용하는 약한 단언, 시간 경과만으로 성공하는 테스트는 추가하지 않는다.
- 숫자가 포함되어 있다는 이유만으로 UI 구현 테스트로 판단하지 않는다. 입력
  임계값, 키보드 높이 계산식, 반복 타이머 하한처럼 사용자 동작과 안전성에
  영향을 주는 정책 수치는 검증한다.
- exact color, font, SF Symbol 이름, corner radius, effect subclass, private
  subview 계층, `Mirror` 기반 private 상태는 unit test에서 고정하지 않는다.
- 같은 규칙·시나리오는 가장 아래 계층(Policy > Coordinator > VC/View) 하나가
  소유한다(`docs/adr/0003`). Policy 테스트가 임계값·경계·입력 조합의 진리표를
  갖고, 위 계층에는 정상 경로 1개 + 경계 1개와 그 계층 고유 동작만 둔다.
  나랏글/천지인/두벌식 간 같은 시나리오는 중복이 아니다.
- production 동작을 검증한다고 설명하는 테스트는 해당 production 진입점을
  호출해야 한다. helper가 결과를 직접 계산하거나 production 로직을 복제한
  경우 통합 검증으로 인정하지 않는다.
- production 클래스에 `ForTesting` 메서드를 추가하지 않는다. 의미 있는 상태
  계산은 production policy로 분리하고 UI 결과는 공개된 동작으로 검증한다.
- processor 단위 테스트는 processor 반환값을 검증하고, controller 수준의
  committed/composing 상태 전이는 `HangeulCompositionState`를 사용한다.
- 테스트·suite·harness 이름과 설명은 실제로 호출한 production 범위와 일치해야
  한다. `HangeulCompositionState` harness는 ViewController 또는 자동완성 통합
  테스트로 부르지 않고 조합/상태 동작으로 한정한다.
- synthetic 자동완성 필드, 수동 상태 갱신, 그 결과에 대한 단언만으로는 실제
  자동완성 검증을 주장하지 않는다. 자동완성 통합 테스트는 controller,
  `inputBuffer`, `SuggestionController` 등 실제 production 경로를 거치며, 그렇지
  않으면 조합/상태 동작으로 이름과 범위를 한정한다.
- 수식 evaluator 변경은 정상 예시뿐 아니라 비유한 숫자 토큰·중간 결과, 주변
  일반 텍스트와 구분자, `x`/`X` 경계, 반올림된 음수 0 같은 적대 입력도
  검토한다. 전체 테스트가 통과해도 이 경계 사례를 별도로 확인한다.
- 실제 화면, 햅틱, 사운드 또는 host 앱 상호작용이 완료 조건이면 자동 테스트와
  빌드가 수동 관찰을 대체하지 않는다. 광고·overlay·키보드 미활성화로 관찰하지
  못한 항목은 미확인 상태와 정확한 차단 경로를 기록하고 완료 또는
  production-ready로 표시하지 않는다.
- selection에서 생성한 수식 후보는 생성 당시 `selectedText`와 현재
  `selectedText`가 정확히 일치할 때만 action을 허용한다. 현재 selection이
  `nil`, 빈 문자열 또는 다른 문자열이면 preview, 후보 탭, 스페이스의 모든
  수식 action을 막고, 미선택 상태에서 생성한 후보의 기존 동작은 유지한다.
- 수식 후보 preview, 후보 탭, 스페이스는 동일한 origin-aware action 계약을
  사용한다. 확정 대치는 `UITextDocumentProxy.insertText`를 사용하고
  `setMarkedText`를 사용하지 않는다.

### 테스트 경계 예시

- 유지: 커서 속도별 이동 step, suggestion bar 표시 여부, 키보드 높이 계산,
  제스처 취소 후 입력 복구
- 제거하거나 실제 화면 검증으로 이동: 정확한 tint, blur/glass 구체 타입,
  SF Symbol 이름, private subview 구조
- 명시적 UI 회귀 계약: 자동완성 후보 버튼 안 텍스트의 두 줄·자동 축소·중간 생략,
  후보 목록의 가로 스크롤 발생 조건(`contentSize.width > bounds.width`)
- 명명 예시: `HangeulCompositionState` harness의 committed/composing 검증은
  조합/상태 테스트이며 ViewController·자동완성 통합 테스트가 아님
- 자동완성 통합 예시: controller 입력에서 `inputBuffer`를 거쳐
  `SuggestionController` 결과를 확인한다. synthetic 필드 수동 갱신은
  조합/상태 테스트로만 설명한다.

새 테스트 추가 전 확인:

- 이 테스트가 실패할 production 동작을 한 문장으로 설명할 수 있는가?
- production 진입점을 실제로 호출하는가?
- helper가 기대 결과나 상태 전이를 다시 구현하고 있지 않은가?
- 테스트·suite·harness 이름과 설명이 실제 production 호출 범위와 일치하는가?
- 자동완성 통합을 주장한다면 controller/`inputBuffer`/`SuggestionController`의
  실제 production 경로를 거치는가? 아니라면 조합/상태 테스트로 한정했는가?
- UI 구조가 바뀌어도 사용자 동작이 같으면 통과하는가?
- 시각 속성을 고정한다면 명시된 제품 계약 또는 접근성 요구가 있는가?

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
  백틱 코드 표기 안의 `~`는 그대로 둔다.
