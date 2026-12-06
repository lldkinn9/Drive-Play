import Foundation

/// Info.plist（= xcconfig から注入されたビルド設定）を読み取るアプリ設定。
nonisolated enum AppConfig {
    /// `MARKETING_VERSION`（npm run version:bump で同期）
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// `CURRENT_PROJECT_VERSION`
    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    private static let clientIDSuffix = ".apps.googleusercontent.com"

    /// Config/Secrets.xcconfig の `GOOGLE_CLIENT_ID`。未設定・形式不正の場合は nil（ダミー値で動作させない）。
    static var googleClientID: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              !value.contains("$("),
              value.hasSuffix(clientIDSuffix),
              value.count > clientIDSuffix.count else { return nil }
        return value
    }

    /// iOS OAuth クライアントのリダイレクト用カスタム URL スキーム
    /// 例: `123-abc.apps.googleusercontent.com` → `com.googleusercontent.apps.123-abc`
    static func reversedClientID(_ clientID: String) -> String {
        let prefix = String(clientID.dropLast(clientIDSuffix.count))
        return "com.googleusercontent.apps.\(prefix)"
    }
}
