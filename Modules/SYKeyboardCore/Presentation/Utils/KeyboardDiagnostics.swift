//
//  KeyboardDiagnostics.swift
//  SYKeyboardCore
//
//  Created by Claude on 8/19/26.
//

import Foundation
import os
#if DEBUG
import UIKit
#endif

/// 크래시 리포트에 남길 진단 기록
///
/// 키보드 확장은 비밀번호와 메시지를 포함한 사용자의 모든 입력을 볼 수 있다.
/// 따라서 이 경로로는 **입력한 텍스트, 그 일부, 정확한 길이를 절대 기록하지 않는다.**
/// 사용자 조작의 흐름과 상태 전이만 남긴다.
///
/// `SYKeyboardCore`는 Firebase에 의존하지 않으므로, 각 확장 타깃이
/// `record`에 실제 리포터를 연결한다.
public enum KeyboardDiagnostics {

    /// 확장 타깃에서 Crashlytics 같은 리포터로 연결한다
    public static var record: ((String) -> Void)?

    /// 리포트에 마지막 값만 남는 키-값 기록. 확장 타깃에서 Crashlytics custom key로 연결한다
    public static var recordValue: ((_ value: Any, _ key: String) -> Void)?

    /// 크래시 없이 지나간 이상 상태를 알리는 비치명 이벤트. 확장 타깃에서 Crashlytics `record(error:)`로 연결한다
    public static var recordNonFatal: ((NSError) -> Void)?

    static func log(_ message: String) {
        record?(message)
    }

    static func setValue(_ value: Any, forKey key: String) {
        recordValue?(value, key)
    }

    /// 반복 횟수를 대략적인 구간 문자열로 바꾼다.
    ///
    /// 반복 삭제 tick 수는 지운 글자 수와 거의 같으므로 그대로 남기면
    /// 사용자가 입력한 길이가 기록된다. 폭주 여부만 알 수 있도록 구간으로 줄인다.
    static func bucket(_ count: Int) -> String {
        switch count {
        case ..<0: return "invalid"
        case 0: return "0"
        case 1..<10: return "1-9"
        case 10..<50: return "10-49"
        case 50..<200: return "50-199"
        default: return "200+"
        }
    }

    /// 경과 시간(초)을 대략적인 구간 문자열로 바꾼다
    static func elapsedBucket(_ seconds: Double) -> String {
        switch seconds {
        case ..<0: return "invalid"
        case ..<1: return "<1s"
        case ..<10: return "1-10s"
        case ..<60: return "10-60s"
        default: return "60s+"
        }
    }
}

// MARK: - 비치명 이벤트

extension KeyboardDiagnostics {

    /// 비치명 이벤트 종류.
    ///
    /// 리포터는 `NSError`의 domain과 code로 이슈를 묶는다. 한 번 배포한 `code`는 바꾸지 않는다
    struct NonFatalEvent {
        let code: Int
        let name: String

        /// `textWillChange` 뒤 `textDidChange`가 대기 상한 안에 오지 않은 채 반복 틱이 왔다(#218)
        static let repeatTickWaitLimitExceeded = NonFatalEvent(code: 1, name: "repeat tick wait limit exceeded")
    }

    static let nonFatalDomain = "SYKeyboardCore.KeyboardDiagnostics"

    /// 이미 보낸 이벤트의 code
    private static let reportedNonFatalCodes = OSAllocatedUnfairLock(initialState: Set<Int>())

    /// 비치명 이벤트를 종류마다 프로세스에서 한 번만 보낸다.
    ///
    /// 리포터가 호출 스레드의 스택을 수집해 비싸고, 세션마다 최근 몇 개만 보관하기 때문이다.
    /// - Parameter info: 리포트에 함께 남길 값. 로그와 같이 입력 텍스트나 정확한 길이를 넣지 않는다
    static func reportNonFatal(_ event: NonFatalEvent, info: [String: String] = [:]) {
        // 리포터가 없으면 보낼 곳이 없다. 한 번뿐인 기회를 쓰지 않도록 먼저 막는다
        guard let recordNonFatal else { return }
        guard reportedNonFatalCodes.withLock({ $0.insert(event.code).inserted }) else { return }

        var userInfo: [String: Any] = info
        userInfo[NSLocalizedDescriptionKey] = event.name
        recordNonFatal(NSError(domain: nonFatalDomain, code: event.code, userInfo: userInfo))
    }
}

// MARK: - 누수·메모리 기록

extension KeyboardDiagnostics {

    /// 리포트에 남기는 custom key 이름
    enum ValueKey {
        static let liveControllerCount = "live_keyboard_vcs"
        static let memoryFootprintMB = "memory_footprint_mb"
    }

    /// 지금 살아 있는 키보드 VC 수. 키보드를 다시 띄울 때마다 1이 아니면 앞의 VC가 해제되지 않은 것이다
    private static let liveControllers = OSAllocatedUnfairLock(initialState: 0)

    static var liveControllerCount: Int {
        liveControllers.withLock { $0 }
    }

    static func controllerDidInit() {
        liveControllers.withLock { $0 += 1 }
    }

    static func controllerDidDeinit() {
        liveControllers.withLock { $0 -= 1 }
    }

    /// 프로세스의 물리 메모리 사용량(MB). jetsam 한도와 같은 기준인 `phys_footprint`를 쓴다
    static func memoryFootprintMB() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint / 1_048_576)
    }
}

// MARK: - Auto Layout 제약 충돌 기록

extension KeyboardDiagnostics {

    /// Debug 빌드에서 Auto Layout 제약 충돌을 `record`로 남기도록 설치한다.
    ///
    /// Release 빌드에서는 아무 일도 하지 않는다.
    static func installConstraintConflictLogging() {
        #if DEBUG
        _ = ConstraintConflictLogger.isInstalled
        #endif
    }
}

#if DEBUG
/// 제약 충돌 시 UIKit이 뷰에 보내는 비공개 콜백을 가로채 진단 기록에 남긴다.
///
/// 비공개 API를 쓰므로 Debug 빌드에서만 컴파일된다.
private enum ConstraintConflictLogger {

    /// 첫 접근 시 한 번만 swizzle한다. 콜백이 사라진 OS에서는 `false`를 반환하고 아무것도 하지 않는다
    static let isInstalled: Bool = {
        let originalSelector = NSSelectorFromString("engine:willBreakConstraint:dueToMutuallyExclusiveConstraints:")
        let swizzledSelector = #selector(
            UIView.syk_engine(_:willBreakConstraint:dueToMutuallyExclusiveConstraints:)
        )
        guard let original = class_getInstanceMethod(UIView.self, originalSelector),
              let swizzled = class_getInstanceMethod(UIView.self, swizzledSelector) else { return false }

        method_exchangeImplementations(original, swizzled)
        return true
    }()

    /// 같은 충돌이 레이아웃 패스마다 반복되므로 요약이 같으면 한 번만 남긴다
    private static var reported = Set<String>()

    /// Crashlytics 로그는 리포트당 64KB 롤링 버퍼라, 제약 충돌이 다른 진단 기록을 밀어내지 않도록 상한을 둔다
    private static let maxReported = 30

    static func report(view: UIView, broken: NSLayoutConstraint, conflicts: [NSLayoutConstraint]) {
        // reported를 동기화하지 않으므로 레이아웃 패스(메인 스레드) 밖의 호출은 버린다
        guard Thread.isMainThread else { return }
        // 리포터가 없으면 기록할 곳이 없다. 상한만 소진하지 않도록 먼저 막는다
        guard KeyboardDiagnostics.record != nil, reported.count < maxReported else { return }

        // constraint의 기본 description에는 UILabel의 text 등 사용자 입력이 섞일 수 있으므로
        // 타입 이름과 수치만 뽑아 쓴다
        let summary = "constraint conflict in \(type(of: view)):"
            + " broke [\(describe(broken))]"
            + " among [\(conflicts.map(describe).joined(separator: " | "))]"
        guard reported.insert(summary).inserted else { return }

        KeyboardDiagnostics.log(summary)
    }

    private static func describe(_ constraint: NSLayoutConstraint) -> String {
        let first = "\(typeName(of: constraint.firstItem)).\(name(constraint.firstAttribute))"
        let second = constraint.secondItem.map {
            " \(typeName(of: $0)).\(name(constraint.secondAttribute))"
        } ?? ""
        // intrinsic content size 제약의 constant는 렌더된 사용자 텍스트의 측정값이다.
        // 정수로 줄여 문자열 지문이 남지 않게 하고, 동시에 중복 억제 키가 매번 달라지는 것도 막는다
        let constant = Int(constraint.constant.rounded())
        // UIKit이 붙이는 UIView-Encapsulated-Layout-Height 같은 identifier가 원인 파악에 가장 유용하다
        let identifier = constraint.identifier.map { " id=\($0)" } ?? ""
        return "\(first) \(name(constraint.relation))\(second)"
            + " x\(constraint.multiplier) \(constant < 0 ? "" : "+")\(constant)"
            + " @\(constraint.priority.rawValue)\(identifier)"
    }

    private static func typeName(of item: AnyObject?) -> String {
        item.map { String(describing: type(of: $0)) } ?? "nil"
    }

    // ObjC NS_ENUM은 Swift로 임포트되면 케이스명 대신 타입명(`NSLayoutAttribute`)을 출력하므로 직접 매핑한다
    private static func name(_ attribute: NSLayoutConstraint.Attribute) -> String {
        switch attribute {
        case .left: return "left"
        case .right: return "right"
        case .top: return "top"
        case .bottom: return "bottom"
        case .leading: return "leading"
        case .trailing: return "trailing"
        case .width: return "width"
        case .height: return "height"
        case .centerX: return "centerX"
        case .centerY: return "centerY"
        case .lastBaseline: return "lastBaseline"
        case .firstBaseline: return "firstBaseline"
        case .leftMargin: return "leftMargin"
        case .rightMargin: return "rightMargin"
        case .topMargin: return "topMargin"
        case .bottomMargin: return "bottomMargin"
        case .leadingMargin: return "leadingMargin"
        case .trailingMargin: return "trailingMargin"
        case .centerXWithinMargins: return "centerXWithinMargins"
        case .centerYWithinMargins: return "centerYWithinMargins"
        case .notAnAttribute: return "notAnAttribute"
        @unknown default: return "attr\(attribute.rawValue)"
        }
    }

    private static func name(_ relation: NSLayoutConstraint.Relation) -> String {
        switch relation {
        case .lessThanOrEqual: return "<="
        case .equal: return "=="
        case .greaterThanOrEqual: return ">="
        @unknown default: return "rel\(relation.rawValue)"
        }
    }
}

private extension UIView {
    @objc dynamic func syk_engine(
        _ engine: Any,
        willBreakConstraint constraint: NSLayoutConstraint,
        dueToMutuallyExclusiveConstraints constraints: [NSLayoutConstraint]
    ) {
        // swizzle 이후 원본 구현을 가리킨다
        syk_engine(engine, willBreakConstraint: constraint, dueToMutuallyExclusiveConstraints: constraints)

        ConstraintConflictLogger.report(view: self, broken: constraint, conflicts: constraints)
    }
}
#endif
