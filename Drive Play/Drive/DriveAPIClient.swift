import Foundation

nonisolated enum DriveError: LocalizedError {
    case invalidResponse
    case http(status: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Google ドライブから不正な応答を受信しました。"
        case .http(let status, let message):
            let detail = message.map { ": \($0)" } ?? ""
            switch status {
            case 401: return "認証エラー (401)\(detail)"
            case 403: return "アクセスが拒否されました (403)\(detail)"
            case 404: return "ファイルが見つかりません (404)\(detail)"
            case 429: return "リクエストが多すぎます (429)。しばらく待ってから再試行してください\(detail)"
            default: return "Google ドライブ API エラー (\(status))\(detail)"
            }
        }
    }
}

/// Google Drive API v3 クライアント（REST / URLSession）
@MainActor
final class DriveAPIClient {
    private let auth: GoogleAuthService
    private let session: URLSession
    private let baseURL = URL(string: "https://www.googleapis.com/drive/v3/")!
    private let listFields = "nextPageToken,files(id,name,mimeType,size,fileExtension,modifiedTime)"
    private let maxItems = 20_000

    init(auth: GoogleAuthService, session: URLSession = .shared) {
        self.auth = auth
        self.session = session
    }

    func accessToken(forceRefresh: Bool = false) async throws -> String {
        try await auth.validAccessToken(forceRefresh: forceRefresh)
    }

    // MARK: - 一覧・検索

    /// フォルダ直下の一覧（folderID に "root" を指定するとマイドライブ直下）
    func listChildren(of folderID: String) async throws -> [DriveItem] {
        try await listAll(query: "'\(Self.escapeQueryLiteral(folderID))' in parents and trashed = false",
                          orderBy: "folder,name_natural")
    }

    /// 共有アイテム（自分と共有されたファイル・フォルダ）
    func listSharedWithMe() async throws -> [DriveItem] {
        try await listAll(query: "sharedWithMe = true and trashed = false", orderBy: "folder,name_natural")
    }

    /// ファイル名検索
    func search(name text: String) async throws -> [DriveItem] {
        let query = "name contains '\(Self.escapeQueryLiteral(text))' and trashed = false"
        let items = try await listAll(query: query, orderBy: "folder,name_natural")
        return items
    }

    private func listAll(query: String, orderBy: String?) async throws -> [DriveItem] {
        var result: [DriveItem] = []
        var pageToken: String?
        repeat {
            try Task.checkCancellation()
            var queryItems = [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "fields", value: listFields),
                URLQueryItem(name: "pageSize", value: "1000"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
                URLQueryItem(name: "includeItemsFromAllDrives", value: "true"),
            ]
            if let orderBy { queryItems.append(URLQueryItem(name: "orderBy", value: orderBy)) }
            if let pageToken { queryItems.append(URLQueryItem(name: "pageToken", value: pageToken)) }

            let data = try await authorizedData(for: makeURL(path: "files", queryItems: queryItems))
            let page: DriveFileList
            do {
                page = try JSONDecoder().decode(DriveFileList.self, from: data)
            } catch {
                throw DriveError.invalidResponse
            }
            result.append(contentsOf: page.files)
            pageToken = page.nextPageToken
        } while pageToken != nil && result.count < maxItems
        return result
    }

    // MARK: - メディア

    /// ストリーミング／ダウンロード用 URL（Authorization: Bearer ヘッダーが必要）
    func mediaURL(fileID: String) -> URL {
        makeURL(path: "files/\(fileID)", queryItems: [
            URLQueryItem(name: "alt", value: "media"),
            URLQueryItem(name: "supportsAllDrives", value: "true"),
        ])
    }

    /// 画像などをメモリに取得
    func downloadData(fileID: String) async throws -> Data {
        try await authorizedData(for: mediaURL(fileID: fileID))
    }

    // MARK: - 共通

    private func authorizedData(for url: URL) async throws -> Data {
        var didRetryAuth = false
        while true {
            let token = try await auth.validAccessToken(forceRefresh: didRetryAuth)
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw DriveError.invalidResponse }
            if http.statusCode == 401 && !didRetryAuth {
                didRetryAuth = true
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                throw DriveError.http(status: http.statusCode, message: Self.googleErrorMessage(from: data))
            }
            return data
        }
    }

    private func makeURL(path: String, queryItems: [URLQueryItem]) -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = queryItems
        // URLComponents は "+" をエンコードしないため、サーバー側で空白と解釈されないよう明示的にエンコードする
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    /// Drive 検索クエリの文字列リテラル用エスケープ（\ と ' ）
    static func escapeQueryLiteral(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
    }

    private nonisolated struct GoogleErrorBody: Decodable {
        nonisolated struct Inner: Decodable { let message: String? }
        let error: Inner?
    }

    private static func googleErrorMessage(from data: Data) -> String? {
        (try? JSONDecoder().decode(GoogleErrorBody.self, from: data))?.error?.message
    }
}
