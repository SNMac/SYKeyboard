//
//  SwitchGestureControllerTests.swift
//  SYKeyboardTests
//
//  Created by Codex on 6/14/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

@Suite("키보드 전환 제스처 컨트롤러 검증")
@MainActor
struct SwitchGestureControllerTests {

    @Test("정상 종료된 키보드 선택 pan은 전환을 확정")
    func test정상종료된키보드선택Pan() {
        let environment = makeEnvironment()
        let gesture = TestPanGestureRecognizer(state: .ended)

        environment.handler.showKeyboardSelectOverlay(needToEmphasizeTarget: true)
        environment.handler.switchButton.addGestureRecognizer(gesture)

        environment.controller.keyboardSelectPanGestureHandler(gesture)

        #expect(environment.delegate.changedKeyboards == [.numeric])
        #expect(environment.handler.keyboardSelectOverlayView.isHidden)
    }

    @Test("취소되거나 실패한 키보드 선택 pan은 전환하지 않고 overlay를 정리",
          arguments: [UIGestureRecognizer.State.cancelled, .failed])
    func test확정되지않은키보드선택Pan(_ state: UIGestureRecognizer.State) {
        let environment = makeEnvironment()
        let gesture = TestPanGestureRecognizer(state: state)

        environment.handler.showKeyboardSelectOverlay(needToEmphasizeTarget: true)
        environment.handler.switchButton.addGestureRecognizer(gesture)

        environment.controller.keyboardSelectPanGestureHandler(gesture)

        #expect(environment.delegate.changedKeyboards.isEmpty)
        #expect(environment.handler.keyboardSelectOverlayView.isHidden)
        #expect(environment.currentPressedButton() == nil)
        #expect(environment.keyboardHStackView.isUserInteractionEnabled)
    }

    @Test("취소된 한 손 모드 pan은 모드를 변경하지 않고 overlay를 정리")
    func test취소된한손모드Pan() {
        let environment = makeEnvironment()
        let gesture = TestPanGestureRecognizer(state: .cancelled)

        environment.handler.showOneHandedModeSelectOverlay(of: .center)
        environment.handler.switchButton.addGestureRecognizer(gesture)

        environment.controller.oneHandedModeSelectPanGestureHandler(gesture)

        #expect(environment.delegate.changedOneHandedModes.isEmpty)
        #expect(environment.handler.oneHandedModeSelectOverlayView.isHidden)
        #expect(environment.currentPressedButton() == nil)
        #expect(environment.keyboardHStackView.isUserInteractionEnabled)
    }

    @Test("위로 끌어 연 한 손 모드 overlay는 키보드 선택 pan이 먼저 끝나도 손을 뗀 위치의 모드로 확정")
    func test키보드선택Pan이먼저끝난한손모드Pan() {
        let handler = SwitchGestureHandlingSpy()
        let delegate = SwitchGestureDelegateSpy()
        let buttonStateController = ButtonStateController(
            suggestionBarView: SuggestionBarView(keyboardHStackView: UIStackView())
        )
        let controller = SwitchGestureController(
            keyboardHStackView: UIView(),
            hangeulKeyboardView: handler,
            englishKeyboardView: nil,
            symbolKeyboardView: handler,
            numericKeyboardView: handler,
            getCurrentKeyboard: { .dubeolsik },
            getCurrentOneHandedMode: { .center },
            getCurrentPressedButton: { buttonStateController.currentPressedButton },
            setCurrentPressedButton: { buttonStateController.currentPressedButton = $0 }
        )
        controller.delegate = delegate

        let keyboardSelectPan = TestPanGestureRecognizer(state: .began)
        let oneHandedModePan = TestPanGestureRecognizer(state: .began)
        handler.switchButton.addGestureRecognizer(keyboardSelectPan)
        handler.switchButton.addGestureRecognizer(oneHandedModePan)
        buttonStateController.currentPressedButton = handler.switchButton
        controller.keyboardSelectPanGestureHandler(keyboardSelectPan)
        controller.oneHandedModeSelectPanGestureHandler(oneHandedModePan)

        let overlayView = handler.oneHandedModeSelectOverlayView
        overlayView.frame = CGRect(x: 0, y: 0, width: 240, height: 60)
        overlayView.layoutIfNeeded()
        handler.showOneHandedModeSelectOverlay(of: .center)
        let leftModeLocation = CGPoint(x: overlayView.leftKeyboardImageContainerView.frame.midX,
                                       y: overlayView.bounds.midY)
        keyboardSelectPan.location = leftModeLocation
        oneHandedModePan.location = leftModeLocation

        // 손을 떼면 두 pan이 모두 종료된 뒤 등록 순서대로 액션이 불린다.
        // iOS 26 이상은 이미 종료된 recognizer에 취소를 넣어도 덮어쓴다(TestPanGestureRecognizer도 같다)
        keyboardSelectPan.state = .ended
        oneHandedModePan.state = .ended
        controller.keyboardSelectPanGestureHandler(keyboardSelectPan)
        controller.oneHandedModeSelectPanGestureHandler(oneHandedModePan)

        #expect(delegate.changedOneHandedModes == [.left])
        #expect(overlayView.isHidden)
        #expect(buttonStateController.currentPressedButton == nil)
    }

    @Test("취소된 한 손 모드 long press는 모드를 변경하지 않고 overlay를 정리")
    func test취소된한손모드LongPress() {
        let environment = makeEnvironment()
        let gesture = TestLongPressGestureRecognizer(state: .cancelled)

        environment.handler.showOneHandedModeSelectOverlay(of: .center)
        environment.handler.switchButton.addGestureRecognizer(gesture)

        environment.controller.oneHandedModeLongPressGestureHandler(gesture)

        #expect(environment.delegate.changedOneHandedModes.isEmpty)
        #expect(environment.handler.oneHandedModeSelectOverlayView.isHidden)
        #expect(environment.currentPressedButton() == nil)
        #expect(environment.keyboardHStackView.isUserInteractionEnabled)
    }

    @Test("취소된 연속 한 손 모드 long press는 모드를 변경하지 않고 overlay를 정리")
    func test취소된연속한손모드LongPress() {
        let environment = makeEnvironment()
        let gesture = TestLongPressGestureRecognizer(state: .cancelled)

        environment.handler.showOneHandedModeSelectOverlay(of: .center)
        environment.keyboardHStackView.addGestureRecognizer(gesture)

        environment.controller.keyboardHStackViewPressGestureHandler(gesture)

        #expect(environment.delegate.changedOneHandedModes.isEmpty)
        #expect(environment.handler.oneHandedModeSelectOverlayView.isHidden)
        #expect(environment.handler.switchButton.isGesturing == false)
    }

    @Test("다른 버튼이 눌린 상태에서 취소된 한 손 모드 long press는 현재 버튼을 해제하지 않음")
    func test취소된한손모드LongPress_다른현재버튼보존() {
        let otherButton = PrimaryKeyButton(
            keyboard: .dubeolsik,
            button: .keyButton(primary: ["ㄱ"], secondary: nil)
        )
        let environment = makeEnvironment(currentPressedButton: otherButton)
        let gesture = TestLongPressGestureRecognizer(state: .cancelled)

        environment.handler.switchButton.addGestureRecognizer(gesture)

        environment.controller.oneHandedModeLongPressGestureHandler(gesture)

        #expect(environment.currentPressedButton() === otherButton)
    }

    @Test("다른 버튼이 눌린 상태에서 취소된 pan은 현재 버튼을 해제하지 않음", arguments: [true, false])
    func test취소된Pan_다른현재버튼보존(isKeyboardSelectPan: Bool) {
        let otherButton = LanguageSwitchButton(mode: .hangeul)
        let environment = makeEnvironment(currentPressedButton: otherButton)
        let gesture = TestPanGestureRecognizer(state: .cancelled)

        environment.handler.switchButton.addGestureRecognizer(gesture)

        if isKeyboardSelectPan {
            environment.controller.keyboardSelectPanGestureHandler(gesture)
        } else {
            environment.controller.oneHandedModeSelectPanGestureHandler(gesture)
        }

        #expect(environment.currentPressedButton() === otherButton)
    }
}

@MainActor
private extension SwitchGestureControllerTests {
    struct Environment {
        let keyboardHStackView: UIView
        let handler: SwitchGestureHandlingSpy
        let delegate: SwitchGestureDelegateSpy
        let controller: SwitchGestureController
        let currentPressedButton: () -> BaseKeyboardButton?
    }

    func makeEnvironment(currentPressedButton initialCurrentPressedButton: BaseKeyboardButton? = nil) -> Environment {
        let keyboardHStackView = UIView()
        let handler = SwitchGestureHandlingSpy()
        let delegate = SwitchGestureDelegateSpy()
        var currentPressedButton: BaseKeyboardButton? = initialCurrentPressedButton ?? handler.switchButton
        let controller = SwitchGestureController(
            keyboardHStackView: keyboardHStackView,
            hangeulKeyboardView: handler,
            englishKeyboardView: nil,
            symbolKeyboardView: handler,
            numericKeyboardView: handler,
            getCurrentKeyboard: { .dubeolsik },
            getCurrentOneHandedMode: { .center },
            getCurrentPressedButton: { currentPressedButton },
            setCurrentPressedButton: { currentPressedButton = $0 }
        )

        controller.delegate = delegate

        return Environment(
            keyboardHStackView: keyboardHStackView,
            handler: handler,
            delegate: delegate,
            controller: controller,
            currentPressedButton: { currentPressedButton }
        )
    }
}

@MainActor
private final class SwitchGestureHandlingSpy: SwitchGestureHandling {
    let keyboard: SYKeyboardType = .dubeolsik
    let switchButton = SwitchButton(keyboard: .dubeolsik)
    let keyboardSelectOverlayView = KeyboardSelectOverlayView(keyboard: .dubeolsik)
    let oneHandedModeSelectOverlayView = OneHandedModeSelectOverlayView()

    init() {
        keyboardSelectOverlayView.isHidden = true
        oneHandedModeSelectOverlayView.isHidden = true
    }

    func enableAllButtonUserInteraction() {}

    func disableAllButtonUserInteraction() {}
}

@MainActor
private final class SwitchGestureDelegateSpy: SwitchGestureControllerDelegate {
    var changedKeyboards: [SYKeyboardType] = []
    var changedOneHandedModes: [OneHandedMode] = []

    func changeKeyboard(_ controller: SwitchGestureController, to newKeyboard: SYKeyboardType) {
        changedKeyboards.append(newKeyboard)
    }

    func changeOneHandedMode(_ controller: SwitchGestureController, to newMode: OneHandedMode) {
        changedOneHandedModes.append(newMode)
    }
}
