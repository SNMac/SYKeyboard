//
//  TextChangeSymbolImageLookupTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/23/26.
//

import Testing
import UIKit

@testable import EnglishKeyboardCore
@testable import HangeulEnglishKeyboardCore
@testable import HangeulKeyboardCore
@testable import SYKeyboardCore

/// `textWillChange`·`textDidChange`는 UIKit이 fallback trait 전역을 맞춰 두지 않은 채 부른다.
/// 새로 띄운 키보드가 여기서 심볼 이미지를 찾으면 전역이 깨져 있을 때 크래시한다(#226)
@Suite("텍스트 변경 콜백의 심볼 이미지 조회", .sharedUserDefaults)
@MainActor
struct TextChangeSymbolImageLookupTests {

    @Test("새로 만든 한글 키보드는 텍스트 변경 콜백에서 심볼 이미지를 찾지 않음",
          arguments: [HangeulKeyboardType.naratgeul, .cheonjiin, .dubeolsik])
    func testHangeulKeyboard(_ keyboard: HangeulKeyboardType) throws {
        try restoringStoredValue(forKey: UserDefaultsKeys.selectedHangeulKeyboard) {
            UserDefaultsManager.shared.selectedHangeulKeyboard = keyboard
            try expectNoLookups(in: TestHangeulViewController())
        }
    }

    @Test("새로 만든 영문 키보드는 자동 대문자로 시프트가 켜져도 텍스트 변경 콜백에서 심볼 이미지를 찾지 않음")
    func testEnglishKeyboard() throws {
        try restoringStoredValue(forKey: UserDefaultsKeys.isAutoCapitalizationEnabled) {
            UserDefaultsManager.shared.isAutoCapitalizationEnabled = true
            try expectNoLookups(in: TestEnglishViewController())
        }
    }

    @Test("새로 만든 한영 키보드는 텍스트 변경 콜백에서 심볼 이미지를 찾지 않음",
          arguments: [HangeulEnglishLanguageMode.hangeul, .english])
    func testHangeulEnglishKeyboard(_ mode: HangeulEnglishLanguageMode) throws {
        try restoringStoredValue(forKey: UserDefaultsKeys.isAutoCapitalizationEnabled) {
            UserDefaultsManager.shared.isAutoCapitalizationEnabled = true
            try restoringStoredValue(forKey: UserDefaultsKeys.lastHangeulEnglishLanguageMode) {
                UserDefaultsManager.shared.lastHangeulEnglishLanguageMode = mode
                try expectNoLookups(in: TestHangeulEnglishViewController())
            }
        }
    }

    @Test("기호 전환 버튼의 오버레이를 연 채 숫자 패드 필드로 옮겨도 텍스트 변경 콜백에서 심볼 이미지를 찾지 않음",
          arguments: [HangeulEnglishLanguageMode.hangeul, .english])
    func testClosingSwitchOverlay(_ mode: HangeulEnglishLanguageMode) throws {
        try restoringStoredValue(forKey: UserDefaultsKeys.lastHangeulEnglishLanguageMode) {
            UserDefaultsManager.shared.lastHangeulEnglishLanguageMode = mode
            let controller = TestHangeulEnglishViewController()
            controller.loadViewIfNeeded()
            controller.textWillChange(nil)
            controller.textDidChange(nil)
            let keyboardView = controller.primaryKeyboardView
            keyboardView.showOneHandedModeSelectOverlay(of: .center)
            keyboardView.switchButton.configureOneHandedComponent(needToEmphasize: true)

            controller.proxy.keyboardType = .numberPad
            let lookups = try recordSymbolImageLookups {
                controller.textWillChange(nil)
                controller.textDidChange(nil)
            }

            #expect(lookups.isEmpty)
            #expect(controller.currentKeyboard == .tenKey)
            #expect(keyboardView.oneHandedModeSelectOverlayView.isHidden)
        }
    }

    /// 빈 입력창(앞 문맥 `nil`)에서 첫 콜백 한 쌍을 보낸다. 이때 영문은 자동 대문자로 시프트가 켜진다
    private func expectNoLookups(
        in controller: some BaseKeyboardViewController & ProxyProviding,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        controller.proxy.beforeInput = nil
        controller.proxy.stubbedHasText = false
        controller.loadViewIfNeeded()

        let lookups = try recordSymbolImageLookups {
            controller.textWillChange(nil)
            controller.textDidChange(nil)
        }

        #expect(lookups.isEmpty, sourceLocation: sourceLocation)
    }
}

// MARK: - Test Helpers

@MainActor
private protocol ProxyProviding {
    var proxy: CountingTextDocumentProxy { get }
}

@MainActor
private final class TestHangeulViewController: HangeulKeyboardCoreViewController, ProxyProviding {
    let proxy = CountingTextDocumentProxy()
    override var textDocumentProxy: any UITextDocumentProxy { proxy }
}

@MainActor
private final class TestEnglishViewController: EnglishKeyboardCoreViewController, ProxyProviding {
    let proxy = CountingTextDocumentProxy()
    override var textDocumentProxy: any UITextDocumentProxy { proxy }
}

@MainActor
private final class TestHangeulEnglishViewController: HangeulEnglishKeyboardCoreViewController, ProxyProviding {
    let proxy = CountingTextDocumentProxy()
    override var textDocumentProxy: any UITextDocumentProxy { proxy }
}

/// `body`가 바꾼 저장값을 끝난 뒤 원래 값으로 되돌린다
@MainActor
private func restoringStoredValue(forKey key: String, _ body: () throws -> Void) rethrows {
    let storage = UserDefaultsManager.shared.storage
    let original = storage.object(forKey: key)
    defer {
        if let original {
            storage.set(original, forKey: key)
        } else {
            storage.removeObject(forKey: key)
        }
    }
    try body()
}
