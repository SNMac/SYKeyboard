//
//  TextInteractionGestureControllerTests.swift
//  SYKeyboardTests
//
//  Created by Codex on 6/14/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

// cursorActiveDistance·cursorMoveInterval을 실제 App Group 저장소에서 바꿨다 되돌리므로 다른 suite와 겹치지 않게 한다
@Suite("텍스트 상호작용 제스처 컨트롤러 검증", .serialized, .sharedUserDefaults)
@MainActor
struct TextInteractionGestureControllerTests {

    @Test("정상 종료된 짧은 pan은 입력을 확정")
    func test정상종료된짧은Pan() {
        let keyboardHStackView = UIView()
        let button = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄱ"], secondary: nil)
        )
        var currentPressedButton: BaseKeyboardButton? = button
        var inputCount = 0
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let gesture = TestPanGestureRecognizer(state: .ended)

        button.addAction(UIAction { _ in inputCount += 1 }, for: .touchUpInside)
        button.addGestureRecognizer(gesture)

        controller.panGestureHandler(gesture)

        #expect(inputCount == 1)
    }

    @Test("취소되거나 실패한 짧은 pan은 입력하지 않고 눌린 버튼을 해제",
          arguments: [UIGestureRecognizer.State.cancelled, .failed])
    func test확정되지않은짧은Pan(_ state: UIGestureRecognizer.State) {
        let keyboardHStackView = UIView()
        let button = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄱ"], secondary: nil)
        )
        var currentPressedButton: BaseKeyboardButton? = button
        var inputCount = 0
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let gesture = TestPanGestureRecognizer(state: state)

        button.addAction(UIAction { _ in inputCount += 1 }, for: .touchUpInside)
        button.addGestureRecognizer(gesture)

        controller.panGestureHandler(gesture)

        #expect(inputCount == 0)
        #expect(currentPressedButton == nil)
        #expect(button.isGesturing == false)
        #expect(keyboardHStackView.isUserInteractionEnabled)
    }

    @Test("취소된 삭제 pan은 입력하지 않고 stop callback을 호출")
    func test취소된삭제Pan() {
        let keyboardHStackView = UIView()
        let button = DeleteButton(keyboard: .dubeolsik)
        var currentPressedButton: BaseKeyboardButton? = button
        var inputCount = 0
        let delegate = TextInteractionGestureDelegateSpy()
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let gesture = TestPanGestureRecognizer(state: .cancelled)

        controller.delegate = delegate
        button.addAction(UIAction { _ in inputCount += 1 }, for: .touchUpInside)
        button.addGestureRecognizer(gesture)

        controller.panGestureHandler(gesture)

        #expect(inputCount == 0)
        #expect(currentPressedButton == nil)
        #expect(delegate.deletePanStoppedCount == 1)
    }

    @Test("취소된 pan은 다른 현재 눌린 버튼을 해제하지 않음")
    func test취소된Pan_다른현재버튼보존() {
        let keyboardHStackView = UIView()
        let gestureButton = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄱ"], secondary: nil)
        )
        let otherButton = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄴ"], secondary: nil)
        )
        var currentPressedButton: BaseKeyboardButton? = otherButton
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let gesture = TestPanGestureRecognizer(state: .cancelled)

        gestureButton.addGestureRecognizer(gesture)

        controller.panGestureHandler(gesture)

        #expect(currentPressedButton === otherButton)
    }

    @Test("primary cursor pan 종료는 stop callback을 호출")
    func testPrimaryCursorPan종료_stopCallback() {
        let keyboardHStackView = UIView()
        let cursorButton = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄷ"], secondary: nil)
        )
        var currentPressedButton: BaseKeyboardButton? = cursorButton
        let delegate = TextInteractionGestureDelegateSpy()
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let cursorGesture = TestPanGestureRecognizer()
        let oldCursorActiveDistance = UserDefaultsManager.shared.cursorActiveDistance

        controller.delegate = delegate
        UserDefaultsManager.shared.cursorActiveDistance = 0
        defer { UserDefaultsManager.shared.cursorActiveDistance = oldCursorActiveDistance }

        cursorButton.addGestureRecognizer(cursorGesture)
        cursorGesture.state = .began
        controller.panGestureHandler(cursorGesture)
        cursorGesture.state = .changed
        controller.panGestureHandler(cursorGesture)
        cursorGesture.state = .ended
        controller.panGestureHandler(cursorGesture)

        #expect(delegate.primaryPanStoppedCount == 1)
    }

    @Test("primary cursor pan 활성화는 keyboard stack interaction을 끔")
    func testPrimaryCursorPan활성화_keyboardStackInteraction비활성화() {
        let keyboardHStackView = UIView()
        let cursorButton = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄷ"], secondary: nil)
        )
        var currentPressedButton: BaseKeyboardButton? = cursorButton
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let cursorGesture = TestPanGestureRecognizer()
        let oldCursorActiveDistance = UserDefaultsManager.shared.cursorActiveDistance

        UserDefaultsManager.shared.cursorActiveDistance = 0
        defer { UserDefaultsManager.shared.cursorActiveDistance = oldCursorActiveDistance }

        cursorButton.addGestureRecognizer(cursorGesture)
        cursorGesture.state = .began
        controller.panGestureHandler(cursorGesture)

        cursorGesture.state = .changed
        controller.panGestureHandler(cursorGesture)

        #expect(keyboardHStackView.isUserInteractionEnabled == false)
    }

    @Test("primary cursor pan 중 이동 간격을 넘으면 cursor pan callback을 호출")
    func testPrimaryCursorPan_cursorCallback() {
        let keyboardHStackView = UIView()
        let cursorButton = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄷ"], secondary: nil)
        )
        var currentPressedButton: BaseKeyboardButton? = cursorButton
        let delegate = TextInteractionGestureDelegateSpy()
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let cursorGesture = TestPanGestureRecognizer()
        let oldCursorActiveDistance = UserDefaultsManager.shared.cursorActiveDistance
        let oldCursorMoveInterval = UserDefaultsManager.shared.cursorMoveInterval

        controller.delegate = delegate
        UserDefaultsManager.shared.cursorActiveDistance = 0
        UserDefaultsManager.shared.cursorMoveInterval = 5
        defer {
            UserDefaultsManager.shared.cursorActiveDistance = oldCursorActiveDistance
            UserDefaultsManager.shared.cursorMoveInterval = oldCursorMoveInterval
        }

        cursorButton.addGestureRecognizer(cursorGesture)
        cursorGesture.state = .began
        cursorGesture.location = .zero
        controller.panGestureHandler(cursorGesture)

        cursorGesture.state = .changed
        cursorGesture.location = .zero
        controller.panGestureHandler(cursorGesture)

        cursorGesture.location = CGPoint(x: 5, y: 0)
        controller.panGestureHandler(cursorGesture)

        #expect(delegate.primaryPanningCount == 1)
    }

    @Test("삭제 pan이 창 가장자리에 머물면 타이머가 가장자리 삭제를 보내고, 구역을 벗어나면 멈춤을 한 번 알림")
    func testDeletePanEdgeTimerUsesEdgeCallbacks() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 300))
        let button = DeleteButton(keyboard: .dubeolsik)
        window.addSubview(button)
        var currentPressedButton: BaseKeyboardButton? = button
        let delegate = TextInteractionGestureDelegateSpy()
        let controller = TextInteractionGestureController(
            keyboardHStackView: UIView(),
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let gesture = TestPanGestureRecognizer()
        let oldCursorActiveDistance = UserDefaultsManager.shared.cursorActiveDistance
        let oldCursorMoveInterval = UserDefaultsManager.shared.cursorMoveInterval

        controller.delegate = delegate
        UserDefaultsManager.shared.cursorActiveDistance = 0
        UserDefaultsManager.shared.cursorMoveInterval = 5
        defer {
            UserDefaultsManager.shared.cursorActiveDistance = oldCursorActiveDistance
            UserDefaultsManager.shared.cursorMoveInterval = oldCursorMoveInterval
        }

        button.addGestureRecognizer(gesture)
        gesture.state = .began
        gesture.location = CGPoint(x: 100, y: 0)
        controller.panGestureHandler(gesture)
        gesture.state = .changed
        gesture.location = CGPoint(x: 5, y: 0)
        controller.panGestureHandler(gesture)

        // 손가락 이동은 바로 보내고, 그 뒤 가만히 있는 동안은 타이머가 보낸다
        #expect(delegate.deletePanDirections == [.left])
        let deadline = Date(timeIntervalSinceNow: 3)
        while delegate.deleteEdgePanDirections.isEmpty, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        #expect(delegate.deleteEdgePanDirections.first == .left)
        #expect(delegate.deletePanDirections == [.left])
        #expect(delegate.deleteEdgePanStoppedCount == 0)

        gesture.location = CGPoint(x: 100, y: 0)
        controller.panGestureHandler(gesture)
        #expect(delegate.deleteEdgePanStoppedCount == 1)

        // 이미 멈춘 뒤 pan이 끝나도 가장자리 멈춤을 다시 알리지 않는다
        gesture.state = .ended
        controller.panGestureHandler(gesture)
        #expect(delegate.deleteEdgePanStoppedCount == 1)
        #expect(delegate.deletePanStoppedCount == 1)
    }

    @Test("삭제 long press 제스처 상태는 실제 종료까지 유지")
    func testDeleteLongPressOwnsGesturingStateUntilEnd() {
        let keyboardHStackView = UIView()
        let button = DeleteButton(keyboard: .dubeolsik)
        var currentPressedButton: BaseKeyboardButton? = button
        let controller = TextInteractionGestureController(
            keyboardHStackView: keyboardHStackView,
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )
        let gesture = TestLongPressGestureRecognizer()

        button.addGestureRecognizer(gesture)
        gesture.state = .began
        controller.longPressGestureHandler(gesture)

        #expect(button.isGesturing)

        gesture.state = .changed
        controller.longPressGestureHandler(gesture)

        #expect(button.isGesturing)

        gesture.state = .ended
        controller.longPressGestureHandler(gesture)

        #expect(button.isGesturing == false)
    }

}

@MainActor
private final class TextInteractionGestureDelegateSpy: TextInteractionGestureControllerDelegate {
    var primaryCursorDragActivatedCount = 0
    var deletePanDirections: [PanDirection] = []
    var deleteEdgePanDirections: [PanDirection] = []
    var deleteEdgePanStoppedCount = 0
    var deletePanStoppedCount = 0
    var primaryPanStoppedCount = 0
    var primaryPanningCount = 0

    func primaryButtonCursorDragActivated(_ controller: TextInteractionGestureController) {
        primaryCursorDragActivatedCount += 1
    }

    func primaryButtonPanning(_ controller: TextInteractionGestureController, to direction: PanDirection, steps: Int) {
        primaryPanningCount += 1
    }

    func deleteButtonPanning(_ controller: TextInteractionGestureController, to direction: PanDirection) {
        deletePanDirections.append(direction)
    }

    func deleteButtonEdgePanning(_ controller: TextInteractionGestureController, to direction: PanDirection) {
        deleteEdgePanDirections.append(direction)
    }

    func deleteButtonEdgePanStopped(_ controller: TextInteractionGestureController) {
        deleteEdgePanStoppedCount += 1
    }

    func primaryButtonPanStopped(_ controller: TextInteractionGestureController) {
        primaryPanStoppedCount += 1
    }

    func deleteButtonPanStopped(_ controller: TextInteractionGestureController) {
        deletePanStoppedCount += 1
    }

    func textInteractableButtonLongPressing(_ controller: TextInteractionGestureController, button: TextInteractable) {}

    func textInteractableButtonLongPressStopped(_ controller: TextInteractionGestureController, button: TextInteractable) {}
}
