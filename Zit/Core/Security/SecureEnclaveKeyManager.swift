import CryptoKit
import Foundation

actor SecureEnclaveKeyManager {
    static let shared = SecureEnclaveKeyManager()

    private let seKeyAccount = "zit.device.auth.p256.key"
    private let softwareFallbackAccount = "zit.device.auth.software.p256.key"

    struct DeviceKeyDescriptor: Sendable {
        let publicKeyPEM: String
        let isHardwareSecureEnclave: Bool
        let keyFingerprintSHA256: String
    }

    func loadOrCreateDeviceSigningKey(vault: KeychainVault = .shared) async throws -> DeviceKeyDescriptor {
        #if targetEnvironment(simulator)
        return try await loadOrCreateSoftwareKey(vault: vault)
        #else
        if SecureEnclave.isAvailable {
            do {
                let blob = try await vault.readGenericSecret(key: seKeyAccount)
                let restored = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob)
                return descriptor(for: restored.publicKey, hardware: true)
            } catch {
                let created = try SecureEnclave.P256.Signing.PrivateKey()
                try await vault.saveGenericSecret(created.dataRepresentation, key: seKeyAccount)
                return descriptor(for: created.publicKey, hardware: true)
            }
        } else {
            return try await loadOrCreateSoftwareKey(vault: vault)
        }
        #endif
    }

    func signChallenge(_ challenge: Data, vault: KeychainVault = .shared) async throws -> Data {
        #if targetEnvironment(simulator)
        let raw = try await vault.readGenericSecret(key: softwareFallbackAccount)
        let key = try P256.Signing.PrivateKey(rawRepresentation: raw)
        return try key.signature(for: challenge).derRepresentation
        #else
        if SecureEnclave.isAvailable {
            let blob = try await vault.readGenericSecret(key: seKeyAccount)
            let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob)
            return try key.signature(for: challenge).derRepresentation
        } else {
            let raw = try await vault.readGenericSecret(key: softwareFallbackAccount)
            let key = try P256.Signing.PrivateKey(rawRepresentation: raw)
            return try key.signature(for: challenge).derRepresentation
        }
        #endif
    }

    private func loadOrCreateSoftwareKey(vault: KeychainVault) async throws -> DeviceKeyDescriptor {
        do {
            let raw = try await vault.readGenericSecret(key: softwareFallbackAccount)
            let restored = try P256.Signing.PrivateKey(rawRepresentation: raw)
            return descriptor(for: restored.publicKey, hardware: false)
        } catch {
            let created = P256.Signing.PrivateKey()
            try await vault.saveGenericSecret(created.rawRepresentation, key: softwareFallbackAccount)
            return descriptor(for: created.publicKey, hardware: false)
        }
    }

    private func descriptor(for publicKey: P256.Signing.PublicKey, hardware: Bool) -> DeviceKeyDescriptor {
        let fingerprint = CryptoVault.sha256Hex(publicKey.derRepresentation)
        return DeviceKeyDescriptor(
            publicKeyPEM: publicKey.pemRepresentation,
            isHardwareSecureEnclave: hardware,
            keyFingerprintSHA256: String(fingerprint.prefix(32))
        )
    }
}
