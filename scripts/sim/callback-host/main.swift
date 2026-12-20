import UIKit

/// 키보드를 쓰는 동안 입력창 쪽에서 `textWillChange`/`textDidChange`를 보내는 테스트용 호스트 앱.
/// `scripts/sim/hold.sh`가 빌드해 시뮬레이터에 띄운다.
///
/// 실행 인자
/// - `--mode none`: 콜백을 보내지 않는다
/// - `--mode noop`: 내용은 그대로 두고 콜백만 초당 `--hz`번 보낸다
/// - `--mode head`: 콜백마다 맨 앞 글자를 바꾼다
/// - `--mode write`: 키보드가 글자를 넣거나 지울 때마다 그 쓰기를 콜백으로 감싼다
/// - `--count`: 처음 채워 둘 글자 묶음(14자)의 수
///
/// 글자 수와 보낸 콜백 수는 위쪽 라벨에 `len=… pushes=… mode=…`로 적는다. `idb ui describe-all`로 읽는다.
final class CallbackTextView: UITextView {
    var wrapsWrites = false

    override func deleteBackward() {
        if wrapsWrites { inputDelegate?.textWillChange(self) }
        super.deleteBackward()
        if wrapsWrites { inputDelegate?.textDidChange(self) }
    }

    override func insertText(_ text: String) {
        if wrapsWrites { inputDelegate?.textWillChange(self) }
        super.insertText(text)
        if wrapsWrites { inputDelegate?.textDidChange(self) }
    }
}

final class HostViewController: UIViewController, UITextViewDelegate {
    private let textView = CallbackTextView()
    private let statLabel = UILabel()
    private var timer: Timer?
    private var pushes = 0
    private var toggle = false
    private var mode = "none"
    private var hz = 100.0
    private var count = 100

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String) -> String? {
            guard let index = args.firstIndex(of: key), index + 1 < args.count else { return nil }
            return args[index + 1]
        }
        mode = value("--mode") ?? mode
        hz = Double(value("--hz") ?? "") ?? hz
        count = Int(value("--count") ?? "") ?? count

        statLabel.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        statLabel.frame = CGRect(x: 12, y: 56, width: view.bounds.width - 24, height: 20)
        view.addSubview(statLabel)

        textView.font = .systemFont(ofSize: 15)
        textView.delegate = self
        textView.autocorrectionType = .no
        textView.frame = CGRect(x: 12, y: 84, width: view.bounds.width - 24, height: 300)
        textView.layer.borderWidth = 1
        textView.layer.borderColor = UIColor.separator.cgColor
        textView.text = String(repeating: "가나다라마바사아자차카타파하", count: count)
        textView.wrapsWrites = (mode == "write")
        view.addSubview(textView)
        updateStat()

        if mode == "noop" || mode == "head" {
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / hz, repeats: true) { [weak self] _ in self?.push() }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textView.becomeFirstResponder()
    }

    private func push() {
        guard textView.isFirstResponder else { return }
        textView.inputDelegate?.textWillChange(textView)
        if mode == "head", textView.textStorage.length > 0 {
            toggle.toggle()
            textView.textStorage.replaceCharacters(in: NSRange(location: 0, length: 1), with: toggle ? "A" : "B")
        }
        textView.inputDelegate?.textDidChange(textView)
        pushes += 1
        if pushes % 20 == 0 { updateStat() }
    }

    func textViewDidChange(_ textView: UITextView) { updateStat() }

    private func updateStat() {
        statLabel.text = "len=\((textView.text as NSString).length) pushes=\(pushes) mode=\(mode)"
    }
}

// iOS 27 SDK로 빌드한 앱은 scene 생명주기가 없으면 iOS 27에서 바로 종료된다
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = HostViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool { true }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}
