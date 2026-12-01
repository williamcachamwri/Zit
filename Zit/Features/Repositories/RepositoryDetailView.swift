import SwiftUI

struct RepositoryDetailView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let name: String
    @Binding var navigationPath: NavigationPath

    @State private var repository: GitHubRepository?
    @State private var readmeMarkdown: String?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && repository == nil {
                ProgressView()
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
            } else if let repo = repository {
                VStack(alignment: .leading, spacing: 18) {
                    headerSection(repo)

                    actionBar(repo)

                    Divider().background(PrimerPalette.hairline)

                    navigationRows(repo)

                    if let readmeMarkdown, !readmeMarkdown.isEmpty {
                        Divider().background(PrimerPalette.hairline)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                OcticonView(name: "book", size: 15)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("README.md")
                                    .font(ZitTypography.mono(13, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            GitHubMarkdownView(markdown: readmeMarkdown)
                                .padding(14)
                                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(.horizontal, 16)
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
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if let url = URL(string: "https://github.com/\(owner)/\(name)") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .frame(width: 40, height: 40)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                }
            }
        }
        .refreshable {
            await loadRepository()
        }
        .task {
            await loadRepository()
        }
    }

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
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            .buttonStyle(.plain)

            Text(repo.name)
                .font(ZitTypography.display(25))
                .foregroundStyle(PrimerPalette.fgDefault)

            if let desc = repo.description, !desc.isEmpty {
                Text(desc)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
            }

            if let homepage = repo.homepageURL, let link = URL(string: homepage.hasPrefix("http") ? homepage : "https://\(homepage)") {
                Link(destination: link) {
                    HStack(spacing: 6) {
                        OcticonView(name: "link", size: 14)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text(homepage)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgAccent)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 16) {
                Label("\(repo.stargazerCount.formatted()) stars", systemImage: "star")
                Label("\(repo.forkCount.formatted()) forks", systemImage: "tuningfork")
                if let license = repo.licenseName {
                    Label(license, systemImage: "checkmark.seal")
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(PrimerPalette.fgMuted)
        }
        .padding(.horizontal, 16)
    }

    private func actionBar(_ repo: GitHubRepository) -> some View {
        let isFav = sessionStore.favoriteRepoFullNames.contains(repo.fullName)
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    Task { await toggleStar(repo) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: repo.viewerHasStarred ? "star.fill" : "star")
                            .foregroundStyle(repo.viewerHasStarred ? Color(red: 0.94, green: 0.75, blue: 0.20) : PrimerPalette.fgDefault)
                            .contentTransition(.symbolEffect(.replace))
                        Text(repo.viewerHasStarred ? "Starred" : "Star")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(TactilePressStyle())

                Button {
                    sessionStore.toggleFavoriteRepository(repo.fullName)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isFav ? "pin.fill" : "pin")
                            .foregroundStyle(isFav ? PrimerPalette.fgAccent : PrimerPalette.fgDefault)
                        Text(isFav ? "Favorited" : "Favorite")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(TactilePressStyle())
            }
            .padding(.horizontal, 16)
        }
    }

    private func navigationRows(_ repo: GitHubRepository) -> some View {
        VStack(spacing: 0) {
            repoRowButton(
                title: "Issues",
                octicon: "issue-opened",
                bg: Color(red: 0.176, green: 0.643, blue: 0.306),
                trailing: "\(repo.openIssuesCount)"
            ) {
                navigationPath.append(ZitRoute.issues(login: repo.ownerLogin))
            }
            Divider().padding(.leading, 64)

            repoRowButton(
                title: "Pull Requests",
                octicon: "git-pull-request",
                bg: Color(red: 0.184, green: 0.506, blue: 0.969),
                trailing: ""
            ) {
                navigationPath.append(ZitRoute.pullRequests(login: repo.ownerLogin))
            }
            Divider().padding(.leading, 64)

            repoRowButton(
                title: "Browse Code",
                octicon: "file-code",
                bg: Color(red: 0.431, green: 0.463, blue: 0.506),
                trailing: repo.defaultBranch
            ) {
                navigationPath.append(ZitRoute.repoFileTree(owner: owner, name: name, branch: repo.defaultBranch, path: ""))
            }
        }
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func repoRowButton(title: String, octicon: String, bg: Color, trailing: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticFeedback.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                MyWorkIconBadge(octicon: octicon, background: bg, size: 32)
                Text(title)
                    .font(.system(size: 16.5))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(TactilePressStyle(pressedScale: 0.99))
    }

    private func loadRepository() async {
        isLoading = true
        async let repoTask = GitHubAPIClient.shared.fetchRepository(owner: owner, name: name)
        async let readmeTask = GitHubAPIClient.shared.fetchRepoReadme(owner: owner, name: name)
        do {
            self.repository = try await repoTask
            self.readmeMarkdown = await readmeTask
            self.errorMessage = nil
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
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
            sessionStore.lastErrorBanner = error.localizedDescription
            HapticFeedback.error()
        }
    }
}

struct RepoFileTreeBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let branch: String
    let path: String
    @Binding var navigationPath: NavigationPath

    @State private var items: [FileTreeItem] = []
    @State private var isLoading: Bool = true

    var body: some View {
        List(items) { item in
            Button {
                HapticFeedback.tap()
                if item.type == .tree {
                    navigationPath.append(ZitRoute.repoFileTree(owner: owner, name: name, branch: branch, path: item.path))
                } else {
                    navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: branch, path: item.path))
                }
            } label: {
                HStack(spacing: 12) {
                    OcticonView(name: item.type == .tree ? "file-directory-fill" : "file-code", size: 17)
                        .foregroundStyle(item.type == .tree ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                    Text(item.name)
                        .font(.system(size: 15.5, weight: item.type == .tree ? .medium : .regular))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    if let size = item.size, item.type == .blob {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PrimerPalette.canvasPrimary)
        .overlay {
            if isLoading { ProgressView() }
        }
        .navigationTitle(path.isEmpty ? name : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
        }
        .task {
            items = (try? await GitHubAPIClient.shared.fetchRepoContents(owner: owner, name: name, path: path, ref: branch)) ?? []
            isLoading = false
        }
    }
}

struct RepoCodeFileView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let branch: String
    let path: String

    @State private var diffStyledLines: [DiffLineItem] = []
    @State private var rawContent: String = ""
    @State private var isLoading: Bool = true

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Fetching \(path)...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if path.lowercased().hasSuffix(".md") {
                ScrollView {
                    GitHubMarkdownView(markdown: rawContent)
                        .padding(16)
                }
            } else {
                NativeDiffCollectionRepresentable(lines: diffStyledLines)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle((path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                LiquidGlassIconButton(systemImage: "doc.on.doc", accessibilityTitle: "Copy File", size: 38) {
                    UIPasteboard.general.string = rawContent
                    HapticFeedback.selection()
                }
            }
        }
        .task {
            let content = (try? await GitHubAPIClient.shared.fetchRawFile(owner: owner, name: name, path: path, ref: branch)) ?? ""
            self.rawContent = content
            self.diffStyledLines = content.components(separatedBy: "\n").enumerated().map { idx, text in
                DiffLineItem(id: "line-\(idx)", kind: .context, oldLineNumber: idx + 1, newLineNumber: idx + 1, content: text)
            }
            isLoading = false
        }
    }
}

struct OrganizationsAndFollowView: View {
    @Environment(\.dismiss) private var dismiss
    enum Mode {
        case organizations
        case follow(kind: String)
    }

    let login: String
    let mode: Mode
    @Binding var navigationPath: NavigationPath

    @State private var orgs: [GitHubOrganizationSummary] = []
    @State private var users: [GitHubUserSummary] = []
    @State private var isLoading: Bool = true

    var body: some View {
        List {
            switch mode {
            case .organizations:
                if !isLoading && orgs.isEmpty {
                    ContentUnavailableView("No Organizations", systemImage: "building.2", description: Text("@\(login) has no public organization memberships."))
                }
                ForEach(orgs) { org in
                    HStack(spacing: 12) {
                        AsyncImage(url: org.avatarURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                RoundedRectangle(cornerRadius: 8).fill(PrimerPalette.canvasCard)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(org.login)
                                .font(.headline)
                            if let desc = org.description {
                                Text(desc)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            case .follow:
                ForEach(users) { u in
                    Button {
                        navigationPath.append(ZitRoute.profile(login: u.login))
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: u.avatarURL) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Circle().fill(PrimerPalette.canvasCard)
                                }
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(.circle)

                            Text(u.login)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PrimerPalette.canvasPrimary)
        .overlay { if isLoading { ProgressView() } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
        }
        .task {
            switch mode {
            case .organizations:
                orgs = (try? await GitHubAPIClient.shared.fetchUserOrganizations(login: login)) ?? []
            case .follow(let kind):
                users = (try? await GitHubAPIClient.shared.fetchFollowList(login: login, kind: kind)) ?? []
            }
            isLoading = false
        }
    }

    private var title: String {
        switch mode {
        case .organizations: "Organizations"
        case .follow(let kind): kind.capitalized
        }
    }
}
