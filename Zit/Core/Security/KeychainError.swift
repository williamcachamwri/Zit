import Foundation
import Security

nonisolated enum KeychainError: Error, LocalizedError, Sendable, Equatable {
    case duplicateItem
    case itemNotFound
    case interactionNotAllowed
    case authenticationFailed
    case userCanceled
    case invalidDataEncoding
    case accessControlCreationFailed(String)
    case unexpectedStatus(OSStatus)

    nonisolated init(status: OSStatus) {
        switch status {
        case errSecDuplicateItem:
            self = .duplicateItem
        case errSecItemNotFound:
            self = .itemNotFound
        case errSecInteractionNotAllowed:
            self = .interactionNotAllowed
        case errSecAuthFailed:
            self = .authenticationFailed
        case errSecUserCanceled:
            self = .userCanceled
        default:
            self = .unexpectedStatus(status)
        }
    }

    var errorDescription: String? {
        switch self {
        case .duplicateItem:
            "Keychain item already exists."
        case .itemNotFound:
            "Credential not found in Keychain."
        case .interactionNotAllowed:
            "Device is locked; Keychain interaction is temporarily unavailable."
        case .authenticationFailed:
            "Biometric or passcode verification failed."
        case .userCanceled:
            "Authentication was canceled."
        case .invalidDataEncoding:
            "Stored Keychain payload could not be decoded."
        case .accessControlCreationFailed(let detail):
            "Could not create Secure Enclave access policy: \(detail)"
        case .unexpectedStatus(let status):
            "Keychain operation failed with OSStatus \(status)."
        }
    }
}
