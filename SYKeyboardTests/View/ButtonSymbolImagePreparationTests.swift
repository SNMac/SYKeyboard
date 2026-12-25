//
//  ButtonSymbolImagePreparationTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/23/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

/// 버튼을 만든 뒤의 상태 변경은 심볼 이미지를 새로 찾지 않는다. 이유는 `recordSymbolImageLookups(during:)`에 있다(#226)
@MainActor
@Suite("버튼 심볼 이미지 준비")
struct ButtonSymbolImagePreparationTests {

    @Test("리턴 버튼은 만든 뒤 처음 기본 리턴 키로 바뀔 때도 이미지를 찾지 않음")
    func testReturnButton() throws {
        let button = ReturnButton(keyboard: .dubeolsik)

        let lookups = try recordSymbolImageLookups { button.update(for: .default) }

        #expect(lookups.isEmpty)
        #expect(button.primaryKeyListImageView.image != nil)
    }

    @Test("스페이스 버튼은 조합 중 이미지와 기본 이미지를 오가도 이미지를 찾지 않음")
    func testSpaceButton() throws {
        let button = SpaceButton(keyboard: .dubeolsik)
        let spaceImage = try #require(button.primaryKeyListImageView.image)
        var composingImage: UIImage?

        let lookups = try recordSymbolImageLookups {
            button.updateImage(systemName: "arrow.right")
            composingImage = button.primaryKeyListImageView.image
            button.updateImage(systemName: "space")
        }

        #expect(lookups.isEmpty)
        #expect(composingImage != nil)
        #expect(composingImage != spaceImage)
        #expect(button.primaryKeyListImageView.image == spaceImage)
    }

    @Test("시프트 버튼은 시프트와 Caps Lock이 바뀌어도 이미지를 찾지 않음", arguments: [SYKeyboardType.dubeolsik, .qwerty])
    func testShiftButton(_ keyboard: SYKeyboardType) throws {
        let button = ShiftButton(keyboard: keyboard)
        var images: [UIImage?] = [button.primaryKeyListImageView.image]

        let lookups = try recordSymbolImageLookups {
            button.updateShiftState(to: true)
            images.append(button.primaryKeyListImageView.image)
            button.updateCapsLockState(to: true)
            images.append(button.primaryKeyListImageView.image)
            button.updateCapsLockState(to: false)
        }

        #expect(lookups.isEmpty)
        // 꺼짐·시프트·Caps Lock 이미지는 서로 다르고, 끄면 처음 이미지로 돌아온다
        #expect(Set(images.compactMap { $0 }).count == 3)
        #expect(button.primaryKeyListImageView.image == images[0])
    }

    /// 오버레이를 연 채 화면이 돌아가면 보조 라벨을 새 크기로 다시 만든다
    @Test("기호 전환 버튼은 강조한 채 크기가 바뀐 뒤 강조를 풀어도 이미지를 찾지 않음")
    func testSwitchButton() throws {
        let button = SwitchButton(keyboard: .dubeolsik)
        button.configureOneHandedComponent(needToEmphasize: true)
        button.configureKeyboardSelectComponent(needToEmphasize: true)
        let textsBeforeResize = subLabelTexts(of: button)
        button.frame = CGRect(x: 0, y: 0, width: 24, height: 30)
        button.layoutIfNeeded()
        let emphasizedTexts = subLabelTexts(of: button)
        try #require(emphasizedTexts != textsBeforeResize)

        let lookups = try recordSymbolImageLookups {
            button.configureOneHandedComponent(needToEmphasize: false)
            button.configureKeyboardSelectComponent(needToEmphasize: false)
        }

        #expect(lookups.isEmpty)
        #expect(zip(subLabelTexts(of: button), emphasizedTexts).allSatisfy { $0 != $1 })
    }

    /// 심볼 이미지가 든 보조 라벨 두 개의 내용
    private func subLabelTexts(of button: SwitchButton) -> [NSAttributedString] {
        return button.subviews
            .compactMap { ($0 as? UILabel)?.attributedText }
            .filter { $0.containsAttachments(in: NSRange(location: 0, length: $0.length)) }
    }
}
