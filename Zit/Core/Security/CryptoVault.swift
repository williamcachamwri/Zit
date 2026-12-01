import CryptoKit
import Foundation

nonisolated struct CryptoAuditSnapshot: Sendable, Equatable {
    let aesGCMVerified: Bool
    let chaChaPolyVerified: Bool
    let sha256DigestHex: String
    let sha3DigestHex: String
    let hmacConstantTimeVerified: Bool
    let ecdhHKDFVerified: Bool
    let hpkeVerified: Bool
    let postQuantumKemVerified: Bool
    let postQuantumSignatureVerified: Bool
    let secureEnclaveHardwareBacked: Bool
}

nonisolated enum CryptoVaultError: Error, LocalizedError, Sendable {
    case combinedCiphertextUnavailable
    case integrityCheckFailed

    var errorDescription: String? {
        switch self {
        case .combinedCiphertextUnavailable:
            "AES-GCM sealed box did not produce a combined representation."
        case .integrityCheckFailed:
            "Cryptographic integrity verification failed."
        }
    }
}

nonisolated struct CryptoVault: Sendable {
    static let cacheMasterKeyAccount = "zit.aes256gcm.cache.key.v1"

    static func loadOrCreateCacheSymmetricKey(vault: KeychainVault = .shared) async throws -> SymmetricKey {
        do {
            let existing = try await vault.readGenericSecret(key: cacheMasterKeyAccount)
            return SymmetricKey(data: existing)
        } catch KeychainError.itemNotFound {
            let generated = SymmetricKey(size: .bits256)
            let raw = generated.withUnsafeBytes { Data($0) }
            try await vault.saveGenericSecret(raw, key: cacheMasterKeyAccount, backgroundSafe: true)
            return generated
        }
    }

    static func sealAESGCM(_ plaintext: Data, using key: SymmetricKey, authenticating aad: Data) throws -> Data {
        // Always allow CryptoKit to generate a random 96-bit nonce per seal operation.
        let sealedBox = try AES.GCM.seal(plaintext, using: key, authenticating: aad)
        guard let combined = sealedBox.combined else {
            throw CryptoVaultError.combinedCiphertextUnavailable
        }
        return combined
    }

    static func openAESGCM(_ combined: Data, using key: SymmetricKey, authenticating aad: Data) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: key, authenticating: aad)
    }

    static func sealChaChaPoly(_ plaintext: Data, using key: SymmetricKey, authenticating aad: Data) throws -> Data {
        let sealed = try ChaChaPoly.seal(plaintext, using: key, authenticating: aad)
        return sealed.combined
    }

    static func openChaChaPoly(_ combined: Data, using key: SymmetricKey, authenticating aad: Data) throws -> Data {
        let box = try ChaChaPoly.SealedBox(combined: combined)
        return try ChaChaPoly.open(box, using: key, authenticating: aad)
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha3_256Hex(_ data: Data) -> String {
        if #available(iOS 26.0, *) {
            let digest = SHA3_256.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        } else {
            return sha256Hex(data)
        }
    }

    static func verifyWebhookHMAC(payload: Data, signatureBytes: Data, secret: SymmetricKey) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(signatureBytes, authenticating: payload, using: secret)
    }

    @concurrent
    static func runDiagnosticSelfTest() async throws -> CryptoAuditSnapshot {
        let sample = Data("zit-security-verification-payload".utf8)
        let aad = Data("zit-aad-v1".utf8)
        let symKey = SymmetricKey(size: .bits256)

        // 1. AES-256-GCM
        let aesSealed = try sealAESGCM(sample, using: symKey, authenticating: aad)
        let aesOpened = try openAESGCM(aesSealed, using: symKey, authenticating: aad)
        let aesOK = SHA256.hash(data: aesOpened) == SHA256.hash(data: sample)

        // 2. ChaCha20-Poly1305
        let chaSealed = try sealChaChaPoly(sample, using: symKey, authenticating: aad)
        let chaOpened = try openChaChaPoly(chaSealed, using: symKey, authenticating: aad)
        let chaOK = SHA256.hash(data: chaOpened) == SHA256.hash(data: sample)

        // 3. HMAC-SHA256 constant-time verification
        let mac = HMAC<SHA256>.authenticationCode(for: sample, using: symKey)
        let hmacOK = HMAC<SHA256>.isValidAuthenticationCode(Data(mac), authenticating: sample, using: symKey)

        // 4. ECDH P256 + HKDF-SHA256
        let alice = P256.KeyAgreement.PrivateKey()
        let bob = P256.KeyAgreement.PrivateKey()
        let aliceShared = try alice.sharedSecretFromKeyAgreement(with: bob.publicKey)
        let bobShared = try bob.sharedSecretFromKeyAgreement(with: alice.publicKey)
        let salt = Data("com.zit.github.hkdf.salt".utf8)
        let info = Data("com.zit.github.session-key-v1".utf8)
        let k1 = aliceShared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: info, outputByteCount: 32)
        let k2 = bobShared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: info, outputByteCount: 32)
        let box = try AES.GCM.seal(sample, using: k1)
        let ecdhOpened = try AES.GCM.open(box, using: k2)
        let ecdhOK = SHA256.hash(data: ecdhOpened) == SHA256.hash(data: sample)

        // 5. HPKE (RFC 9180)
        let recipientKey = Curve25519.KeyAgreement.PrivateKey()
        let hpkeInfo = Data("com.zit.github.hpke.v1".utf8)
        var sender = try HPKE.Sender(
            recipientKey: recipientKey.publicKey,
            ciphersuite: .Curve25519_SHA256_ChachaPoly,
            info: hpkeInfo
        )
        let hpkeCipher = try sender.seal(sample, authenticating: aad)
        var recipient = try HPKE.Recipient(
            privateKey: recipientKey,
            ciphersuite: .Curve25519_SHA256_ChachaPoly,
            info: hpkeInfo,
            encapsulatedKey: sender.encapsulatedKey
        )
        let hpkePlain = try recipient.open(hpkeCipher, authenticating: aad)
        let hpkeOK = SHA256.hash(data: hpkePlain) == SHA256.hash(data: sample)

        // 6. Post-Quantum ML-KEM-768 & ML-DSA-65 (iOS 26+)
        var pqKemOK = false
        var pqSigOK = false
        if #available(iOS 26.0, *) {
            let kemKey = try MLKEM768.PrivateKey()
            let encap = try kemKey.publicKey.encapsulate()
            let decapSecret = try kemKey.decapsulate(encap.encapsulated)
            let pqK1 = HKDF<SHA256>.deriveKey(inputKeyMaterial: encap.sharedSecret, salt: salt, info: info, outputByteCount: 32)
            let pqK2 = HKDF<SHA256>.deriveKey(inputKeyMaterial: decapSecret, salt: salt, info: info, outputByteCount: 32)
            let pqBox = try AES.GCM.seal(sample, using: pqK1)
            let pqPlain = try AES.GCM.open(pqBox, using: pqK2)
            pqKemOK = SHA256.hash(data: pqPlain) == SHA256.hash(data: sample)

            let dsaKey = try MLDSA65.PrivateKey()
            let sig = try dsaKey.signature(for: sample)
            pqSigOK = dsaKey.publicKey.isValidSignature(sig, for: sample)
        }

        let seAvailable: Bool
        #if targetEnvironment(simulator)
        seAvailable = false
        #else
        seAvailable = SecureEnclave.isAvailable
        #endif

        return CryptoAuditSnapshot(
            aesGCMVerified: aesOK,
            chaChaPolyVerified: chaOK,
            sha256DigestHex: sha256Hex(sample),
            sha3DigestHex: sha3_256Hex(sample),
            hmacConstantTimeVerified: hmacOK,
            ecdhHKDFVerified: ecdhOK,
            hpkeVerified: hpkeOK,
            postQuantumKemVerified: pqKemOK,
            postQuantumSignatureVerified: pqSigOK,
            secureEnclaveHardwareBacked: seAvailable
        )
    }
}
