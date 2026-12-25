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

    @Test("눌려 있고 지금 보이는 자판에 있는 전환 버튼에서만 제스처를 시작")
    func test제스처시작조건() {
        let hangeulHandler = SwitchGestureHandlingSpy(keyboard: .dubeolsik)
        let englishHandler = SwitchGestureHandlingSpy(keyboard: .qwerty)
        var currentKeyboard = SYKeyboardType.dubeolsik
        var pressedButton: BaseKeyboardButton? = hangeulHandler.switchButton
        let controller = makeController(hangeul: hangeulHandler,
                                        english: englishHandler,
                                        getCurrentKeyboard: { currentKeyboard },
                                        getCurrentPressedButton: { pressedButton },
                                        setCurrentPressedButton: { pressedButton = $0 })
        let gesture = TestPanGestureRecognizer()
        hangeulHandler.switchButton.addGestureRecognizer(gesture)

        #expect(controller.gestureRecognizerShouldBegin(gesture))

        // 누르고 있는 동안 언어가 바뀌어 버튼이 가려진 경우
        currentKeyboard = .qwerty
        #expect(controller.gestureRecognizerShouldBegin(gesture) == false)

        // 다른 버튼을 눌러 눌림이 풀린 경우
        currentKeyboard = .dubeolsik
        pressedButton = LanguageSwitchButton(mode: .hangeul)
        #expect(controller.gestureRecognizerShouldBegin(gesture) == false)
    }

    @Test("제스처 도중 자판이 바뀌어도 제스처를 시작한 자판의 overlay와 눌림 표시를 정리", arguments: SwitchGesture.allCases)
    func test자판이바뀐뒤취소된제스처(_ switchGesture: SwitchGesture) {
        let hangeulHandler = SwitchGestureHandlingSpy(keyboard: .dubeolsik)
        let englishHandler = SwitchGestureHandlingSpy(keyboard: .qwerty)
        let delegate = SwitchGestureDelegateSpy()
        var currentKeyboard = SYKeyboardType.dubeolsik
        var pressedButton: BaseKeyboardButton? = hangeulHandler.switchButton
        let controller = makeController(hangeul: hangeulHandler,
                                        english: englishHandler,
                                        getCurrentKeyboard: { currentKeyboard },
                                        getCurrentPressedButton: { pressedButton },
                                        setCurrentPressedButton: { pressedButton = $0 })
        controller.delegate = delegate
        hangeulHandler.switchButton.isGesturing = true

        switch switchGesture {
        case .keyboardSelectPan:
            hangeulHandler.showKeyboardSelectOverlay(needToEmphasizeTarget: true)
            currentKeyboard = .qwerty
            let gesture = TestPanGestureRecognizer(state: .cancelled)
            hangeulHandler.switchButton.addGestureRecognizer(gesture)
            controller.keyboardSelectPanGestureHandler(gesture)
        case .oneHandedModePan:
            hangeulHandler.showOneHandedModeSelectOverlay(of: .center)
            currentKeyboard = .qwerty
            let gesture = TestPanGestureRecognizer(state: .cancelled)
            hangeulHandler.switchButton.addGestureRecognizer(gesture)
            controller.oneHandedModeSelectPanGestureHandler(gesture)
        case .oneHandedModeLongPress:
            hangeulHandler.showOneHandedModeSelectOverlay(of: .center)
            currentKeyboard = .qwerty
            let gesture = TestLongPressGestureRecognizer(state: .cancelled)
            hangeulHandler.switchButton.addGestureRecognizer(gesture)
            controller.oneHandedModeLongPressGestureHandler(gesture)
        }

        #expect(hangeulHandler.keyboardSelectOverlayView.isHidden)
        #expect(hangeulHandler.oneHandedModeSelectOverlayView.isHidden)
        #expect(hangeulHandler.switchButton.isGesturing == false)
        #expect(delegate.changedKeyboards.isEmpty)
        #expect(delegate.changedOneHandedModes.isEmpty)
    }

    @Test("손가락을 뗀 뒤에도 열려 있던 한 손 모드 overlay는 숫자 패드로 바뀌면 모드를 확정하지 않고 닫힘")
    func test열어둔한손모드Overlay_자판이가려지면닫힘() {
        let keyboardHStackView = UIView()
        let hangeulHandler = SwitchGestureHandlingSpy(keyboard: .dubeolsik)
        let delegate = SwitchGestureDelegateSpy()
        var currentKeyboard = SYKeyboardType.dubeolsik
        var pressedButton: BaseKeyboardButton? = hangeulHandler.switchButton
        let controller = makeController(keyboardHStackView: keyboardHStackView,
                                        hangeul: hangeulHandler,
                                        english: SwitchGestureHandlingSpy(keyboard: .qwerty),
                                        getCurrentKeyboard: { currentKeyboard },
                                        getCurrentPressedButton: { pressedButton },
                                        setCurrentPressedButton: { pressedButton = $0 })
        controller.delegate = delegate
        let longPress = TestLongPressGestureRecognizer(state: .ended)
        hangeulHandler.switchButton.addGestureRecognizer(longPress)
        hangeulHandler.showOneHandedModeSelectOverlay(of: .center)
        controller.oneHandedModeLongPressGestureHandler(longPress)
        #expect(hangeulHandler.oneHandedModeSelectOverlayView.isHidden == false)
        #expect(hangeulHandler.isButtonInteractionEnabled == false)
        #expect(keyboardHStackView.gestureRecognizers?.count == 1)

        currentKeyboard = .tenKey
        controller.closeOverlaysOnHiddenKeyboards()

        #expect(hangeulHandler.oneHandedModeSelectOverlayView.isHidden)
        #expect(hangeulHandler.switchButton.isGesturing == false)
        #expect(hangeulHandler.isButtonInteractionEnabled)
        #expect(keyboardHStackView.gestureRecognizers?.isEmpty != false)
        #expect(delegate.changedOneHandedModes.isEmpty)
    }

    @Test("손가락을 떼기 전에 자판이 가려지면 눌림을 풀고 overlay를 닫음")
    func test누르고있는전환버튼_자판이가려지면눌림해제() {
        let keyboardHStackView = UIView()
        let hangeulHandler = SwitchGestureHandlingSpy(keyboard: .dubeolsik)
        var pressedButton: BaseKeyboardButton? = hangeulHandler.switchButton
        let controller = makeController(keyboardHStackView: keyboardHStackView,
                                        hangeul: hangeulHandler,
                                        english: SwitchGestureHandlingSpy(keyboard: .qwerty),
                                        getCurrentKeyboard: { .tenKey },
                                        getCurrentPressedButton: { pressedButton },
                                        setCurrentPressedButton: { pressedButton = $0 })
        hangeulHandler.showKeyboardSelectOverlay(needToEmphasizeTarget: true)
        hangeulHandler.switchButton.isGesturing = true
        keyboardHStackView.isUserInteractionEnabled = false

        controller.closeOverlaysOnHiddenKeyboards()

        #expect(pressedButton == nil)
        #expect(hangeulHandler.keyboardSelectOverlayView.isHidden)
        #expect(hangeulHandler.switchButton.isGesturing == false)
        #expect(keyboardHStackView.isUserInteractionEnabled)
    }

    @Test("막 끌기 시작해 overlay가 열리기 전이어도 자판이 가려지면 눌림을 풀어 끌기를 취소")
    func test끌기시작한전환버튼_자판이가려지면눌림해제() {
        let hangeulHandler = SwitchGestureHandlingSpy(keyboard: .dubeolsik)
        let buttonStateController = ButtonStateController(
            suggestionBarView: SuggestionBarView(keyboardHStackView: UIStackView())
        )
        let controller = makeController(hangeul: hangeulHandler,
                                        english: SwitchGestureHandlingSpy(keyboard: .qwerty),
                                        getCurrentKeyboard: { .tenKey },
                                        getCurrentPressedButton: { buttonStateController.currentPressedButton },
                                        setCurrentPressedButton: { buttonStateController.currentPressedButton = $0 })
        let gesture = TestPanGestureRecognizer(state: .began)
        hangeulHandler.switchButton.addGestureRecognizer(gesture)
        buttonStateController.currentPressedButton = hangeulHandler.switchButton
        controller.keyboardSelectPanGestureHandler(gesture)

        controller.closeOverlaysOnHiddenKeyboards()

        #expect(gesture.state == .cancelled)
        #expect(buttonStateController.currentPressedButton == nil)
        #expect(hangeulHandler.switchButton.isGesturing == false)
    }

    @Test("보이는 자판에 열어 둔 overlay는 닫지 않음")
    func test보이는자판의Overlay_유지() {
        let environment = makeEnvironment()
        environment.handler.showOneHandedModeSelectOverlay(of: .center)

        environment.controller.closeOverlaysOnHiddenKeyboards()

        #expect(environment.handler.oneHandedModeSelectOverlayView.isHidden == false)
        #expect(environment.currentPressedButton() === environment.handler.switchButton)
    }
}

enum SwitchGesture: CaseIterable {
    case keyboardSelectPan
    case oneHandedModePan
    case oneHandedModeLongPress
}

@MainActor
private extension SwitchGestureControllerTests {
    func makeController(keyboardHStackView: UIView? = nil,
                        hangeul: SwitchGestureHandlingSpy,
                        english: SwitchGestureHandlingSpy,
                        getCurrentKeyboard: @escaping () -> SYKeyboardType,
                        getCurrentPressedButton: @escaping () -> BaseKeyboardButton?,
                        setCurrentPressedButton: @escaping (BaseKeyboardButton?) -> Void) -> SwitchGestureController {
        SwitchGestureController(
            keyboardHStackView: keyboardHStackView ?? UIView(),
            hangeulKeyboardView: hangeul,
            englishKeyboardView: english,
            symbolKeyboardView: SwitchGestureHandlingSpy(keyboard: .symbol),
            numericKeyboardView: SwitchGestureHandlingSpy(keyboard: .numeric),
            getCurrentKeyboard: getCurrentKeyboard,
            getCurrentOneHandedMode: { .center },
            getCurrentPressedButton: getCurrentPressedButton,
            setCurrentPressedButton: setCurrentPressedButton
        )
    }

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
    let keyboard: SYKeyboardType
    let switchButton: SwitchButton
    let keyboardSelectOverlayView: KeyboardSelectOverlayView
    let oneHandedModeSelectOverlayView = OneHandedModeSelectOverlayView()
    private(set) var isButtonInteractionEnabled = true

    init(keyboard: SYKeyboardType = .dubeolsik) {
        self.keyboard = keyboard
        self.switchButton = SwitchButton(keyboard: keyboard)
        self.keyboardSelectOverlayView = KeyboardSelectOverlayView(keyboard: keyboard)
        keyboardSelectOverlayView.isHidden = true
        oneHandedModeSelectOverlayView.isHidden = true
    }

    func enableAllButtonUserInteraction() { isButtonInteractionEnabled = true }

    func disableAllButtonUserInteraction() { isButtonInteractionEnabled = false }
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
