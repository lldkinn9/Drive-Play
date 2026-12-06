import SwiftUI

/// ファイル一覧（横画面: 左ペイン / 縦画面: シート）
struct FileBrowserView: View {
    @EnvironmentObject private var auth: GoogleAuthService
    @EnvironmentObject private var browser: DriveBrowserModel
    @EnvironmentObject private var player: PlayerController

    /// メディア選択時（縦画面のシートを閉じる用途）
    var onMediaSelected: () -> Void = {}

    var body: some View {
        Group {
            switch auth.state {
            case .notConfigured:
                notConfiguredView
            case .signedOut, .signingIn:
                signInView
            case .signedIn:
                browserContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.04))
    }

    // MARK: - 未設定

    private var notConfiguredView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Google OAuth クライアント ID が未設定です", systemImage: "exclamationmark.octagon.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("Mac で `Config/Secrets.xcconfig` を作成し、`GOOGLE_CLIENT_ID` に GCP で作成した iOS 用 OAuth クライアント ID を設定してから再ビルドしてください。")
                .font(.callout)
            Text("詳細はリポジトリの README.md を参照してください。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - サインイン

    private var signInView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "externaldrive.badge.icloud")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tint)
            Text("Google ドライブに接続")
                .font(.headline)
            Text("閲覧専用（drive.readonly）の権限でアクセスします。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                Task { await auth.signIn() }
            } label: {
                if auth.state == .signingIn {
                    ProgressView().frame(minWidth: 180)
                } else {
                    Label("Google でサインイン", systemImage: "person.badge.key")
                        .frame(minWidth: 180)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(auth.state == .signingIn)

            if let message = auth.lastErrorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .padding(20)
    }

    // MARK: - 一覧

    private var browserContent: some View {
        VStack(spacing: 0) {
            Picker("場所", selection: Binding(
                get: { browser.source },
                set: { browser.switchSource($0) }
            )) {
                ForEach(DriveBrowserModel.Source.allCases) { source in
                    Text(source.rawValue).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.top, 10)

            searchField
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            navigationRow
                .padding(.horizontal, 8)
                .padding(.bottom, 6)

            Divider()

            listArea
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("ファイル名で検索", text: $browser.searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { browser.submitSearch() }
            if !browser.searchText.isEmpty || browser.activeSearch != nil {
                Button {
                    browser.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("検索をクリア")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
    }

    private var navigationRow: some View {
        HStack(spacing: 4) {
            if browser.canGoUp {
                Button {
                    browser.goUp()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上の階層へ")
            }
            Text(browser.currentTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, browser.canGoUp ? 0 : 6)
            Spacer(minLength: 4)
            Button {
                browser.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(browser.isLoading)
            .accessibilityLabel("再読み込み")
        }
    }

    @ViewBuilder
    private var listArea: some View {
        if browser.isLoading && browser.items.isEmpty {
            ProgressView("読み込み中…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let message = browser.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                Button("再試行") { browser.reload() }
                    .buttonStyle(.bordered)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if browser.items.isEmpty {
            Text(browser.hasLoaded ? "表示できるファイルがありません\n（フォルダと対応形式のみ表示）" : "")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(browser.items) { item in
                Button {
                    handleTap(item)
                } label: {
                    FileRow(item: item, isCurrent: player.currentItem?.id == item.id, isPlaying: player.isPlaying)
                }
                .buttonStyle(.plain)
                .listRowBackground(player.currentItem?.id == item.id ? Color.accentColor.opacity(0.15) : Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .top) {
                if browser.isLoading {
                    ProgressView().padding(8)
                }
            }
        }
    }

    private func handleTap(_ item: DriveItem) {
        if item.isFolder {
            browser.open(item)
        } else if item.mediaKind != nil {
            player.select(item, in: browser.mediaItems)
            onMediaSelected()
        }
    }
}

private struct FileRow: View {
    let item: DriveItem
    let isCurrent: Bool
    let isPlaying: Bool

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 18))
                .foregroundStyle(iconColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(2)
                if let bytes = item.byteSize, !item.isFolder {
                    Text(Self.byteFormatter.string(fromByteCount: bytes))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if isCurrent {
                Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
            } else if item.isFolder {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var iconName: String {
        if item.isFolder { return "folder.fill" }
        switch item.mediaKind {
        case .video: return "film"
        case .audio: return "music.note"
        case .image: return "photo"
        case .none: return "doc"
        }
    }

    private var iconColor: Color {
        if item.isFolder { return Color(red: 0.98, green: 0.78, blue: 0.30) }
        switch item.mediaKind {
        case .video: return Color(red: 0.45, green: 0.70, blue: 1.0)
        case .audio: return Color(red: 0.75, green: 0.55, blue: 1.0)
        case .image: return Color(red: 0.40, green: 0.85, blue: 0.60)
        case .none: return .secondary
        }
    }
}
