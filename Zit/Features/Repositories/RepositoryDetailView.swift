import SwiftUI

struct RepositoryDetailView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let name: String
    @Binding var navigationPath: NavigationPath

    @State private var repository: GitHubRepository?
    @State private var selectedBranch: String = ""
    @State private var activeReadmeFilename: String = "README.md"
    @State private var readmeHTML: String?
    @State private var readmeMarkdown: String?
    @State private var isMoreExpanded: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    @State private var showNewIssueComposer: Bool = false
    @State private var showAddToListSheet: Bool = false
    @State private var showBranchPicker: Bool = false
    @State private var showForkConfirmation: Bool = false
    @State private var statusBanner: String?

    private var effectiveBranch: String {
        selectedBranch.isEmpty ? (repository?.defaultBranch ?? "main") : selectedBranch
    }

    var body: some View {
        ScrollView {
            if isLoading && repository == nil {
                ProgressView()
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
            } else if let repo = repository {
                VStack(alignment: .leading, spacing: 0) {
                    headerSection(repo)
                        .padding(.bottom, 16)

                    actionBarFourButtons(repo)
                        .padding(.bottom, 18)

                    if let statusBanner {
                        Text(statusBanner)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(PrimerPalette.fgAccent)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }

                    Divider().background(PrimerPalette.hairline)

                    primaryMenuRows(repo)

                    thickSectionSeparator

                    branchAndCodeRows(repo)

                    if (readmeHTML != nil && !(readmeHTML?.isEmpty ?? true)) || (readmeMarkdown != nil && !(readmeMarkdown?.isEmpty ?? true)) {
                        thickSectionSeparator
                        readmeContainerSection(repo)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 100)
            } else if let errorMessage {
                ContentUnavailableView("Repository Unavailable", systemImage: "book.closed", description: Text(errorMessage))
                    .padding(.top, 70)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    HapticFeedback.tap()
                    showNewIssueComposer = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("New Issue in \(name)")

                Menu {
                    let full = "\(owner)/\(name)"
                    let isFav = sessionStore.favoriteRepoFullNames.contains(full)
                    Button {
                        sessionStore.toggleFavoriteRepository(full)
                    } label: {
                        Label(isFav ? "Remove from Favorites" : "Add to Favorites", systemImage: isFav ? "star.slash" : "pin")
                    }

                    Button {
                        UIPasteboard.general.string = "https://github.com/\(owner)/\(name)"
                        HapticFeedback.selection()
                    } label: {
                        Label("Copy Link", systemImage: "link")
                    }

                    if let webURL = URL(string: "https://github.com/\(owner)/\(name)") {
                        ShareLink(item: webURL) {
                            Label("Share Repository", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            UIApplication.shared.open(webURL)
                        } label: {
                            Label("Open in Safari", systemImage: "safari")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("More Repository Actions")
            }
        }
        .refreshable {
            await loadRepository(bypassCache: true)
        }
        .sheet(isPresented: $showNewIssueComposer) {
            if let repo = repository {
                NavigationStack {
                    IssueComposerView(repository: repo) {
                        showNewIssueComposer = false
                    }
                }
            }
        }
        .sheet(isPresented: $showAddToListSheet) {
            RepoStarListsSheet(repoFullName: "\(owner)/\(name)")
        }
        .sheet(isPresented: $showBranchPicker) {
            RepoBranchPickerSheet(
                owner: owner,
                name: name,
                currentBranch: effectiveBranch
            ) { chosenBranch in
                selectedBranch = chosenBranch
                activeReadmeFilename = "README.md"
                Task { await reloadReadmeForActiveBranch(bypassCache: true) }
            }
        }
        .confirmationDialog("Fork \(owner)/\(name)?", isPresented: $showForkConfirmation, titleVisibility: .visible) {
            Button("Create Fork in @\(sessionStore.activeLogin)") {
                Task { await performFork() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Creates a real fork under your authenticated GitHub account.")
        }
        .task(id: "\(owner)/\(name)") {
            await loadRepository(bypassCache: false)
        }
    }

    private var thickSectionSeparator: some View {
        Rectangle()
            .fill(Color.black.opacity(0.35))
            .frame(height: 12)
            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
    }

    // MARK: - Header (`photo_4_2026-12-01_01-37-59.jpg`)

    private func headerSection(_ repo: GitHubRepository) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                navigationPath.append(ZitRoute.profile(login: repo.ownerLogin))
            } label: {
                HStack(spacing: 8) {
                    AsyncImage(url: repo.ownerAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .clipShape(.circle)

                    Text(repo.ownerLogin)
                        .font(.system(size: 15.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            .buttonStyle(.plain)

            Text(repo.name)
                .font(ZitTypography.display(27))
                .foregroundStyle(PrimerPalette.fgDefault)

            if repo.isFork, let parent = repo.parentFullName {
                HStack(spacing: 5) {
                    OcticonView(name: "repo-forked", size: 13)
                    Text("Forked from \(parent)")
                        .font(.caption)
                }
                .foregroundStyle(PrimerPalette.fgMuted)
            }

            if let desc = repo.description, !desc.isEmpty {
                Text(desc)
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.94))
                    .lineSpacing(2)
            }

            if let homepage = repo.homepageURL, let link = URL(string: homepage.hasPrefix("http") ? homepage : "https://\(homepage)") {
                Link(destination: link) {
                    HStack(spacing: 6) {
                        OcticonView(name: "link", size: 14)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text(homepage.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 18) {
                Button {
                    navigationPath.append(ZitRoute.repoUsers(owner: owner, name: name, kind: .stargazers))
                } label: {
                    HStack(spacing: 5) {
                        OcticonView(name: "star-fill", size: 15)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text("\(repo.stargazerCount.formatted())")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text(repo.stargazerCount == 1 ? "star" : "stars")
                            .font(.system(size: 15.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    navigationPath.append(ZitRoute.repoUsers(owner: owner, name: name, kind: .forks))
                } label: {
                    HStack(spacing: 5) {
                        OcticonView(name: "repo-forked", size: 15)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text("\(repo.forkCount.formatted())")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text(repo.forkCount == 1 ? "fork" : "forks")
                            .font(.system(size: 15.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
    }

    /// Exact 4-button action row from `photo_4_2026-12-01_01-37-59.jpg`:
    /// `[ ★ ]` | `[ + Add to list ]` | `[ ⑂ ]` | `[ 🔔 ]`
    private func actionBarFourButtons(_ repo: GitHubRepository) -> some View {
        HStack(spacing: 10) {
            // 1. Star toggle button
            Button {
                Task { await toggleStar(repo) }
            } label: {
                Image(systemName: repo.viewerHasStarred ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(repo.viewerHasStarred ? Color(red: 0.94, green: 0.75, blue: 0.20) : PrimerPalette.fgDefault)
                    .frame(width: 52, height: 46)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }
            .buttonStyle(TactilePressStyle())
            .accessibilityLabel(repo.viewerHasStarred ? "Unstar Repository" : "Star Repository")

            // 2. + Add to list wide center button
            Button {
                HapticFeedback.tap()
                showAddToListSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Add to list")
                        .font(.system(size: 15.5, weight: .semibold))
                }
                .foregroundStyle(PrimerPalette.fgDefault)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }
            .buttonStyle(TactilePressStyle())

            // 3. Fork button
            Button {
                HapticFeedback.tap()
                showForkConfirmation = true
            } label: {
                OcticonView(name: "repo-forked", size: 17)
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .frame(width: 52, height: 46)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }
            .buttonStyle(TactilePressStyle())
            .accessibilityLabel("Fork Repository")

            // 4. Watch / Notification Bell menu
            Menu {
                Button {
                    Task { await changeSubscription("SUBSCRIBED") }
                } label: {
                    Label("All Activity", systemImage: repo.viewerSubscription == "SUBSCRIBED" ? "checkmark" : "bell.fill")
                }
                Button {
                    Task { await changeSubscription("UNSUBSCRIBED") }
                } label: {
                    Label("Participating and @mentions", systemImage: repo.viewerSubscription == "UNSUBSCRIBED" ? "checkmark" : "bell")
                }
                Button {
                    Task { await changeSubscription("IGNORED") }
                } label: {
                    Label("Ignore", systemImage: repo.viewerSubscription == "IGNORED" ? "checkmark" : "bell.slash")
                }
            } label: {
                OcticonView(name: repo.viewerSubscription == "SUBSCRIBED" ? "bell-fill" : "bell", size: 17)
                    .foregroundStyle(repo.viewerSubscription == "SUBSCRIBED" ? PrimerPalette.fgAccent : PrimerPalette.fgDefault)
                    .frame(width: 52, height: 46)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }
            .accessibilityLabel("Repository Notifications")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Section 1 Menu Rows (`photo_4` & `photo_6`)

    private func primaryMenuRows(_ repo: GitHubRepository) -> some View {
        VStack(spacing: 0) {
            repoRowButton(
                title: "Issues",
                octicon: "issue-opened",
                bg: Color(red: 0.176, green: 0.643, blue: 0.306),
                trailing: "\(repo.openIssuesCount)"
            ) {
                navigationPath.append(ZitRoute.issues(login: sessionStore.activeLogin, repoScope: repo.fullName))
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 64)

            repoRowButton(
                title: "Pull Requests",
                octicon: "git-pull-request",
                bg: Color(red: 0.184, green: 0.506, blue: 0.969),
                trailing: "\(repo.openPullRequestsCount)"
            ) {
                navigationPath.append(ZitRoute.pullRequests(login: sessionStore.activeLogin, repoScope: repo.fullName))
            }

            if repo.hasDiscussionsEnabled {
                Divider().background(PrimerPalette.hairline).padding(.leading, 64)

                repoRowButton(
                    title: "Discussions",
                    octicon: "comment-discussion",
                    bg: Color(red: 0.537, green: 0.341, blue: 0.898),
                    trailing: ""
                ) {
                    navigationPath.append(ZitRoute.discussions(login: sessionStore.activeLogin, repoScope: repo.fullName))
                }
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 64)

            repoRowButton(
                title: "Actions",
                octicon: "play",
                bg: Color(red: 0.812, green: 0.620, blue: 0.125),
                trailing: ""
            ) {
                navigationPath.append(ZitRoute.repoActions(owner: owner, name: name))
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 64)

            // Releases row + embedded Latest Release card (`photo_4_2026-12-01_01-37-59.jpg`)
            VStack(spacing: 0) {
                repoRowButton(
                    title: "Releases",
                    octicon: "tag",
                    bg: Color(red: 0.255, green: 0.282, blue: 0.322),
                    trailing: repo.releasesCount.map(String.init) ?? ""
                ) {
                    navigationPath.append(ZitRoute.repoReleases(owner: owner, name: name))
                }

                if let latest = repo.latestRelease {
                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(ZitRoute.repoReleases(owner: owner, name: name))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(latest.name)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .lineLimit(1)

                            HStack(spacing: 4) {
                                Text(RelativeTimeFormatter.compactString(from: latest.publishedAt) + " ago")
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("·")
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("Latest")
                                    .foregroundStyle(PrimerPalette.fgOpen)
                                    .fontWeight(.medium)
                            }
                            .font(.system(size: 14))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))
                    .padding(.leading, 64)
                    .padding(.trailing, 16)
                    .padding(.bottom, 14)
                }
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 64)

            if isMoreExpanded {
                repoRowButton(
                    title: "Contributors",
                    octicon: "people",
                    bg: Color(red: 0.859, green: 0.443, blue: 0.165),
                    trailing: repo.contributorsCount.map(String.init) ?? ""
                ) {
                    navigationPath.append(ZitRoute.repoUsers(owner: owner, name: name, kind: .contributors))
                }

                Divider().background(PrimerPalette.hairline).padding(.leading, 64)

                repoRowButton(
                    title: "Watchers",
                    octicon: "eye",
                    bg: Color(red: 0.808, green: 0.596, blue: 0.125),
                    trailing: "\(repo.watchersCount)"
                ) {
                    navigationPath.append(ZitRoute.repoUsers(owner: owner, name: name, kind: .watchers))
                }

                if let lic = repo.licenseName {
                    Divider().background(PrimerPalette.hairline).padding(.leading, 64)

                    repoRowButton(
                        title: "License",
                        octicon: "law",
                        bg: Color(red: 0.898, green: 0.306, blue: 0.310),
                        trailing: lic,
                        showChevron: false
                    ) {
                        navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: effectiveBranch, path: "LICENSE"))
                    }
                }

                Divider().background(PrimerPalette.hairline).padding(.leading, 64)
            }

            // Expandable `More` row (`photo_4` collapsed vs `photo_6` expanded)
            Button {
                HapticFeedback.selection()
                withAnimation(FluidMotion.snappy) {
                    isMoreExpanded.toggle()
                }
            } label: {
                HStack(spacing: 14) {
                    MyWorkIconBadge(octicon: "kebab-horizontal", background: Color(red: 0.165, green: 0.192, blue: 0.227), size: 34)
                    Text(isMoreExpanded ? "Less" : "More")
                        .font(.system(size: 17))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Image(systemName: isMoreExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(.rect)
            }
            .buttonStyle(TactilePressStyle(pressedScale: 0.99))
        }
    }

    // MARK: - Section 2 Branch + Code + Commits (`photo_5_2026-12-01_01-37-59.jpg`)

    private func branchAndCodeRows(_ repo: GitHubRepository) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                OcticonView(name: "git-branch", size: 17)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text(effectiveBranch)
                    .font(ZitTypography.mono(15, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .lineLimit(1)
                Spacer()
                Button("Change branch") {
                    HapticFeedback.tap()
                    showBranchPicker = true
                }
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(PrimerPalette.fgAccent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().background(PrimerPalette.hairline)

            repoRowButton(
                title: "Code",
                octicon: "file-code",
                bg: Color(red: 0.165, green: 0.192, blue: 0.227),
                trailing: ""
            ) {
                navigationPath.append(ZitRoute.repoFileTree(owner: owner, name: name, branch: effectiveBranch, path: ""))
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 64)

            repoRowButton(
                title: "Commits",
                octicon: "git-commit",
                bg: Color(red: 0.165, green: 0.192, blue: 0.227),
                trailing: repo.commitsCount.map(String.init) ?? ""
            ) {
                navigationPath.append(ZitRoute.repoCommits(owner: owner, name: name, branch: effectiveBranch))
            }
        }
    }

    // MARK: - Section 3 README (`photo_5_2026-12-01_01-37-59.jpg`)

    private func readmeContainerSection(_ repo: GitHubRepository) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgMuted)

                Text(activeReadmeFilename)
                    .font(ZitTypography.mono(15, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)

                if activeReadmeFilename != "README.md" {
                    Button("Reset") {
                        activeReadmeFilename = "README.md"
                        Task { await reloadReadmeForActiveBranch(bypassCache: false) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PrimerPalette.fgAccent)
                }

                Spacer()

                Button("Edit") {
                    navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: effectiveBranch, path: activeReadmeFilename))
                }
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(PrimerPalette.fgAccent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().background(PrimerPalette.hairline)

            if let readmeHTML, !readmeHTML.isEmpty {
                NativeGitHubReadmeWebView(
                    htmlBody: readmeHTML,
                    owner: owner,
                    repo: name,
                    branch: effectiveBranch,
                    onOpenRelativeFile: { relativeMDPath in
                        activeReadmeFilename = relativeMDPath
                        Task {
                            if let nextHTML = await GitHubAPIClient.shared.fetchRepoReadmeRendered(
                                owner: owner,
                                name: name,
                                path: relativeMDPath,
                                branch: effectiveBranch
                            ) {
                                self.readmeHTML = nextHTML
                            }
                        }
                    },
                    onOpenRoute: { route in
                        navigationPath.append(route)
                    }
                )
            } else if let readmeMarkdown {
                GitHubMarkdownView(
                    markdown: readmeMarkdown,
                    baseRawURLString: "https://raw.githubusercontent.com/\(owner)/\(name)/\(effectiveBranch)"
                )
                .padding(16)
            }
        }
    }

    private func repoRowButton(
        title: String,
        octicon: String,
        bg: Color,
        trailing: String,
        showChevron: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticFeedback.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                MyWorkIconBadge(octicon: octicon, background: bg, size: 34)
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 16))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(.rect)
        }
        .buttonStyle(TactilePressStyle(pressedScale: 0.99))
    }

    // MARK: - Actions & Loading

    private func loadRepository(bypassCache: Bool) async {
        isLoading = true
        do {
            let repo = try await GitHubAPIClient.shared.fetchRepository(owner: owner, name: name, bypassCache: bypassCache)
            self.repository = repo
            if selectedBranch.isEmpty {
                selectedBranch = repo.defaultBranch
            }
            sessionStore.recordRecentItem(
                RecentActivityItem(
                    id: "repo:\(repo.fullName)",
                    kind: .repository,
                    owner: repo.ownerLogin,
                    repo: repo.name,
                    number: nil,
                    title: repo.description ?? repo.fullName,
                    subtitle: repo.primaryLanguage,
                    commentCount: 0,
                    updatedAt: .now
                )
            )
            await reloadReadmeForActiveBranch(bypassCache: bypassCache)
            self.errorMessage = nil
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func reloadReadmeForActiveBranch(bypassCache: Bool) async {
        let ref = effectiveBranch
        let pathArg: String? = activeReadmeFilename == "README.md" ? nil : activeReadmeFilename
        async let htmlTask = GitHubAPIClient.shared.fetchRepoReadmeRendered(
            owner: owner,
            name: name,
            path: pathArg,
            branch: ref,
            bypassCache: bypassCache
        )
        async let rawTask = GitHubAPIClient.shared.fetchRepoReadme(
            owner: owner,
            name: name,
            branch: ref,
            bypassCache: bypassCache
        )
        self.readmeHTML = await htmlTask
        self.readmeMarkdown = await rawTask
    }

    private func toggleStar(_ repo: GitHubRepository) async {
        do {
            let newState = try await GitHubAPIClient.shared.toggleStar(
                owner: repo.ownerLogin,
                name: repo.name,
                currentlyStarred: repo.viewerHasStarred
            )
            HapticFeedback.commit()
            withAnimation(FluidMotion.momentum) {
                repository?.viewerHasStarred = newState
                repository?.stargazerCount += newState ? 1 : -1
            }
        } catch {
            statusBanner = error.localizedDescription
            HapticFeedback.error()
        }
    }

    private func performFork() async {
        do {
            let forked = try await GitHubAPIClient.shared.forkRepository(owner: owner, name: name)
            HapticFeedback.success()
            repository?.forkCount += 1
            navigationPath.append(ZitRoute.repositoryDetail(owner: forked.ownerLogin, name: forked.name))
        } catch {
            statusBanner = error.localizedDescription
            HapticFeedback.error()
        }
    }

    private func changeSubscription(_ mode: String) async {
        do {
            let next = try await GitHubAPIClient.shared.updateRepoSubscription(owner: owner, name: name, mode: mode)
            HapticFeedback.selection()
            repository?.viewerSubscription = next
        } catch {
            statusBanner = error.localizedDescription
        }
    }
}

// MARK: - File Tree Browser (with Programming Language Logos!)

struct RepoFileTreeBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let branch: String
    let path: String
    @Binding var navigationPath: NavigationPath

    @State private var items: [FileTreeItem] = []
    @State private var filterText: String = ""
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    private var visibleItems: [FileTreeItem] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !path.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        OcticonView(name: "repo", size: 13)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text("\(name) / \(path)")
                            .font(ZitTypography.mono(12.5, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                Divider().background(PrimerPalette.hairline)
            }

            List {
                if !isLoading && visibleItems.isEmpty {
                    ContentUnavailableView("Empty Directory", systemImage: "folder", description: Text(errorMessage ?? "No files match your filter."))
                        .listRowBackground(PrimerPalette.canvasPrimary)
                } else {
                    ForEach(visibleItems) { item in
                        Button {
                            HapticFeedback.tap()
                            if item.type == .tree {
                                navigationPath.append(ZitRoute.repoFileTree(owner: owner, name: name, branch: branch, path: item.path))
                            } else {
                                navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: branch, path: item.path))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                if item.type == .tree {
                                    OcticonView(name: "file-directory-fill", size: 19)
                                        .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                                } else if item.type == .submodule {
                                    OcticonView(name: "file-submodule", size: 18)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                } else {
                                    ProgrammingLanguageIconView(languageOrPath: item.name, size: 20)
                                }

                                Text(item.name)
                                    .font(.system(size: 15.5, weight: item.type == .tree ? .medium : .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)

                                Spacer()

                                if let size = item.size, item.type == .blob, size > 0 {
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.vertical, 3)
                        }
                        .listRowBackground(PrimerPalette.canvasPrimary)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await loadContents(bypassCache: true)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .searchable(text: $filterText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Filter files")
        .overlay {
            if isLoading && items.isEmpty { ProgressView() }
        }
        .navigationTitle(path.isEmpty ? name : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .task(id: "\(owner)/\(name)/\(branch)/\(path)") {
            await loadContents(bypassCache: false)
        }
    }

    private func loadContents(bypassCache: Bool) async {
        isLoading = true
        do {
            items = try await GitHubAPIClient.shared.fetchRepoContents(owner: owner, name: name, path: path, ref: branch, bypassCache: bypassCache)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Crash-Free Syntax-Highlighted Code & Markdown Viewer (with Programming Language Logo Header!)

struct RepoCodeFileView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let branch: String
    let path: String
    @Binding var navigationPath: NavigationPath

    @State private var diffStyledLines: [DiffLineItem] = []
    @State private var rawContent: String = ""
    @State private var renderedMarkdownHTML: String?
    @State private var showRenderedMarkdown: Bool = true
    @State private var wrapLines: Bool = true
    @State private var copiedToast: Bool = false
    @State private var isLoading: Bool = true
    @State private var loadErrorMessage: String?

    private var isMarkdownFile: Bool {
        let lower = path.lowercased()
        return lower.hasSuffix(".md") || lower.hasSuffix(".markdown") || lower.hasSuffix(".mdx")
    }

    private var isImageFile: Bool {
        let lower = path.lowercased()
        return lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".gif") || lower.hasSuffix(".webp")
    }

    private var langDescriptor: ProgrammingLanguageDescriptor {
        ProgrammingLanguageDescriptor.resolve(languageOrPath: path)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Programming Language Logo + Metadata Header Bar
            HStack(spacing: 10) {
                ProgrammingLanguageIconView(descriptor: langDescriptor, size: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(langDescriptor.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("\(diffStyledLines.count) lines · \(ByteCountFormatter.string(fromByteCount: Int64(rawContent.utf8.count), countStyle: .file))")
                        .font(ZitTypography.mono(11))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Spacer()

                if isMarkdownFile {
                    Picker("Mode", selection: $showRenderedMarkdown) {
                        Text("Preview").tag(true)
                        Text("Code").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 148)
                } else if !isImageFile {
                    Button {
                        HapticFeedback.selection()
                        wrapLines.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: wrapLines ? "text.word.spacing" : "arrow.left.and.right")
                                .font(.caption.weight(.semibold))
                            Text(wrapLines ? "Wrap" : "Raw")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(PrimerPalette.canvasCard, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(PrimerPalette.canvasElevated)

            Divider().background(PrimerPalette.hairline)

            if isLoading {
                Spacer()
                ProgressView("Loading \((path as NSString).lastPathComponent)...")
                Spacer()
            } else if let loadErrorMessage, rawContent.isEmpty, !isImageFile {
                Spacer()
                ContentUnavailableView(
                    "Unable to Load File",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text(loadErrorMessage)
                )
                Spacer()
            } else if isImageFile, let rawURL = URL(string: "https://raw.githubusercontent.com/\(owner)/\(name)/\(branch)/\(path)") {
                ScrollView {
                    AsyncImage(url: rawURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .padding(20)
                        default:
                            ProgressView()
                                .padding(.top, 60)
                        }
                    }
                }
            } else if isMarkdownFile && showRenderedMarkdown {
                ScrollView {
                    if let renderedMarkdownHTML, !renderedMarkdownHTML.isEmpty {
                        NativeGitHubReadmeWebView(
                            htmlBody: renderedMarkdownHTML,
                            owner: owner,
                            repo: name,
                            branch: branch,
                            directoryPath: (path as NSString).deletingLastPathComponent,
                            onOpenRoute: { route in navigationPath.append(route) }
                        )
                    } else {
                        GitHubMarkdownView(
                            markdown: rawContent,
                            baseRawURLString: "https://raw.githubusercontent.com/\(owner)/\(name)/\(branch)"
                        )
                        .padding(16)
                    }
                }
            } else {
                NativeDiffCollectionRepresentable(
                    lines: diffStyledLines,
                    language: langDescriptor.id,
                    wrapLines: wrapLines
                )
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle((path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = rawContent
                    HapticFeedback.selection()
                    copiedToast = true
                } label: {
                    Image(systemName: copiedToast ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 15, weight: .semibold))
                }
                .accessibilityLabel("Copy File Contents")

                if let fileURL = URL(string: "https://github.com/\(owner)/\(name)/blob/\(branch)/\(path)") {
                    ShareLink(item: fileURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
            }
        }
        .task(id: "\(owner)/\(name)/\(branch)/\(path)") {
            isLoading = true
            loadErrorMessage = nil
            if !isImageFile {
                do {
                    let content = try await GitHubAPIClient.shared.fetchRawFile(owner: owner, name: name, path: path, ref: branch)
                    self.rawContent = content
                    self.diffStyledLines = content.components(separatedBy: "\n").enumerated().map { idx, text in
                        DiffLineItem(id: "line-\(idx)", kind: .context, oldLineNumber: idx + 1, newLineNumber: idx + 1, content: text)
                    }
                    if isMarkdownFile {
                        self.renderedMarkdownHTML = await GitHubAPIClient.shared.fetchRepoReadmeRendered(
                            owner: owner,
                            name: name,
                            path: path,
                            branch: branch
                        )
                    }
                } catch {
                    self.rawContent = ""
                    self.diffStyledLines = []
                    self.loadErrorMessage = error.localizedDescription
                }
            }
            isLoading = false
        }
    }
}
