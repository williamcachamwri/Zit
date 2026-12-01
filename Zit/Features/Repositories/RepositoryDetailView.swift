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
    @State private var showCreateForkSheet: Bool = false
    @State private var showExistingForkDialog: Bool = false
    @State private var viewerOwnedRepoNamesLowercased: Set<String> = []
    @State private var statusBanner: String?

    private var effectiveBranch: String {
        selectedBranch.isEmpty ? (repository?.defaultBranch ?? "main") : selectedBranch
    }

    private func computeForkState(for repo: GitHubRepository) -> RepoForkAvailability {
        repo.forkAvailability(
            viewerLogin: sessionStore.activeLogin,
            viewerOrganizationsCount: sessionStore.currentUserProfile?.organizationsCount ?? 0,
            viewerOwnedRepoNamesLowercased: viewerOwnedRepoNamesLowercased
        )
    }

    var body: some View {
        ScrollView {
            if isLoading && repository == nil {
                ProgressView()
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
            } else if let repo = repository {
                VStack(alignment: .leading, spacing: 0) {
                    // Band 1 (`PrimerPalette.canvasElevated` `#0F141B` — `media_1796148817395_630a6a58.jpg`)
                    VStack(alignment: .leading, spacing: 0) {
                        if repo.isArchived {
                            HStack(spacing: 10) {
                                OcticonView(name: "archive", size: 15)
                                    .foregroundStyle(PrimerPalette.fgAttention)
                                Text("This repository has been archived by the owner. It is now read-only.")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgAttention)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(PrimerPalette.bgAttentionMuted)
                            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
                            .padding(.bottom, 12)
                        }

                        headerSection(repo)
                            .padding(.top, 8)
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
                    }
                    .background(PrimerPalette.canvasElevated)

                    Divider().background(PrimerPalette.hairline)

                    // Recessed Band A (`PrimerPalette.bgDefault` `#01030A` — `⑂ main   Change branch`)
                    branchHeaderBand(repo)

                    Divider().background(PrimerPalette.hairline)

                    // Band 2 (`PrimerPalette.canvasElevated` `#0F141B` — `Code` & `Commits`)
                    codeAndCommitsRows(repo)
                        .background(PrimerPalette.canvasElevated)

                    Divider().background(PrimerPalette.hairline)

                    if (readmeHTML != nil && !(readmeHTML?.isEmpty ?? true)) || (readmeMarkdown != nil && !(readmeMarkdown?.isEmpty ?? true)) {
                        // Recessed Band B (`PrimerPalette.bgDefault` `#01030A` — `ⓘ README.md   Edit`)
                        readmeHeaderBand(repo)

                        Divider().background(PrimerPalette.hairline)

                        // Band 3 (`PrimerPalette.canvasElevated` `#0F141B` — Rendered README body)
                        readmeBodySection(repo)
                            .background(PrimerPalette.canvasElevated)

                        Divider().background(PrimerPalette.hairline)
                    }
                }
                .padding(.bottom, 100)
            } else if let errorMessage {
                ContentUnavailableView("Repository Unavailable", systemImage: "book.closed", description: Text(errorMessage))
                    .padding(.top, 70)
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let repo = repository, repo.hasIssuesEnabled && !repo.isArchived {
                    Button {
                        HapticFeedback.tap()
                        showNewIssueComposer = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("New Issue in \(name)")
                }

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
        .sheet(isPresented: $showCreateForkSheet) {
            if let repo = repository {
                CreateForkSheet(repository: repo) { forkedRepo in
                    repository?.forkCount += 1
                    repository?.viewerExistingForkFullName = forkedRepo.fullName
                    viewerOwnedRepoNamesLowercased.insert(forkedRepo.name.lowercased())
                    navigationPath.append(ZitRoute.repositoryDetail(owner: forkedRepo.ownerLogin, name: forkedRepo.name))
                }
            }
        }
        .confirmationDialog(
            "Repository already exists",
            isPresented: $showExistingForkDialog,
            titleVisibility: .visible
        ) {
            if let repo = repository, case .existingFork(let existingFullName, let canForkOrg) = computeForkState(for: repo) {
                let parts = existingFullName.split(separator: "/").map(String.init)
                let fOwner = parts.first ?? sessionStore.activeLogin
                let fName = parts.dropFirst().first ?? repo.name
                Button("View existing fork for this account (\(existingFullName))") {
                    navigationPath.append(ZitRoute.repositoryDetail(owner: fOwner, name: fName))
                }
                if canForkOrg && !repo.isArchived {
                    Button("Create fork in an organization…") {
                        showCreateForkSheet = true
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: "\(owner)/\(name)") {
            await loadRepository(bypassCache: false)
        }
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

            // 3. Fork button (`RepoForkAvailability` — disabled & dimmed on own repo with 0 orgs like `williamcachamwri/Qipao` matching `photo_4_2026-12-01_01-37-59.jpg`!)
            let forkState = computeForkState(for: repo)
            Button {
                HapticFeedback.tap()
                switch forkState {
                case .canCreateFork:
                    showCreateForkSheet = true
                case .existingFork:
                    showExistingForkDialog = true
                default:
                    break
                }
            } label: {
                OcticonView(name: "repo-forked", size: 17)
                    .foregroundStyle(
                        forkState.isButtonEnabled
                            ? (forkState != .canCreateFork ? PrimerPalette.fgAccent : PrimerPalette.fgDefault)
                            : PrimerPalette.fgSubtle.opacity(0.45)
                    )
                    .frame(width: 52, height: 46)
                    .background(
                        forkState.isButtonEnabled ? PrimerPalette.canvasCard : PrimerPalette.canvasCard.opacity(0.60),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PrimerPalette.hairline.opacity(forkState.isButtonEnabled ? 1.0 : 0.55), lineWidth: 0.8)
                    )
            }
            .buttonStyle(TactilePressStyle())
            .disabled(!forkState.isButtonEnabled)
            .accessibilityLabel(forkState.isButtonEnabled ? "Fork Repository" : "Fork Disabled")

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
            if repo.hasIssuesEnabled || repo.openIssuesCount > 0 {
                repoRowButton(
                    title: "Issues",
                    octicon: "issue-opened",
                    bg: Color(red: 0.176, green: 0.643, blue: 0.306),
                    trailing: "\(repo.openIssuesCount)"
                ) {
                    navigationPath.append(ZitRoute.issues(login: sessionStore.activeLogin, repoScope: repo.fullName))
                }

                Divider().background(PrimerPalette.hairline).padding(.leading, 64)
            }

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
                                Text(RelativeTimeFormatter.spelledOutAgoString(from: latest.publishedAt))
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
                        .background(Color(red: 0.114, green: 0.133, blue: 0.169), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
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

    // MARK: - Recessed Band A + Elevated Band 2 (`media_1796148817395_630a6a58.jpg`)

    private func branchHeaderBand(_ repo: GitHubRepository) -> some View {
        HStack(spacing: 12) {
            OcticonView(name: "git-branch", size: 16)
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
        .padding(.top, 22)
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity)
        .background(PrimerPalette.bgDefault)
    }

    private func codeAndCommitsRows(_ repo: GitHubRepository) -> some View {
        VStack(spacing: 0) {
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

    // MARK: - Recessed Band B + Elevated Band 3 README (`media_1796148817395_630a6a58.jpg`)

    private func readmeHeaderBand(_ repo: GitHubRepository) -> some View {
        HStack(spacing: 10) {
            OcticonView(name: "info", size: 16)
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

            if repo.viewerCanPush && !repo.isArchived {
                Button("Edit") {
                    navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: effectiveBranch, path: activeReadmeFilename))
                }
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(PrimerPalette.fgAccent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity)
        .background(PrimerPalette.bgDefault)
    }

    private func readmeBodySection(_ repo: GitHubRepository) -> some View {
        VStack(alignment: .leading, spacing: 0) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
            async let repoTask = GitHubAPIClient.shared.fetchRepository(owner: owner, name: name, bypassCache: bypassCache)
            let activeLogin = sessionStore.activeLogin
            if !activeLogin.isEmpty && viewerOwnedRepoNamesLowercased.isEmpty {
                if let myRepos = try? await GitHubAPIClient.shared.fetchUserRepositories(login: activeLogin, bypassCache: false) {
                    viewerOwnedRepoNamesLowercased = Set(
                        myRepos
                            .filter { $0.ownerLogin.caseInsensitiveCompare(activeLogin) == .orderedSame }
                            .map { $0.name.lowercased() }
                    )
                }
            }
            let repo = try await repoTask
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

// MARK: - File Tree Browser (`media_1796148822391_c231269c.png` 100% parity)

struct RepoFileTreeBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let branch: String
    let path: String
    @Binding var navigationPath: NavigationPath

    @State private var items: [FileTreeItem] = []
    @State private var filterText: String = ""
    @State private var showFilterBar: Bool = false
    @State private var showScopedRepoSearch: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    private var visibleItems: [FileTreeItem] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { $0.name.lowercased().contains(q) }
    }

    private var webTreeURL: URL? {
        if path.isEmpty {
            return URL(string: "https://github.com/\(owner)/\(name)/tree/\(branch)")
        }
        return URL(string: "https://github.com/\(owner)/\(name)/tree/\(branch)/\(path)")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if showFilterBar {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        TextField("Filter files in directory", text: $filterText)
                            .font(.system(size: 15))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !filterText.isEmpty {
                            Button {
                                filterText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(PrimerPalette.canvasElevated)

                    Divider().background(PrimerPalette.hairline)
                }

                if isLoading && items.isEmpty {
                    ProgressView()
                        .padding(.top, 90)
                        .frame(maxWidth: .infinity)
                } else if visibleItems.isEmpty {
                    ContentUnavailableView(
                        "Empty Directory",
                        systemImage: "folder",
                        description: Text(errorMessage ?? "No files match your filter.")
                    )
                    .padding(.top, 70)
                } else {
                    Divider().background(PrimerPalette.hairline)

                    LazyVStack(spacing: 0) {
                        ForEach(Array(visibleItems.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                HapticFeedback.tap()
                                if item.type == .tree {
                                    navigationPath.append(ZitRoute.repoFileTree(owner: owner, name: name, branch: branch, path: item.path))
                                } else {
                                    navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: branch, path: item.path))
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    if item.type == .tree {
                                        OcticonView(name: "file-directory-fill", size: 20)
                                            .foregroundStyle(Color(red: 0.329, green: 0.682, blue: 1.0))
                                            .frame(width: 22, height: 22)
                                    } else if item.type == .submodule {
                                        OcticonView(name: "file-submodule", size: 19)
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                            .frame(width: 22, height: 22)
                                    } else {
                                        ProgrammingLanguageIconView(languageOrPath: item.name, size: 20)
                                            .frame(width: 22, height: 22)
                                    }

                                    Text(item.name)
                                        .font(.system(size: 16.5, weight: .regular))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)

                                    Spacer(minLength: 8)

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgSubtle)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .background(PrimerPalette.canvasElevated)
                                .contentShape(.rect)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.995))

                            if idx + 1 < visibleItems.count {
                                Divider()
                                    .background(PrimerPalette.hairline)
                                    .padding(.leading, 52)
                                    .background(PrimerPalette.canvasElevated)
                            }
                        }
                    }

                    Divider().background(PrimerPalette.hairline)
                }
            }
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.bgDefault)
        .refreshable {
            await loadContents(bypassCache: true)
        }
        .navigationTitle(path.isEmpty ? "" : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button {
                        withAnimation(FluidMotion.snappy) {
                            showFilterBar.toggle()
                            if !showFilterBar { filterText = "" }
                        }
                    } label: {
                        Label(showFilterBar ? "Hide Filter" : "Filter Directory", systemImage: "line.3.horizontal.decrease.circle")
                    }

                    if let webTreeURL {
                        Button {
                            UIPasteboard.general.string = webTreeURL.absoluteString
                            HapticFeedback.selection()
                        } label: {
                            Label("Copy Link", systemImage: "link")
                        }

                        ShareLink(item: webTreeURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            UIApplication.shared.open(webTreeURL)
                        } label: {
                            Label("Open in Safari", systemImage: "safari")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Directory Options")

                Button {
                    HapticFeedback.tap()
                    showScopedRepoSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Search in \(name)")
            }
        }
        .fullScreenCover(isPresented: $showScopedRepoSearch) {
            GlobalSearchView(initialQuery: "repo:\(owner)/\(name) ") { selectedRoute in
                showScopedRepoSearch = false
                navigationPath.append(selectedRoute)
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
    @AppStorage("com.zit.settings.lineWrapping") private var wrapLines: Bool = true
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

// MARK: - 100% IPA `CreateForkSheet` (`CreateForkViewController` parity)

struct CreateForkSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let repository: GitHubRepository
    let onCreated: (GitHubRepository) -> Void

    @State private var selectedOwner: String = ""
    @State private var customRepoName: String = ""
    @State private var defaultBranchOnly: Bool = true
    @State private var organizations: [GitHubOrganizationSummary] = []
    @State private var isCreating: Bool = false
    @State private var errorMessage: String?
    @State private var didInitialize: Bool = false

    private var candidateOwners: [String] {
        var list: [String] = []
        let viewer = sessionStore.activeLogin
        if !viewer.isEmpty && repository.ownerLogin.caseInsensitiveCompare(viewer) != .orderedSame {
            list.append(viewer)
        }
        for org in organizations {
            if !list.contains(where: { $0.caseInsensitiveCompare(org.login) == .orderedSame }) {
                list.append(org.login)
            }
        }
        if list.isEmpty && !viewer.isEmpty {
            list.append(viewer)
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header Context Card (`label.status.forking` + `label.creating.fork.personal.account`)
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(PrimerPalette.canvasCard)
                                .frame(width: 40, height: 40)
                            OcticonView(name: "repo-forked", size: 18)
                                .foregroundStyle(PrimerPalette.fgAccent)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Forking \(repository.fullName)")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Text(
                                selectedOwner.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame || selectedOwner.isEmpty
                                    ? "You are creating a fork in your personal account."
                                    : "You are creating a fork in \(selectedOwner)."
                            )
                            .font(.system(size: 13.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Owner & Repository Name Card (`photo_14_22-33-50.jpg` dark card style)
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(spacing: 0) {
                            HStack {
                                Text("Owner")
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                if candidateOwners.count > 1 {
                                    Menu {
                                        ForEach(candidateOwners, id: \.self) { candidate in
                                            Button {
                                                selectedOwner = candidate
                                            } label: {
                                                if selectedOwner == candidate {
                                                    Label(candidate, systemImage: "checkmark")
                                                } else {
                                                    Text(candidate)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(selectedOwner.isEmpty ? sessionStore.activeLogin : selectedOwner)
                                                .font(.system(size: 17))
                                                .foregroundStyle(PrimerPalette.fgAccent)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(PrimerPalette.fgAccent)
                                        }
                                    }
                                } else {
                                    Text(selectedOwner.isEmpty ? sessionStore.activeLogin : selectedOwner)
                                        .font(.system(size: 17))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)

                            Divider().background(PrimerPalette.hairline).padding(.leading, 16)

                            HStack {
                                Text("Repository name")
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer(minLength: 12)
                                TextField(repository.name, text: $customRepoName)
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .multilineTextAlignment(.trailing)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)
                        }
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Text("By default, forks are named the same as their upstream repository. You can customize the name to distinguish it further.")
                            .font(.system(size: 13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .padding(.horizontal, 6)
                    }

                    // Default branch toggle (`label.fork.toggle.description`)
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: $defaultBranchOnly) {
                            Text("Copy the \(repository.defaultBranch) branch only")
                                .font(.system(size: 16.5))
                                .foregroundStyle(PrimerPalette.fgDefault)
                        }
                        .tint(PrimerPalette.fgAccent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Text("Contribute back to \(repository.fullName) by adding your own branch.")
                            .font(.system(size: 13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .padding(.horizontal, 6)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                            .padding(.horizontal, 6)
                    }
                }
                .padding(16)
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("New Fork")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await createFork() }
                    } label: {
                        if isCreating {
                            ProgressView()
                        } else {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .disabled(isCreating || customRepoName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Create Fork")
                }
            }
            .onAppear {
                guard !didInitialize else { return }
                didInitialize = true
                customRepoName = repository.name
                selectedOwner = sessionStore.activeLogin
            }
            .task {
                if !sessionStore.activeLogin.isEmpty {
                    organizations = (try? await GitHubAPIClient.shared.fetchUserOrganizations(login: sessionStore.activeLogin)) ?? []
                    if repository.ownerLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame,
                       let firstOrg = organizations.first {
                        selectedOwner = firstOrg.login
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func createFork() async {
        isCreating = true
        errorMessage = nil
        let targetOrg: String? = (selectedOwner.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame || selectedOwner.isEmpty)
            ? nil
            : selectedOwner
        let trimmedName = customRepoName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let created = try await GitHubAPIClient.shared.forkRepository(
                owner: repository.ownerLogin,
                name: repository.name,
                organization: targetOrg,
                customName: trimmedName == repository.name ? nil : trimmedName,
                defaultBranchOnly: defaultBranchOnly
            )
            HapticFeedback.success()
            onCreated(created)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isCreating = false
    }
}
