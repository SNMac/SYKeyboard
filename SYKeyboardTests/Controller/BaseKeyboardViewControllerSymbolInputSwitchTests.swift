//
//  BaseKeyboardViewControllerSymbolInputSwitchTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/20/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

/// 기호 자판에서 입력한 뒤 기본 자판으로 돌아가는 동작을 VC가 버튼에 붙인 production `UIAction`으로 확인한다.
/// 전환 조건의 진리표는 `KeyboardSymbolInputPolicyTests`가 갖고, 여기서는 액션이 버튼에 연결돼 실제로 자판을 바꾸는지만 본다
@MainActor
@Suite("기호 자판 입력 뒤 기본 자판 전환 동작 고정", .sharedUserDefaults)
struct BaseKeyboardViewControllerSymbolInputSwitchTests {

    @Test("기호를 입력한 뒤 스페이스를 누르면 기본 자판으로 돌아감")
    func testSpaceAfterSymbolInputSwitchesToPrimary() throws {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()
        let symbolKey = try #require(controller.symbolKeyboardView.totalTextInterableButtonList.first {
            KeyboardSymbolInputPolicy.shouldMarkSymbolInput(buttonType: $0.type)
        })

        tap(symbolKey)
        #expect(controller.currentKeyboard == .symbol)

        tap(controller.symbolKeyboardView.spaceButton)
        #expect(controller.currentKeyboard == controller.primaryView.keyboard)
    }

    @Test("기호를 입력하지 않고 스페이스를 누르면 기호 자판에 머묾")
    func testSpaceWithoutSymbolInputStaysOnSymbolKeyboard() {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()

        tap(controller.symbolKeyboardView.spaceButton)

        #expect(controller.currentKeyboard == .symbol)
    }

    @Test("기호를 입력한 뒤 리턴을 누르면 기본 자판으로 돌아감")
    func testReturnAfterSymbolInputSwitchesToPrimary() throws {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()
        let symbolKey = try #require(controller.symbolKeyboardView.totalTextInterableButtonList.first {
            KeyboardSymbolInputPolicy.shouldMarkSymbolInput(buttonType: $0.type)
        })

        tap(symbolKey)
        tap(controller.symbolKeyboardView.returnButton)

        #expect(controller.currentKeyboard == controller.primaryView.keyboard)
    }

    @Test("작은따옴표를 누르면 기본 자판으로 돌아감")
    func testApostropheSwitchesToPrimary() throws {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()
        let apostropheKey = try #require(controller.symbolKeyboardView.totalTextInterableButtonList.first {
            KeyboardSymbolInputPolicy.isApostropheKey($0.type)
        })

        tap(apostropheKey)

        #expect(controller.currentKeyboard == controller.primaryView.keyboard)
    }

    @Test("스페이스·리턴을 누른 채 기호를 입력하면 손가락을 떼도 기호 자판에 머묾", arguments: [true, false])
    func testReleaseAfterRolloverStaysOnSymbolKeyboard(holdsSpace: Bool) throws {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()
        let symbolKeyboardView = controller.symbolKeyboardView
        let heldButton: UIControl = holdsSpace ? symbolKeyboardView.spaceButton : symbolKeyboardView.returnButton
        let symbolKey = try #require(symbolKeyboardView.totalTextInterableButtonList.first {
            KeyboardSymbolInputPolicy.shouldMarkSymbolInput(buttonType: $0.type)
        })

        heldButton.sendActions(for: .touchDown)
        tap(symbolKey)
        heldButton.simulateTouchRelease()
        #expect(controller.currentKeyboard == .symbol)

        // 입력한 기호는 그대로 표시되어 있어 다음 스페이스에서 돌아간다
        tap(symbolKeyboardView.spaceButton)
        #expect(controller.currentKeyboard == controller.primaryView.keyboard)
    }

    @Test("작은따옴표를 누른 채 다른 키를 눌러 전환된 뒤에는 손가락을 떼도 다시 전환하지 않음")
    func testApostropheReleaseAfterRolloverDoesNotSwitchAgain() throws {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()
        let buttonList = controller.symbolKeyboardView.totalTextInterableButtonList
        let apostropheKey = try #require(buttonList.first { KeyboardSymbolInputPolicy.isApostropheKey($0.type) })
        let symbolKey = try #require(buttonList.first {
            KeyboardSymbolInputPolicy.shouldMarkSymbolInput(buttonType: $0.type)
        })

        apostropheKey.sendActions(for: .touchDown)
        tap(symbolKey)
        #expect(controller.currentKeyboard == controller.primaryView.keyboard)

        controller.currentKeyboard = .symbol
        apostropheKey.simulateTouchRelease()
        #expect(controller.currentKeyboard == .symbol)
    }

    @Test("기호를 누른 채 스페이스로 돌아간 뒤에는 손가락을 떼도 새로 연 기호 자판에 입력한 것으로 표시하지 않음")
    func testSymbolReleaseAfterRolloverDoesNotMarkInput() throws {
        let restoreSetting = enableAutoChangeToPrimary()
        defer { restoreSetting() }
        let controller = makeControllerShowingSymbolKeyboard()
        let symbolKeyboardView = controller.symbolKeyboardView
        let symbolKey = try #require(symbolKeyboardView.totalTextInterableButtonList.first {
            KeyboardSymbolInputPolicy.shouldMarkSymbolInput(buttonType: $0.type)
        })

        symbolKey.sendActions(for: .touchDown)
        tap(symbolKeyboardView.spaceButton)
        #expect(controller.currentKeyboard == controller.primaryView.keyboard)

        controller.currentKeyboard = .symbol
        symbolKey.simulateTouchRelease()
        tap(symbolKeyboardView.spaceButton)
        #expect(controller.currentKeyboard == .symbol)
    }

    // MARK: - Helpers

    private func makeControllerShowingSymbolKeyboard() -> SymbolInputSwitchTestViewController {
        let controller = SymbolInputSwitchTestViewController()
        controller.loadViewIfNeeded()
        controller.currentKeyboard = .symbol
        return controller
    }

    /// 실제 탭처럼 누르고 뗀다. 입력 액션은 눌린 버튼과 뗀 버튼이 같아야 동작한다
    private func tap(_ button: UIControl) {
        button.sendActions(for: .touchDown)
        button.simulateTouchRelease()
    }

    /// 자동 전환 설정을 켜고, 원래 값으로 되돌리는 클로저를 돌려준다
    private func enableAutoChangeToPrimary() -> () -> Void {
        let settings = UserDefaultsManager.shared
        let oldValue = settings.isAutoChangeToPrimaryEnabled
        settings.isAutoChangeToPrimaryEnabled = true
        return { settings.isAutoChangeToPrimaryEnabled = oldValue }
    }
}

private final class SymbolInputSwitchTestViewController: BaseKeyboardViewController {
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
}
