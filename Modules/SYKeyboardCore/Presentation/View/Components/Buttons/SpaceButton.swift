//
//  SpaceButton.swift
//  SYKeyboardCore
//
//  Created by 서동환 on 7/14/25.
//

import UIKit

/// 스페이스 버튼
final public class SpaceButton: PrimaryButton, TextInteractable {
    
    // MARK: - Properties
    
    public let type: TextInteractableType = .spaceButton

    private let imageConfig = UIImage.SymbolConfiguration(pointSize: FontSize.imageMedium, weight: .medium, scale: .large)
    /// 심볼 이름별로 한 번 만든 이미지. 한글 자판은 `textWillChange`마다 이미지를 바꾸므로 버튼을 만들 때 준비한다.
    /// 이유는 `ReturnButton.imageCache`와 같다(#226)
    private var imageCache: [String: UIImage] = [:]
    
    // MARK: - Initializer
    
    public override init(keyboard: SYKeyboardType) {
        super.init(keyboard: keyboard)
        
        setupUI()
    }
    
    @MainActor required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Override Methods
    
    public override func playFeedback() {
        FeedbackManager.shared.playHaptic()
        FeedbackManager.shared.playModifierSound()
    }
    
    // MARK: - Internal Methods
    
    /// 버튼의 시스템 이미지를 업데이트합니다.
    func updateImage(systemName: String) {
        primaryKeyListImageView.image = cachedImage(systemName: systemName)
    }
}

// MARK: - UI Methods

private extension SpaceButton {
    func setupUI() {
        setStyles()
    }
    
    func setStyles() {
        primaryKeyListImageView.image = cachedImage(systemName: "space")
        // 한글 조합 중에 쓰는 이미지
        _ = cachedImage(systemName: "arrow.right")
    }

    func cachedImage(systemName: String) -> UIImage? {
        if let image = imageCache[systemName] { return image }
        let image = UIImage(systemName: systemName)?.withConfiguration(imageConfig).withTintColor(.label, renderingMode: .alwaysOriginal)
        imageCache[systemName] = image
        return image
    }
}
