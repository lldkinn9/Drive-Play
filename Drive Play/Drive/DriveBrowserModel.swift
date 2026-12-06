import Combine
import Foundation

/// ファイル一覧（フォルダ階層・共有アイテム・検索）の状態
@MainActor
final class DriveBrowserModel: ObservableObject {
    nonisolated enum Source: String, CaseIterable, Identifiable {
        case myDrive = "マイドライブ"
        case sharedWithMe = "共有アイテム"
        var id: String { rawValue }
    }

    nonisolated struct Crumb: Hashable {
        let id: String
        let name: String
    }

    @Published private(set) var source: Source = .myDrive
    @Published private(set) var path: [Crumb] = []
    @Published private(set) var items: [DriveItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasLoaded = false
    @Published var searchText = ""
    @Published private(set) var activeSearch: String?

    private let drive: DriveAPIClient
    private var loadTask: Task<Void, Never>?

    init(drive: DriveAPIClient) {
        self.drive = drive
    }

    var currentTitle: String {
        if let activeSearch { return "検索: \(activeSearch)" }
        return path.last?.name ?? source.rawValue
    }

    var canGoUp: Bool { activeSearch != nil || !path.isEmpty }

    /// 現在の一覧に含まれる再生・表示可能なメディア（プレイリストとして使用）
    var mediaItems: [DriveItem] { items.filter { $0.mediaKind != nil } }

    // MARK: - 操作

    func reload() {
        if let activeSearch {
            run { [drive] in try await drive.search(name: activeSearch) }
            return
        }
        if let folder = path.last {
            run { [drive] in try await drive.listChildren(of: folder.id) }
            return
        }
        switch source {
        case .myDrive:
            run { [drive] in try await drive.listChildren(of: "root") }
        case .sharedWithMe:
            run { [drive] in try await drive.listSharedWithMe() }
        }
    }

    func switchSource(_ newSource: Source) {
        guard newSource != source || activeSearch != nil || !path.isEmpty else { return }
        source = newSource
        path = []
        activeSearch = nil
        searchText = ""
        reload()
    }

    func open(_ folder: DriveItem) {
        guard folder.isFolder else { return }
        if activeSearch != nil {
            activeSearch = nil
            path = [Crumb(id: folder.id, name: folder.name)]
        } else {
            path.append(Crumb(id: folder.id, name: folder.name))
        }
        reload()
    }

    func goUp() {
        if activeSearch != nil {
            clearSearch()
            return
        }
        guard !path.isEmpty else { return }
        path.removeLast()
        reload()
    }

    func submitSearch() {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            clearSearch()
            return
        }
        activeSearch = text
        reload()
    }

    func clearSearch() {
        searchText = ""
        guard activeSearch != nil else { return }
        activeSearch = nil
        reload()
    }

    /// サインアウト時に一覧を破棄
    func reset() {
        loadTask?.cancel()
        loadTask = nil
        source = .myDrive
        path = []
        items = []
        activeSearch = nil
        searchText = ""
        errorMessage = nil
        isLoading = false
        hasLoaded = false
    }

    // MARK: - 内部

    private func run(_ operation: @escaping () async throws -> [DriveItem]) {
        loadTask?.cancel()
        isLoading = true
        errorMessage = nil
        loadTask = Task { [weak self] in
            do {
                let fetched = try await operation()
                guard !Task.isCancelled, let self else { return }
                self.items = Self.sorted(fetched.filter { $0.isFolder || $0.mediaKind != nil })
                self.isLoading = false
                self.hasLoaded = true
            } catch {
                guard !Task.isCancelled, let self else { return }
                if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
                self.items = []
                self.errorMessage = error.localizedDescription
                self.isLoading = false
                self.hasLoaded = true
            }
        }
    }

    /// フォルダ優先 → 名前の自然順（Finder 準拠）
    private static func sorted(_ items: [DriveItem]) -> [DriveItem] {
        items.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}
