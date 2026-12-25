//
//  ShiftButton.swift
//  SYKeyboardCore
//
//  Created by 서동환 on 7/13/25.
//

import UIKit

import SYKeyboardAssets

/// 대문자/기호 전환 버튼
final public class ShiftButton: SecondaryButton {
    
    // MARK: - Properties
    
    private let keyboard: SYKeyboardType
    
    private let imageConfig = UIImage.SymbolConfiguration(pointSize: FontSize.imageMedium, weight: .medium, scale: .large)
    /// 심볼 이름별로 한 번 만든 이미지. 자동 대문자 판정이 `textWillChange`마다 이미지를 바꾸므로 버튼을 만들 때 준비한다.
    /// 이유는 `ReturnButton.imageCache`와 같다(#226)
    private var imageCache: [String: UIImage] = [:]
    
    // MARK: - Initializer
    
    override init(keyboard: SYKeyboardType) {
        self.keyboard = keyboard
        super.init(keyboard: keyboard)
        
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Override Methods
    
    public override func playFeedback() {
        FeedbackManager.shared.playHaptic()
        FeedbackManager.shared.playModifierSound()
    }
    
    // MARK: - Public Methods
    
    public func updateShiftState(to isShifted: Bool) {
        switch keyboard {
        case .dubeolsik, .qwerty:
            if isShifted {
                self.isGesturing = true
                primaryKeyListImageView.image = cachedImage(systemName: "shift.fill")
            } else {
                self.isGesturing = false
                primaryKeyListImageView.image = cachedImage(systemName: "shift")
            }
        case .symbol:
            if isShifted {
                primaryKeyListLabel.text = "2/2"
            } else {
                primaryKeyListLabel.text = "1/2"
            }
        default:
            assertionFailure("도달할 수 없는 case 입니다.")
        }
    }
    
    public func updateCapsLockState(to isCapsLocked: Bool) {
        switch keyboard {
        case .dubeolsik, .qwerty:
            if isCapsLocked {
                self.isPressed = true
                self.isGesturing = true
                primaryKeyListImageView.image = cachedImage(systemName: "capslock.fill")
            } else {
                self.isPressed = false
                self.isGesturing = false
                primaryKeyListImageView.image = cachedImage(systemName: "shift")
            }
        default:
            assertionFailure("도달할 수 없는 case 입니다.")
        }
    }
}

// MARK: - UI Methods

private extension ShiftButton {
    func setupUI() {
        setStyles()
    }
    
    func setStyles() {
        switch keyboard {
        case .dubeolsik, .qwerty:
            primaryKeyListImageView.image = cachedImage(systemName: "shift")
            // 시프트와 Caps Lock이 켜졌을 때 쓰는 이미지
            _ = cachedImage(systemName: "shift.fill")
            _ = cachedImage(systemName: "capslock.fill")
        case .symbol:
            primaryKeyListLabel.text = "1/2"
            primaryKeyListLabel.font = .monospacedSystemFont(ofSize: FontSize.stringKeyMedium, weight: .regular)
            
            self.configurationUpdateHandler = { [weak self] _ in
                self?.backgroundView.backgroundColor = .secondaryButton
            }
        case .naratgeul, .cheonjiin, .numeric, .tenKey:
            assertionFailure("도달할 수 없는 case 입니다.")
        }
    }

    func cachedImage(systemName: String) -> UIImage? {
        if let image = imageCache[systemName] { return image }
        let image = UIImage(systemName: systemName)?.withConfiguration(imageConfig).withTintColor(.label, renderingMode: .alwaysOriginal)
        imageCache[systemName] = image
        return image
    }
}
