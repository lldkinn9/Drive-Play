import SwiftUI

/// 上部ヘッダー（右端にバージョンを常時表示）
struct HeaderView: View {
    @EnvironmentObject private var auth: GoogleAuthService

    let showsBrowserButton: Bool
    let onBrowserTap: () -> Void

    @State private var confirmSignOut = false

    var body: some View {
        HStack(spacing: 12) {
            if showsBrowserButton {
                Button(action: onBrowserTap) {
                    Image(systemName: "folder")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ファイル一覧")
            }

            Image(systemName: "play.rectangle.on.rectangle.fill")
                .foregroundStyle(.tint)
            Text("Drive Play")
                .font(.headline)

            Spacer(minLength: 8)

            if auth.state == .signedIn {
                Menu {
                    Button(role: .destructive) {
                        confirmSignOut = true
                    } label: {
                        Label("サインアウト", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 20))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("アカウント")
            }

            // 右端: バージョン表記（Config/Version.xcconfig の MARKETING_VERSION）
            Text("v\(AppConfig.appVersion)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("バージョン \(AppConfig.appVersion)")
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(Color(white: 0.06))
        .overlay(alignment: .bottom) { Divider() }
        .confirmationDialog("サインアウトしますか？", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("サインアウトしてアクセス許可を取り消す", role: .destructive) {
                Task { await auth.signOut() }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この端末に保存された Google の認証情報を削除し、Google 側の本アプリへのアクセス許可も取り消します。")
        }
    }
}
