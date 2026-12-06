import Combine
import SwiftUI
import UIKit

/// 端末の回転ロックに関わらず、画面の向きを縦/横に強制切替する。
@MainActor
final class OrientationManager: ObservableObject {
    static let shared = OrientationManager()

    nonisolated enum Lock: Equatable {
        case automatic
        case portrait
        case landscape
    }

    @Published private(set) var lock: Lock = .automatic
    /// 直近の requestGeometryUpdate のエラー（成功したフリをしないため UI へ通知）
    @Published private(set) var lastError: String?

    private init() {}

    /// AppDelegate から参照される、現在許可する向き
    var supportedMask: UIInterfaceOrientationMask {
        switch lock {
        case .automatic:
            return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        case .portrait:
            return .portrait
        case .landscape:
            return .landscape
        }
    }

    var isLocked: Bool { lock != .automatic }

    /// 現在の向きの逆へ強制切替
    func toggle(currentlyLandscape: Bool) {
        lock = currentlyLandscape ? .portrait : .landscape
        apply()
    }

    /// 強制を解除し自動回転へ戻す
    func releaseLock() {
        lock = .automatic
        apply()
    }

    private func apply() {
        lastError = nil
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            lastError = "ウィンドウシーンが見つからないため回転できません。"
            return
        }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        let mask = supportedMask
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { [weak self] error in
            let message = error.localizedDescription
            Task { @MainActor in
                self?.lastError = "画面回転に失敗しました: \(message)"
            }
        }
    }
}
