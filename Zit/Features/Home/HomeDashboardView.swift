import SwiftUI

struct HomeDashboardView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var showNewRepoSheet = false
    @State private var showNewIssueSheet = false
    @State private var showFavoritePicker = false
    @State private var showShortcutsSheet = false
    @State private var showAuthSheet = false
    @State private var showGlobalSearch = false
    @State private var liveRecentItems: [RecentActivityItem] = []
    @State private var isLoadingRecents = true
    @Namespace private var avatarZoomNamespace

    private struct MyWorkItem: Identifiable {
        var id: String { title }
        let title: String
        let octicon: String
        let color: Color
        let route: ZitRoute
    }

    private var myWorkItems: [MyWorkItem] {
        let login = sessionStore.activeLogin
        return [
            MyWorkItem(title: "Issues", octicon: "issue-opened", color: Color(red: 0.176, green: 0.643, blue: 0.306), route: .issues(login: login)),
            MyWorkItem(title: "Pull Requests", octicon: "git-pull-request", color: Color(red: 0.184, green: 0.506, blue: 0.969), route: .pullRequests(login: login)),
            MyWorkItem(title: "Discussions", octicon: "comment-discussion", color: Color(red: 0.537, green: 0.341, blue: 0.898), route: .discussions(login: login)),
            MyWorkItem(title: "Projects", octicon: "table", color: Color(red: 0.431, green: 0.463, blue: 0.506), route: .repositories(login: login, title: "Projects & Repositories")),
            MyWorkItem(title: "Top Repositories", octicon: "repo", color: Color(red: 0.216, green: 0.243, blue: 0.278), route: .repositories(login: login, title: "Top Repositories")),
            MyWorkItem(title: "Organizations", octicon: "organization", color: Color(red: 0.859, green: 0.427, blue: 0.157), route: .organizations(login: login)),
            MyWorkItem(title: "Starred", octicon: "star-fill", color: Color(red: 0.824, green: 0.600, blue: 0.133), route: .starred(login: login)),
        ]
    }

    /// Merges locally visited items in `SessionStore` with live GitHub recent interactions (`involves:<login>`), deduplicated by ID.
    private var combinedRecentItems: [RecentActivityItem] {
        var seen = Set<String>()
        var merged: [RecentActivityItem] = []
        for item in (sessionStore.recentActivityItems + liveRecentItems) {
            if seen.insert(item.id).inserted {
                merged.append(item)
            }
        }
        return merged.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                topHeaderBar

                myWorkSection

                favoritesSection

                shortcutsSection

                recentSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            async let profileRefresh: Void = sessionStore.refreshViewerProfile(bypassCache: true)
            async let badgeRefresh: Void = sessionStore.refreshUnreadBadge()
            async let recentRefresh = GitHubAPIClient.shared.fetchHomeRecentInteractions(login: sessionStore.activeLogin, bypassCache: true)
            _ = await (profileRefresh, badgeRefresh)
            liveRecentItems = await recentRefresh
        }
        .task(id: sessionStore.activeLogin) {
            guard !sessionStore.activeLogin.isEmpty else {
                isLoadingRecents = false
                return
            }
            isLoadingRecents = true
            liveRecentItems = await GitHubAPIClient.shared.fetchHomeRecentInteractions(login: sessionStore.activeLogin, bypassCache: false)
            isLoadingRecents = false
        }
        .sheet(isPresented: $showNewRepoSheet) {
            NewRepositorySheetView()
        }
        .sheet(isPresented: $showNewIssueSheet) {
            CreateIssueFlowView()
        }
        .sheet(isPresented: $showFavoritePicker) {
            FavoriteRepositoriesPickerSheet()
        }
        .sheet(isPresented: $showShortcutsSheet) {
            HomeShortcutsPickerSheet()
        }
        .sheet(isPresented: $showAuthSheet) {
            AuthenticationSheetView()
        }
        .fullScreenCover(isPresented: $showGlobalSearch) {
            GlobalSearchView { selectedRoute in
                showGlobalSearch = false
                navigationPath.append(selectedRoute)
            }
        }
    }

    private var topHeaderBar: some View {
        HStack(spacing: 12) {
            Button {
                HapticFeedback.tap()
                navigationPath.append(ZitRoute.profile(login: sessionStore.activeLogin))
            } label: {
                AsyncImage(url: sessionStore.currentUserProfile?.avatarURL ?? URL(string: "https://github.com/\(sessionStore.activeLogin).png?size=128")) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Circle().fill(PrimerPalette.canvasCard)
                            .overlay(OcticonView(name: "person", size: 18).foregroundStyle(PrimerPalette.fgMuted))
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(.circle)
                .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 1))
                .matchedTransitionSource(id: "profile-avatar-\(sessionStore.activeLogin)", in: avatarZoomNamespace)
            }
            .buttonStyle(TactilePressStyle())
            .accessibilityLabel("Open profile for \(sessionStore.activeLogin)")

            Spacer()

            // Fixed Ảnh 4: Equal-sized icons (`magnifyingglass` + `plus`) unified inside ONE single Liquid Glass capsule!
            HStack(spacing: 4) {
                Button {
                    HapticFeedback.tap()
                    showGlobalSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .frame(width: 38, height: 38)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search GitHub")

                Menu {
                    Button {
                        showNewIssueSheet = true
                    } label: {
                        Label("New Issue", systemImage: "smallcircle.filled.circle")
                    }

                    Button {
                        showNewRepoSheet = true
                    } label: {
                        Label("New Repository", systemImage: "book.closed")
                    }

                    Divider()

                    Button {
                        showAuthSheet = true
                    } label: {
                        Label("Manage Accounts", systemImage: "person.badge.key")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .frame(width: 38, height: 38)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Create New Issue or Repository")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private var myWorkSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("My Work")
                    .font(ZitTypography.sectionHeader(21))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                Button {
                    showAuthSheet = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel("Account Options")
            }

            VStack(spacing: 0) {
                ForEach(Array(myWorkItems.enumerated()), id: \.element.id) { index, item in
                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(item.route)
                    } label: {
                        HStack(spacing: 14) {
                            MyWorkIconBadge(octicon: item.octicon, background: item.color, size: 34)

                            Text(item.title)
                                .font(.system(size: 17, weight: .regular))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .contentShape(.rect)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                    if index + 1 < myWorkItems.count {
                        Divider()
                            .background(PrimerPalette.hairline)
                            .padding(.leading, 64)
                    }
                }
            }
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Favorites")
                    .font(ZitTypography.sectionHeader(21))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                Button {
                    showFavoritePicker = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Manage Favorites")
            }

            if sessionStore.favoriteRepoFullNames.isEmpty {
                VStack(spacing: 16) {
                    Text("Add favorite repositories here to have quick access at any time, without having to search")
                        .font(.system(size: 15))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .padding(.horizontal, 12)

                    Button {
                        HapticFeedback.tap()
                        showFavoritePicker = true
                    } label: {
                        Text("Add Favorites")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(TactilePressStyle())
                }
                .padding(20)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sessionStore.favoriteRepoFullNames.enumerated()), id: \.element) { idx, fullName in
                        let parts = fullName.split(separator: "/")
                        let owner = parts.first.map(String.init) ?? sessionStore.activeLogin
                        let repo = parts.dropFirst().first.map(String.init) ?? fullName

                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.repositoryDetail(owner: owner, name: repo))
                        } label: {
                            HStack(spacing: 12) {
                                AsyncImage(url: URL(string: "https://github.com/\(owner).png?size=96")) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 28, height: 28)
                                .clipShape(.circle)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(owner)
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(repo)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                        if idx + 1 < sessionStore.favoriteRepoFullNames.count {
                            Divider().padding(.leading, 56)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    /// 100% IPA-identical `Shortcuts` section (`photo_17_2026-11-30_22-33-50.jpg` + `GitHubUI` `Localizable.strings`):
    /// Row of 8 colorful circular Octicon icons + "The things you need, one tap away" + subtitle + "Get Started" button!
    private var shortcutsSection: some View {
        let previewCircles: [(octicon: String, tint: Color, bg: Color)] = [
            ("zap", PrimerPalette.fgMuted, Color(white: 0.20)),
            ("issue-opened", Color(red: 0.24, green: 0.84, blue: 0.36), Color(red: 0.10, green: 0.32, blue: 0.16)),
            ("git-pull-request", Color(red: 0.34, green: 0.65, blue: 1.0), Color(red: 0.08, green: 0.24, blue: 0.48)),
            ("comment-discussion", Color(red: 0.72, green: 0.52, blue: 1.0), Color(red: 0.26, green: 0.16, blue: 0.46)),
            ("organization", Color(red: 0.95, green: 0.56, blue: 0.24), Color(red: 0.38, green: 0.20, blue: 0.08)),
            ("people", Color(red: 0.96, green: 0.42, blue: 0.38), Color(red: 0.38, green: 0.12, blue: 0.14)),
            ("project", Color(red: 0.72, green: 0.52, blue: 1.0), Color(red: 0.26, green: 0.16, blue: 0.46)),
            ("file-diff", PrimerPalette.fgMuted, Color(white: 0.22)),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Shortcuts")
                    .font(ZitTypography.sectionHeader(21))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                if !sessionStore.homeShortcuts.isEmpty {
                    Button {
                        showShortcutsSheet = true
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Edit Shortcuts")
                }
            }

            if sessionStore.homeShortcuts.isEmpty {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        ForEach(Array(previewCircles.enumerated()), id: \.offset) { _, item in
                            ZStack {
                                Circle()
                                    .fill(item.bg)
                                    .frame(width: 34, height: 34)
                                OcticonView(name: item.octicon, size: 16)
                                    .foregroundStyle(item.tint)
                            }
                        }
                    }

                    VStack(spacing: 6) {
                        Text("The things you need, one tap away")
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .multilineTextAlignment(.center)

                        Text("Fast access to your lists of Issues, Pull Requests, or Discussions.")
                            .font(.system(size: 15))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }

                    Button {
                        HapticFeedback.tap()
                        showShortcutsSheet = true
                    } label: {
                        Text("Get Started")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(red: 0.05, green: 0.19, blue: 0.42))
                            )
                    }
                    .buttonStyle(TactilePressStyle())
                    .padding(.top, 2)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sessionStore.homeShortcuts.enumerated()), id: \.element.id) { idx, sc in
                        Button {
                            HapticFeedback.tap()
                            openShortcut(sc)
                        } label: {
                            HStack(spacing: 14) {
                                MyWorkIconBadge(
                                    octicon: sc.octicon,
                                    background: Color(hex: sc.colorHex) ?? PrimerPalette.fgAccent,
                                    size: 32
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sc.title)
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text(sc.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                        if idx + 1 < sessionStore.homeShortcuts.count {
                            Divider().padding(.leading, 62)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    /// 100% IPA-identical `Recent` section directly below `Shortcuts`!
    private var recentSection: some View {
        let items = combinedRecentItems
        return VStack(alignment: .leading, spacing: 12) {
            Text("Recent")
                .font(ZitTypography.sectionHeader(21))
                .foregroundStyle(PrimerPalette.fgDefault)

            if isLoadingRecents && items.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .padding(.vertical, 24)
                    Spacer()
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if items.isEmpty {
                Text("Issues and Pull Requests that you’ve interacted with recently will appear here.")
                    .font(.system(size: 15))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.prefix(12).enumerated()), id: \.element.id) { idx, item in
                        Button {
                            HapticFeedback.tap()
                            openRecentItem(item)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                recentIcon(for: item.kind)
                                    .padding(.top, 3)

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(item.number != nil ? "\(item.owner)/\(item.repo) #\(item.number!)" : "\(item.owner)/\(item.repo)")
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(RelativeTimeFormatter.compactString(from: item.updatedAt))
                                            .font(.system(size: 13))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }

                                    Text(item.title)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)

                                    if item.commentCount > 0 {
                                        CommentCountRowPill(count: item.commentCount)
                                            .padding(.top, 1)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                        if idx + 1 < min(items.count, 12) {
                            Divider().padding(.leading, 46)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func recentIcon(for kind: RecentActivityItem.Kind) -> some View {
        switch kind {
        case .issueOpen:
            OcticonView(name: "issue-opened", size: 17)
                .foregroundStyle(PrimerPalette.fgOpen)
        case .issueClosed:
            OcticonView(name: "issue-closed", size: 17)
                .foregroundStyle(PrimerPalette.fgDone)
        case .prOpen:
            OcticonView(name: "git-pull-request", size: 17)
                .foregroundStyle(PrimerPalette.fgOpen)
        case .prMerged:
            OcticonView(name: "git-merge", size: 17)
                .foregroundStyle(PrimerPalette.fgDone)
        case .prClosed:
            OcticonView(name: "git-pull-request-closed", size: 17)
                .foregroundStyle(PrimerPalette.fgDanger)
        case .prDraft:
            OcticonView(name: "git-pull-request-draft", size: 17)
                .foregroundStyle(PrimerPalette.fgMuted)
        case .discussion:
            OcticonView(name: "comment-discussion", size: 17)
                .foregroundStyle(PrimerPalette.fgDone)
        case .repository:
            OcticonView(name: "repo", size: 17)
                .foregroundStyle(PrimerPalette.fgMuted)
        }
    }

    private func openShortcut(_ sc: HomeShortcutItem) {
        let login = sessionStore.activeLogin
        switch sc.target {
        case .assignedIssues:
            navigationPath.append(ZitRoute.issues(login: login, filterPreset: "assignee"))
        case .mentionedIssues:
            navigationPath.append(ZitRoute.issues(login: login, filterPreset: "mentions"))
        case .createdIssues:
            navigationPath.append(ZitRoute.issues(login: login, filterPreset: "author"))
        case .reviewRequests:
            navigationPath.append(ZitRoute.pullRequests(login: login, filterPreset: "reviewRequested"))
        case .assignedPRs:
            navigationPath.append(ZitRoute.pullRequests(login: login, filterPreset: "assigned"))
        case .createdPRs:
            navigationPath.append(ZitRoute.pullRequests(login: login, filterPreset: "created"))
        case .discussions:
            navigationPath.append(ZitRoute.discussions(login: login))
        case .trending:
            navigationPath.append(ZitRoute.trending)
        }
    }

    private func openRecentItem(_ item: RecentActivityItem) {
        switch item.kind {
        case .issueOpen, .issueClosed:
            if let num = item.number {
                navigationPath.append(ZitRoute.issueDetail(owner: item.owner, repo: item.repo, number: num))
            }
        case .prOpen, .prMerged, .prClosed, .prDraft:
            if let num = item.number {
                navigationPath.append(ZitRoute.pullRequestDetail(owner: item.owner, repo: item.repo, number: num))
            }
        default:
            navigationPath.append(ZitRoute.repositoryDetail(owner: item.owner, name: item.repo))
        }
    }
}

struct HomeShortcutsPickerSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Suggested Shortcuts") {
                    ForEach(HomeShortcutItem.suggestedCatalog) { item in
                        let enabled = sessionStore.homeShortcuts.contains(where: { $0.id == item.id })
                        Button {
                            sessionStore.toggleHomeShortcut(item)
                        } label: {
                            HStack(spacing: 12) {
                                MyWorkIconBadge(
                                    octicon: item.octicon,
                                    background: Color(hex: item.colorHex) ?? PrimerPalette.fgAccent,
                                    size: 32
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                Spacer()
                                Image(systemName: enabled ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.title3)
                                    .foregroundStyle(enabled ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Shortcuts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

struct FavoriteRepositoriesPickerSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var repos: [GitHubRepository] = []
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading repositories...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(repos) { repo in
                        let isFav = sessionStore.favoriteRepoFullNames.contains(repo.fullName)
                        Button {
                            sessionStore.toggleFavoriteRepository(repo.fullName)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(repo.ownerLogin)
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(repo.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                }
                                Spacer()
                                Image(systemName: isFav ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isFav ? PrimerPalette.fgAccent : PrimerPalette.fgSubtle)
                                    .font(.title3)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Add Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                repos = (try? await GitHubAPIClient.shared.fetchUserRepositories(login: sessionStore.activeLogin)) ?? []
                isLoading = false
            }
        }
    }
}
