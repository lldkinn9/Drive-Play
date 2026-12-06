import AVFoundation
import UIKit

/// AVPlayerLayer をホストする UIView。PlayerController が 1 インスタンスだけ保持し、
/// レイアウト切替（縦/横/全画面）でも同じレイヤーを使い回すことで PiP を途切れさせない。
final class PlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // layerClass を AVPlayerLayer にしているため必ず成功する
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false // ジェスチャーは SwiftUI 側で処理
        playerLayer.videoGravity = .resizeAspect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
