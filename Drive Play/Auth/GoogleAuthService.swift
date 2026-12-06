import AuthenticationServices
import Combine
import Foundation
import UIKit

nonisolated enum AuthError: LocalizedError {
    case notConfigured
    case cancelled
    case stateMismatch
    case missingAuthorizationCode
    case authorizationDenied(String)
    case tokenEndpoint(code: String, description: String?)
    case missingRefreshToken
    case scopeNotGranted
    case notSignedIn
    case reauthenticationRequired
    case sessionStartFailed
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "GOOGLE_CLIENT_ID が未設定です。Config/Secrets.xcconfig を設定して再ビルドしてください。"
        case .cancelled:
            return "サインインがキャンセルされました。"
        case .stateMismatch:
            return "認証応答の state が一致しません（安全のため中断しました）。"
        case .missingAuthorizationCode:
            return "認可コードを取得できませんでした。"
        case .authorizationDenied(let reason):
            return "Google が認可を拒否しました: \(reason)"
        case .tokenEndpoint(let code, let description):
            return "トークン取得エラー: \(code)\(description.map { "（\($0)）" } ?? "")"
        case .missingRefreshToken:
            return "リフレッシュトークンが返されませんでした。Google アカウントの「サードパーティ アクセス」から本アプリを削除して再度サインインしてください。"
        case .scopeNotGranted:
            return "Google ドライブの閲覧権限が許可されていません。サインイン時にドライブへのアクセスにチェックを入れてください。"
        case .notSignedIn:
            return "サインインしていません。"
        case .reauthenticationRequired:
            return "Google の認証が失効しました。再度サインインしてください。"
        case .sessionStartFailed:
            return "認証画面を開始できませんでした。"
        case .invalidResponse:
            return "認証サーバーから不正な応答を受信しました。"
        }
    }
}

/// Google OAuth 2.0（Authorization Code + PKCE）。リフレッシュトークンは Keychain に保存する。
@MainActor
final class GoogleAuthService: NSObject, ObservableObject {
    nonisolated enum State: Equatable {
        case notConfigured
        case signedOut
        case signingIn
        case signedIn
    }

    @Published private(set) var state: State
    @Published var lastErrorMessage: String?

    static let driveScope = "https://www.googleapis.com/auth/drive.readonly"

    private let authorizationEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    private let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
    private let revokeEndpoint = URL(string: "https://oauth2.googleapis.com/revoke")!

    private let keychain: KeychainStore
    private static let refreshTokenAccount = "refresh_token"
    private var refreshTokenAccount: String { Self.refreshTokenAccount }
    private let clientID: String?
    private let session: URLSession

    private var accessToken: String?
    private var accessTokenExpiry: Date = .distantPast
    private var refreshTask: Task<String, Error>?
    private var authSession: ASWebAuthenticationSession?

    init(session: URLSession = .shared) {
        let clientID = AppConfig.googleClientID
        let store = KeychainStore(service: "DrivePlay.GoogleOAuth")
        self.clientID = clientID
        self.session = session
        self.keychain = store

        let initialState: State
        var initialError: String?
        if clientID == nil {
            initialState = .notConfigured
        } else {
            do {
                initialState = try store.data(for: Self.refreshTokenAccount) != nil ? .signedIn : .signedOut
            } catch {
                initialState = .signedOut
                initialError = error.localizedDescription
            }
        }
        _state = Published(initialValue: initialState)
        _lastErrorMessage = Published(initialValue: initialError)
        super.init()
    }

    // MARK: - Sign in

    func signIn() async {
        guard let clientID else {
            state = .notConfigured
            lastErrorMessage = AuthError.notConfigured.localizedDescription
            return
        }
        guard state != .signingIn else { return }
        lastErrorMessage = nil
        state = .signingIn

        do {
            let verifier = PKCE.randomURLSafeString(byteCount: 64)
            let challenge = PKCE.codeChallenge(for: verifier)
            let expectedState = PKCE.randomURLSafeString(byteCount: 24)
            let scheme = AppConfig.reversedClientID(clientID)
            let redirectURI = "\(scheme):/oauth2redirect"

            var components = URLComponents(url: authorizationEndpoint, resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: clientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: Self.driveScope),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: expectedState),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
            ]
            guard let authURL = components.url else { throw AuthError.invalidResponse }

            let callbackURL = try await presentAuthSession(url: authURL, callbackScheme: scheme)
            let params = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func param(_ name: String) -> String? { params.first(where: { $0.name == name })?.value }

            if let error = param("error") { throw AuthError.authorizationDenied(error) }
            guard param("state") == expectedState else { throw AuthError.stateMismatch }
            guard let code = param("code"), !code.isEmpty else { throw AuthError.missingAuthorizationCode }

            let token = try await requestToken(form: [
                "code": code,
                "client_id": clientID,
                "redirect_uri": redirectURI,
                "grant_type": "authorization_code",
                "code_verifier": verifier,
            ])
            // 段階的な同意画面でドライブ権限が外された場合を検出する
            guard let scope = token.scope, scope.split(separator: " ").contains(Substring(Self.driveScope)) else {
                throw AuthError.scopeNotGranted
            }
            guard let refreshToken = token.refreshToken, !refreshToken.isEmpty else {
                throw AuthError.missingRefreshToken
            }
            try keychain.set(Data(refreshToken.utf8), for: refreshTokenAccount)
            storeAccessToken(token)
            state = .signedIn
        } catch AuthError.cancelled {
            state = .signedOut
        } catch {
            state = .signedOut
            lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Sign out

    /// Keychain のトークンを削除し、Google 側のアクセス許可も取り消す（UI 側で確認ダイアログを経由すること）
    func signOut() async {
        let storedRefresh = (try? keychain.data(for: refreshTokenAccount)).flatMap { $0 }.flatMap { String(data: $0, encoding: .utf8) }
        do {
            try keychain.delete(account: refreshTokenAccount)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        refreshTask?.cancel()
        refreshTask = nil
        accessToken = nil
        accessTokenExpiry = .distantPast
        state = clientID == nil ? .notConfigured : .signedOut

        if let token = storedRefresh {
            var request = URLRequest(url: revokeEndpoint)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.formEncoded(["token": token])
            do {
                let (_, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    lastErrorMessage = "端末からはサインアウトしましたが、Google 側のアクセス取り消しに失敗しました（HTTP \(http.statusCode)）。Google アカウント設定から手動で削除してください。"
                }
            } catch {
                lastErrorMessage = "端末からはサインアウトしましたが、Google 側のアクセス取り消しに失敗しました: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Access token

    /// 有効なアクセストークンを返す。期限が近い場合や forceRefresh 時はリフレッシュする。
    func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let accessToken, accessTokenExpiry.timeIntervalSinceNow > 120 {
            return accessToken
        }
        if let refreshTask {
            return try await refreshTask.value
        }
        let task = Task { try await self.refreshAccessToken() }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func refreshAccessToken() async throws -> String {
        guard let clientID else { throw AuthError.notConfigured }
        guard let data = try keychain.data(for: refreshTokenAccount),
              let refreshToken = String(data: data, encoding: .utf8) else {
            state = .signedOut
            throw AuthError.notSignedIn
        }
        do {
            let token = try await requestToken(form: [
                "client_id": clientID,
                "refresh_token": refreshToken,
                "grant_type": "refresh_token",
            ])
            if let rotated = token.refreshToken, !rotated.isEmpty {
                try keychain.set(Data(rotated.utf8), for: refreshTokenAccount)
            }
            storeAccessToken(token)
            return token.accessToken
        } catch AuthError.tokenEndpoint(let code, _) where code == "invalid_grant" {
            // リフレッシュトークン失効（取り消し・テストモードの 7 日失効など）
            try? keychain.delete(account: refreshTokenAccount)
            accessToken = nil
            accessTokenExpiry = .distantPast
            state = .signedOut
            lastErrorMessage = AuthError.reauthenticationRequired.localizedDescription
            throw AuthError.reauthenticationRequired
        }
    }

    private func storeAccessToken(_ token: TokenResponse) {
        accessToken = token.accessToken
        accessTokenExpiry = Date().addingTimeInterval(TimeInterval(token.expiresIn ?? 3600))
    }

    // MARK: - Token endpoint

    private nonisolated struct TokenResponse: Decodable {
        let accessToken: String
        let expiresIn: Int?
        let refreshToken: String?
        let scope: String?
        let tokenType: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresIn = "expires_in"
            case refreshToken = "refresh_token"
            case scope
            case tokenType = "token_type"
        }
    }

    private nonisolated struct TokenErrorResponse: Decodable {
        let error: String
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case error
            case errorDescription = "error_description"
        }
    }

    private func requestToken(form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncoded(form)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let body = try? JSONDecoder().decode(TokenErrorResponse.self, from: data) {
                throw AuthError.tokenEndpoint(code: body.error, description: body.errorDescription)
            }
            throw AuthError.tokenEndpoint(code: "HTTP \(http.statusCode)", description: nil)
        }
        do {
            return try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw AuthError.invalidResponse
        }
    }

    private static let formAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func formEncoded(_ params: [String: String]) -> Data {
        params
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
            .data(using: .utf8) ?? Data()
    }

    // MARK: - ASWebAuthenticationSession

    /// 継続（continuation）の二重 resume を防ぐための箱
    private nonisolated final class ResumeOnce {
        private var continuation: CheckedContinuation<URL, Error>?
        private let lock = NSLock()

        init(_ continuation: CheckedContinuation<URL, Error>) { self.continuation = continuation }

        func resume(with result: Result<URL, Error>) {
            lock.lock()
            let c = continuation
            continuation = nil
            lock.unlock()
            c?.resume(with: result)
        }
    }

    private func presentAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        defer { authSession = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let once = ResumeOnce(continuation)
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme)) { callbackURL, error in
                if let error {
                    if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                        once.resume(with: .failure(AuthError.cancelled))
                    } else {
                        once.resume(with: .failure(error))
                    }
                    return
                }
                guard let callbackURL else {
                    once.resume(with: .failure(AuthError.invalidResponse))
                    return
                }
                once.resume(with: .success(callbackURL))
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() {
                once.resume(with: .failure(AuthError.sessionStartFailed))
            }
        }
    }
}

extension GoogleAuthService: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
                return keyWindow
            }
            if let window = scenes.first?.windows.first {
                return window
            }
            return ASPresentationAnchor()
        }
    }
}
