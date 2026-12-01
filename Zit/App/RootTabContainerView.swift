import SwiftUI

struct RootTabContainerView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: TabID = .home
    @State private var homePath = NavigationPath()
    @State private var inboxPath = NavigationPath()
    @State private var explorePath = NavigationPath()
    @State private var copilotPath = NavigationPath()
    @State private var showDeepLinkedArcade = false
    @State private var deepLinkedSheet: DeepLinkedSheet?

    enum DeepLinkedSheet: Identifiable {
        case favorites
        case shortcuts
        case createShortcut
        case editMyWork
        case comment(owner: String, repo: String, number: Int, isPR: Bool)

        var id: String {
            switch self {
            case .favorites: "favorites"
            case .shortcuts: "shortcuts"
            case .createShortcut: "createShortcut"
            case .editMyWork: "editMyWork"
            case .comment(let o, let r, let n, _): "comment-\(o)-\(r)-\(n)"
            }
        }
    }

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
        .sheet(item: $deepLinkedSheet) { sheet in
            switch sheet {
            case .favorites:
                FavoriteRepositoriesPickerSheet()
            case .shortcuts:
                HomeShortcutsPickerSheet()
            case .createShortcut:
                CreateShortcutSheetView { created in
                    sessionStore.homeShortcuts.append(created)
                }
            case .editMyWork:
                EditMyWorkSheet()
            case .comment(let owner, let repo, let number, let isPR):
                NativeCommentComposerSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    mode: .newIssueOrPRComment(isPullRequest: isPR)
                )
            }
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
            Tab("Home", image: "octicon-home-fill-24", value: .home) {
                NavigationStack(path: $homePath) {
                    HomeDashboardView(navigationPath: $homePath)
                        .zitRouteDestinations(path: $homePath)
                }
            }

            Tab("Inbox", image: "octicon-inbox-fill-24", value: .inbox) {
                NavigationStack(path: $inboxPath) {
                    InboxNotificationsView(navigationPath: $inboxPath)
                        .zitRouteDestinations(path: $inboxPath)
                }
            }
            .badge(sessionStore.unreadNotificationsCount)

            Tab("Explore", image: "octicon-telescope-fill-24", value: .explore) {
                NavigationStack(path: $explorePath) {
                    ExploreHubView(navigationPath: $explorePath)
                        .zitRouteDestinations(path: $explorePath)
                }
            }

            // ONLY the 24pt Copilot icon (`octicon-copilot-24`), NO wide "GitHub Copilot" wordmark!
            Tab("Copilot", image: "octicon-copilot-24", value: .copilot) {
                NavigationStack(path: $copilotPath) {
                    CopilotChatView(navigationPath: $copilotPath)
                        .zitRouteDestinations(path: $copilotPath)
                }
            }
        }
        .tabBarMinimizeBehavior(.never)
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
        case "inbox":
            selectedTab = .inbox
            inboxPath = NavigationPath()
        case "explore":
            selectedTab = .explore
            explorePath = NavigationPath()
        case "repo":
            if comps.count >= 2 {
                homePath = NavigationPath()
                homePath.append(ZitRoute.repositoryDetail(owner: comps[0], name: comps[1]))
            }
        case "actions", "workflows":
            if comps.count >= 2 {
                homePath = NavigationPath()
                homePath.append(ZitRoute.repoActions(owner: comps[0], name: comps[1]))
            }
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
                if comps.count >= 4 {
                    let sub = comps[3].lowercased()
                    Task {
                        try? await Task.sleep(for: .seconds(2.8))
                        if sub == "info" {
                            NotificationCenter.default.post(name: .zitDeepLinkOpenDetailInfo, object: nil)
                        } else {
                            NotificationCenter.default.post(name: .zitDeepLinkScrollAnchor, object: sub)
                        }
                    }
                }
            }
        case "badge":
            if comps.count >= 2 {
                homePath = NavigationPath()
                homePath.append(ZitRoute.profile(login: comps[0]))
                let slug = comps[1].lowercased()
                Task {
                    try? await Task.sleep(for: .seconds(2.5))
                    NotificationCenter.default.post(name: .zitDeepLinkOpenAchievementSlug, object: slug)
                }
            }
        case "step-log":
            if comps.count >= 3, let jobID = Int(comps[2]) {
                let owner = comps[0]
                let repo = comps[1]
                let stepNum = comps.count >= 4 ? Int(comps[3]) : nil
                Task {
                    if let job = await GitHubAPIClient.shared.fetchSingleWorkflowJob(owner: owner, name: repo, jobID: jobID) {
                        var wfTitle = ""
                        if job.runID > 0,
                           let runs = try? await GitHubAPIClient.shared.fetchRepoWorkflowRuns(owner: owner, name: repo),
                           let matched = runs.first(where: { $0.databaseID == job.runID }) {
                            wfTitle = "\(matched.name) / \(job.name) (\(matched.event))"
                        }
                        let step = stepNum.flatMap { sn in job.steps.first(where: { $0.number == sn }) } ?? job.steps.first
                        homePath = NavigationPath()
                        homePath.append(ZitRoute.workflowStepLogs(owner: owner, name: repo, runTitle: wfTitle, job: job, focusedStep: step))
                    }
                }
            }
        case "pr-files":
            if comps.count >= 3, let num = Int(comps[2]) {
                homePath = NavigationPath()
                homePath.append(ZitRoute.pullRequestFiles(owner: comps[0], repo: comps[1], number: num))
            }
        case "pr-commits":
            if comps.count >= 3, let num = Int(comps[2]) {
                homePath = NavigationPath()
                homePath.append(ZitRoute.pullRequestCommits(owner: comps[0], repo: comps[1], number: num))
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
        case "favorites":
            deepLinkedSheet = .favorites
        case "shortcuts":
            deepLinkedSheet = .shortcuts
        case "create-shortcut":
            deepLinkedSheet = .createShortcut
        case "edit-my-work":
            deepLinkedSheet = .editMyWork
        case "comment":
            if comps.count >= 3, let num = Int(comps[2]) {
                let isPR = comps.count >= 4 ? (comps[3].lowercased() == "pr") : true
                deepLinkedSheet = .comment(owner: comps[0], repo: comps[1], number: num, isPR: isPR)
            }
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
            Group {
                switch route {
                case .profile(let login):
                    UserProfileView(login: login, navigationPath: path)
                case .pullRequests(let login, let preset, let repoScope, let customQuery, let customTitle):
                    PullRequestsListView(
                        login: login,
                        filterPreset: preset,
                        repoScope: repoScope,
                        customQuery: customQuery,
                        customTitle: customTitle,
                        navigationPath: path
                    )
                case .pullRequestDetail(let owner, let repo, let number):
                    PullRequestDetailView(owner: owner, repo: repo, number: number, navigationPath: path)
                case .pullRequestFiles(let owner, let repo, let number):
                    PullRequestFilesChangedView(owner: owner, repo: repo, number: number)
                case .pullRequestCommits(let owner, let repo, let number):
                    PullRequestCommitsListView(owner: owner, repo: repo, number: number, navigationPath: path)
                case .issues(let login, let preset, let repoScope, let customQuery, let customTitle):
                    IssuesListView(
                        login: login,
                        filterPreset: preset,
                        repoScope: repoScope,
                        customQuery: customQuery,
                        customTitle: customTitle,
                        navigationPath: path
                    )
                case .issueDetail(let owner, let repo, let number):
                    IssueDetailView(owner: owner, repo: repo, number: number, navigationPath: path)
                case .discussions(let login, let repoScope):
                    DiscussionsListView(login: login, repoScope: repoScope, navigationPath: path)
                case .discussionDetail(let discussion):
                    DiscussionDetailView(discussion: discussion, navigationPath: path)
                case .repositories(let login, let title):
                    RepositoriesListView(login: login, screenTitle: title, navigationPath: path)
                case .repositoryDetail(let owner, let name):
                    RepositoryDetailView(owner: owner, name: name, navigationPath: path)
                case .repoFileTree(let owner, let name, let branch, let subpath):
                    RepoFileTreeBrowserView(owner: owner, name: name, branch: branch, path: subpath, navigationPath: path)
                case .repoCodeFile(let owner, let name, let branch, let subpath):
                    RepoCodeFileView(owner: owner, name: name, branch: branch, path: subpath, navigationPath: path)
                case .repoCommits(let owner, let name, let branch):
                    RepoCommitsListView(owner: owner, name: name, branch: branch, navigationPath: path)
                case .repoCommitDetail(let owner, let name, let sha):
                    RepoCommitDetailView(owner: owner, name: name, sha: sha, navigationPath: path)
                case .repoReleases(let owner, let name):
                    RepoReleasesView(owner: owner, name: name, navigationPath: path)
                case .repoActions(let owner, let name):
                    RepoActionsListView(owner: owner, name: name, navigationPath: path)
                case .repoWorkflowRuns(let owner, let name, let workflow):
                    SingleWorkflowRunsView(owner: owner, name: name, workflow: workflow, navigationPath: path)
                case .workflowRunDetail(let owner, let name, let run):
                    WorkflowRunDetailView(owner: owner, name: name, run: run, navigationPath: path)
                case .workflowJobLogs(let owner, let name, let runTitle, let job):
                    WorkflowJobStepsAndLogsView(owner: owner, name: name, runTitle: runTitle, job: job, navigationPath: path)
                case .workflowStepLogs(let owner, let name, let runTitle, let job, let focusedStep):
                    WorkflowStepLogsView(owner: owner, name: name, runTitle: runTitle, job: job, focusedStep: focusedStep)
                case .repoUsers(let owner, let name, let kind):
                    RepoUsersListView(owner: owner, name: name, kind: kind, navigationPath: path)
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
}
