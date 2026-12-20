# Copilot 코드 리뷰 지침

이 지침은 GitHub Copilot 코드 리뷰에 적용한다. 프로젝트 구조와 일반 개발 규칙은 저장소 루트의 `CLAUDE.md`를 따른다.

## 리뷰 언어

- 모든 리뷰 코멘트와 수정 제안 설명은 한국어로 작성한다.
- 코드, 명령, 파일 경로, 타입, 함수, 변수, API 이름은 원문 표기를 유지한다.

## 리뷰 범위

- PR diff로 새로 발생하거나 기존보다 악화된 문제를 우선 보고한다.
- 실제 사용자 동작, 안정성, 데이터 손실, 회귀 가능성이 있는 문제만 인라인 코멘트로 남긴다.
- 단순 취향, 포매팅, 명명 선호, 동작에 영향 없는 리팩터링 제안은 보고하지 않는다.
- 문제를 재현할 수 있는 입력이나 실행 경로를 코드에서 확인할 수 있을 때만 결함으로 보고한다.
- 추측만으로 문제를 단정하지 않는다. 근거가 부족하면 코멘트를 남기지 않는다.
- 각 코멘트에는 발생 조건, 실제 영향, 문제가 되는 이유를 구체적으로 설명한다.
- 가능한 경우 가장 작은 수정 방향을 제안하되, 요청되지 않은 대규모 구조 변경은 권하지 않는다.
- 성능·효율을 이유로 든 변경은 PR 본문에 같은 조건에서 잰 전후 측정값이 있는지 본다. 측정값이 없으면 근거를 요청한다.

## 기준 소스

- 현재 production 코드와 테스트를 동작 판단의 최우선 근거로 사용한다.
- 루트 `CLAUDE.md`의 프로젝트별 제약과 명시적 제품 계약을 따른다.
- `docs/adr/`의 ADR은 결정과 그 이유의 기록이다. 변경이 ADR과 어긋나면 해당 ADR 번호를 들어 지적한다.
- 테스트 변경은 `docs/agents/test-standards.md`의 기준으로 본다.

## SYKeyboard 핵심 회귀 검사

- 한글 입력 변경은 composing, committed tail, 삭제, 겹받침·겹모음 분해, 스페이스 및 리턴 상태 전이를 확인한다.
- 나랏글, 천지인, 두벌식이 같은 상태 전이를 사용한다고 가정하지 않는다.
- 커서 이동과 외부 텍스트 변경 동기화를 `selectionWillChange(_:)` 또는 `selectionDidChange(_:)`에만 의존하는 변경을 경고한다.
- 키보드 확장에서 메인 스레드를 막는 작업, 입력 이벤트마다 발생하는 무거운 연산, 불필요한 객체 재생성을 확인한다.
- 설정 키 변경 시 `UserDefaultsKeys`, `DefaultValues`, 앱 설정 화면과 키보드 런타임 적용 위치의 불일치를 확인한다.
- 테스트가 production 진입점을 호출하지 않거나 production 로직을 테스트 내부에서 복제하면 회귀 검증으로 인정하지 않는다.
- exact color, font, SF Symbol, corner radius, private subview 구조처럼 명시적 제품 계약이 아닌 시각 구현 세부사항을 단위 테스트로 고정하도록 요구하지 않는다.
- Policy 테스트가 이미 고정한 규칙을 Coordinator·VC·View 테스트에 진리표 모양으로 다시 추가하도록 요구하지 않는다(`docs/adr/0003`). 위 계층에는 정상 경로 1개 + 경계 1개와 그 계층 고유 동작만 둔다.
- 자동완성 후보 목록(`SuggestionBarView`)은 `UIScrollView` 가로 스크롤이다. offset 직접 조작, 거리 임계값 기반 제스처 중재,
  가장자리 표시(`UIScrollEdgeEffect`·mask 페이드)를 추가하도록 제안하지 않는다. 기준은 `docs/architecture/자동완성 로직.md`의
  `10. SuggestionBar 표시 제어`다.
- `Package.resolved`에 새 의존성이 추가되었는데 `SYKeyboard/Resources/opensource_license.json`에 해당 라이브러리 고지가 없으면 지적한다. 버전만 바뀐 경우는 해당하지 않는다.
- `textDocumentProxy`를 직접 읽거나 쓰는 새 코드를 경고한다. 텍스트 프록시는 `textDocument`(`CachingTextDocumentProxy`)로만 다루며, 직접 쓰면 콜백 범위 캐시가 비워지지 않는다.
