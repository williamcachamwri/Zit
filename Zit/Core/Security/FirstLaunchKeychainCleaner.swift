import Foundation
import OSLog
import Security

actor FirstLaunchKeychainCleaner {
    static let shared = FirstLaunchKeychainCleaner()
    private let installationFlagKey = "com.zit.github.hasCompletedInitialInstall"

    func purgeOrphanedItemsIfReinstalled() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: installationFlagKey) else { return }

        let classes: [CFString] = [
            kSecClassGenericPassword,
            kSecClassInternetPassword,
            kSecClassCertificate,
            kSecClassKey,
            kSecClassIdentity,
        ]

        for secClass in classes {
            let query: [String: Any] = [kSecClass as String: secClass]
            let status = SecItemDelete(query as CFDictionary)
            switch status {
            case errSecSuccess, errSecItemNotFound:
                break
            default:
                AppLogger.security.notice("Initial keychain sweep status \(status) for class")
            }
        }

        defaults.set(true, forKey: installationFlagKey)
        AppLogger.security.info("Completed first-launch Keychain hygiene sweep.")
    }
}
