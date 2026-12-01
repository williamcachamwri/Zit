import Foundation
import OSLog
import SwiftUI

nonisolated enum MyWorkItemKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case issues
    case pullRequests
    case discussions
    case projects
    case topRepositories
    case organizations
    case starred

    var id: String { rawValue }

    var title: String {
        switch self {
        case .issues: "Issues"
        case .pullRequests: "Pull Requests"
        case .discussions: "Discussions"
        case .projects: "Projects"
        case .topRepositories: "Top Repositories"
        case .organizations: "Organizations"
        case .starred: "Starred"
        }
    }

    var octicon: String {
        switch self {
        case .issues: "issue-opened"
        case .pullRequests: "git-pull-request"
        case .discussions: "comment-discussion"
        case .projects: "table"
        case .topRepositories: "repo"
        case .organizations: "organization"
        case .starred: "star-fill"
        }
    }
}

nonisolated struct MyWorkPreference: Identifiable, Codable, Hashable, Sendable {
    var id: String { kind.rawValue }
    let kind: MyWorkItemKind
    var isEnabled: Bool

    static let defaultPreferences: [MyWorkPreference] = MyWorkItemKind.allCases.map {
        MyWorkPreference(kind: $0, isEnabled: true)
    }
}

@Observable
final class SessionStore {
    private let activeLoginDefaultsKey = "com.zit.github.activeLogin"
    private let knownAccountsDefaultsKey = "com.zit.github.knownAccounts"
    private let enterpriseURLPrefixKey = "com.zit.github.enterpriseURL."
    private let appLockEnabledDefaultsKey = "com.zit.github.appLockEnabled"
    private let favoriteReposDefaultsKey = "com.zit.github.favoriteRepos"
    private let myWorkDefaultsKey = "com.zit.github.myWorkPreferences"
    private let shortcutsDefaultsKey = "com.zit.github.homeShortcuts"
    private let recentsDefaultsKey = "com.zit.github.recentActivityItems"
    private let savedNotificationsKey = "com.zit.github.savedNotifications"
    private let doneNotificationsKey = "com.zit.github.doneNotifications"
    private let copilotThreadsKey = "com.zit.github.copilotThreads"
    private let copilotPromoDismissedKey = "com.zit.github.copilotPromoDismissed"
    private let statusCachePrefixKey = "com.zit.github.userStatus."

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
    var myWorkPreferences: [MyWorkPreference] {
        didSet {
            if let data = try? JSONEncoder().encode(myWorkPreferences) {
                UserDefaults.standard.set(data, forKey: myWorkDefaultsKey)
            }
        }
    }
    var homeShortcuts: [HomeShortcutItem] {
        didSet {
            if let data = try? JSONEncoder().encode(homeShortcuts) {
                UserDefaults.standard.set(data, forKey: shortcutsDefaultsKey)
            }
        }
    }
    var recentActivityItems: [RecentActivityItem] {
        didSet {
            if let data = try? JSONEncoder().encode(Array(recentActivityItems.prefix(25))) {
                UserDefaults.standard.set(data, forKey: recentsDefaultsKey)
            }
        }
    }
    var savedNotificationIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(savedNotificationIDs), forKey: savedNotificationsKey) }
    }
    var doneNotificationIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(doneNotificationIDs), forKey: doneNotificationsKey) }
    }
    var copilotThreads: [CopilotConversationThread] {
        didSet {
            if let data = try? JSONEncoder().encode(Array(copilotThreads.prefix(30))) {
                UserDefaults.standard.set(data, forKey: copilotThreadsKey)
            }
        }
    }
    var dismissedCopilotDesktopPromo: Bool {
        didSet { UserDefaults.standard.set(dismissedCopilotDesktopPromo, forKey: copilotPromoDismissedKey) }
    }
    var lastErrorBanner: String?

    let smartCardService = SmartCardTokenService()

    init() {
        self.appLockEnabled = UserDefaults.standard.bool(forKey: appLockEnabledDefaultsKey)
        self.favoriteRepoFullNames = UserDefaults.standard.stringArray(forKey: favoriteReposDefaultsKey) ?? []
        self.signedInAccounts = UserDefaults.standard.stringArray(forKey: knownAccountsDefaultsKey) ?? []
        self.savedNotificationIDs = Set(UserDefaults.standard.stringArray(forKey: savedNotificationsKey) ?? [])
        self.doneNotificationIDs = Set(UserDefaults.standard.stringArray(forKey: doneNotificationsKey) ?? [])
        self.dismissedCopilotDesktopPromo = UserDefaults.standard.bool(forKey: copilotPromoDismissedKey)

        if let mwData = UserDefaults.standard.data(forKey: myWorkDefaultsKey),
           let decodedMW = try? JSONDecoder().decode([MyWorkPreference].self, from: mwData),
           !decodedMW.isEmpty {
            var merged = decodedMW
            let existingKinds = Set(merged.map(\.kind))
            for k in MyWorkItemKind.allCases where !existingKinds.contains(k) {
                merged.append(MyWorkPreference(kind: k, isEnabled: true))
            }
            self.myWorkPreferences = merged
        } else {
            self.myWorkPreferences = MyWorkPreference.defaultPreferences
        }

        if let scData = UserDefaults.standard.data(forKey: shortcutsDefaultsKey),
           let decodedSC = try? JSONDecoder().decode([HomeShortcutItem].self, from: scData) {
            self.homeShortcuts = decodedSC
        } else {
            self.homeShortcuts = []
        }

        if let recData = UserDefaults.standard.data(forKey: recentsDefaultsKey),
           let decodedRec = try? JSONDecoder().decode([RecentActivityItem].self, from: recData) {
            self.recentActivityItems = decodedRec
        } else {
            self.recentActivityItems = []
        }

        if let copData = UserDefaults.standard.data(forKey: copilotThreadsKey),
           let decodedCop = try? JSONDecoder().decode([CopilotConversationThread].self, from: copData) {
            self.copilotThreads = decodedCop
        } else {
            self.copilotThreads = []
        }

        UserDefaults.standard.removeObject(forKey: "com.zit.github.publicInspectorHandle")
    }

    func bootstrap() async {
        await FirstLaunchKeychainCleaner.shared.purgeOrphanedItemsIfReinstalled()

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
            await refreshViewerProfile(bypassCache: false)
            await refreshUnreadBadge()
            isBootstrapping = false
            return
        }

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
            await refreshViewerProfile(bypassCache: true)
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
        await refreshViewerProfile(bypassCache: true)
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
            await refreshViewerProfile(bypassCache: true)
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

    func refreshViewerProfile(bypassCache: Bool = true) async {
        guard isAuthenticated, !activeLogin.isEmpty else {
            self.currentUserProfile = nil
            return
        }
        do {
            var profile = try await GitHubAPIClient.shared.fetchUserProfile(login: activeLogin, bypassCache: bypassCache)
            if let st = profile.status, st.hasContent {
                persistStatusLocally(st, for: activeLogin)
            } else if profile.status == nil, let cachedStatus = readPersistedStatus(for: activeLogin), cachedStatus.hasContent {
                profile.status = cachedStatus
            }
            self.currentUserProfile = profile
            self.lastErrorBanner = nil
        } catch {
            self.lastErrorBanner = error.localizedDescription
        }
    }

    /// Synchronously updates both `currentUserProfile.status` AND durable per-account storage so
    /// leaving `UserProfileView` and re-entering NEVER loses the newly saved status!
    func syncViewerStatus(_ status: GitHubUserStatus?) {
        let normalized = (status?.hasContent == true) ? status : nil
        currentUserProfile?.status = normalized
        if !activeLogin.isEmpty {
            persistStatusLocally(normalized, for: activeLogin)
        }
    }

    func persistedStatus(for login: String) -> GitHubUserStatus? {
        readPersistedStatus(for: login)
    }

    private func persistStatusLocally(_ status: GitHubUserStatus?, for login: String) {
        let key = statusCachePrefixKey + login.lowercased()
        if let status, status.hasContent, let data = try? JSONEncoder().encode(status) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func readPersistedStatus(for login: String) -> GitHubUserStatus? {
        let key = statusCachePrefixKey + login.lowercased()
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(GitHubUserStatus.self, from: data)
    }

    func refreshUnreadBadge() async {
        guard isAuthenticated else {
            unreadNotificationsCount = 0
            return
        }
        if let threads = try? await GitHubAPIClient.shared.fetchNotifications(all: false) {
            unreadNotificationsCount = threads.filter { $0.isUnread && !doneNotificationIDs.contains($0.id) }.count
        }
    }

    func recordRecentItem(_ item: RecentActivityItem) {
        if let existing = recentActivityItems.first(where: { $0.id == item.id }) {
            let preserved = RecentActivityItem(
                id: item.id,
                kind: item.kind,
                owner: item.owner,
                repo: item.repo,
                number: item.number,
                title: item.title,
                subtitle: existing.subtitle ?? item.subtitle,
                commentCount: max(existing.commentCount, item.commentCount),
                updatedAt: existing.updatedAt
            )
            recentActivityItems.removeAll { $0.id == item.id }
            recentActivityItems.insert(preserved, at: 0)
        } else {
            recentActivityItems.insert(item, at: 0)
        }
        if recentActivityItems.count > 25 {
            recentActivityItems = Array(recentActivityItems.prefix(25))
        }
    }

    func toggleHomeShortcut(_ item: HomeShortcutItem) {
        HapticFeedback.selection()
        if let idx = homeShortcuts.firstIndex(where: { $0.id == item.id }) {
            homeShortcuts.remove(at: idx)
        } else {
            homeShortcuts.append(item)
        }
    }

    func toggleSavedNotification(_ id: String) {
        HapticFeedback.selection()
        if savedNotificationIDs.contains(id) {
            savedNotificationIDs.remove(id)
        } else {
            savedNotificationIDs.insert(id)
        }
    }

    func markNotificationDone(_ id: String, done: Bool) {
        HapticFeedback.selection()
        if done {
            doneNotificationIDs.insert(id)
        } else {
            doneNotificationIDs.remove(id)
        }
    }

    func upsertCopilotThread(_ thread: CopilotConversationThread) {
        if let idx = copilotThreads.firstIndex(where: { $0.id == thread.id }) {
            copilotThreads[idx] = thread
        } else {
            copilotThreads.insert(thread, at: 0)
        }
        copilotThreads.sort { $0.updatedAt > $1.updatedAt }
    }

    func deleteCopilotThread(_ id: UUID) {
        copilotThreads.removeAll { $0.id == id }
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
