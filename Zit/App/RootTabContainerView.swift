import SwiftUI

struct RootTabContainerView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: TabID = .home
    @State private var homePath = NavigationPath()
    @State private var inboxPath = NavigationPath()
    @State private var explorePath = NavigationPath()
    @State private var showDeepLinkedArcade = false

    enum TabID: Hashable {
        case home
        case inbox
        case explore
        case copilot
    }

    var body: some View {
        ZStack {
            if sessionStore.isBootstrapping {
                launchSplashView
            } else if !sessionStore.isAuthenticated {
                NativeGitHubLoginView()
                    .transition(.opacity)
            } else {
                authenticatedTabShell
                    .transition(.opacity)
            }

            if sessionStore.isAuthenticated && sessionStore.isLockedByBiometrics {
                biometricLockOverlay
            }
        }
        .animation(reduceMotion ? .none : FluidMotion.standard, value: sessionStore.isBootstrapping)
        .animation(reduceMotion ? .none : FluidMotion.snappy, value: sessionStore.isAuthenticated)
        .fullScreenCover(isPresented: $showDeepLinkedArcade) {
            FlappyOctocatArcadeView()
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
    }

    private var launchSplashView: some View {
        ZStack {
            PrimerPalette.canvasPrimary
                .ignoresSafeArea()

            NativeBrandIcon(name: "mark-github", size: 88, tinted: true)
                .foregroundStyle(PrimerPalette.fgDefault)
        }
    }

    private var authenticatedTabShell: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house.fill", value: .home) {
                NavigationStack(path: $homePath) {
                    HomeDashboardView(navigationPath: $homePath)
                        .zitRouteDestinations(path: $homePath)
                }
            }

            Tab("Inbox", systemImage: "tray.fill", value: .inbox) {
                NavigationStack(path: $inboxPath) {
                    InboxNotificationsView(navigationPath: $inboxPath)
                        .zitRouteDestinations(path: $inboxPath)
                }
            }
            .badge(sessionStore.unreadNotificationsCount)

            Tab("Explore", systemImage: "binoculars.fill", value: .explore) {
                NavigationStack(path: $explorePath) {
                    ExploreHubView(navigationPath: $explorePath)
                        .zitRouteDestinations(path: $explorePath)
                }
            }

            Tab("Copilot", image: "ghui-github-copilot-logo-white", value: .copilot) {
                NavigationStack {
                    CopilotChatView()
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "zit" else { return }
        let host = (url.host() ?? "").lowercased()
        let comps = url.pathComponents.filter { $0 != "/" }

        if host == "arcade" {
            showDeepLinkedArcade = true
            return
        }

        guard sessionStore.isAuthenticated else { return }

        selectedTab = .home
        switch host {
        case "home":
            homePath = NavigationPath()
        case "profile":
            let target = comps.first ?? sessionStore.activeLogin
            guard !target.isEmpty else { return }
            homePath = NavigationPath()
            homePath.append(ZitRoute.profile(login: target))
        case "pulls":
            let target = comps.first ?? sessionStore.activeLogin
            guard !target.isEmpty else { return }
            homePath = NavigationPath()
            homePath.append(ZitRoute.pullRequests(login: target))
        case "pr":
            if comps.count >= 3, let num = Int(comps[2]) {
                homePath = NavigationPath()
                homePath.append(ZitRoute.pullRequestDetail(owner: comps[0], repo: comps[1], number: num))
            }
        case "issues":
            let target = comps.first ?? sessionStore.activeLogin
            guard !target.isEmpty else { return }
            homePath = NavigationPath()
            homePath.append(ZitRoute.issues(login: target))
        case "issue":
            if comps.count >= 3, let num = Int(comps[2]) {
                homePath = NavigationPath()
                homePath.append(ZitRoute.issueDetail(owner: comps[0], repo: comps[1], number: num))
            }
        case "discussions":
            let target = comps.first ?? sessionStore.activeLogin
            guard !target.isEmpty else { return }
            homePath = NavigationPath()
            homePath.append(ZitRoute.discussions(login: target))
        case "trending":
            selectedTab = .explore
            explorePath = NavigationPath()
            explorePath.append(ZitRoute.trending)
        case "awesome":
            selectedTab = .explore
            explorePath = NavigationPath()
            explorePath.append(ZitRoute.awesomeLists)
        case "copilot":
            selectedTab = .copilot
        case "settings":
            homePath = NavigationPath()
            homePath.append(ZitRoute.settings)
        default:
            break
        }
    }

    private var biometricLockOverlay: some View {
        ZStack {
            PrimerPalette.canvasPrimary
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: "faceid")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(PrimerPalette.fgAccent)
                    .padding(22)
                    .glassEffect(.regular, in: .circle)

                Text("Zit Vault Locked")
                    .font(ZitTypography.display(24))
                    .foregroundStyle(PrimerPalette.fgDefault)

                Text("Verify via Keychain-bound biometrics to unlock your GitHub session.")
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Button {
                    Task { await sessionStore.unlockAppWithBiometrics() }
                } label: {
                    Text("Unlock with Biometrics")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
            }
        }
    }
}

extension View {
    func zitRouteDestinations(path: Binding<NavigationPath>) -> some View {
        self.navigationDestination(for: ZitRoute.self) { route in
            switch route {
            case .profile(let login):
                UserProfileView(login: login, navigationPath: path)
            case .pullRequests(let login, _):
                PullRequestsListView(login: login, navigationPath: path)
            case .pullRequestDetail(let owner, let repo, let number):
                PullRequestDetailView(owner: owner, repo: repo, number: number, navigationPath: path)
            case .issues(let login, _):
                IssuesListView(login: login, navigationPath: path)
            case .issueDetail(let owner, let repo, let number):
                IssueDetailView(owner: owner, repo: repo, number: number, navigationPath: path)
            case .discussions(let login):
                DiscussionsListView(login: login, navigationPath: path)
            case .discussionDetail(let discussion):
                DiscussionDetailView(discussion: discussion)
            case .repositories(let login, let title):
                RepositoriesListView(login: login, screenTitle: title, navigationPath: path)
            case .repositoryDetail(let owner, let name):
                RepositoryDetailView(owner: owner, name: name, navigationPath: path)
            case .repoFileTree(let owner, let name, let branch, let subpath):
                RepoFileTreeBrowserView(owner: owner, name: name, branch: branch, path: subpath, navigationPath: path)
            case .repoCodeFile(let owner, let name, let branch, let subpath):
                RepoCodeFileView(owner: owner, name: name, branch: branch, path: subpath)
            case .starred(let login):
                StarredRepositoriesView(login: login, navigationPath: path)
            case .organizations(let login):
                OrganizationsAndFollowView(login: login, mode: .organizations, navigationPath: path)
            case .followList(let login, let kind):
                OrganizationsAndFollowView(login: login, mode: .follow(kind: kind), navigationPath: path)
            case .achievementsVault(let login, let achievements, let highlights):
                AchievementsVaultView(login: login, unlockedAchievements: achievements, profileHighlights: highlights)
            case .trending:
                TrendingRepositoriesView(navigationPath: path)
            case .awesomeLists:
                AwesomeListsView(navigationPath: path)
            case .settings:
                SettingsAndSecurityView()
            }
        }
    }
}
