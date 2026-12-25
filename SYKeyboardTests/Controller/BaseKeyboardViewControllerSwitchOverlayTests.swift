//
//  BaseKeyboardViewControllerSwitchOverlayTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/24/26.
//

import Testing
import UIKit

@testable import HangeulEnglishKeyboardCore
@testable import SYKeyboardCore

/// 기호 전환 버튼의 오버레이가 열려 있는 동안 자판이 바뀌는 경우를 실제 자판 전환을 거쳐 확인한다
@Suite("BaseKeyboardViewController 기호 전환 버튼 오버레이", .sharedUserDefaults)
@MainActor
struct BaseKeyboardViewControllerSwitchOverlayTests {

    @Test("한 손 모드 오버레이를 열어 둔 채 숫자 패드 필드로 옮기면 오버레이가 닫히고, 돌아와도 다시 보이지 않음")
    func testKeptOverlayClosesWhenFieldChangesToNumberPad() {
        withLastLanguageMode(.hangeul) {
            let controller = TestHangeulEnglishProxyReadViewController()
            controller.loadViewIfNeeded()
            controller.textDidChange(nil)
            let keyboardView = controller.primaryKeyboardView
            keyboardView.showOneHandedModeSelectOverlay(of: .center)
            keyboardView.disableAllButtonUserInteraction()
            keyboardView.switchButton.isGesturing = true

            controller.proxy.keyboardType = .numberPad
            controller.textWillChange(nil)
            controller.textDidChange(nil)
            #expect(controller.currentKeyboard == .tenKey)
            #expect(keyboardView.oneHandedModeSelectOverlayView.isHidden)

            controller.proxy.keyboardType = .default
            controller.textWillChange(nil)
            controller.textDidChange(nil)
            #expect(controller.currentKeyboard == keyboardView.keyboard)
            #expect(keyboardView.oneHandedModeSelectOverlayView.isHidden)
            #expect(keyboardView.switchButton.isGesturing == false)
            #expect(keyboardView.switchButton.isUserInteractionEnabled)
        }
    }

    /// 오버레이가 열린 직후 손을 떼면 탭 처리로 기호 자판이 된 뒤 선택이 확정된다
    @Test("기호 전환 버튼을 옆으로 튕겨 오버레이가 열린 직후 손을 떼도 숫자 자판이 열림")
    func testReleaseRightAfterOverlayOpensSelectsNumericKeyboard() throws {
        try withLastLanguageMode(.hangeul) {
            let controller = TestHangeulEnglishProxyReadViewController()
            controller.loadViewIfNeeded()
            controller.textDidChange(nil)
            let keyboardView = controller.primaryKeyboardView
            let switchButton = keyboardView.switchButton
            let gestureController = try #require(
                switchButton.gestureRecognizers?.lazy.compactMap { $0.delegate as? SwitchGestureController }.first
            )
            let direction = KeyboardSelectDirectionPolicy.targetDirection(
                for: keyboardView.keyboard,
                usesBottomSpaceLayout: keyboardView.usesBottomSpaceLayout
            )
            let pan = TestPanGestureRecognizer(state: .began)
            switchButton.addGestureRecognizer(pan)
            controller.buttonStateController.currentPressedButton = switchButton
            gestureController.keyboardSelectPanGestureHandler(pan)

            pan.location = CGPoint(x: direction == .left ? switchButton.bounds.minX - 30 : switchButton.bounds.maxX + 30,
                                   y: switchButton.bounds.midY)
            pan.state = .changed
            gestureController.keyboardSelectPanGestureHandler(pan)
            #expect(keyboardView.keyboardSelectOverlayView.isHidden == false)

            // 손을 뗄 때는 오버레이 기준 좌표로 판정하므로, 취소(X) 영역 바깥의 숫자 자판 쪽 위치로 바꾼다
            let xmarkFrame = keyboardView.keyboardSelectOverlayView.xmarkImageContainerView.frame
            pan.location.x = direction == .left ? xmarkFrame.minX - 1 : xmarkFrame.maxX + 1
            pan.state = .ended
            gestureController.keyboardSelectPanGestureHandler(pan)

            #expect(controller.currentKeyboard == .numeric)
            #expect(keyboardView.keyboardSelectOverlayView.isHidden)
            #expect(controller.buttonStateController.currentPressedButton == nil)
        }
    }
}
