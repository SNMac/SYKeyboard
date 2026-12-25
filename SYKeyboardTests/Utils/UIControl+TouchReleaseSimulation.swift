//
//  UIControl+TouchReleaseSimulation.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/23/26.
//

import UIKit

extension UIControl {
    /// 손가락을 뗀 것처럼 `touchUpInside`에 등록된 `UIAction`을 등록 순서대로 실행한다.
    ///
    /// `BaseKeyboardButton`은 `sendActions(for:)`를 코드 호출로 구분하므로(`isProgrammaticCall`)
    /// 그것으로는 이미 처리한 누름에서 손가락을 떼는 경우를 만들 수 없다
    func simulateTouchRelease() {
        var releaseActions: [UIAction] = []
        enumerateEventHandlers { action, _, event, _ in
            if let action, event.contains(.touchUpInside) { releaseActions.append(action) }
        }
        releaseActions.forEach { sendAction($0) }
    }
}
