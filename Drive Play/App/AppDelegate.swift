import AVFoundation
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// 起動時のオーディオセッション設定エラー（UI に表示する）
    static var audioSessionSetupError: String?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        configureAudioSession()
        return true
    }

    /// 回転ボタンによる強制回転のため、許可する向きを OrientationManager から返す
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationManager.shared.supportedMask
    }

    /// バックグラウンド再生・PiP のため `.playback` カテゴリを設定
    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        } catch {
            Self.audioSessionSetupError = "オーディオセッションの設定に失敗しました: \(error.localizedDescription)"
        }
    }
}
