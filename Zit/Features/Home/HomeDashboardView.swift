import SwiftUI

struct HomeDashboardView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var showNewRepoSheet = false
    @State private var showNewIssueSheet = false
    @State private var showFavoritePicker = false
    @State private var showAuthSheet = false
    @State private var showGlobalSearch = false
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                topHeaderBar

                myWorkSection

                favoritesSection

                shortcutsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await sessionStore.refreshViewerProfile()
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

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 8) {
                    LiquidGlassIconButton(systemImage: "magnifyingglass", accessibilityTitle: "Search GitHub", size: 40) {
                        showGlobalSearch = true
                    }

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
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .frame(width: 40, height: 40)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .accessibilityLabel("Create New Issue or Repository")
                }
            }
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
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(PrimerPalette.hairline.opacity(0.6), lineWidth: 0.6)
            )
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
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private var shortcutsSection: some View {
        let login = sessionStore.activeLogin
        let shortcuts: [(octicon: String, tint: Color, bg: Color, label: String, route: ZitRoute)] = [
            ("zap", PrimerPalette.fgMuted, PrimerPalette.canvasCard, "Trending", .trending),
            ("issue-opened", Color(red: 0.25, green: 0.80, blue: 0.38), Color(red: 0.14, green: 0.45, blue: 0.22).opacity(0.35), "Open Issues", .issues(login: login, filterPreset: "open")),
            ("git-pull-request", Color(red: 0.35, green: 0.65, blue: 1.0), Color(red: 0.12, green: 0.38, blue: 0.80).opacity(0.35), "Open PRs", .pullRequests(login: login, filterPreset: "open")),
            ("comment-discussion", Color(red: 0.68, green: 0.48, blue: 1.0), Color(red: 0.42, green: 0.24, blue: 0.72).opacity(0.35), "Discussions", .discussions(login: login)),
            ("organization", Color(red: 0.95, green: 0.55, blue: 0.25), Color(red: 0.65, green: 0.30, blue: 0.10).opacity(0.35), "Orgs", .organizations(login: login)),
            ("people", Color(red: 0.96, green: 0.40, blue: 0.36), Color(red: 0.62, green: 0.18, blue: 0.18).opacity(0.35), "Followers", .followList(login: login, kind: "followers")),
            ("star", Color(red: 0.94, green: 0.75, blue: 0.25), Color(red: 0.58, green: 0.44, blue: 0.10).opacity(0.35), "Awesome", .awesomeLists),
            ("gear", PrimerPalette.fgDefault, PrimerPalette.canvasCard, "Security Vault", .settings),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            Text("Shortcuts")
                .font(ZitTypography.sectionHeader(21))
                .foregroundStyle(PrimerPalette.fgDefault)

            VStack(spacing: 14) {
                Text("The things you need, one tap away")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shortcuts, id: \.label) { sc in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(sc.route)
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(sc.bg)
                                        .frame(width: 38, height: 38)
                                    OcticonView(name: sc.octicon, size: 17)
                                        .foregroundStyle(sc.tint)
                                }
                            }
                            .buttonStyle(TactilePressStyle())
                            .accessibilityLabel(sc.label)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                        .buttonStyle(.glassProminent)
                }
            }
            .task {
                repos = (try? await GitHubAPIClient.shared.fetchUserRepositories(login: sessionStore.activeLogin)) ?? []
                isLoading = false
            }
        }
    }
}
