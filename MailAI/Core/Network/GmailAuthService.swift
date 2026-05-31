import Foundation
import AuthenticationServices
import SwiftUI
import UIKit

// MARK: - Gmail OAuth 服务

@MainActor
class GmailAuthService: NSObject, ObservableObject {
    static let shared = GmailAuthService()

    @Published var isAuthenticated = false
    @Published var userEmail: String = ""
    @Published var userName: String = ""
    @Published var accessToken: String = ""
    @Published var error: Error?

    private let clientID: String
    private let redirectURI: String
    private let scopes = [
        "https://www.googleapis.com/auth/gmail.readonly",
        "https://www.googleapis.com/auth/gmail.send",
        "https://www.googleapis.com/auth/gmail.modify",
        "https://www.googleapis.com/auth/userinfo.email",
        "https://www.googleapis.com/auth/userinfo.profile"
    ]

    override private init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let configuredClientID = (info["GCP_CLIENT_ID"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.mailai.app"

        self.clientID = configuredClientID
        self.redirectURI = "\(bundleIdentifier):/oauth2callback"

        super.init()

        SecureStore.shared.migrateLegacyValues()
    }

    // MARK: - OAuth URL 生成

    /// 生成 OAuth 授权 URL
    private func generateAuthURL() -> URL? {
        guard isOAuthConfigured else {
            return nil
        }

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        return components?.url
    }

    // MARK: - 登录

    /// 使用 ASWebAuthenticationSession 登录
    func signIn(presentationContextProvider: ASWebAuthenticationPresentationContextProviding) async throws {
        guard isOAuthConfigured else {
            throw GmailAuthError.missingConfiguration
        }

        guard let authURL = generateAuthURL() else {
            throw GmailAuthError.invalidURL
        }

        let callbackScheme = "com.mailai.app"

        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let callbackURL = callbackURL,
                      let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "code" })?.value else {
                    continuation.resume(throwing: GmailAuthError.noAuthCode)
                    return
                }

                // 获取访问令牌
                Task { @MainActor in
                    do {
                        try await self.exchangeCodeForToken(code: code)
                        try await self.fetchUserInfo()
                        self.isAuthenticated = true
                        self.saveAuthData()
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            session.presentationContextProvider = presentationContextProvider
            session.prefersEphemeralWebBrowserSession = false
            session.start()
        }
    }

    // MARK: - Token 交换

    /// 使用授权码交换访问令牌
    private func exchangeCodeForToken(code: String) async throws {
        let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "code": code,
            "client_id": clientID,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code"
        ]

        request.httpBody = bodyParams
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw GmailAuthError.tokenExchangeFailed
        }

        let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
        self.accessToken = tokenResponse.accessToken
        try? SecureStore.shared.set(tokenResponse.accessToken, for: .gmailAccessToken)

        // 保存刷新令牌
        if let refreshToken = tokenResponse.refreshToken {
            try? SecureStore.shared.set(refreshToken, for: .gmailRefreshToken)
        }
    }

    // MARK: - 用户信息获取

    /// 获取用户信息
    private func fetchUserInfo() async throws {
        let userInfoURL = URL(string: "https://www.googleapis.com/oauth2/v2/userinfo")!

        var request = URLRequest(url: userInfoURL)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw GmailAuthError.userInfoFetchFailed
        }

        let userInfo = try JSONDecoder().decode(UserInfo.self, from: data)
        self.userEmail = userInfo.email
        self.userName = userInfo.name
    }

    // MARK: - 静默登录

    /// 使用刷新令牌静默登录
    func silentSignIn() async throws {
        guard let refreshToken = SecureStore.shared.string(for: .gmailRefreshToken) else {
            throw GmailAuthError.noRefreshToken
        }

        let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "refresh_token": refreshToken,
            "client_id": clientID,
            "grant_type": "refresh_token"
        ]

        request.httpBody = bodyParams
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw GmailAuthError.tokenRefreshFailed
        }

        let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
        self.accessToken = tokenResponse.accessToken
        self.isAuthenticated = true
        try? SecureStore.shared.set(tokenResponse.accessToken, for: .gmailAccessToken)

        // 尝试获取用户信息
        try? await fetchUserInfo()
    }

    // MARK: - 登出

    /// 登出
    func signOut() {
        isAuthenticated = false
        userEmail = ""
        userName = ""
        accessToken = ""
        SecureStore.shared.removeValue(for: .gmailRefreshToken)
        SecureStore.shared.removeValue(for: .gmailAccessToken)
        clearAuthData()
    }

    // MARK: - 数据持久化

    /// 保存认证数据
    private func saveAuthData() {
        UserDefaults.standard.set(userEmail, forKey: "gmail_user_email")
        UserDefaults.standard.set(userName, forKey: "gmail_user_name")
        UserDefaults.standard.set(isAuthenticated, forKey: "gmail_is_authenticated")
    }

    /// 加载保存的认证数据
    func loadSavedAuthData() {
        userEmail = UserDefaults.standard.string(forKey: "gmail_user_email") ?? ""
        userName = UserDefaults.standard.string(forKey: "gmail_user_name") ?? ""
        isAuthenticated = UserDefaults.standard.bool(forKey: "gmail_is_authenticated")
        accessToken = SecureStore.shared.string(for: .gmailAccessToken) ?? ""
    }

    private func clearAuthData() {
        UserDefaults.standard.removeObject(forKey: "gmail_user_email")
        UserDefaults.standard.removeObject(forKey: "gmail_user_name")
        UserDefaults.standard.set(false, forKey: "gmail_is_authenticated")
    }

    private var isOAuthConfigured: Bool {
        !clientID.isEmpty && !clientID.contains("YOUR_GCP_CLIENT_ID")
    }
}

// MARK: - 数据模型

struct TokenResponse: Codable {
    let accessToken: String
    let expiresIn: Int
    let tokenType: String
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case tokenType = "token_type"
        case refreshToken = "refresh_token"
    }
}

struct UserInfo: Codable {
    let id: String
    let email: String
    let name: String
    let picture: String?
}

// MARK: - 错误类型

enum GmailAuthError: LocalizedError {
    case invalidURL
    case noAuthCode
    case tokenExchangeFailed
    case tokenRefreshFailed
    case userInfoFetchFailed
    case noRefreshToken
    case missingConfiguration

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "无效的授权 URL"
        case .noAuthCode:
            return "未获取到授权码"
        case .tokenExchangeFailed:
            return "令牌交换失败"
        case .tokenRefreshFailed:
            return "令牌刷新失败"
        case .userInfoFetchFailed:
            return "获取用户信息失败"
        case .noRefreshToken:
            return "没有保存的刷新令牌，请重新登录"
        case .missingConfiguration:
            return "Google 登录尚未配置。请先在 Info.plist 中填写真实的 GCP Client ID。"
        }
    }
}

// MARK: - ASWebAuthenticationPresentationContextProviding 扩展

extension GmailAuthService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first else {
            return ASPresentationAnchor()
        }
        return window
    }
}
