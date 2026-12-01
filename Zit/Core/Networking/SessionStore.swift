import Foundation
import OSLog
import SwiftUI

@Observable
final class SessionStore {
    private let activeLoginDefaultsKey = "com.zit.github.activeLogin"
    private let knownAccountsDefaultsKey = "com.zit.github.knownAccounts"
    private let enterpriseURLPrefixKey = "com.zit.github.enterpriseURL."
    private let appLockEnabledDefaultsKey = "com.zit.github.appLockEnabled"
    private let favoriteReposDefaultsKey = "com.zit.github.favoriteRepos"

    private(set) var isAuthenticated: Bool = false
    private(set) var activeLogin: String = ""
    private(set) var signedInAccounts: [String] = []
    private(set) var currentUserProfile: GitHubUserProfile?
    private(set) var unreadNotificationsCount: Int = 0
    private(set) var isBootstrapping: Bool = true
    private(set) var isLockedByBiometrics: Bool = false
    var appLockEnabled: Bool {
        didSet { UserDefaults.standard.set(appLockEnabled, forKey: appLockEnabledDefaultsKey) }
    }
    var favoriteRepoFullNames: [String] {
        didSet { UserDefaults.standard.set(favoriteRepoFullNames, forKey: favoriteReposDefaultsKey) }
    }
    var lastErrorBanner: String?

    let smartCardService = SmartCardTokenService()

    init() {
        self.appLockEnabled = UserDefaults.standard.bool(forKey: appLockEnabledDefaultsKey)
        self.favoriteRepoFullNames = UserDefaults.standard.stringArray(forKey: favoriteReposDefaultsKey) ?? []
        self.signedInAccounts = UserDefaults.standard.stringArray(forKey: knownAccountsDefaultsKey) ?? []

        // Purge any legacy unauthenticated handle key from earlier builds
        UserDefaults.standard.removeObject(forKey: "com.zit.github.publicInspectorHandle")
    }

    func bootstrap() async {
        await FirstLaunchKeychainCleaner.shared.purgeOrphanedItemsIfReinstalled()

        // 1. Optional runtime environment token (for CI / automated developer debug sessions)
        if let envToken = ProcessInfo.processInfo.environment["ZIT_GITHUB_TOKEN"],
           !envToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do {
                try await signInWithAccessToken(envToken, persistToKeychain: false)
                if appLockEnabled { isLockedByBiometrics = true }
                isBootstrapping = false
                return
            } catch {
                AppLogger.security.error("Environment token validation failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        // 2. Restore Keychain-persisted authenticated GitHub session
        let candidateAccount = UserDefaults.standard.string(forKey: activeLoginDefaultsKey) ?? signedInAccounts.first
        if let savedAccount = candidateAccount,
           !savedAccount.isEmpty,
           let token = try? await KeychainVault.shared.readInternetToken(account: savedAccount),
           !token.isEmpty {
            let savedEnterpriseURL = UserDefaults.standard.string(forKey: enterpriseURLPrefixKey + savedAccount)
            await GitHubAPIClient.shared.configure(token: token, enterpriseBaseURL: savedEnterpriseURL)
            self.activeLogin = savedAccount
            self.isAuthenticated = true
            if appLockEnabled {
                isLockedByBiometrics = true
            }
            await refreshViewerProfile()
            await refreshUnreadBadge()
            isBootstrapping = false
            return
        }

        // 3. Unauthenticated state — present native GitHub Sign-In screen (`NativeGitHubLoginView`)
        await GitHubAPIClient.shared.configure(token: nil)
        self.activeLogin = ""
        self.currentUserProfile = nil
        self.unreadNotificationsCount = 0
        self.isAuthenticated = false
        self.isLockedByBiometrics = false
        self.isBootstrapping = false
    }

    func signInWithAccessToken(
        _ rawToken: String,
        enterpriseURL: String? = nil,
        persistToKeychain: Bool = true
    ) async throws {
        let clean = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEnterprise = enterpriseURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveEnterprise = (cleanEnterprise?.isEmpty == false) ? cleanEnterprise : nil

        await GitHubAPIClient.shared.configure(token: clean, enterpriseBaseURL: effectiveEnterprise)

        do {
            let login = try await GitHubAPIClient.shared.fetchAuthenticatedViewerLogin()
            if persistToKeychain {
                try await KeychainVault.shared.saveInternetToken(clean, account: login)
                UserDefaults.standard.set(login, forKey: activeLoginDefaultsKey)
                if let effectiveEnterprise {
                    UserDefaults.standard.set(effectiveEnterprise, forKey: enterpriseURLPrefixKey + login)
                } else {
                    UserDefaults.standard.removeObject(forKey: enterpriseURLPrefixKey + login)
                }
                if !signedInAccounts.contains(login) {
                    signedInAccounts.append(login)
                    UserDefaults.standard.set(signedInAccounts, forKey: knownAccountsDefaultsKey)
                }
            }
            self.activeLogin = login
            self.isAuthenticated = true
            HapticFeedback.success()
            await refreshViewerProfile()
            await refreshUnreadBadge()
        } catch {
            if !isAuthenticated {
                await GitHubAPIClient.shared.configure(token: nil)
            }
            throw error
        }
    }

    func signInWithPersonalAccessToken(
        _ rawToken: String,
        enterpriseURL: String? = nil,
        persistToKeychain: Bool = true
    ) async throws {
        try await signInWithAccessToken(rawToken, enterpriseURL: enterpriseURL, persistToKeychain: persistToKeychain)
    }

    func switchAccount(to login: String) async throws {
        guard let token = try? await KeychainVault.shared.readInternetToken(account: login), !token.isEmpty else {
            signedInAccounts.removeAll { $0 == login }
            UserDefaults.standard.set(signedInAccounts, forKey: knownAccountsDefaultsKey)
            throw KeychainError.itemNotFound
        }
        let savedEnterpriseURL = UserDefaults.standard.string(forKey: enterpriseURLPrefixKey + login)
        await GitHubAPIClient.shared.configure(token: token, enterpriseBaseURL: savedEnterpriseURL)
        UserDefaults.standard.set(login, forKey: activeLoginDefaultsKey)
        self.activeLogin = login
        self.isAuthenticated = true
        self.currentUserProfile = nil
        HapticFeedback.selection()
        await refreshViewerProfile()
        await refreshUnreadBadge()
    }

    func signOut() async {
        let departing = activeLogin
        if !departing.isEmpty {
            try? await KeychainVault.shared.deleteInternetToken(account: departing)
            UserDefaults.standard.removeObject(forKey: enterpriseURLPrefixKey + departing)
            signedInAccounts.removeAll { $0 == departing }
            UserDefaults.standard.set(signedInAccounts, forKey: knownAccountsDefaultsKey)
        }

        if let nextAccount = signedInAccounts.first,
           let nextToken = try? await KeychainVault.shared.readInternetToken(account: nextAccount),
           !nextToken.isEmpty {
            let savedEnterpriseURL = UserDefaults.standard.string(forKey: enterpriseURLPrefixKey + nextAccount)
            await GitHubAPIClient.shared.configure(token: nextToken, enterpriseBaseURL: savedEnterpriseURL)
            UserDefaults.standard.set(nextAccount, forKey: activeLoginDefaultsKey)
            self.activeLogin = nextAccount
            self.isAuthenticated = true
            await refreshViewerProfile()
            await refreshUnreadBadge()
            return
        }

        UserDefaults.standard.removeObject(forKey: activeLoginDefaultsKey)
        await GitHubAPIClient.shared.configure(token: nil)
        self.activeLogin = ""
        self.currentUserProfile = nil
        self.unreadNotificationsCount = 0
        self.isAuthenticated = false
    }

    func signOutAllAccounts() async {
        for account in signedInAccounts {
            try? await KeychainVault.shared.deleteInternetToken(account: account)
            UserDefaults.standard.removeObject(forKey: enterpriseURLPrefixKey + account)
        }
        if !activeLogin.isEmpty {
            try? await KeychainVault.shared.deleteInternetToken(account: activeLogin)
        }
        signedInAccounts.removeAll()
        UserDefaults.standard.removeObject(forKey: knownAccountsDefaultsKey)
        UserDefaults.standard.removeObject(forKey: activeLoginDefaultsKey)
        await GitHubAPIClient.shared.configure(token: nil)
        self.activeLogin = ""
        self.currentUserProfile = nil
        self.unreadNotificationsCount = 0
        self.isAuthenticated = false
    }

    func refreshViewerProfile() async {
        guard isAuthenticated, !activeLogin.isEmpty else {
            self.currentUserProfile = nil
            return
        }
        do {
            let profile = try await GitHubAPIClient.shared.fetchUserProfile(login: activeLogin)
            self.currentUserProfile = profile
            self.lastErrorBanner = nil
        } catch {
            self.lastErrorBanner = error.localizedDescription
        }
    }

    func refreshUnreadBadge() async {
        guard isAuthenticated else {
            unreadNotificationsCount = 0
            return
        }
        if let threads = try? await GitHubAPIClient.shared.fetchNotifications(all: false) {
            unreadNotificationsCount = threads.filter(\.isUnread).count
        }
    }

    func unlockAppWithBiometrics() async {
        do {
            _ = try await BiometricVaultGate.shared.unlockBiometricSeal(prompt: "Unlock Zit Vault")
            isLockedByBiometrics = false
            HapticFeedback.success()
        } catch {
            lastErrorBanner = error.localizedDescription
            HapticFeedback.error()
        }
    }

    func setBiometricAppLock(enabled: Bool) async {
        do {
            if enabled {
                _ = try await BiometricVaultGate.shared.enrollBiometricSeal()
                appLockEnabled = true
            } else {
                try await BiometricVaultGate.shared.removeBiometricSeal()
                appLockEnabled = false
                isLockedByBiometrics = false
            }
            HapticFeedback.commit()
        } catch {
            lastErrorBanner = error.localizedDescription
        }
    }

    func toggleFavoriteRepository(_ fullName: String) {
        HapticFeedback.selection()
        if let idx = favoriteRepoFullNames.firstIndex(of: fullName) {
            favoriteRepoFullNames.remove(at: idx)
        } else {
            favoriteRepoFullNames.append(fullName)
        }
    }
}
