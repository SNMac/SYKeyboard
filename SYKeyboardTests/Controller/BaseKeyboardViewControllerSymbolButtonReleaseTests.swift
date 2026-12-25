//
//  BaseKeyboardViewControllerSymbolButtonReleaseTests.swift
//  SYKeyboardTests
//
//  Created by Claude on 12/20/26.
//

import Testing
import UIKit

@testable import SYKeyboardCore

/// 기호 자판의 작은따옴표·스페이스·리턴 버튼에는 입력 뒤 기본 자판으로 돌아가는 `UIAction`이 붙는다.
/// 그 액션이 자기가 붙은 버튼을 강하게 붙잡으면 VC가 해제된 뒤에도 버튼이 하위 뷰·제약·제스처째 남는다(#219).
/// VC와 Coordinator의 `deinit`은 정상으로 찍혀 로그로는 드러나지 않으므로 버튼 해제를 직접 확인한다
@MainActor
@Suite("기호 자판 입력 버튼이 키보드 VC와 함께 해제되는 계약", .sharedUserDefaults)
struct BaseKeyboardViewControllerSymbolButtonReleaseTests {

    @Test("VC를 놓으면 기호 자판의 입력 버튼이 하나도 남지 않음")
    func testSymbolTextInteractableButtonsAreReleasedWithController() {
        weak var weakController: SymbolButtonReleaseTestViewController?
        var trackedButtons: [TrackedButton] = []
        autoreleasepool {
            let controller = SymbolButtonReleaseTestViewController()
            let window = UIWindow(frame: UIScreen.main.bounds)
            window.addSubview(controller.view)
            // 실제 키보드처럼 첫 표시까지 진행해 버튼이 뷰 계층에 올라간 상태를 만든다
            controller.viewWillAppear(false)
            trackedButtons = controller.symbolKeyboardView.totalTextInterableButtonList.map {
                TrackedButton(button: $0, name: "\(Swift.type(of: $0)) \($0.type)")
            }
            controller.view.removeFromSuperview()
            weakController = controller
        }
        // 창에 올렸던 VC는 UIKit이 예약한 main queue 작업이 끝난 뒤 해제되므로 런루프를 한 번 돌린다
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))

        let remainingButtonNames = trackedButtons.filter { $0.button != nil }.map(\.name)

        #expect(weakController == nil)
        #expect(!trackedButtons.isEmpty)
        #expect(remainingButtonNames.isEmpty)
    }
}

/// 버튼을 붙잡지 않고 해제 여부만 지켜본다. `name`은 실패했을 때 어느 버튼이 남았는지 알리는 용도다
private struct TrackedButton {
    weak var button: BaseKeyboardButton?
    let name: String
}

private final class SymbolButtonReleaseTestViewController: BaseKeyboardViewController {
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
