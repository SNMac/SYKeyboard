//
//  BaseKeyboardViewControllerProxyReadTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 10/7/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

/// 문서 상태 교체와 겹친 프록시 읽기는 크래시하므로, 결과에 쓰이지 않는 읽기가 없는지 확인한다
@Suite("BaseKeyboardViewController 불필요한 텍스트 프록시 읽기", .sharedUserDefaults)
@MainActor
struct BaseKeyboardViewControllerProxyReadTests {

    @Test("viewWillDisappear는 텍스트 프록시 문맥을 읽지 않음")
    func testViewWillDisappearDoesNotReadDocumentContext() {
        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        controller.proxy.resetReadCounts()

        controller.viewWillDisappear(false)

        #expect(controller.proxy.contextReadCount == 0)
    }

    @Test("undo 기록이 남은 채 키보드가 사라져도 텍스트 프록시 문맥을 읽지 않음")
    func testViewWillDisappearWithUndoHistoryDoesNotReadDocumentContext() {
        let oldIsUndoRedoEnabled = UserDefaultsManager.shared.isUndoRedoEnabled
        UserDefaultsManager.shared.isUndoRedoEnabled = true
        defer { UserDefaultsManager.shared.isUndoRedoEnabled = oldIsUndoRedoEnabled }

        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        // 입력으로 아직 확정되지 않은 undo 기록을 만든다. 실제 크래시는 이 상태에서 키보드가 내려갈 때 났다
        controller.insertText("가")
        controller.proxy.resetReadCounts()

        controller.viewWillDisappear(false)

        #expect(controller.proxy.contextReadCount == 0)
    }

    @Test("수식 모드가 아닌 후보 갱신 알림은 텍스트 프록시를 읽지 않음")
    func testNonMathSuggestionUpdateDoesNotReadProxy() {
        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        controller.proxy.resetReadCounts()

        // 후보 갱신 알림은 production 연결(`suggestionBarView.suggestionDelegate`)이 가리키는 Coordinator가 받는다.
        // 넘기는 controller는 표시 분기에만 쓰인다. 하이라이트는 VC 자신의 controller(기본 nGram 모드)를 본다
        let bar = controller.primaryView.enclosingKeyboardView!.suggestionBarView
        let suggestionDelegate = bar.suggestionDelegate as? SuggestionControllerDelegate
        #expect(suggestionDelegate != nil)
        suggestionDelegate?.suggestionController(
            SuggestionController(),
            didUpdateCurrentWord: "안녕",
            suggestions: ["안녕하세요"]
        )

        #expect(controller.proxy.contextReadCount == 0)
    }

    @Test("textDidChange 한 번에 같은 프록시 값을 두 번 읽지 않음")
    func testTextDidChangeReadsEachProxyValueAtMostOnce() {
        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        controller.proxy.resetReadCounts()

        controller.textDidChange(nil)

        let readCounts = controller.proxy.readCounts
        #expect(readCounts.values.allSatisfy { $0 <= 1 }, "\(readCounts)")
        #expect(controller.proxy.readCount(of: "documentContextBeforeInput") == 1)
        #expect(controller.proxy.readCount(of: "keyboardType") == 1)
        #expect(controller.proxy.readCount(of: "returnKeyType") == 1)
    }

    @Test("textWillChange 한 번에 같은 프록시 값을 두 번 읽지 않음")
    func testTextWillChangeReadsEachProxyValueAtMostOnce() {
        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        controller.proxy.resetReadCounts()

        controller.textWillChange(nil)

        let readCounts = controller.proxy.readCounts
        #expect(readCounts.values.allSatisfy { $0 <= 1 }, "\(readCounts)")
        #expect(controller.proxy.readCount(of: "documentContextBeforeInput") == 1)
        #expect(controller.proxy.readCount(of: "returnKeyType") == 1)
    }

    @Test("반복 입력 도중 textWillChange로 버퍼가 비워진 틱은 쓰기 전 앞 문맥을 한 번만 읽음")
    func testRepeatInsertTickAfterTextWillChangeReadsContextOnceBeforeWrite() {
        let controller = TestProxyReadViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(controller.view)
        let button = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["a"], secondary: nil)
        )
        // 길게 누르기가 인식되면 첫 글자가 바로 입력돼 버퍼가 찬다. 크래시는 그 뒤 문서 상태가 리셋된 틱에서 났다
        controller.repeatTextInteractionWillPerform(button: button)
        controller.textWillChange(nil)
        // 짝이 되는 textDidChange 전의 틱은 미뤄지므로(#218) 문서 상태 교체가 끝난 뒤의 틱을 본다
        controller.textDidChange(nil)
        let writeCountBeforeTick = controller.proxy.writes.count
        controller.proxy.resetReadCounts()

        controller.performRepeatTextInteraction(for: button)

        #expect(controller.proxy.writes.dropFirst(writeCountBeforeTick) == ["insertText(a)"])
        // 쓰기 뒤 undo 기록·컨트롤 갱신의 읽기는 새 문맥이 필요하므로 쓰기 전 읽기만 센다
        let readCountsBeforeTickWrite = controller.proxy.readCountsBeforeEachWrite.dropFirst(writeCountBeforeTick).first
        #expect(readCountsBeforeTickWrite?["documentContextBeforeInput"] == 1)

        controller.repeatTextInteractionDidPerform(button: button)
        window.removeFromSuperview()
    }

    @Test("반복 삭제 틱은 쓰기 전 문맥과 선택 텍스트를 한 번씩만 읽음")
    func testRepeatDeleteTickReadsContextOnceBeforeWrite() throws {
        let controller = TestProxyReadViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(controller.view)
        let button = DeleteButton(keyboard: .dubeolsik)
        controller.repeatTextInteractionWillPerform(button: button)
        let writeCountBeforeTicks = controller.proxy.writes.count
        controller.proxy.resetReadCounts()

        // 첫 틱은 처리할 이전 결과가 없고, 둘째 틱은 첫 틱의 삭제 결과를 처리한 뒤 삭제한다
        controller.performRepeatTextInteraction(for: button)
        controller.proxy.resetReadCounts()
        controller.performRepeatTextInteraction(for: button)

        // 아래에서 쓰기 인덱스로 읽기 기록을 꺼내므로 삭제가 두 번 일어났다는 전제가 깨지면 여기서 끝낸다
        try #require(controller.proxy.writes.dropFirst(writeCountBeforeTicks) == ["deleteBackward", "deleteBackward"])
        // 쓰기 뒤 undo 기록·컨트롤 갱신의 읽기는 새 문맥이 필요하므로 쓰기 전 읽기만 센다
        let readCountsBeforeFirstWrite = controller.proxy.readCountsBeforeEachWrite[writeCountBeforeTicks]
        #expect(readCountsBeforeFirstWrite["documentContextBeforeInput"] == 1)
        #expect(readCountsBeforeFirstWrite["documentContextAfterInput"] == 1)
        #expect(readCountsBeforeFirstWrite["selectedText"] == 1)
        // 둘째 기록은 첫 틱이 끝난 뒤 초기화한 횟수부터 센다
        let readCountsBeforeSecondWrite = controller.proxy.readCountsBeforeEachWrite[writeCountBeforeTicks + 1]
        #expect(readCountsBeforeSecondWrite["documentContextBeforeInput"] == 1)
        #expect(readCountsBeforeSecondWrite["documentContextAfterInput"] == 1)
        #expect(readCountsBeforeSecondWrite["selectedText"] == 1)

        controller.repeatTextInteractionDidPerform(button: button)
        window.removeFromSuperview()
    }

    @Test("textWillChange와 textDidChange 사이의 반복 틱은 프록시를 건드리지 않고 textDidChange에서 한 번 실행됨")
    func testRepeatTickBetweenTextWillChangeAndTextDidChangeIsDeferred() {
        let controller = TestProxyReadViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(controller.view)
        let button = DeleteButton(keyboard: .dubeolsik)
        controller.repeatTextInteractionWillPerform(button: button)
        controller.textWillChange(nil)
        let writeCountBeforeTick = controller.proxy.writes.count
        controller.proxy.resetReadCounts()

        // UIKit은 이 사이에 XPC 스레드에서 문서 상태를 교체한다(#218). 틱이 두 번 걸려도 실행은 한 번이다
        controller.performRepeatTextInteraction(for: button)
        controller.performRepeatTextInteraction(for: button)

        #expect(controller.proxy.readCounts.values.allSatisfy { $0 == 0 }, "\(controller.proxy.readCounts)")
        #expect(controller.proxy.writes.count == writeCountBeforeTick)

        controller.textDidChange(nil)

        #expect(controller.proxy.writes.dropFirst(writeCountBeforeTick) == ["deleteBackward"])

        controller.repeatTextInteractionDidPerform(button: button)
        window.removeFromSuperview()
    }

    @Test("미뤄 둔 반복 틱은 손을 떼면 버려져 textDidChange에서 입력되지 않음")
    func testDeferredRepeatTickIsDiscardedWhenRepeatEnds() {
        let controller = TestProxyReadViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(controller.view)
        let button = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["a"], secondary: nil)
        )
        controller.repeatTextInteractionWillPerform(button: button)
        controller.textWillChange(nil)
        controller.performRepeatTextInteraction(for: button)
        controller.repeatTextInteractionDidPerform(button: button)
        let writeCountAfterRelease = controller.proxy.writes.count

        controller.textDidChange(nil)

        #expect(controller.proxy.writes.count == writeCountAfterRelease)
        window.removeFromSuperview()
    }

    @Test("textWillChange와 textDidChange 사이의 삭제 드래그 가장자리 틱은 프록시를 건드리지 않고 textDidChange에서 한 번 실행됨")
    func testEdgePanBetweenTextWillChangeAndTextDidChangeIsDeferred() {
        let controller = TestProxyReadViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(controller.view)
        let gesture = makeGestureController()
        controller.textWillChange(nil)
        controller.proxy.resetReadCounts()

        controller.deleteButtonEdgePanning(gesture, to: .left)

        #expect(controller.proxy.readCounts.values.allSatisfy { $0 == 0 }, "\(controller.proxy.readCounts)")
        #expect(controller.proxy.writes.isEmpty)

        controller.textDidChange(nil)

        #expect(controller.proxy.writes == ["deleteBackward"])

        // 가장자리를 벗어난 뒤에는 미뤄 둔 틱이 남지 않는다
        controller.textWillChange(nil)
        controller.deleteButtonEdgePanning(gesture, to: .left)
        controller.deleteButtonEdgePanStopped(gesture)
        controller.textDidChange(nil)

        #expect(controller.proxy.writes == ["deleteBackward"])
        window.removeFromSuperview()
    }

    @Test("textWillChange에서 읽은 값을 textDidChange가 다시 읽음")
    func testTextDidChangeRereadsValuesReadInTextWillChange() {
        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        controller.textWillChange(nil)
        controller.proxy.resetReadCounts()
        controller.proxy.beforeInput = "바뀐 문맥"

        controller.textDidChange(nil)

        #expect(controller.proxy.readCount(of: "documentContextBeforeInput") == 1)
    }

    @Test("keyboardType이 바뀐 textDidChange는 새 값으로 trait 변경 훅을 한 번 부름")
    func testKeyboardTypeChangeCallsTraitHookOnceWithNewValue() {
        let controller = TestProxyReadViewController()
        controller.loadViewIfNeeded()
        controller.textDidChange(nil)
        controller.proxy.keyboardType = .emailAddress

        controller.textDidChange(nil)

        #expect(controller.keyboardTypesAtTraitChange == [.emailAddress])
        #expect(controller.oldKeyboardType == .emailAddress)
    }
}

// MARK: - Test Helpers

/// 제스처 delegate 메서드는 `controller` 인자를 쓰지 않으므로 빈 컨트롤러를 넘긴다
@MainActor
private func makeGestureController() -> TextInteractionGestureController {
    TextInteractionGestureController(
        keyboardHStackView: UIStackView(),
        getCurrentPressedButton: { nil },
        setCurrentPressedButton: { _ in }
    )
}

@MainActor
private final class TestProxyReadViewController: BaseKeyboardViewController {
    let primaryView = TestPrimaryKeyboardView(keyboard: .dubeolsik)
    let proxy = CountingTextDocumentProxy()

    override var primaryKeyboardView: PrimaryKeyboardRepresentable {
        primaryView
    }

    override var textDocumentProxy: any UITextDocumentProxy {
        proxy
    }

    init() {
        super.init(language: "ko-KR")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateKeyboardType() {}

    private(set) var keyboardTypesAtTraitChange: [UIKeyboardType?] = []

    override func inputTraitsDidChange() {
        keyboardTypesAtTraitChange.append(textDocument.keyboardType)
    }
}
