//
//  SymbolImageLookupRecorder.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/23/26.
//

import ObjectiveC
import Testing
import UIKit

/// `body`가 도는 동안 메인 스레드에서 `UIImage(systemName:)`으로 찾은 심볼 이름을 순서대로 돌려준다
///
/// `UIImage(systemName:)`은 UIKit의 fallback trait 전역을 읽고, 이 전역은 해제된 객체를 가리킨 채 남을 수 있다(#226).
/// 조회 결과는 화면에 드러나지 않으므로 `+[UIImage systemImageNamed:]` 호출을 직접 기록한다.
/// `body`는 메인 액터에서 동기로 돌아 다른 테스트의 메인 스레드 호출이 끼어들지 않는다
@MainActor
func recordSymbolImageLookups(during body: () -> Void) throws -> [String] {
    typealias Lookup = @convention(c) (AnyClass, Selector, NSString) -> UIImage?
    let selector = NSSelectorFromString("systemImageNamed:")
    let method = try #require(class_getClassMethod(UIImage.self, selector))
    let originalImplementation = method_getImplementation(method)
    let original = unsafeBitCast(originalImplementation, to: Lookup.self)
    var names: [String] = []

    let recording: @convention(block) (AnyClass, NSString) -> UIImage? = { imageClass, name in
        if Thread.isMainThread { names.append(name as String) }
        return original(imageClass, selector, name)
    }
    method_setImplementation(method, imp_implementationWithBlock(recording))
    defer { method_setImplementation(method, originalImplementation) }

    // Swift 초기화가 이 메서드를 거치지 않게 되면 기록이 늘 비어 테스트가 저절로 통과하므로 먼저 확인한다
    _ = UIImage(systemName: "circle")
    try #require(names == ["circle"])
    names.removeAll()

    body()
    return names
}
