import SwiftUI
import UniformTypeIdentifiers

struct HomeDashboardView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var showNewRepoSheet = false
    @State private var showNewIssueSheet = false
    @State private var showFavoritePicker = false
    @State private var showShortcutsSheet = false
    @State private var showEditMyWorkSheet = false
    @State private var showAuthSheet = false
    @State private var showGlobalSearch = false
    @State private var liveRecentItems: [RecentActivityItem] = []
    @State private var isLoadingRecents = true
    @Namespace private var avatarZoomNamespace

    fileprivate struct MyWorkItem: Identifiable {
        let kind: MyWorkItemKind
        var id: String { kind.rawValue }
        var title: String { kind.title }
        var octicon: String { kind.octicon }
        let color: Color
        let route: ZitRoute
    }

    fileprivate static func badgeColor(for kind: MyWorkItemKind) -> Color {
        switch kind {
        case .issues: Color(red: 0.176, green: 0.643, blue: 0.306)
        case .pullRequests: Color(red: 0.184, green: 0.506, blue: 0.969)
        case .discussions: Color(red: 0.537, green: 0.341, blue: 0.898)
        case .projects: Color(red: 0.431, green: 0.463, blue: 0.506)
        case .topRepositories: Color(red: 0.216, green: 0.243, blue: 0.278)
        case .organizations: Color(red: 0.859, green: 0.427, blue: 0.157)
        case .starred: Color(red: 0.824, green: 0.600, blue: 0.133)
        }
    }

    private func route(for kind: MyWorkItemKind, login: String) -> ZitRoute {
        switch kind {
        case .issues: .issues(login: login)
        case .pullRequests: .pullRequests(login: login)
        case .discussions: .discussions(login: login)
        case .projects: .repositories(login: login, title: "Projects & Repositories")
        case .topRepositories: .repositories(login: login, title: "Top Repositories")
        case .organizations: .organizations(login: login)
        case .starred: .starred(login: login)
        }
    }

    private var myWorkItems: [MyWorkItem] {
        let login = sessionStore.activeLogin
        let enabledPrefs = sessionStore.myWorkPreferences.filter(\.isEnabled)
        let activePrefs = enabledPrefs.isEmpty ? MyWorkPreference.defaultPreferences : enabledPrefs
        return activePrefs.map { pref in
            MyWorkItem(
                kind: pref.kind,
                color: Self.badgeColor(for: pref.kind),
                route: route(for: pref.kind, login: login)
            )
        }
    }

    /// Merges live GitHub recent interactions (`Ảnh 6`) with locally visited fallback items,
    /// NEVER allowing local visit timestamps to clobber real API interaction timestamps or reasons (`"You received a review"`).
    private var combinedRecentItems: [RecentActivityItem] {
        if !liveRecentItems.isEmpty {
            var byID: [String: RecentActivityItem] = [:]
            for item in liveRecentItems {
                byID[item.id] = item
            }
            for local in sessionStore.recentActivityItems where byID[local.id] == nil {
                byID[local.id] = local
            }
            return byID.values.sorted { $0.updatedAt > $1.updatedAt }
        }
        return sessionStore.recentActivityItems.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var candidateScopeRepos: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for full in sessionStore.favoriteRepoFullNames {
            if seen.insert(full.lowercased()).inserted {
                result.append(full)
            }
        }
        for item in combinedRecentItems {
            let full = "\(item.owner)/\(item.repo)"
            if seen.insert(full.lowercased()).inserted {
                result.append(full)
            }
        }
        return result
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    topHeaderBar

                    Text("Home")
                        .font(ZitTypography.display(34))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .padding(.top, -6)

                    myWorkSection

                    favoritesSection

                    shortcutsSection

                    recentSection
                        .id("recent")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 100)
            }
            .onReceive(NotificationCenter.default.publisher(for: .zitDeepLinkScrollAnchor)) { note in
                if let anchor = note.object as? String, anchor == "recent" {
                    withAnimation(FluidMotion.snappy) {
                        scrollProxy.scrollTo("recent", anchor: .top)
                    }
                }
            }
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
            HomeShortcutsPickerSheet(recentRepos: candidateScopeRepos)
        }
        .sheet(isPresented: $showEditMyWorkSheet) {
            EditMyWorkSheet()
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

    /// Exact IPA Top Bar (`photo_1_2026-12-01_03-13-41.jpg` & `photo_17_2026-11-30_22-33-50.jpg`):
    /// Avatar on left; single unified Liquid Glass capsule on right with `+` on LEFT and `🔍` on RIGHT (`( +   🔍 )`).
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

            HStack(spacing: 4) {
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
                    .font(ZitTypography.sectionHeader(20))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                Button {
                    HapticFeedback.tap()
                    showEditMyWorkSheet = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit My Work")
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
                    .font(ZitTypography.sectionHeader(20))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                if !sessionStore.favoriteRepoFullNames.isEmpty {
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
            }

            if sessionStore.favoriteRepoFullNames.isEmpty {
                VStack(spacing: 16) {
                    Text("Add favorite repositories here to have quick access at any time, without having to search")
                        .font(.system(size: 15.5))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(PrimerPalette.fgDefault.opacity(0.90))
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
                                .frame(width: 32, height: 32)
                                .clipShape(.circle)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(owner)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(repo)
                                        .font(.system(size: 16.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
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

                        if idx + 1 < sessionStore.favoriteRepoFullNames.count {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 60)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    /// 100% IPA-identical `Shortcuts` section (`photo_1_2026-12-01_03-13-41.jpg`):
    /// Row of 8 rounded-square tinted Octicon badges + "The things you need, one tap away" + subtitle + "Get started" button!
    private var shortcutsSection: some View {
        let previewBadges: [(octicon: String, tint: Color, bg: Color)] = [
            ("zap", PrimerPalette.fgMuted, Color(white: 0.19)),
            ("issue-opened", Color(red: 0.247, green: 0.725, blue: 0.314), Color(red: 0.07, green: 0.19, blue: 0.11)),
            ("git-pull-request", Color(red: 0.267, green: 0.576, blue: 0.973), Color(red: 0.07, green: 0.15, blue: 0.26)),
            ("comment-discussion", Color(red: 0.639, green: 0.443, blue: 0.969), Color(red: 0.16, green: 0.11, blue: 0.27)),
            ("organization", Color(red: 0.941, green: 0.533, blue: 0.243), Color(red: 0.22, green: 0.13, blue: 0.06)),
            ("people", Color(red: 0.973, green: 0.318, blue: 0.286), Color(red: 0.22, green: 0.09, blue: 0.11)),
            ("project", Color(red: 0.639, green: 0.443, blue: 0.969), Color(red: 0.16, green: 0.11, blue: 0.27)),
            ("file-diff", PrimerPalette.fgMuted, Color(white: 0.19)),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Shortcuts")
                    .font(ZitTypography.sectionHeader(20))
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
                    HStack(spacing: 7) {
                        ForEach(Array(previewBadges.enumerated()), id: \.offset) { _, item in
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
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
                        Text("Get started")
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
                                ShortcutTintedIconBadge(shortcut: sc, size: 36)

                                VStack(alignment: .leading, spacing: 2) {
                                    if !sc.subtitle.isEmpty && !sc.title.isEmpty {
                                        Text(sc.subtitle)
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                        Text(sc.title)
                                            .font(.system(size: 16.5, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                    } else {
                                        Text(sc.title.isEmpty ? sc.subtitle : sc.title)
                                            .font(.system(size: 16.5, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                    }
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
                            Divider().background(PrimerPalette.hairline).padding(.leading, 66)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    /// 100% IPA-identical `Recent` section (`photo_1_2026-12-01_03-13-41.jpg`):
    /// `owner / repo #num` + `3d`, title + right-aligned `[ 8 ]` comment count pill, and `"You created"` / `"You commented"` line!
    private var recentSection: some View {
        let items = combinedRecentItems
        return VStack(alignment: .leading, spacing: 12) {
            Text("Recent")
                .font(ZitTypography.sectionHeader(20))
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
                                        Text(
                                            verbatim: item.number != nil
                                                ? "\(item.owner) / \(item.repo) #\(item.number!)"
                                                : "\(item.owner) / \(item.repo)"
                                        )
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(1)

                                        Spacer()

                                        Text(RelativeTimeFormatter.compactString(from: item.updatedAt))
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }

                                    HStack(alignment: .center, spacing: 10) {
                                        Text(item.title)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(4)

                                        Spacer(minLength: 4)

                                        if item.commentCount > 0 {
                                            Text("\(item.commentCount)")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .strokeBorder(PrimerPalette.hairline, lineWidth: 0.7)
                                                )
                                        }
                                    }

                                    if let sub = item.subtitle, !sub.isEmpty {
                                        Text(sub)
                                            .font(.system(size: 14))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                        if idx + 1 < min(items.count, 12) {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 46)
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
            OcticonView(name: "issue-opened", size: 18)
                .foregroundStyle(PrimerPalette.fgOpen)
        case .issueClosed:
            OcticonView(name: "issue-closed", size: 18)
                .foregroundStyle(PrimerPalette.fgDone)
        case .prOpen:
            OcticonView(name: "git-pull-request", size: 18)
                .foregroundStyle(PrimerPalette.fgOpen)
        case .prMerged:
            OcticonView(name: "git-merge", size: 18)
                .foregroundStyle(PrimerPalette.fgDone)
        case .prClosed:
            OcticonView(name: "git-pull-request-closed", size: 18)
                .foregroundStyle(PrimerPalette.fgDanger)
        case .prDraft:
            OcticonView(name: "git-pull-request-draft", size: 18)
                .foregroundStyle(PrimerPalette.fgMuted)
        case .discussion:
            OcticonView(name: "comment-discussion", size: 18)
                .foregroundStyle(PrimerPalette.fgDone)
        case .repository:
            OcticonView(name: "repo", size: 18)
                .foregroundStyle(PrimerPalette.fgMuted)
        }
    }

    private func openShortcut(_ sc: HomeShortcutItem) {
        let login = sessionStore.activeLogin
        let displayTitle = sc.title.isEmpty ? sc.subtitle : sc.title
        switch sc.target {
        case .assignedIssues:
            navigationPath.append(ZitRoute.issues(login: login, filterPreset: "assignee", repoScope: sc.scopeRepo, customTitle: displayTitle))
        case .mentionedIssues:
            navigationPath.append(ZitRoute.issues(login: login, filterPreset: "mentions", repoScope: sc.scopeRepo, customTitle: displayTitle))
        case .createdIssues:
            navigationPath.append(ZitRoute.issues(login: login, filterPreset: "author", repoScope: sc.scopeRepo, customTitle: displayTitle))
        case .reviewRequests:
            navigationPath.append(ZitRoute.pullRequests(login: login, filterPreset: "reviewRequested", repoScope: sc.scopeRepo, customTitle: displayTitle))
        case .assignedPRs:
            navigationPath.append(ZitRoute.pullRequests(login: login, filterPreset: "assigned", repoScope: sc.scopeRepo, customTitle: displayTitle))
        case .createdPRs:
            navigationPath.append(ZitRoute.pullRequests(login: login, filterPreset: "created", repoScope: sc.scopeRepo, customTitle: displayTitle))
        case .discussions:
            navigationPath.append(ZitRoute.discussions(login: login, repoScope: sc.scopeRepo))
        case .trending:
            navigationPath.append(ZitRoute.trending)
        case .customSearch:
            switch sc.searchType {
            case .issues:
                navigationPath.append(
                    ZitRoute.issues(
                        login: login,
                        repoScope: sc.scopeRepo,
                        customQuery: sc.customQuery,
                        customTitle: displayTitle
                    )
                )
            case .pullRequests:
                navigationPath.append(
                    ZitRoute.pullRequests(
                        login: login,
                        repoScope: sc.scopeRepo,
                        customQuery: sc.customQuery,
                        customTitle: displayTitle
                    )
                )
            case .discussions:
                navigationPath.append(ZitRoute.discussions(login: login, repoScope: sc.scopeRepo))
            }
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

struct ShortcutTintedIconBadge: View {
    let shortcut: HomeShortcutItem
    var size: CGFloat = 38

    var body: some View {
        let fg = Color(hex: shortcut.colorHex) ?? PrimerPalette.fgAccent
        let bg: Color = {
            if let bgHex = shortcut.bgHex, let parsed = Color(hex: bgHex) {
                return parsed
            }
            return fg.opacity(0.18)
        }()

        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(bg)
                .frame(width: size, height: size)
            OcticonView(name: shortcut.octicon, size: size * 0.48)
                .foregroundStyle(fg)
        }
    }
}

// MARK: - 100% IPA `Shortcuts` Sheet (`photo_5_2026-12-01_03-13-41.jpg`)

struct HomeShortcutsPickerSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    var recentRepos: [String] = []

    @State private var draftShortcuts: [HomeShortcutItem] = []
    @State private var didInitialize: Bool = false
    @State private var showCreateShortcutSheet: Bool = false

    private var suggestedItems: [HomeShortcutItem] {
        let all = HomeShortcutItem.buildSuggestedShortcuts(recentRepos: recentRepos)
        let activeIDs = Set(draftShortcuts.map(\.id))
        return all.filter { !activeIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // `+ Create New Shortcut` top card (`photo_5_2026-12-01_03-13-41.jpg`)
                    Button {
                        HapticFeedback.tap()
                        showCreateShortcutSheet = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Create New Shortcut")
                                .font(.system(size: 17, weight: .regular))
                            Spacer()
                        }
                        .foregroundStyle(PrimerPalette.fgAccent)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                    if !draftShortcuts.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Your Shortcuts")
                                .font(ZitTypography.sectionHeader(20))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            VStack(spacing: 0) {
                                ForEach(Array(draftShortcuts.enumerated()), id: \.element.id) { idx, sc in
                                    HStack(spacing: 14) {
                                        Button {
                                            HapticFeedback.selection()
                                            withAnimation(FluidMotion.snappy) {
                                                draftShortcuts.removeAll { $0.id == sc.id }
                                            }
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .font(.system(size: 22))
                                                .foregroundStyle(PrimerPalette.fgDanger)
                                        }
                                        .buttonStyle(.plain)

                                        ShortcutTintedIconBadge(shortcut: sc, size: 38)

                                        shortcutTwoLineLabel(sc)

                                        Spacer()

                                        Image(systemName: "line.3.horizontal")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(PrimerPalette.fgSubtle)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)

                                    if idx + 1 < draftShortcuts.count {
                                        Divider().background(PrimerPalette.hairline).padding(.leading, 54)
                                    }
                                }
                            }
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }

                    // `Suggested Shortcuts` (`photo_5_2026-12-01_03-13-41.jpg`)
                    if !suggestedItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Suggested Shortcuts")
                                .font(ZitTypography.sectionHeader(20))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            VStack(spacing: 0) {
                                ForEach(Array(suggestedItems.enumerated()), id: \.element.id) { idx, item in
                                    Button {
                                        HapticFeedback.selection()
                                        withAnimation(FluidMotion.snappy) {
                                            draftShortcuts.append(item)
                                        }
                                    } label: {
                                        HStack(spacing: 14) {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.system(size: 22))
                                                .foregroundStyle(Color(red: 0.247, green: 0.725, blue: 0.314))

                                            ShortcutTintedIconBadge(shortcut: item, size: 38)

                                            shortcutTwoLineLabel(item)

                                            Spacer()
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 13)
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)

                                    if idx + 1 < suggestedItems.count {
                                        Divider().background(PrimerPalette.hairline).padding(.leading, 54)
                                    }
                                }
                            }
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 40)
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Shortcuts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Close Shortcuts")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        sessionStore.homeShortcuts = draftShortcuts
                        HapticFeedback.commit()
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .accessibilityLabel("Save Shortcuts")
                }
            }
            .sheet(isPresented: $showCreateShortcutSheet) {
                CreateShortcutSheetView { createdShortcut in
                    draftShortcuts.append(createdShortcut)
                }
            }
            .onAppear {
                guard !didInitialize else { return }
                didInitialize = true
                draftShortcuts = sessionStore.homeShortcuts
            }
        }
    }

    @ViewBuilder
    private func shortcutTwoLineLabel(_ item: HomeShortcutItem) -> some View {
        if !item.subtitle.isEmpty && !item.title.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text(item.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }
        } else {
            Text(item.subtitle.isEmpty ? item.title : item.subtitle)
                .font(.system(size: 16))
                .foregroundStyle(PrimerPalette.fgMuted)
        }
    }
}

// MARK: - 100% IPA `Create Shortcut` Sheet (`photo_7_2026-12-01_03-13-41.jpg`)

struct CreateShortcutSheetView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let onSave: (HomeShortcutItem) -> Void

    @State private var title: String = ""
    @State private var selectedScopeRepo: String? = nil // nil = All Repositories
    @State private var selectedType: HomeShortcutItem.SearchType = .issues
    @State private var stateFilter: String = "Open"
    @State private var roleFilter: String = "Created by me"
    @State private var visibilityFilter: String = "Visibility"
    @State private var organizationFilter: String = "Organization"
    @State private var sortFilter: String = "Newest"
    @State private var viewerOrgs: [String] = []

    @State private var selectedSwatchIndex: Int = 0
    @State private var selectedOcticon: String = "zap"
    @State private var showScopePickerSheet: Bool = false

    private var canSaveShortcut: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var activeSwatch: (name: String, fgHex: String, bgHex: String) {
        let swatches = HomeShortcutItem.nativeColorSwatches
        return swatches[min(max(0, selectedSwatchIndex), swatches.count - 1)]
    }

    private var previewShortcut: HomeShortcutItem {
        HomeShortcutItem(
            id: "preview",
            title: title,
            subtitle: selectedScopeRepo ?? selectedType.rawValue,
            octicon: selectedOcticon,
            colorHex: activeSwatch.fgHex,
            bgHex: activeSwatch.bgHex,
            target: .customSearch,
            searchType: selectedType,
            scopeRepo: selectedScopeRepo
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Card 1: Live Badge Preview + Scope/Type Subtitle + Title Input (`photo_7`)
                    HStack(spacing: 14) {
                        ShortcutTintedIconBadge(shortcut: previewShortcut, size: 46)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(selectedScopeRepo ?? selectedType.rawValue)
                                .font(.system(size: 14))
                                .foregroundStyle(PrimerPalette.fgMuted)

                            TextField("Title", text: $title)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                        }
                    }
                    .padding(16)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Card 2: Scope + Type + Filter Pills (`photo_7`)
                    VStack(spacing: 0) {
                        Button {
                            HapticFeedback.tap()
                            showScopePickerSheet = true
                        } label: {
                            HStack {
                                Text("Scope")
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                Text(selectedScopeRepo ?? "All Repositories")
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgAccent)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        Divider().background(PrimerPalette.hairline).padding(.leading, 16)

                        Menu {
                            ForEach(HomeShortcutItem.SearchType.allCases, id: \.self) { t in
                                Button {
                                    selectedType = t
                                } label: {
                                    if selectedType == t {
                                        Label(t.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(t.rawValue)
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Text("Type")
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                Text(selectedType.rawValue)
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgAccent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        Divider().background(PrimerPalette.hairline).padding(.leading, 16)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Menu {
                                    ForEach(["Open", "Closed", "All"], id: \.self) { st in
                                        Button(st) { stateFilter = st }
                                    }
                                } label: {
                                    shortcutFilterChip(stateFilter, active: stateFilter != "All")
                                }

                                Menu {
                                    ForEach(["Created by me", "Assigned", "Mentioned", "Review requested", "All"], id: \.self) { r in
                                        Button(r) { roleFilter = r }
                                    }
                                } label: {
                                    shortcutFilterChip(roleFilter == "All" ? "Author" : roleFilter, active: roleFilter != "All")
                                }

                                if selectedScopeRepo == nil {
                                    Menu {
                                        ForEach(["Visibility", "Public", "Private"], id: \.self) { v in
                                            Button(v == "Visibility" ? "All" : v) { visibilityFilter = v }
                                        }
                                    } label: {
                                        shortcutFilterChip(visibilityFilter, active: visibilityFilter != "Visibility")
                                    }

                                    Menu {
                                        Button("All Organizations") { organizationFilter = "Organization" }
                                        ForEach(viewerOrgs, id: \.self) { org in
                                            Button(org) { organizationFilter = org }
                                        }
                                    } label: {
                                        shortcutFilterChip(organizationFilter, active: organizationFilter != "Organization")
                                    }

                                    Button {
                                        HapticFeedback.tap()
                                        showScopePickerSheet = true
                                    } label: {
                                        shortcutFilterChip("Repository", active: false)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Menu {
                                    ForEach(["Newest", "Oldest", "Most commented", "Recently updated"], id: \.self) { srt in
                                        Button(srt) { sortFilter = srt }
                                    }
                                } label: {
                                    shortcutFilterChip("Sort: \(sortFilter)", active: false)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                    }
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Card 3: 7 Rounded-Square Tinted Color Swatches + 45-Octicon Grid (`photo_7_2026-12-01_03-13-41.jpg`)
                    VStack(spacing: 4) {
                        HStack(spacing: 8) {
                            ForEach(Array(HomeShortcutItem.nativeColorSwatches.enumerated()), id: \.offset) { idx, swatch in
                                let isSelected = (selectedSwatchIndex == idx)
                                let fg = Color(hex: swatch.fgHex) ?? PrimerPalette.fgAccent
                                let bg = Color(hex: swatch.bgHex) ?? fg.opacity(0.18)
                                Button {
                                    HapticFeedback.selection()
                                    selectedSwatchIndex = idx
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(bg)
                                            .frame(width: 38, height: 38)

                                        if isSelected {
                                            Circle()
                                                .fill(fg)
                                                .frame(width: 20, height: 20)
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .black))
                                                .foregroundStyle(PrimerPalette.canvasElevated)
                                        } else {
                                            Circle()
                                                .strokeBorder(fg, lineWidth: 2)
                                                .frame(width: 20, height: 20)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(swatch.name) color")
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 14)
                        .padding(.bottom, 4)

                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7),
                            spacing: 10
                        ) {
                            ForEach(HomeShortcutItem.nativeOcticonGrid, id: \.self) { iconName in
                                let isChosen = (selectedOcticon == iconName)
                                Button {
                                    HapticFeedback.selection()
                                    selectedOcticon = iconName
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isChosen ? PrimerPalette.canvasCard : Color.clear)
                                            .frame(width: 38, height: 38)
                                        OcticonView(name: iconName, size: 18)
                                            .foregroundStyle(isChosen ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(iconName)
                            }
                        }
                        .padding(14)
                    }
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 40)
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Create Shortcut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Cancel")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        saveCustomShortcut()
                    } label: {
                        Text("Save")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .disabled(!canSaveShortcut)
                    .accessibilityLabel("Save Shortcut")
                }
            }
            .sheet(isPresented: $showScopePickerSheet) {
                ShortcutScopeRepositoryPickerSheet(selectedScopeRepo: $selectedScopeRepo)
            }
            .task {
                if !sessionStore.activeLogin.isEmpty,
                   let orgs = try? await GitHubAPIClient.shared.fetchUserOrganizations(login: sessionStore.activeLogin) {
                    viewerOrgs = orgs.map(\.login)
                }
            }
        }
    }

    private func shortcutFilterChip(_ text: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(.system(size: 13.5, weight: active ? .semibold : .medium))
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
        }
        .foregroundStyle(PrimerPalette.fgDefault)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            active ? PrimerPalette.canvasCard : PrimerPalette.canvasPrimary.opacity(0.65),
            in: .capsule
        )
        .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }

    private func saveCustomShortcut() {
        let login = sessionStore.activeLogin
        var qualifiers: [String] = []

        if stateFilter == "Open" {
            qualifiers.append("is:open")
        } else if stateFilter == "Closed" {
            qualifiers.append("is:closed")
        }

        if !login.isEmpty {
            switch roleFilter {
            case "Created by me": qualifiers.append("author:\(login)")
            case "Assigned": qualifiers.append("assignee:\(login)")
            case "Mentioned": qualifiers.append("mentions:\(login)")
            case "Review requested": qualifiers.append("review-requested:\(login)")
            default: break
            }
        }

        if selectedScopeRepo == nil {
            if visibilityFilter == "Public" {
                qualifiers.append("is:public")
            } else if visibilityFilter == "Private" {
                qualifiers.append("is:private")
            }
            if organizationFilter != "Organization" && !organizationFilter.isEmpty {
                qualifiers.append("org:\(organizationFilter)")
            }
        }

        switch sortFilter {
        case "Oldest": qualifiers.append("sort:created-asc")
        case "Most commented": qualifiers.append("sort:comments-desc")
        case "Recently updated": qualifiers.append("sort:updated-desc")
        default: qualifiers.append("sort:created-desc")
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackTitle: String = {
            if !trimmedTitle.isEmpty { return trimmedTitle }
            if roleFilter != "All" { return roleFilter }
            return stateFilter
        }()

        let created = HomeShortcutItem(
            id: "custom-\(UUID().uuidString)",
            title: fallbackTitle,
            subtitle: selectedScopeRepo ?? selectedType.rawValue,
            octicon: selectedOcticon,
            colorHex: activeSwatch.fgHex,
            bgHex: activeSwatch.bgHex,
            target: .customSearch,
            searchType: selectedType,
            scopeRepo: selectedScopeRepo,
            customQuery: qualifiers.joined(separator: " ")
        )
        HapticFeedback.commit()
        onSave(created)
        dismiss()
    }
}

struct ShortcutScopeRepositoryPickerSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedScopeRepo: String?

    @State private var repos: [GitHubRepository] = []
    @State private var searchQuery: String = ""
    @State private var isLoading: Bool = true

    private var visibleRepos: [GitHubRepository] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return repos }
        return repos.filter { $0.fullName.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    selectedScopeRepo = nil
                    HapticFeedback.selection()
                    dismiss()
                } label: {
                    HStack {
                        OcticonView(name: "globe", size: 17)
                            .foregroundStyle(PrimerPalette.fgAccent)
                        Text("All Repositories")
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Spacer()
                        if selectedScopeRepo == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(PrimerPalette.fgAccent)
                        }
                    }
                }
                .listRowBackground(PrimerPalette.canvasElevated)

                Section("Repositories") {
                    if isLoading && repos.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .listRowBackground(PrimerPalette.canvasElevated)
                    } else {
                        ForEach(visibleRepos) { repo in
                            Button {
                                selectedScopeRepo = repo.fullName
                                HapticFeedback.selection()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    AsyncImage(url: repo.ownerAvatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasCard)
                                        }
                                    }
                                    .frame(width: 28, height: 28)
                                    .clipShape(.circle)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(repo.ownerLogin)
                                            .font(.caption)
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                        Text(repo.name)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                    }
                                    Spacer()
                                    if selectedScopeRepo == repo.fullName {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(PrimerPalette.fgAccent)
                                    }
                                }
                            }
                            .listRowBackground(PrimerPalette.canvasElevated)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrimerPalette.canvasPrimary)
            .searchable(text: $searchQuery, prompt: "Search repositories")
            .navigationTitle("Scope")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                repos = await GitHubAPIClient.shared.fetchFavoriteCandidateRepositories(login: sessionStore.activeLogin)
                isLoading = false
            }
        }
    }
}

// MARK: - 100% IPA `Favorites` Picker Sheet (`photo_9`, `photo_10`, `photo_11` of `03-13-41`)

struct FavoriteRepositoriesPickerSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var repos: [GitHubRepository] = []
    @State private var draftSelected: [String] = []
    @State private var searchQuery: String = ""
    @State private var isLoading: Bool = true
    @State private var didInitialize: Bool = false

    private var repoLookup: [String: GitHubRepository] {
        Dictionary(uniqueKeysWithValues: repos.map { ($0.fullName, $0) })
    }

    private var unselectedRepos: [GitHubRepository] {
        let selectedSet = Set(draftSelected.map { $0.lowercased() })
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return repos.filter { repo in
            guard !selectedSet.contains(repo.fullName.lowercased()) else { return false }
            guard !q.isEmpty else { return true }
            return repo.fullName.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // `[ 🔍 Search ]` pill (`photo_9_2026-12-01_03-13-41.jpg`)
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        TextField("Search", text: $searchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(PrimerPalette.fgDefault)
                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(PrimerPalette.canvasElevated, in: .capsule)

                    // `Selected` section (`photo_9`)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Selected")
                            .font(ZitTypography.sectionHeader(20))
                            .foregroundStyle(PrimerPalette.fgDefault)

                        if draftSelected.isEmpty {
                            Text("No repositories selected")
                                .font(.system(size: 16))
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 15)
                                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(draftSelected.enumerated()), id: \.element) { idx, fullName in
                                    let resolved = repoLookup[fullName]
                                    let parts = fullName.split(separator: "/")
                                    let owner = resolved?.ownerLogin ?? parts.first.map(String.init) ?? sessionStore.activeLogin
                                    let name = resolved?.name ?? parts.dropFirst().first.map(String.init) ?? fullName
                                    let isOrg = resolved?.ownerIsOrganization ?? false

                                    HStack(spacing: 14) {
                                        Button {
                                            HapticFeedback.selection()
                                            withAnimation(FluidMotion.snappy) {
                                                draftSelected.removeAll { $0 == fullName }
                                            }
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .font(.system(size: 22))
                                                .foregroundStyle(PrimerPalette.fgDanger)
                                        }
                                        .buttonStyle(.plain)

                                        repoAvatar(
                                            url: resolved?.ownerAvatarURL ?? URL(string: "https://github.com/\(owner).png?size=96"),
                                            isOrganization: isOrg
                                        )

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(owner)
                                                .font(.system(size: 14))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                            Text(name)
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(PrimerPalette.fgDefault)
                                        }

                                        Spacer()

                                        Image(systemName: "line.3.horizontal")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(PrimerPalette.fgSubtle)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)

                                    if idx + 1 < draftSelected.count {
                                        Divider().background(PrimerPalette.hairline).padding(.leading, 54)
                                    }
                                }
                            }
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }

                    // `Select Repositories` section (`photo_9`, `photo_10`, `photo_11`)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Select Repositories")
                            .font(ZitTypography.sectionHeader(20))
                            .foregroundStyle(PrimerPalette.fgDefault)

                        if isLoading && repos.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .padding(.vertical, 28)
                                Spacer()
                            }
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else if unselectedRepos.isEmpty {
                            Text("No matching repositories")
                                .font(.system(size: 15.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(unselectedRepos.enumerated()), id: \.element.id) { idx, repo in
                                    Button {
                                        HapticFeedback.selection()
                                        withAnimation(FluidMotion.snappy) {
                                            if !draftSelected.contains(repo.fullName) {
                                                draftSelected.append(repo.fullName)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 14) {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.system(size: 22))
                                                .foregroundStyle(Color(red: 0.247, green: 0.725, blue: 0.314))

                                            repoAvatar(url: repo.ownerAvatarURL, isOrganization: repo.ownerIsOrganization)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(repo.ownerLogin)
                                                    .font(.system(size: 14))
                                                    .foregroundStyle(PrimerPalette.fgMuted)
                                                Text(repo.name)
                                                    .font(.system(size: 17, weight: .semibold))
                                                    .foregroundStyle(PrimerPalette.fgDefault)
                                            }

                                            Spacer()
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)

                                    if idx + 1 < unselectedRepos.count {
                                        Divider().background(PrimerPalette.hairline).padding(.leading, 54)
                                    }
                                }
                            }
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Close Favorites")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        sessionStore.favoriteRepoFullNames = draftSelected
                        HapticFeedback.commit()
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .accessibilityLabel("Save Favorites")
                }
            }
            .onAppear {
                guard !didInitialize else { return }
                didInitialize = true
                draftSelected = sessionStore.favoriteRepoFullNames
            }
            .task {
                repos = await GitHubAPIClient.shared.fetchFavoriteCandidateRepositories(login: sessionStore.activeLogin)
                isLoading = false
            }
        }
    }

    private func repoAvatar(url: URL?, isOrganization: Bool) -> some View {
        AsyncImage(url: url) { phase in
            if case .success(let img) = phase {
                img.resizable().scaledToFill()
            } else {
                PrimerPalette.canvasCard
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(
            isOrganization
                ? AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                : AnyShape(Circle())
        )
    }
}

// MARK: - 100% IPA `Edit My Work` Sheet (`Ảnh 2` & `Ảnh 3` — `EditMyWorkViewController` parity)

struct EditMyWorkSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var draftPreferences: [MyWorkPreference] = []
    @State private var draggingItem: MyWorkPreference?
    @State private var didSeed = false

    private var enabledCount: Int {
        draftPreferences.filter(\.isEnabled).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(draftPreferences.enumerated()), id: \.element.id) { idx, pref in
                        let isLastEnabled = pref.isEnabled && enabledCount <= 1

                        HStack(spacing: 14) {
                            Button {
                                guard !isLastEnabled else {
                                    HapticFeedback.error()
                                    return
                                }
                                HapticFeedback.selection()
                                withAnimation(FluidMotion.snappy) {
                                    draftPreferences[idx].isEnabled.toggle()
                                }
                            } label: {
                                ZStack {
                                    if pref.isEnabled {
                                        Circle()
                                            .fill(Color(red: 0.145, green: 0.545, blue: 0.996))
                                            .frame(width: 23, height: 23)
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(.white)
                                    } else {
                                        Circle()
                                            .strokeBorder(PrimerPalette.fgSubtle, lineWidth: 1.7)
                                            .frame(width: 23, height: 23)
                                    }
                                }
                                .frame(width: 28, height: 28)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(pref.kind.title)
                            .accessibilityValue(pref.isEnabled ? "Selected" : "Unselected")

                            MyWorkIconBadge(
                                octicon: pref.kind.octicon,
                                background: HomeDashboardView.badgeColor(for: pref.kind),
                                size: 34
                            )

                            Button {
                                guard !isLastEnabled else {
                                    HapticFeedback.error()
                                    return
                                }
                                HapticFeedback.selection()
                                withAnimation(FluidMotion.snappy) {
                                    draftPreferences[idx].isEnabled.toggle()
                                }
                            } label: {
                                Text(pref.kind.title)
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            Menu {
                                if idx > 0 {
                                    Button {
                                        HapticFeedback.selection()
                                        withAnimation(FluidMotion.snappy) {
                                            draftPreferences.swapAt(idx, idx - 1)
                                        }
                                    } label: {
                                        Label("Move Up", systemImage: "arrow.up")
                                    }
                                }
                                if idx + 1 < draftPreferences.count {
                                    Button {
                                        HapticFeedback.selection()
                                        withAnimation(FluidMotion.snappy) {
                                            draftPreferences.swapAt(idx, idx + 1)
                                        }
                                    } label: {
                                        Label("Move Down", systemImage: "arrow.down")
                                    }
                                }
                            } label: {
                                Image(systemName: "line.3.horizontal")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                                    .frame(width: 32, height: 32)
                                    .contentShape(.rect)
                            }
                            .accessibilityLabel("Reorder \(pref.kind.title)")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated)
                        .onDrag {
                            draggingItem = pref
                            return NSItemProvider(object: pref.id as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: EditMyWorkReorderDropDelegate(
                                target: pref,
                                items: $draftPreferences,
                                draggingItem: $draggingItem
                            )
                        )

                        if idx + 1 < draftPreferences.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                                .padding(.leading, 106)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Edit My Work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        commitChanges()
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15.5, weight: .bold))
                    }
                    .accessibilityLabel("Done")
                }
            }
            .onAppear {
                guard !didSeed else { return }
                didSeed = true
                draftPreferences = sessionStore.myWorkPreferences
            }
            .onDisappear {
                // `EditMyWorkViewController.presentationControllerWillDismiss:` saves on swipe-down too!
                if !draftPreferences.isEmpty {
                    sessionStore.myWorkPreferences = draftPreferences
                }
            }
        }
    }

    private func commitChanges() {
        HapticFeedback.commit()
        sessionStore.myWorkPreferences = draftPreferences
    }
}

private struct EditMyWorkReorderDropDelegate: DropDelegate {
    let target: MyWorkPreference
    @Binding var items: [MyWorkPreference]
    @Binding var draggingItem: MyWorkPreference?

    func dropEntered(info: DropInfo) {
        guard let draggingItem,
              draggingItem.id != target.id,
              let fromIdx = items.firstIndex(of: draggingItem),
              let toIdx = items.firstIndex(of: target) else { return }
        HapticFeedback.selection()
        withAnimation(FluidMotion.snappy) {
            items.move(fromOffsets: IndexSet(integer: fromIdx), toOffset: toIdx > fromIdx ? toIdx + 1 : toIdx)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingItem = nil
        return true
    }
}
