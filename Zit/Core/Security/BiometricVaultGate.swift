import CryptoKit
import Foundation
import LocalAuthentication
import Security

actor BiometricVaultGate {
    static let shared = BiometricVaultGate()

    private let service = "com.zit.github.applock"
    private let account = "biometric-vault-canary"

    func enrollBiometricSeal() throws -> Data {
        var canaryBytes = Data(count: 32)
        _ = canaryBytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }

        #if targetEnvironment(simulator)
        try saveSimulatorFallbackCanary(canaryBytes)
        return canaryBytes
        #else
        var cfError: Unmanaged<CFError>?
        guard let accessControl = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            .biometryCurrentSet,
            &cfError
        ) else {
            let msg = cfError?.takeRetainedValue().localizedDescription ?? "Unknown SecAccessControl error"
            throw .accessControlCreationFailed(msg)
        }

        let primaryKey: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        _ = SecItemDelete(primaryKey as CFDictionary)

        var addQuery = primaryKey
        addQuery[kSecValueData as String] = canaryBytes
        addQuery[kSecAttrAccessControl as String] = accessControl

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
        return canaryBytes
        #endif
    }

    func unlockBiometricSeal(prompt: String) throws -> Data {
        #if targetEnvironment(simulator)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError(status: status)
        }
        return data
        #else
        let context = LAContext()
        context.localizedReason = prompt

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context,
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                throw .invalidDataEncoding
            }
            return data
        default:
            throw KeychainError(status: status)
        }
        #endif
    }

    func removeBiometricSeal() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        switch status {
        case errSecSuccess, errSecItemNotFound:
            return
        default:
            throw KeychainError(status: status)
        }
    }

    #if targetEnvironment(simulator)
    private func saveSimulatorFallbackCanary(_ data: Data) throws {
        let primaryKey: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        var addQuery = primaryKey
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let upd = SecItemUpdate(primaryKey as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            guard upd == errSecSuccess else { throw KeychainError(status: upd) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }
    #endif
}
