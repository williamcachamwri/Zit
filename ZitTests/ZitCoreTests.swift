import CryptoKit
import Foundation
import Testing
@testable import Zit

struct ZitCoreTests {
    @Test("CryptoVault passes AES-GCM, ChaChaPoly, HMAC, ECDH-HKDF, HPKE, and Post-Quantum self-tests")
    func cryptoVaultSelfTest() async throws {
        let audit = try await CryptoVault.runDiagnosticSelfTest()
        #expect(audit.aesGCMVerified)
        #expect(audit.chaChaPolyVerified)
        #expect(audit.hmacConstantTimeVerified)
        #expect(audit.ecdhHKDFVerified)
        #expect(audit.hpkeVerified)
        #expect(audit.postQuantumKemVerified)
        #expect(audit.postQuantumSignatureVerified)
        #expect(!audit.sha256DigestHex.isEmpty)
        #expect(!audit.sha3DigestHex.isEmpty)
    }

    @Test("Unified diff parser accurately tracks addition, deletion, and context line numbers")
    func unifiedPatchParsing() {
        let samplePatch = """
        @@ -10,4 +10,5 @@ struct Sample {
         let unchanged = 1
        -let oldVal = 2
        +let newVal = 3
        +let extraVal = 4
         let footer = 5
        """
        let lines = GitHubAPIClient.parseUnifiedPatch(samplePatch, fileKey: "Sample.swift")
        #expect(lines.count == 6)
        #expect(lines[0].kind == .hunkHeader)
        #expect(lines[1].kind == .context)
        #expect(lines[1].oldLineNumber == 10)
        #expect(lines[1].newLineNumber == 10)
        #expect(lines[2].kind == .deletion)
        #expect(lines[2].oldLineNumber == 11)
        #expect(lines[3].kind == .addition)
        #expect(lines[3].newLineNumber == 11)
        #expect(lines[4].kind == .addition)
        #expect(lines[4].newLineNumber == 12)
    }

    @Test("RelativeTimeFormatter produces compact GitHub-style intervals", arguments: [
        (45.0, "45s"),
        (3600.0 * 11, "11h"),
        (86400.0 * 3, "3d"),
        (86400.0 * 185, "6mo"),
    ])
    func relativeTimeFormatting(secondsAgo: Double, expected: String) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let target = now.addingTimeInterval(-secondsAgo)
        #expect(RelativeTimeFormatter.compactString(from: target, now: now) == expected)
    }

    @Test("FluidMotion rubber-banding asymptotically bounds overshoot")
    func rubberBandingBounds() {
        let damped = FluidMotion.rubberBand(overshoot: 300, dimension: 120)
        #expect(damped > 0)
        #expect(damped < 120)
    }

    @Test("Official GitHub Achievement catalog contains all 11 native badges")
    func nativeBadgeCatalog() {
        #expect(GitHubAchievement.officialCatalogDefinitions.count == 11)
        #expect(AlternateIconOption.allIcons.count == 36)
    }

    @Test("KeychainVault performs atomic add-or-update, read, and delete on Simulator")
    func keychainVaultRoundTrip() async throws {
        let account = "zit-unit-test-account"
        try await KeychainVault.shared.saveInternetToken("first-token", account: account)
        try await KeychainVault.shared.saveInternetToken("rotated-token", account: account)
        let fetched = try await KeychainVault.shared.readInternetToken(account: account)
        #expect(fetched == "rotated-token")
        try await KeychainVault.shared.deleteInternetToken(account: account)
    }
}
