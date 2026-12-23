//
//  SwitchGestureController.swift
//  SYKeyboardCore
//
//  Created by 서동환 on 9/2/25.
//

import UIKit
import OSLog

protocol SwitchGestureControllerDelegate: AnyObject {
    func changeKeyboard(_ controller: SwitchGestureController, to newKeyboard: SYKeyboardType)
    func changeOneHandedMode(_ controller: SwitchGestureController, to newMode: OneHandedMode)
}

/// 키보드 전환 버튼 제스처 컨트롤러
final class SwitchGestureController: NSObject {
    
    // MARK: - Properties
    
    private lazy var logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Unknown Bundle",
        category: String(describing: type(of: self))
    )
    
    enum PanGestureName: String {
        case keyboardSelect
        case oneHandedModeSelect
    }
    
    typealias PanConfig = (gestureHandler: SwitchGestureHandling,
                           keyboardSelectTargetkeyboard: SYKeyboardType,
                           keyboardSelectTargetDirection: PanDirection)
    
    private var lockedPanDirection: PanDirection?
    private var isOverlayActive: Bool = false
    private var isDragOutside: Bool = false
    private var isKeepGesturing: Bool = false
    /// 시작했지만 아직 종료 처리하지 않은 전환 버튼 pan
    private var unfinishedPans: Set<ObjectIdentifier> = []
    
    private lazy var keyboardHStackViewPressGestureRecognizer: UILongPressGestureRecognizer = {
        let gestureRecognizer = UILongPressGestureRecognizer(target: self, action: #selector(keyboardHStackViewPressGestureHandler(_:)))
        gestureRecognizer.minimumPressDuration = 0
        
        return gestureRecognizer
    }()
    
    // Initializer Injection
    private weak var keyboardHStackView: UIView?
    private weak var hangeulKeyboardView: SwitchGestureHandling?
    private weak var englishKeyboardView: SwitchGestureHandling?
    private weak var symbolKeyboardView: SwitchGestureHandling?
    private weak var numericKeyboardView: SwitchGestureHandling?
    private let getCurrentKeyboard: () -> SYKeyboardType
    private let getCurrentOneHandedMode: () -> OneHandedMode
    private let getCurrentPressedButton: () -> BaseKeyboardButton?
    private let setCurrentPressedButton: (BaseKeyboardButton?) -> ()
    
    // Property Injection
    weak var delegate: SwitchGestureControllerDelegate?
    
    // MARK: - Initializer
    
    init(keyboardHStackView: UIView,
         hangeulKeyboardView: SwitchGestureHandling?,
         englishKeyboardView: SwitchGestureHandling?,
         symbolKeyboardView: SwitchGestureHandling,
         numericKeyboardView: SwitchGestureHandling,
         getCurrentKeyboard: @escaping () -> SYKeyboardType,
         getCurrentOneHandedMode: @escaping () -> OneHandedMode,
         getCurrentPressedButton: @escaping () -> BaseKeyboardButton?,
         setCurrentPressedButton: @escaping (BaseKeyboardButton?) -> ()) {
        self.keyboardHStackView = keyboardHStackView
        self.hangeulKeyboardView = hangeulKeyboardView
        self.englishKeyboardView = englishKeyboardView
        self.symbolKeyboardView = symbolKeyboardView
        self.numericKeyboardView = numericKeyboardView
        self.getCurrentKeyboard = getCurrentKeyboard
        self.getCurrentOneHandedMode = getCurrentOneHandedMode
        self.getCurrentPressedButton = getCurrentPressedButton
        self.setCurrentPressedButton = setCurrentPressedButton
    }
    
    deinit {
        logger.debug("\(String(describing: type(of: self))) deinit")
    }
    
    // MARK: - @objc Gesture Methods
    
    @objc func keyboardSelectPanGestureHandler(_ gesture: UIPanGestureRecognizer) {
        guard let switchButton = gesture.view as? SwitchButton else {
            assertionFailure("SwitchButton이 아닙니다.")
            return
        }
        let config = setPanConfig()
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        switch gesture.state {
        case .began:
            lockedPanDirection = nil
            switchButton.isGesturing = true
            unfinishedPans.insert(ObjectIdentifier(gesture))
            logger.debug("키보드 선택 팬 제스처 활성화")
        case .changed:
            isOverlayActive = !keyboardSelectOverlayView.isHidden || !oneHandedModeSelectOverlayView.isHidden
            if !isOverlayActive && calcDistance(point1: switchButton.bounds.center, point2: gesture.location(in: switchButton)) > 100 {
                switchButton.isGesturing = false
            } else {
                switchButton.isGesturing = true
            }
            if isOverlayActive { keyboardHStackView?.isUserInteractionEnabled = false }
            onkeyboardSelectPanGestureChanged(gesture, config: config)
        case .ended, .cancelled, .failed:
            // 순서 중요
            let shouldCommit = gesture.state == .ended
            lockedPanDirection = nil
            if shouldCommit && !isOverlayActive && switchButton.isGesturing {
                switchButton.sendActions(for: .touchUpInside)
            }
            releasePressedButtonIfLastPan(gesture)
            
            onkeyboardSelectPanGestureEnded(gesture, config: config, shouldCommit: shouldCommit)
            isOverlayActive = false
            switchButton.isGesturing = false
            
            keyboardHStackView?.isUserInteractionEnabled = true
            logger.debug("키보드 선택 팬 제스처 비활성화")
        default:
            break
        }
    }
    
    @objc func oneHandedModeSelectPanGestureHandler(_ gesture: UIPanGestureRecognizer) {
        guard let switchButton = gesture.view as? SwitchButton else {
            assertionFailure("SwitchButton이 아닙니다.")
            return
        }
        let config = setPanConfig()
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        switch gesture.state {
        case .began:
            lockedPanDirection = nil
            switchButton.isGesturing = true
            unfinishedPans.insert(ObjectIdentifier(gesture))
            logger.debug("팬 제스처 활성화")
        case .changed:
            isOverlayActive = !keyboardSelectOverlayView.isHidden || !oneHandedModeSelectOverlayView.isHidden
            if !isOverlayActive && calcDistance(point1: switchButton.bounds.center, point2: gesture.location(in: switchButton)) > 100 {
                switchButton.isGesturing = false
            } else {
                switchButton.isGesturing = true
            }
            if isOverlayActive { keyboardHStackView?.isUserInteractionEnabled = false }
            onOneHandedModeSelectPanGestureChanged(gesture, config: config)
        case .ended, .cancelled, .failed:
            // 순서 중요
            let shouldCommit = gesture.state == .ended
            lockedPanDirection = nil
            if shouldCommit && !isOverlayActive && switchButton.isGesturing {
                switchButton.sendActions(for: .touchUpInside)
            }
            releasePressedButtonIfLastPan(gesture)
            
            onOneHandedModeSelectPanGestureEnded(gesture, config: config, shouldCommit: shouldCommit)
            isOverlayActive = false
            switchButton.isGesturing = false
            
            keyboardHStackView?.isUserInteractionEnabled = true
            logger.debug("팬 제스처 비활성화")
        default:
            break
        }
    }
    
    @objc func oneHandedModeLongPressGestureHandler(_ gesture: UILongPressGestureRecognizer) {
        guard let switchButton = gesture.view as? SwitchButton else {
            assertionFailure("SwitchButton이 아닙니다.")
            return
        }
        let config = setPanConfig()
        
        switch gesture.state {
        case .began:
            guard getCurrentPressedButton() == switchButton else {
                gesture.state = .cancelled
                return
            }
            keyboardHStackView?.isUserInteractionEnabled = false
            
            switchButton.isGesturing = true
            onLongPressGestureBegan(config: config)
            logger.debug("길게 누르기 제스처 활성화")
        case .changed:
            onLongPressGestureChanged(gesture, config: config)
        case .ended, .cancelled, .failed:
            // 순서 중요
            let shouldCommit = gesture.state == .ended
            if getCurrentPressedButton() === switchButton {
                setCurrentPressedButton(nil)
            }
            if shouldCommit {
                logger.debug("길게 누르기 제스처 비활성화")
            } else {
                logger.debug("길게 누르기 제스처 취소")
            }
            onLongPressGestureEnded(gesture, config: config, shouldCommit: shouldCommit)
            switchButton.isGesturing = isKeepGesturing
            if isKeepGesturing { config.gestureHandler.disableAllButtonUserInteraction() }
            
            keyboardHStackView?.isUserInteractionEnabled = true
        default:
            break
        }
    }
    
    @objc func keyboardHStackViewPressGestureHandler(_ gesture: UILongPressGestureRecognizer) {
        let gestureHandler = setGestureHandler()
        let switchButton = gestureHandler.switchButton
        
        switch gesture.state {
        case .began:
            logger.debug("키보드 길게 누르기 제스처 활성화")
            fallthrough
        case .changed:
            onkeyboardHStackViewPressGestureChanged(gesture, gestureHandler: gestureHandler)
        case .ended, .cancelled, .failed:
            onkeyboardHStackViewPressGestureEnded(
                gesture,
                gestureHandler: gestureHandler,
                shouldCommit: gesture.state == .ended
            )
            switchButton.isGesturing = false
            gestureHandler.enableAllButtonUserInteraction()
            logger.debug("키보드 길게 누르기 제스처 비활성화")
        default:
            break
        }
    }
}

// MARK: - Keyboard Select Pan Gesture Methods

private extension SwitchGestureController {
    func onkeyboardSelectPanGestureChanged(_ gesture: UIPanGestureRecognizer, config: PanConfig) {
        let switchButton = config.gestureHandler.switchButton
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        let panLocation = gesture.location(in: switchButton)
        
        if switchButton.bounds.contains(panLocation) {
            lockedPanDirection = nil
            
            if keyboardSelectOverlayView.isHidden {
                return
            }
        }
        
        if keyboardSelectOverlayView.isHidden && oneHandedModeSelectOverlayView.isHidden {
            let panDirection = checkSwitchButtonPanGestureDirection(panLocation: panLocation, targetRect: switchButton.bounds)
            
            if lockedPanDirection == nil, let direction = panDirection {
                lockedPanDirection = direction
            }
            
            if lockedPanDirection == config.keyboardSelectTargetDirection {
                startkeyboardSelect(gesture, config: config, switchButton: switchButton)
            }
            
        } else if !keyboardSelectOverlayView.isHidden && oneHandedModeSelectOverlayView.isHidden {
            selectKeyboard(keyboardSelectOverlayView,
                           gesture: gesture,
                           config: config)
        }
    }
    
    func onkeyboardSelectPanGestureEnded(_ gesture: UIPanGestureRecognizer, config: PanConfig, shouldCommit: Bool) {
        let switchButton = config.gestureHandler.switchButton
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        if !keyboardSelectOverlayView.isHidden && oneHandedModeSelectOverlayView.isHidden {
            endKeyboardSelect(keyboardSelectOverlayView,
                              gesture: gesture,
                              config: config,
                              switchButton: switchButton,
                              shouldCommit: shouldCommit)
            
        }
    }
}

// MARK: - One Handed Mode Select Pan Gesture Methods

private extension SwitchGestureController {
    func onOneHandedModeSelectPanGestureChanged(_ gesture: UIPanGestureRecognizer, config: PanConfig) {
        let switchButton = config.gestureHandler.switchButton
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        let panLocation = gesture.location(in: switchButton)
        
        if switchButton.bounds.contains(panLocation) {
            lockedPanDirection = nil
            
            if oneHandedModeSelectOverlayView.isHidden {
                return
            }
        }
        
        if keyboardSelectOverlayView.isHidden && oneHandedModeSelectOverlayView.isHidden {
            let panDirection = checkSwitchButtonPanGestureDirection(panLocation: panLocation, targetRect: switchButton.bounds)
            
            if lockedPanDirection == nil, let direction = panDirection {
                lockedPanDirection = direction
            }
            
            if lockedPanDirection == .up {
                startOneHandedModeSelect(config: config, switchButton: switchButton)
            }
            
        } else if keyboardSelectOverlayView.isHidden && !oneHandedModeSelectOverlayView.isHidden {
            selectOneHandedMode(oneHandedModeSelectOverlayView,
                                gesture: gesture,
                                config: config)
        }
    }
    
    func onOneHandedModeSelectPanGestureEnded(_ gesture: UIPanGestureRecognizer, config: PanConfig, shouldCommit: Bool) {
        let switchButton = config.gestureHandler.switchButton
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        if keyboardSelectOverlayView.isHidden && !oneHandedModeSelectOverlayView.isHidden {
            endOneHandedModeSelect(oneHandedModeSelectOverlayView,
                                   gesture: gesture,
                                   config: config,
                                   switchButton: switchButton,
                                   shouldCommit: shouldCommit)
        }
    }
}

// MARK: - One Handed Mode Select Long Press Gesture Methods

private extension SwitchGestureController {
    func onLongPressGestureBegan(config: PanConfig) {
        let switchButton = config.gestureHandler.switchButton
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        if keyboardSelectOverlayView.isHidden && oneHandedModeSelectOverlayView.isHidden {
            startOneHandedModeSelect(config: config, switchButton: switchButton)
        }
    }
    
    func onLongPressGestureChanged(_ gesture: UILongPressGestureRecognizer, config: PanConfig) {
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        if !oneHandedModeSelectOverlayView.isHidden && keyboardSelectOverlayView.isHidden {
            selectOneHandedMode(oneHandedModeSelectOverlayView, gesture: gesture, config: config)
        }
    }
    
    func onLongPressGestureEnded(_ gesture: UILongPressGestureRecognizer, config: PanConfig, shouldCommit: Bool) {
        let switchButton = config.gestureHandler.switchButton
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        let oneHandedModeSelectOverlayView = config.gestureHandler.oneHandedModeSelectOverlayView
        
        if !oneHandedModeSelectOverlayView.isHidden && keyboardSelectOverlayView.isHidden {
            endOneHandedModeSelect(
                oneHandedModeSelectOverlayView,
                gesture: gesture,
                config: config,
                switchButton: switchButton,
                shouldCommit: shouldCommit
            )
        }
        
        isDragOutside = false
    }
}

// MARK: - KeyboardView Pan Gesture Methods

private extension SwitchGestureController {
    func onkeyboardHStackViewPressGestureChanged(_ gesture: UILongPressGestureRecognizer, gestureHandler: SwitchGestureHandling) {
        let oneHandedModeSelectOverlayView = gestureHandler.oneHandedModeSelectOverlayView
        
        if !oneHandedModeSelectOverlayView.isHidden {
            let panLocation = gesture.location(in: oneHandedModeSelectOverlayView)
            let panDirection = checkOneHandModePanDirection(panLocation: panLocation,
                                                            targetMinX: oneHandedModeSelectOverlayView.leftKeyboardImageContainerView.frame.maxX,
                                                            targetMaxX: oneHandedModeSelectOverlayView.rightKeyboardImageContainerView.frame.minX,
                                                            targetRect: oneHandedModeSelectOverlayView.bounds)
            
            let targetOneHandedMode = selectOneHandedModeOverlay(panDirection: panDirection)
            gestureHandler.showOneHandedModeSelectOverlay(of: targetOneHandedMode)
        }
    }
    
    func onkeyboardHStackViewPressGestureEnded(
        _ gesture: UILongPressGestureRecognizer,
        gestureHandler: SwitchGestureHandling,
        shouldCommit: Bool
    ) {
        let switchButton = gestureHandler.switchButton
        let oneHandedModeSelectOverlayView = gestureHandler.oneHandedModeSelectOverlayView
        
        if !oneHandedModeSelectOverlayView.isHidden {
            let panLocation = gesture.location(in: oneHandedModeSelectOverlayView)
            let panDirection = checkOneHandModePanDirection(panLocation: panLocation,
                                                            targetMinX: oneHandedModeSelectOverlayView.leftKeyboardImageContainerView.frame.maxX,
                                                            targetMaxX: oneHandedModeSelectOverlayView.rightKeyboardImageContainerView.frame.minX,
                                                            targetRect: oneHandedModeSelectOverlayView.bounds)
            
            if shouldCommit {
                delegate?.changeOneHandedMode(self, to: selectOneHandedModeOverlay(panDirection: panDirection))
            }
            gestureHandler.hideOneHandedModeSelectOverlay()
            switchButton.configureOneHandedComponent(needToEmphasize: false)
            
            keyboardHStackView?.removeGestureRecognizer(keyboardHStackViewPressGestureRecognizer)
        }
    }
}

// MARK: - Gesture Helper Methods

private extension SwitchGestureController {
    func setGestureHandler() -> SwitchGestureHandling {
        let gestureHandler: SwitchGestureHandling
        
        let currentKeyboard = getCurrentKeyboard()
        switch currentKeyboard {
        case .naratgeul, .cheonjiin, .dubeolsik:
            guard let hangeulKeyboardView else { fatalError("옵셔널 바인딩 실패 - hangeulKeyboardView가 nil입니다.") }
            gestureHandler = hangeulKeyboardView
        case .qwerty:
            guard let englishKeyboardView else { fatalError("옵셔널 바인딩 실패 - englishKeyboardView가 nil입니다.") }
            gestureHandler = englishKeyboardView
        case .symbol:
            guard let symbolKeyboardView else { fatalError("옵셔널 바인딩 실패 - symbolKeyboardView가 nil입니다.") }
            gestureHandler = symbolKeyboardView
        case .numeric:
            guard let numericKeyboardView else { fatalError("옵셔널 바인딩 실패 - numericKeyboardView가 nil입니다.") }
            gestureHandler = numericKeyboardView
        case .tenKey:
            fatalError("도달할 수 없는 case입니다.")
        }
        return gestureHandler
    }
    
    func setPanConfig() -> PanConfig {
        let config: PanConfig
        
        let currentKeyboard = getCurrentKeyboard()
        switch currentKeyboard {
        case .naratgeul, .cheonjiin, .dubeolsik:
            guard let hangeulKeyboardView else { fatalError("옵셔널 바인딩 실패 - hangeulKeyboardView가 nil입니다.") }
            config = (gestureHandler: hangeulKeyboardView,
                      keyboardSelectTargetkeyboard: .numeric,
                      keyboardSelectTargetDirection: KeyboardSelectDirectionPolicy.targetDirection(
                        for: currentKeyboard,
                        usesBottomSpaceLayout: hangeulKeyboardView.usesBottomSpaceLayout))
        case .qwerty:
            guard let englishKeyboardView else { fatalError("옵셔널 바인딩 실패 - englishKeyboardView가 nil입니다.") }
            config = (gestureHandler: englishKeyboardView,
                      keyboardSelectTargetkeyboard: .numeric,
                      keyboardSelectTargetDirection: KeyboardSelectDirectionPolicy.targetDirection(
                        for: currentKeyboard,
                        usesBottomSpaceLayout: englishKeyboardView.usesBottomSpaceLayout))
        case .symbol:
            guard let symbolKeyboardView else { fatalError("옵셔널 바인딩 실패 - symbolKeyboardView가 nil입니다.") }
            config = (gestureHandler: symbolKeyboardView,
                      keyboardSelectTargetkeyboard: .numeric,
                      keyboardSelectTargetDirection: KeyboardSelectDirectionPolicy.targetDirection(
                        for: currentKeyboard,
                        usesBottomSpaceLayout: symbolKeyboardView.usesBottomSpaceLayout))
        case .numeric:
            guard let numericKeyboardView else { fatalError("옵셔널 바인딩 실패 - numericKeyboardView가 nil입니다.") }
            config = (gestureHandler: numericKeyboardView,
                      keyboardSelectTargetkeyboard: .symbol,
                      keyboardSelectTargetDirection: KeyboardSelectDirectionPolicy.targetDirection(
                        for: currentKeyboard,
                        usesBottomSpaceLayout: numericKeyboardView.usesBottomSpaceLayout))
        case .tenKey:
            fatalError("도달할 수 없는 case입니다.")
        }
        return config
    }
    
    func checkSwitchButtonPanGestureDirection(panLocation: CGPoint, targetRect: CGRect) -> PanDirection? {
        if panLocation.x >= targetRect.minX && panLocation.x <= targetRect.maxX
            && panLocation.y < targetRect.minY {
            return .up
        } else if panLocation.y >= targetRect.minY && panLocation.y <= targetRect.maxY
                    && panLocation.x < targetRect.minX {
            return .left
        } else if panLocation.y >= targetRect.minY && panLocation.y <= targetRect.maxY
                    && panLocation.x > targetRect.maxX {
            return .right
        } else if panLocation.x >= targetRect.minX && panLocation.x <= targetRect.maxX
                    && panLocation.y > targetRect.maxY {
            return .down
        } else {
            return nil
        }
    }
    
    func checkKeyboardSelectPanDirection(panLocation: CGPoint, xmarkRect: CGRect, targetDirection: PanDirection) -> PanDirection? {
        switch targetDirection {
        case .left:
            if panLocation.x <= xmarkRect.minX {
                return .left
            } else if panLocation.x > xmarkRect.minX {
                return .right
            } else {
                return nil
            }
        case .right:
            if panLocation.x < xmarkRect.maxX {
                return .left
            } else if panLocation.x >= xmarkRect.maxX {
                return .right
            } else {
                return nil
            }
        default:
            assertionFailure("사용되지 않는 targetDirection 입니다.")
            return nil
        }
    }
    
    func checkOneHandModePanDirection(panLocation: CGPoint, targetMinX: CGFloat, targetMaxX: CGFloat, targetRect: CGRect) -> PanDirection? {
        if targetRect.contains(panLocation) {
            if panLocation.x < targetMinX {
                return .left
            } else if panLocation.x > targetMaxX {
                return .right
            } else if panLocation.x >= targetMinX && panLocation.x <= targetMaxX {
                return .center
            }
        }
        return nil
    }
    
    func selectOneHandedModeOverlay(panDirection: PanDirection?) -> OneHandedMode {
        switch panDirection {
        case .left:
            return .left
        case .right:
            return .right
        case .center:
            return .center
        default:
            return getCurrentOneHandedMode()
        }
    }
    
    func startkeyboardSelect(_ gesture: UIGestureRecognizer, config: PanConfig, switchButton: SwitchButton) {
        // 강조 상태를 고정값으로 열면, 다음 pan 이벤트에서 위치 기반으로 다시 계산되며
        // 곧바로 뒤집힌다. 손을 뗄 때의 판정도 위치 기반이므로 처음부터 같은 계산을 쓴다
        let keyboardSelectOverlayView = config.gestureHandler.keyboardSelectOverlayView
        keyboardSelectOverlayView.layoutIfNeeded()
        selectKeyboard(keyboardSelectOverlayView, gesture: gesture, config: config)
        switchButton.configureKeyboardSelectComponent(needToEmphasize: true)
    }
    
    func selectKeyboard(_ keyboardSelectOverlayView: KeyboardSelectOverlayView, gesture: UIGestureRecognizer, config: PanConfig) {
        let xmarkRect = keyboardSelectOverlayView.xmarkImageContainerView.frame
        let panLocation = gesture.location(in: keyboardSelectOverlayView)
        let panDirection = checkKeyboardSelectPanDirection(panLocation: panLocation, xmarkRect: xmarkRect, targetDirection: config.keyboardSelectTargetDirection)
        
        config.gestureHandler.showKeyboardSelectOverlay(needToEmphasizeTarget: panDirection == config.keyboardSelectTargetDirection)
    }
    
    func endKeyboardSelect(
        _ keyboardSelectOverlayView: KeyboardSelectOverlayView,
        gesture: UIGestureRecognizer,
        config: PanConfig,
        switchButton: SwitchButton,
        shouldCommit: Bool
    ) {
        let xmarkRect = keyboardSelectOverlayView.xmarkImageContainerView.frame
        let panLocation = gesture.location(in: keyboardSelectOverlayView)
        let panDirection = checkKeyboardSelectPanDirection(panLocation: panLocation, xmarkRect: xmarkRect, targetDirection: config.keyboardSelectTargetDirection)
        
        if shouldCommit && panDirection == config.keyboardSelectTargetDirection {
            delegate?.changeKeyboard(self, to: config.keyboardSelectTargetkeyboard)
        }
        config.gestureHandler.hideKeyboardSelectOverlay()
        switchButton.configureKeyboardSelectComponent(needToEmphasize: false)
    }
    
    func startOneHandedModeSelect(config: PanConfig, switchButton: SwitchButton) {
        let currentOneHandedMode = getCurrentOneHandedMode()
        config.gestureHandler.showOneHandedModeSelectOverlay(of: currentOneHandedMode)
        switchButton.configureOneHandedComponent(needToEmphasize: true)
    }
    
    func selectOneHandedMode(_ oneHandedModeSelectOverlayView: OneHandedModeSelectOverlayView, gesture: UIGestureRecognizer, config: PanConfig) {
        let panLocation = gesture.location(in: oneHandedModeSelectOverlayView)
        let panDirection = checkOneHandModePanDirection(panLocation: panLocation,
                                                        targetMinX: oneHandedModeSelectOverlayView.leftKeyboardImageContainerView.frame.maxX,
                                                        targetMaxX: oneHandedModeSelectOverlayView.rightKeyboardImageContainerView.frame.minX,
                                                        targetRect: oneHandedModeSelectOverlayView.bounds)
        
        if gesture is UILongPressGestureRecognizer && panDirection == nil {
            isDragOutside = true
        }
        let targetOneHandedMode = selectOneHandedModeOverlay(panDirection: panDirection)
        config.gestureHandler.showOneHandedModeSelectOverlay(of: targetOneHandedMode)
    }
    
    func endOneHandedModeSelect(
        _ oneHandedModeSelectOverlayView: OneHandedModeSelectOverlayView,
        gesture: UIGestureRecognizer,
        config: PanConfig,
        switchButton: SwitchButton,
        shouldCommit: Bool
    ) {
        guard shouldCommit else {
            config.gestureHandler.hideOneHandedModeSelectOverlay()
            switchButton.configureOneHandedComponent(needToEmphasize: false)
            isKeepGesturing = false
            return
        }

        let panLocation = gesture.location(in: oneHandedModeSelectOverlayView)
        let panDirection = checkOneHandModePanDirection(panLocation: panLocation,
                                                        targetMinX: oneHandedModeSelectOverlayView.leftKeyboardImageContainerView.frame.maxX,
                                                        targetMaxX: oneHandedModeSelectOverlayView.rightKeyboardImageContainerView.frame.minX,
                                                        targetRect: oneHandedModeSelectOverlayView.bounds)
        
        if gesture is UILongPressGestureRecognizer {
            if panDirection != nil || isDragOutside {
                delegate?.changeOneHandedMode(self, to: selectOneHandedModeOverlay(panDirection: panDirection))
                config.gestureHandler.hideOneHandedModeSelectOverlay()
                switchButton.configureOneHandedComponent(needToEmphasize: false)
                isKeepGesturing = false
            } else {
                keyboardHStackView?.addGestureRecognizer(keyboardHStackViewPressGestureRecognizer)
                isKeepGesturing = true
            }
        } else {
            delegate?.changeOneHandedMode(self, to: selectOneHandedModeOverlay(panDirection: panDirection))
            config.gestureHandler.hideOneHandedModeSelectOverlay()
            switchButton.configureOneHandedComponent(needToEmphasize: false)
        }
    }
    
    /// 같은 터치에서 시작한 pan 중 마지막으로 종료 처리되는 pan만 눌림 버튼을 비운다
    ///
    /// 눌림 버튼을 비우면 `ButtonStateController`가 그 버튼의 recognizer를 모두 취소한다.
    /// 손을 떼면 키보드 선택 pan의 액션이 먼저 불리는데, 이때 비우면 iOS 26 이상에서는 이미 종료된
    /// 한 손 모드 pan도 취소로 덮어써져 결과가 확정되지 않는다.
    /// recognizer 상태는 OS마다 다르게 바뀌므로 종료 처리 여부는 직접 기록한 값으로 판단한다.
    ///
    /// 전환 버튼을 끌던 중 다른 버튼을 누르면 취소 액션이 그 버튼의 `touchDown` 뒤에 불리므로, 새로 눌린 버튼은 비우지 않는다
    func releasePressedButtonIfLastPan(_ gesture: UIPanGestureRecognizer) {
        unfinishedPans.remove(ObjectIdentifier(gesture))
        if unfinishedPans.isEmpty, getCurrentPressedButton() === gesture.view {
            setCurrentPressedButton(nil)
        }
    }
    
    func calcDistance(point1: CGPoint, point2: CGPoint) -> CGFloat {
        let dx = point2.x - point1.x
        let dy = point2.y - point1.y
        return sqrt(dx * dx + dy * dy)
    }
}

// MARK: - UIGestureRecognizerDelegate

extension SwitchGestureController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer
            || gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UILongPressGestureRecognizer {
            return true
        }
        
        if let gestureA = gestureRecognizer as? UIPanGestureRecognizer,
           let gestureB = otherGestureRecognizer as? UIPanGestureRecognizer {
            let nameA = gestureA.name
            let nameB = gestureB.name
            
            if (nameA == PanGestureName.keyboardSelect.rawValue && nameB == PanGestureName.oneHandedModeSelect.rawValue) ||
                (nameA == PanGestureName.oneHandedModeSelect.rawValue && nameB == PanGestureName.keyboardSelect.rawValue) {
                return true
            }
        }
        return false
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer {
            return true
        }
        return false
    }
}
