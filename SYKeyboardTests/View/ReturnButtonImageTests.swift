//
//  ReturnButtonImageTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/21/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

@MainActor
@Suite("리턴 버튼 이미지")
struct ReturnButtonImageTests {

    @Test("제목을 쓰는 리턴 키에서는 이미지를 비우고, 기본 리턴 키로 돌아오면 처음 만든 이미지를 다시 쓴다")
    func testClearsImageForTitledKeyAndRestoresIt() {
        let button = ReturnButton(keyboard: .dubeolsik)

        button.update(for: .default)
        let defaultImage = button.primaryKeyListImageView.image
        button.update(for: .search)
        #expect(button.primaryKeyListImageView.image == nil)

        button.update(for: .default)
        #expect(defaultImage != nil)
        #expect(button.primaryKeyListImageView.image === defaultImage)
    }
}
