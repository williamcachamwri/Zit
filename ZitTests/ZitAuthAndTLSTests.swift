import Foundation
import Testing
@testable import Zit

struct ZitAuthAndTLSTests {
    @Test("CertificateTrustEvaluator validates live GitHub TLS trust chain on dedicated serial queue without crashing")
    func liveGitHubTLSTrustEvaluation() async throws {
        let session = URLSession(
            configuration: .ephemeral,
            delegate: CertificateTrustEvaluator.shared,
            delegateQueue: nil
        )
        var request = URLRequest(url: URL(string: "https://api.github.com/rate_limit")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Zit-iOS-Tests/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
        #expect(!data.isEmpty)
    }

    @Test("GitHubDeviceAuthService builds native IPA OAuth authorize URL and verifies constant-time CSRF state")
    func oauthDescriptorAndCSRFVerification() async throws {
        let service = await GitHubAPIClient.shared.deviceAuthService
        let descriptor = try service.makeDotcomOAuthDescriptor()

        #expect(descriptor.callbackScheme == "github")
        #expect(descriptor.expectedState.count == 64)
        #expect(descriptor.authorizeURL.host() == "github.com")
        #expect(descriptor.authorizeURL.path() == "/login/oauth/authorize")
        #expect(descriptor.authorizeURL.absoluteString.contains("2cfa9b7a1b57de32dd0d"))

        #expect(GitHubDeviceAuthService.constantTimeEquals(descriptor.expectedState, descriptor.expectedState))
        #expect(!GitHubDeviceAuthService.constantTimeEquals(descriptor.expectedState, "tampered-state"))

        let ghes = try GitHubDeviceAuthService.normalizeEnterpriseHost("github.corp.example.com")
        #expect(ghes.webBase.absoluteString == "https://github.corp.example.com")
        #expect(ghes.apiBaseURL == "https://github.corp.example.com/api/v3")
    }

    @MainActor
    @Test("SessionStore initializes with empty login and unauthenticated state without mock or hardcoded accounts")
    func cleanUnauthenticatedDefaultState() {
        UserDefaults.standard.removeObject(forKey: "com.zit.github.activeLogin")
        UserDefaults.standard.removeObject(forKey: "com.zit.github.knownAccounts")
        let store = SessionStore()
        #expect(!store.isAuthenticated)
        #expect(store.activeLogin.isEmpty)
        #expect(store.currentUserProfile == nil)
    }
}
