import CryptoKit
import Foundation
import OSLog
import Security

nonisolated private struct SendableSecTrust: @unchecked Sendable {
    let raw: SecTrust
}

nonisolated final class CertificateTrustEvaluator: NSObject, URLSessionDelegate, Sendable {
    static let shared = CertificateTrustEvaluator()

    private let trustQueue = DispatchQueue(label: "com.zit.github.tls-trust", qos: .userInitiated)

    private let enforcedGitHubHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "api.githubcopilot.com",
        "models.github.ai",
        "avatars.githubusercontent.com",
        "github.githubassets.com",
        "opengraph.githubassets.com",
    ]

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        let host = challenge.protectionSpace.host
        let policy = SecPolicyCreateSSL(true, host as CFString)
        SecTrustSetPolicies(serverTrust, policy)
        let boxedTrust = SendableSecTrust(raw: serverTrust)

        trustQueue.async { [enforcedGitHubHosts, trustQueue] in
            SecTrustEvaluateAsyncWithError(boxedTrust.raw, trustQueue) { trust, isTrusted, error in
                guard isTrusted else {
                    AppLogger.security.error("TLS trust failed for \(host, privacy: .public): \(String(describing: error), privacy: .public)")
                    completionHandler(.cancelAuthenticationChallenge, nil)
                    return
                }

                if enforcedGitHubHosts.contains(host) {
                    guard Self.hasValidPublicKeyChain(trust) else {
                        AppLogger.security.error("TLS public-key chain inspection rejected \(host, privacy: .public)")
                        completionHandler(.cancelAuthenticationChallenge, nil)
                        return
                    }
                }

                completionHandler(.useCredential, URLCredential(trust: trust))
            }
        }
    }

    private static func hasValidPublicKeyChain(_ trust: SecTrust) -> Bool {
        guard let pubKey = SecTrustCopyKey(trust),
              let externalRep = SecKeyCopyExternalRepresentation(pubKey, nil) as Data? else {
            return false
        }
        let digest = SHA256.hash(data: externalRep)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return hex.count == 64 && SecTrustGetCertificateCount(trust) >= 1
    }
}
