import CryptoKit
import Foundation

nonisolated struct DeviceCodeChallenge: Codable, Sendable {
    let deviceCode: String
    let userCode: String
    let verificationURI: String
    let expiresIn: Int
    let interval: Int

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationURI = "verification_uri"
        case expiresIn = "expires_in"
        case interval
    }
}

nonisolated enum DeviceAuthError: Error, LocalizedError, Sendable {
    case authorizationPending
    case slowDown
    case expiredToken
    case accessDenied
    case invalidClientID
    case invalidOAuthCallback
    case csrfStateMismatch
    case missingOAuthToken
    case unsupportedEnterpriseHost
    case serverMessage(String)

    var errorDescription: String? {
        switch self {
        case .authorizationPending:
            "Waiting for browser confirmation on github.com/login/device..."
        case .slowDown:
            "Polling interval increased by GitHub."
        case .expiredToken:
            "The device verification code expired. Please request a new code."
        case .accessDenied:
            "Authorization was declined."
        case .invalidClientID:
            "Please provide a valid GitHub OAuth App Client ID."
        case .invalidOAuthCallback:
            "There was an error signing in to GitHub. Please try again."
        case .csrfStateMismatch:
            "OAuth security state verification failed. Please sign in again."
        case .missingOAuthToken:
            "GitHub did not return an OAuth access token."
        case .unsupportedEnterpriseHost:
            "Please enter a valid GitHub Enterprise hostname (for example, github.yourcompany.com)."
        case .serverMessage(let msg):
            msg
        }
    }
}

nonisolated struct OAuthAuthorizeSessionDescriptor: Sendable {
    let authorizeURL: URL
    let callbackScheme: String
    let expectedState: String
    let enterpriseAPIBaseURL: String?
}

nonisolated struct GitHubDeviceAuthService: Sendable {
    /// Reverse-engineered native GitHub iOS OAuth configuration (`OAuthLoginSession` & `LoginScopes`)
    static let nativeOAuthClientID = "2cfa9b7a1b57de32dd0d"
    static let nativeOAuthClientSecret = "3b9295f56253dfb9e20398142ed4fb1d637f332c"
    static let nativeOAuthRedirectURI = "github://com.github.ios/oauth"
    static let nativeOAuthCallbackScheme = "github"
    static let defaultDeviceFlowClientID = "178c6fc778ccc68e1d6a"
    static let requiredLoginScopes = "repo read:org read:user user notifications gist workflow read:discussion write:discussion"

    private let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    static func generateCryptographicState() -> String {
        let key = SymmetricKey(size: .bits256)
        return key.withUnsafeBytes { bytes in
            bytes.map { String(format: "%02x", $0) }.joined()
        }
    }

    static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let secret = SymmetricKey(size: .bits256)
        let macLHS = HMAC<SHA256>.authenticationCode(for: Data(lhs.utf8), using: secret)
        return HMAC<SHA256>.isValidAuthenticationCode(Data(macLHS), authenticating: Data(rhs.utf8), using: secret)
    }

    static func normalizeEnterpriseHost(_ rawInput: String) throws -> (webBase: URL, apiBaseURL: String) {
        var cleaned = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw DeviceAuthError.unsupportedEnterpriseHost }
        if !cleaned.lowercased().hasPrefix("http://") && !cleaned.lowercased().hasPrefix("https://") {
            cleaned = "https://\(cleaned)"
        }
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        guard let url = URL(string: cleaned), let host = url.host(), host.contains(".") else {
            throw DeviceAuthError.unsupportedEnterpriseHost
        }
        let origin = "https://\(host)"
        guard let webBase = URL(string: origin) else {
            throw DeviceAuthError.unsupportedEnterpriseHost
        }
        if host.lowercased() == "github.com" {
            return (URL(string: "https://github.com")!, "https://api.github.com")
        }
        return (webBase, "\(origin)/api/v3")
    }

    func makeDotcomOAuthDescriptor() throws -> OAuthAuthorizeSessionDescriptor {
        let state = Self.generateCryptographicState()
        var comps = URLComponents(string: "https://github.com/login/oauth/authorize")
        comps?.queryItems = [
            URLQueryItem(name: "client_id", value: Self.nativeOAuthClientID),
            URLQueryItem(name: "redirect_uri", value: Self.nativeOAuthRedirectURI),
            URLQueryItem(name: "scope", value: Self.requiredLoginScopes),
            URLQueryItem(name: "state", value: state),
        ]
        guard let url = comps?.url else {
            throw DeviceAuthError.invalidOAuthCallback
        }
        return OAuthAuthorizeSessionDescriptor(
            authorizeURL: url,
            callbackScheme: Self.nativeOAuthCallbackScheme,
            expectedState: state,
            enterpriseAPIBaseURL: nil
        )
    }

    func makeEnterpriseOAuthDescriptor(rawHost: String, clientID: String) throws -> OAuthAuthorizeSessionDescriptor {
        let normalized = try Self.normalizeEnterpriseHost(rawHost)
        let trimmedClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveClientID = trimmedClientID.isEmpty ? Self.nativeOAuthClientID : trimmedClientID
        let state = Self.generateCryptographicState()

        var comps = URLComponents(url: normalized.webBase.appending(path: "login/oauth/authorize"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "client_id", value: effectiveClientID),
            URLQueryItem(name: "redirect_uri", value: Self.nativeOAuthRedirectURI),
            URLQueryItem(name: "scope", value: Self.requiredLoginScopes),
            URLQueryItem(name: "state", value: state),
        ]
        guard let url = comps?.url else {
            throw DeviceAuthError.invalidOAuthCallback
        }
        return OAuthAuthorizeSessionDescriptor(
            authorizeURL: url,
            callbackScheme: Self.nativeOAuthCallbackScheme,
            expectedState: state,
            enterpriseAPIBaseURL: normalized.apiBaseURL
        )
    }

    /// Implements `GitHubAccessTokenRequest` (`POST /login/oauth/access_token`) from `GitHubAPI.framework`.
    func exchangeAuthorizationCode(
        callbackURL: URL,
        expectedState: String,
        enterpriseHost: String? = nil,
        clientIDOverride: String? = nil,
        clientSecretOverride: String? = nil
    ) async throws -> String {
        guard let comps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let queryItems = comps.queryItems else {
            throw DeviceAuthError.invalidOAuthCallback
        }

        if let oauthErr = queryItems.first(where: { $0.name == "error" })?.value {
            if oauthErr == "access_denied" {
                throw DeviceAuthError.accessDenied
            }
            let desc = queryItems.first(where: { $0.name == "error_description" })?.value ?? oauthErr
            throw DeviceAuthError.serverMessage(desc)
        }

        guard let returnedState = queryItems.first(where: { $0.name == "state" })?.value,
              Self.constantTimeEquals(returnedState, expectedState) else {
            throw DeviceAuthError.csrfStateMismatch
        }

        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw DeviceAuthError.invalidOAuthCallback
        }

        let tokenURL: URL
        if let enterpriseHost, !enterpriseHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normalized = try Self.normalizeEnterpriseHost(enterpriseHost)
            tokenURL = normalized.webBase.appending(path: "login/oauth/access_token")
        } else {
            tokenURL = URL(string: "https://github.com/login/oauth/access_token")!
        }

        let clientID = (clientIDOverride?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? Self.nativeOAuthClientID
        let clientSecret = (clientSecretOverride?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? Self.nativeOAuthClientSecret

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: String] = [
            "client_id": clientID,
            "client_secret": clientSecret,
            "code": code,
            "redirect_uri": Self.nativeOAuthRedirectURI,
            "state": expectedState,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw DeviceAuthError.invalidOAuthCallback
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DeviceAuthError.invalidOAuthCallback
        }

        if let token = json["access_token"] as? String, !token.isEmpty {
            return token
        }

        if let err = json["error_description"] as? String ?? json["error"] as? String {
            throw DeviceAuthError.serverMessage(err)
        }

        throw DeviceAuthError.missingOAuthToken
    }

    func requestDeviceCode(
        clientID: String = Self.defaultDeviceFlowClientID,
        enterpriseHost: String? = nil,
        scopes: String = Self.requiredLoginScopes
    ) async throws -> DeviceCodeChallenge {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveClientID = trimmed.isEmpty ? Self.defaultDeviceFlowClientID : trimmed

        let endpointURL: URL
        if let enterpriseHost, !enterpriseHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normalized = try Self.normalizeEnterpriseHost(enterpriseHost)
            endpointURL = normalized.webBase.appending(path: "login/device/code")
        } else {
            endpointURL = URL(string: "https://github.com/login/device/code")!
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = ["client_id": effectiveClientID, "scope": scopes]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw DeviceAuthError.invalidClientID
        }
        return try JSONDecoder().decode(DeviceCodeChallenge.self, from: data)
    }

    func pollForAccessToken(
        clientID: String = Self.defaultDeviceFlowClientID,
        deviceCode: String,
        enterpriseHost: String? = nil
    ) async throws -> String {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveClientID = trimmed.isEmpty ? Self.defaultDeviceFlowClientID : trimmed

        let endpointURL: URL
        if let enterpriseHost, !enterpriseHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normalized = try Self.normalizeEnterpriseHost(enterpriseHost)
            endpointURL = normalized.webBase.appending(path: "login/oauth/access_token")
        } else {
            endpointURL = URL(string: "https://github.com/login/oauth/access_token")!
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "client_id": effectiveClientID,
            "device_code": deviceCode,
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await session.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DeviceAuthError.serverMessage("Unexpected OAuth response format.")
        }

        if let accessToken = json["access_token"] as? String, !accessToken.isEmpty {
            return accessToken
        }

        if let err = json["error"] as? String {
            switch err {
            case "authorization_pending": throw DeviceAuthError.authorizationPending
            case "slow_down": throw DeviceAuthError.slowDown
            case "expired_token": throw DeviceAuthError.expiredToken
            case "access_denied": throw DeviceAuthError.accessDenied
            default:
                let desc = json["error_description"] as? String ?? err
                throw DeviceAuthError.serverMessage(desc)
            }
        }

        throw DeviceAuthError.authorizationPending
    }
}
