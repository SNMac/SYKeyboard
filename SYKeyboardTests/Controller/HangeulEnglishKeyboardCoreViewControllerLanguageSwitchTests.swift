//
//  HangeulEnglishKeyboardCoreViewControllerLanguageSwitchTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/23/26.
//

import Testing
import UIKit

@testable import HangeulEnglishKeyboardCore
@testable import SYKeyboardCore

/// 한영 전환 버튼을 한 번 누르면 한 번만 전환되는지 VC가 버튼에 붙인 production `UIAction`으로 확인한다
@Suite("HangeulEnglishKeyboardCoreViewController 한영 전환 버튼", .sharedUserDefaults)
@MainActor
struct HangeulEnglishKeyboardCoreViewControllerLanguageSwitchTests {

    @Test("한영 전환 버튼을 탭할 때마다 자판이 한 번씩 바뀜")
    func testTapSwitchesLanguageOnce() throws {
        try withLastLanguageMode(.hangeul) {
            let controller = TestHangeulEnglishProxyReadViewController()
            controller.loadViewIfNeeded()
            let hangeulKeyboard = controller.currentKeyboard

            let hangeulSideButton = try #require(controller.primaryKeyboardView.languageSwitchButton)
            hangeulSideButton.sendActions(for: .touchDown)
            hangeulSideButton.simulateTouchRelease()
            #expect(controller.currentKeyboard == .qwerty)

            let englishSideButton = try #require(controller.primaryKeyboardView.languageSwitchButton)
            englishSideButton.sendActions(for: .touchDown)
            englishSideButton.simulateTouchRelease()
            #expect(controller.currentKeyboard == hangeulKeyboard)
        }
    }

    @Test("한영 전환 버튼을 누른 채 글자 키를 눌러 전환된 뒤에는 손가락을 떼도 되돌아가지 않음")
    func testReleaseAfterRolloverDoesNotSwitchBack() throws {
        try withLastLanguageMode(.hangeul) {
            let controller = TestHangeulEnglishProxyReadViewController()
            controller.loadViewIfNeeded()
            let languageSwitchButton = try #require(controller.primaryKeyboardView.languageSwitchButton)
            let letterButton = try #require(controller.primaryKeyboardView.totalTextInterableButtonList.first)

            languageSwitchButton.sendActions(for: .touchDown)
            letterButton.sendActions(for: .touchDown)
            #expect(controller.currentKeyboard == .qwerty)

            languageSwitchButton.simulateTouchRelease()
            #expect(controller.currentKeyboard == .qwerty)
            #expect(UserDefaultsManager.shared.lastHangeulEnglishLanguageMode == .english)
        }
    }

    @Test("한영 전환 버튼을 누르고 있는 동안 입력 필드 종류가 바뀌어도 손가락을 떼면 전환됨")
    func testFieldChangeWhilePressedKeepsPress() throws {
        try withLastLanguageMode(.hangeul) {
            let controller = TestHangeulEnglishProxyReadViewController()
            controller.loadViewIfNeeded()
            controller.textDidChange(nil)
            let hangeulKeyboard = controller.currentKeyboard
            let languageSwitchButton = try #require(controller.primaryKeyboardView.languageSwitchButton)

            languageSwitchButton.sendActions(for: .touchDown)
            controller.proxy.keyboardType = .webSearch
            controller.textDidChange(nil)
            #expect(controller.currentKeyboard == hangeulKeyboard)

            languageSwitchButton.simulateTouchRelease()
            #expect(controller.currentKeyboard == .qwerty)
            #expect(controller.buttonStateController.currentPressedButton == nil)
        }
    }

    @Test("한영 전환 버튼을 누른 채 누른 기호 전환 버튼은 가려진 뒤 제스처를 시작하지 않고, 떼면 기호 자판으로 바뀜")
    func testSwitchButtonHiddenByRolloverOnlyActsAsTap() throws {
        try withLastLanguageMode(.hangeul) {
            let controller = TestHangeulEnglishProxyReadViewController()
            controller.loadViewIfNeeded()
            let languageSwitchButton = try #require(controller.primaryKeyboardView.languageSwitchButton)
            let switchButton = controller.primaryKeyboardView.switchButton
            // 시스템이 버튼에 붙인 제스처는 뺀다
            let gestures = (switchButton.gestureRecognizers ?? []).filter { $0.delegate is SwitchGestureController }
            #expect(gestures.isEmpty == false)

            switchButton.sendActions(for: .touchDown)
            #expect(gestures.allSatisfy { $0.delegate?.gestureRecognizerShouldBegin?($0) == true })
            controller.buttonStateController.currentPressedButton = nil

            languageSwitchButton.sendActions(for: .touchDown)
            switchButton.sendActions(for: .touchDown)
            #expect(controller.currentKeyboard == .qwerty)
            #expect(gestures.allSatisfy { $0.delegate?.gestureRecognizerShouldBegin?($0) == false })

            switchButton.simulateTouchRelease()
            #expect(controller.currentKeyboard == .symbol)
        }
    }
}
