import SwiftUI

// MARK: - Commits List (`photo_8_2026-12-01_01-37-59.jpg`)

struct RepoCommitsListView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let branch: String
    @Binding var navigationPath: NavigationPath

    @State private var commits: [RepositoryCommitSummary] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && commits.isEmpty {
                ProgressView()
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity)
            } else if commits.isEmpty {
                ContentUnavailableView("No Commits", systemImage: "point.3.connected.trianglepath.dotted", description: Text(errorMessage ?? "No commits found on \(branch)."))
                    .padding(.top, 60)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(commits.enumerated()), id: \.element.id) { idx, commit in
                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.repoCommitDetail(owner: owner, name: name, sha: commit.sha))
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(commit.headline)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)

                                    Spacer(minLength: 8)

                                    HStack(spacing: 5) {
                                        if commit.checkState == "SUCCESS" {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(PrimerPalette.fgOpen)
                                        } else if commit.checkState == "FAILURE" {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(PrimerPalette.fgDanger)
                                        } else if commit.checkState == "PENDING" {
                                            Circle()
                                                .fill(PrimerPalette.fgAttention)
                                                .frame(width: 7, height: 7)
                                        }

                                        Text(RelativeTimeFormatter.compactString(from: commit.authoredDate))
                                            .font(.system(size: 14))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }
                                }

                                if let body = commit.body {
                                    Text(body)
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(1)
                                }

                                HStack(spacing: 8) {
                                    AsyncImage(url: commit.authorAvatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasCard)
                                                .overlay(OcticonView(name: "mark-github", size: 12).foregroundStyle(PrimerPalette.fgMuted))
                                        }
                                    }
                                    .frame(width: 20, height: 20)
                                    .clipShape(.circle)

                                    Text(commit.authorLogin)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)

                                    Text("authored")
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                        if idx + 1 < commits.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                        }
                    }
                }
                .padding(.bottom, 100)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Commits")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .refreshable {
            await loadCommits(bypassCache: true)
        }
        .task(id: "\(owner)/\(name)/\(branch)") {
            await loadCommits(bypassCache: false)
        }
    }

    private func loadCommits(bypassCache: Bool) async {
        isLoading = true
        do {
            commits = try await GitHubAPIClient.shared.fetchRepoCommits(owner: owner, name: name, branch: branch, bypassCache: bypassCache)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Commit Detail (`photo_9` Changes & `photo_10` Details)

struct RepoCommitDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let sha: String
    @Binding var navigationPath: NavigationPath

    enum TabMode: String, CaseIterable {
        case changes = "Changes"
        case details = "Details"
    }

    @State private var selectedMode: TabMode = .changes
    @State private var detail: RepositoryCommitDetail?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollViewReader { proxy in
                ScrollView {
                    if isLoading && detail == nil {
                        ProgressView()
                            .padding(.top, 90)
                            .frame(maxWidth: .infinity)
                    } else if let detail {
                        if selectedMode == .changes {
                            changesTabContent(detail)
                        } else {
                            detailsTabContent(detail)
                        }
                    } else if let errorMessage {
                        ContentUnavailableView("Commit Unavailable", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                            .padding(.top, 60)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if selectedMode == .changes, let files = detail?.files, files.count > 1 {
                        Menu {
                            ForEach(files) { file in
                                Button(file.filename) {
                                    withAnimation(FluidMotion.standard) {
                                        proxy.scrollTo(file.id, anchor: .top)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 7) {
                                OcticonView(name: "file-symlink-file", size: 15)
                                Text("Jump to file")
                                    .font(.system(size: 14.5, weight: .semibold))
                            }
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .padding(.trailing, 16)
                        .padding(.bottom, 18)
                    }
                }
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $selectedMode) {
                    ForEach(TabMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let webURL = URL(string: "https://github.com/\(owner)/\(name)/commit/\(sha)") {
                    ShareLink(item: webURL) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
        .refreshable {
            await loadCommit(bypassCache: true)
        }
        .task(id: sha) {
            await loadCommit(bypassCache: false)
        }
    }

    private func changesTabContent(_ d: RepositoryCommitDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    AsyncImage(url: d.summary.authorAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .clipShape(.circle)

                    Text(d.summary.authorLogin)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("authored")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Spacer()
                    Text(RelativeTimeFormatter.compactString(from: d.summary.authoredDate))
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text(d.summary.headline)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)

                if let body = d.summary.body {
                    Text(body)
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            .padding(16)

            Divider().background(PrimerPalette.hairline)

            VStack(alignment: .leading, spacing: 4) {
                Text("\(d.changedFilesCount) \(d.changedFilesCount == 1 ? "file" : "files") changed")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                HStack(spacing: 4) {
                    Text("\(d.additions) additions")
                        .foregroundStyle(PrimerPalette.fgOpen)
                    Text("and")
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text("\(d.deletions) deletions")
                        .foregroundStyle(PrimerPalette.fgDanger)
                }
                .font(.system(size: 14.5))
            }
            .padding(16)

            Divider().background(PrimerPalette.hairline)

            ForEach(d.files) { file in
                let lang = ProgrammingLanguageDescriptor.resolve(languageOrPath: file.filename)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        ProgrammingLanguageIconView(descriptor: lang, size: 18)
                        Text(file.filename)
                            .font(ZitTypography.mono(13, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .lineLimit(1)
                        Spacer()
                        Text("+\(file.additions)")
                            .font(ZitTypography.mono(12))
                            .foregroundStyle(PrimerPalette.fgOpen)
                        Text("-\(file.deletions)")
                            .font(ZitTypography.mono(12))
                            .foregroundStyle(PrimerPalette.fgDanger)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(PrimerPalette.canvasElevated)

                    Divider().background(PrimerPalette.hairline)

                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(file.patchLines.prefix(220)) { line in
                                commitDiffLineRow(line, language: lang.id)
                            }
                        }
                        .frame(minWidth: 390, alignment: .leading)
                    }

                    Divider().background(PrimerPalette.hairline)
                }
                .id(file.id)
            }
        }
        .padding(.bottom, 110)
    }

    private func commitDiffLineRow(_ line: DiffLineItem, language: String) -> some View {
        let bg: Color = switch line.kind {
        case .hunkHeader: Color(red: 0.12, green: 0.43, blue: 0.92).opacity(0.18)
        case .addition: Color(red: 0.18, green: 0.64, blue: 0.27).opacity(0.20)
        case .deletion: Color(red: 0.85, green: 0.21, blue: 0.20).opacity(0.20)
        case .context: .clear
        }
        let numStr: String = switch line.kind {
        case .hunkHeader: "···"
        case .addition: line.newLineNumber.map(String.init) ?? ""
        case .deletion: line.oldLineNumber.map(String.init) ?? ""
        case .context: line.newLineNumber.map(String.init) ?? ""
        }
        let marker: String = switch line.kind {
        case .hunkHeader: ""
        case .addition: "+"
        case .deletion: "-"
        case .context: " "
        }

        return HStack(spacing: 8) {
            Text(numStr)
                .font(ZitTypography.mono(11.5))
                .foregroundStyle(PrimerPalette.fgSubtle)
                .frame(width: 34, alignment: .trailing)

            Text(marker)
                .font(ZitTypography.mono(12.5, weight: .semibold))
                .foregroundStyle(line.kind == .addition ? PrimerPalette.fgOpen : (line.kind == .deletion ? PrimerPalette.fgDanger : PrimerPalette.fgMuted))
                .frame(width: 12)

            if line.kind == .hunkHeader {
                Text(line.content)
                    .font(ZitTypography.mono(12.5))
                    .foregroundStyle(Color(red: 0.35, green: 0.65, blue: 1.0))
            } else {
                Text(SyntaxHighlighter.highlightAttributedString(line.content.isEmpty ? " " : line.content, language: language))
                    .font(ZitTypography.mono(12.5))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
    }

    private func detailsTabContent(_ d: RepositoryCommitDetail) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Commit")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)

                HStack {
                    Text(d.summary.sha)
                        .font(ZitTypography.mono(15))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = d.summary.sha
                        HapticFeedback.selection()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                    .accessibilityLabel("Copy SHA")
                }
                .padding(16)
                .background(PrimerPalette.canvasElevated)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Contributors")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)

                Button {
                    navigationPath.append(ZitRoute.profile(login: d.summary.authorLogin))
                } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: d.summary.authorAvatarURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(PrimerPalette.canvasCard)
                            }
                        }
                        .frame(width: 34, height: 34)
                        .clipShape(.circle)

                        Text(d.summary.authorLogin)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Spacer()
                        Text("Author")
                            .font(.system(size: 15))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                    .padding(16)
                    .background(PrimerPalette.canvasElevated)
                }
                .buttonStyle(.plain)
            }

            if !d.parentSHAs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Parent")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .padding(.horizontal, 16)

                    ForEach(d.parentSHAs, id: \.self) { parentSHA in
                        Button {
                            navigationPath.append(ZitRoute.repoCommitDetail(owner: owner, name: name, sha: parentSHA))
                        } label: {
                            HStack(spacing: 12) {
                                OcticonView(name: "git-commit", size: 16)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(parentSHA)
                                    .font(ZitTypography.mono(15))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(16)
                            .background(PrimerPalette.canvasElevated)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.vertical, 16)
    }

    private func loadCommit(bypassCache: Bool) async {
        isLoading = true
        do {
            detail = try await GitHubAPIClient.shared.fetchCommitDetail(owner: owner, name: name, sha: sha, bypassCache: bypassCache)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Releases Screen (`photo_11_2026-12-01_01-37-59.jpg`)

struct RepoReleasesView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    @Binding var navigationPath: NavigationPath

    @State private var releases: [RepositoryRelease] = []
    @State private var selectedRelease: RepositoryRelease?
    @State private var expandHeroNotes: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && releases.isEmpty {
                ProgressView()
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity)
            } else if releases.isEmpty {
                ContentUnavailableView("No Releases", systemImage: "tag", description: Text(errorMessage ?? "\(owner)/\(name) has not published any releases yet."))
                    .padding(.top, 60)
            } else {
                let hero = selectedRelease ?? releases[0]
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(hero.name)
                            .font(ZitTypography.display(26))
                            .foregroundStyle(PrimerPalette.fgDefault)

                        if hero.isLatest {
                            Text("Latest release")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgOpen)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(PrimerPalette.bgOpenMuted, in: .capsule)
                                .overlay(Capsule().strokeBorder(PrimerPalette.fgOpen.opacity(0.45), lineWidth: 1))
                        } else if hero.isPrerelease {
                            Text("Pre-release")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgAttention)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(PrimerPalette.bgAttentionMuted, in: .capsule)
                        }

                        HStack(spacing: 8) {
                            AsyncImage(url: hero.authorAvatarURL) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Circle().fill(PrimerPalette.canvasCard)
                                }
                            }
                            .frame(width: 24, height: 24)
                            .clipShape(.circle)

                            Text(hero.authorLogin)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            if let pub = hero.publishedAt {
                                Text("released this \(pub.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.system(size: 15))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }

                        if !hero.bodyMarkdown.isEmpty || !(hero.bodyHTML?.isEmpty ?? true) {
                            GitHubMarkdownView(
                                markdown: hero.bodyMarkdown,
                                bodyHTML: hero.bodyHTML,
                                owner: owner,
                                repo: name,
                                collapsible: !expandHeroNotes,
                                collapsedMaxHeight: 280,
                                collapseButtonLabel: "View Release Details",
                                collapseTrailingChevron: true,
                                onOpenRoute: { route in
                                    navigationPath.append(route)
                                }
                            )
                        }

                        if !hero.assets.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Assets (\(hero.assets.count))")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgMuted)

                                ForEach(hero.assets) { asset in
                                    if let dl = asset.browserDownloadURL {
                                        Link(destination: dl) {
                                            HStack(spacing: 10) {
                                                OcticonView(name: "package", size: 15)
                                                    .foregroundStyle(PrimerPalette.fgAccent)
                                                Text(asset.name)
                                                    .font(.system(size: 14.5, weight: .medium))
                                                    .foregroundStyle(PrimerPalette.fgDefault)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(ByteCountFormatter.string(fromByteCount: Int64(asset.sizeBytes), countStyle: .file))
                                                    .font(.caption)
                                                    .foregroundStyle(PrimerPalette.fgMuted)
                                            }
                                            .padding(12)
                                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        }
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(16)

                    Divider().background(PrimerPalette.hairline)

                    Text("All releases")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(PrimerPalette.canvasElevated.opacity(0.6))

                    Divider().background(PrimerPalette.hairline)

                    ForEach(Array(releases.enumerated()), id: \.element.id) { idx, rel in
                        Button {
                            HapticFeedback.selection()
                            withAnimation(FluidMotion.snappy) {
                                selectedRelease = rel
                                expandHeroNotes = false
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(rel.name)
                                        .font(.system(size: 16.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    HStack(spacing: 4) {
                                        Text(RelativeTimeFormatter.compactString(from: rel.publishedAt))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                        if rel.isLatest {
                                            Text("·")
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                            Text("Latest release")
                                                .foregroundStyle(PrimerPalette.fgOpen)
                                        }
                                    }
                                    .font(.system(size: 14))
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if idx + 1 < releases.count {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                        }
                    }
                }
                .padding(.bottom, 100)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Releases")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let url = (selectedRelease ?? releases.first)?.htmlURL ?? URL(string: "https://github.com/\(owner)/\(name)/releases") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                }
            }
        }
        .refreshable {
            await loadReleases(bypassCache: true)
        }
        .task(id: "\(owner)/\(name)") {
            await loadReleases(bypassCache: false)
        }
    }

    private func loadReleases(bypassCache: Bool) async {
        isLoading = true
        do {
            releases = try await GitHubAPIClient.shared.fetchRepoReleases(owner: owner, name: name, bypassCache: bypassCache)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - 100% IPA `Actions.framework` Suite (`Workflows` Ảnh 8 + `SingleWorkflowRunsView` Ảnh 9 + `WorkflowRunDetailView` + `WorkflowJobStepsAndLogsView` Ảnh 10 + `WorkflowStepLogsView`)

/// Exact `WorkflowsViewController` (`Ảnh 8`):
/// NavBar `<` + `Workflows` + Share `[↑]`, full-width rows with `workflow` Octicon, workflow name (`CI`, `Release`),
/// `Latest: 20 hours ago`, total run count (`25`, `23`) + `>` chevron pushing `SingleWorkflowRunsView` (`Ảnh 9`).
struct RepoActionsListView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    @Binding var navigationPath: NavigationPath

    @State private var workflows: [RepositoryWorkflowDefinition] = []
    @State private var fallbackRuns: [RepositoryWorkflowRun] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && workflows.isEmpty && fallbackRuns.isEmpty {
                ProgressView()
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
            } else if !workflows.isEmpty {
                LazyVStack(spacing: 0) {
                    Divider().background(PrimerPalette.hairline)

                    ForEach(Array(workflows.enumerated()), id: \.element.id) { idx, wf in
                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.repoWorkflowRuns(owner: owner, name: name, workflow: wf))
                        } label: {
                            HStack(spacing: 14) {
                                OcticonView(name: "workflow", size: 19)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(wf.name)
                                        .font(.system(size: 16.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)

                                    Text(workflowSubtitle(wf))
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                if let total = wf.totalRunsCount {
                                    Text(verbatim: "\(total)")
                                        .font(.system(size: 16))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                        if idx + 1 < workflows.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                                .padding(.leading, 54)
                        }
                    }

                    Divider().background(PrimerPalette.hairline)
                }
                .padding(.bottom, 100)
            } else if !fallbackRuns.isEmpty {
                LazyVStack(spacing: 0) {
                    Divider().background(PrimerPalette.hairline)
                    ForEach(Array(fallbackRuns.enumerated()), id: \.element.id) { idx, run in
                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.workflowRunDetail(owner: owner, name: name, run: run))
                        } label: {
                            SingleWorkflowRunRowView(run: run)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                        if idx + 1 < fallbackRuns.count {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 50)
                        }
                    }
                    Divider().background(PrimerPalette.hairline)
                }
                .padding(.bottom, 100)
            } else {
                ContentUnavailableView(
                    "This repository has no workflows",
                    systemImage: "point.3.connected.trianglepath.dotted",
                    description: Text(errorMessage ?? "No GitHub Actions workflows configured in \(owner)/\(name).")
                )
                .padding(.top, 70)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Workflows")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let url = URL(string: "https://github.com/\(owner)/\(name)/actions") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .accessibilityLabel("Share Workflows")
                }
            }
        }
        .refreshable {
            await loadWorkflows(bypassCache: true)
        }
        .task(id: "\(owner)/\(name)") {
            await loadWorkflows(bypassCache: false)
        }
    }

    private func workflowSubtitle(_ wf: RepositoryWorkflowDefinition) -> String {
        if !wf.isEnabled {
            return "Disabled"
        }
        if let latest = wf.latestRunAt {
            return "Latest: \(RelativeTimeFormatter.spelledOutAgoString(from: latest))"
        }
        if wf.totalRunsCount == 0 {
            return "No runs yet"
        }
        return (wf.path as NSString).lastPathComponent
    }

    private func loadWorkflows(bypassCache: Bool) async {
        isLoading = true
        errorMessage = nil
        let fetched = await GitHubAPIClient.shared.fetchRepoWorkflows(owner: owner, name: name, bypassCache: bypassCache)
        workflows = fetched
        if fetched.isEmpty {
            do {
                fallbackRuns = try await GitHubAPIClient.shared.fetchRepoWorkflowRuns(owner: owner, name: name, bypassCache: bypassCache)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
}

/// Exact Single-Workflow Runs screen (`Ảnh 9` — e.g. `CI` on `williamcachamwri/Qipao`):
/// NavBar `<` + workflow name + Share `[↑]`, deep-blue `workflow_dispatch` banner with blue `Run Workflow ⌄` button,
/// and run rows with status icon (red `✕`, green `✓`, gray octagon `!`), 2-line title,
/// `<Workflow> <runNumber> (via commit by <actor>)`, and 3 dark capsule pills (`stopwatch`, `calendar`, `git-branch`).
struct SingleWorkflowRunsView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let workflow: RepositoryWorkflowDefinition
    @Binding var navigationPath: NavigationPath

    @State private var runs: [RepositoryWorkflowRun] = []
    @State private var availableBranches: [String] = []
    @State private var dispatchConfig: (hasDispatch: Bool, inputs: [WorkflowDispatchInputSpec]) = (false, [])
    @State private var viewerCanPush: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var showDispatchSheet: Bool = false
    @State private var statusToast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !workflow.isEnabled {
                    HStack(spacing: 10) {
                        OcticonView(name: "alert", size: 15)
                            .foregroundStyle(PrimerPalette.fgAttention)
                        Text("This workflow was manually disabled.")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgAttention)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(PrimerPalette.bgAttentionMuted)
                    Divider().background(PrimerPalette.hairline)
                } else if dispatchConfig.hasDispatch && viewerCanPush {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("This workflow has a workflow_dispatch event trigger.")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack {
                            Spacer()
                            Button {
                                HapticFeedback.tap()
                                showDispatchSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    Text("Run Workflow")
                                        .font(.system(size: 15.5, weight: .medium))
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(Color(red: 0.267, green: 0.576, blue: 0.973))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Run Workflow")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .background(Color(red: 0.043, green: 0.090, blue: 0.165))

                    Divider().background(PrimerPalette.hairline)
                }

                if let statusToast {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(PrimerPalette.fgOpen)
                        Text(statusToast)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(PrimerPalette.canvasElevated)
                    Divider().background(PrimerPalette.hairline)
                }

                if isLoading && runs.isEmpty {
                    ProgressView()
                        .padding(.top, 80)
                        .frame(maxWidth: .infinity)
                } else if runs.isEmpty {
                    ContentUnavailableView(
                        "No Workflow Runs",
                        systemImage: "bolt.horizontal.circle",
                        description: Text(errorMessage ?? "No runs recorded for \(workflow.name).")
                    )
                    .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(runs.enumerated()), id: \.element.id) { idx, run in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(ZitRoute.workflowRunDetail(owner: owner, name: name, run: run))
                            } label: {
                                SingleWorkflowRunRowView(run: run)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                            if idx + 1 < runs.count {
                                Divider()
                                    .background(PrimerPalette.hairline)
                                    .padding(.leading, 50)
                            }
                        }
                        Divider().background(PrimerPalette.hairline)
                    }
                    .padding(.bottom, 100)
                }
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(workflow.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let url = workflow.htmlURL ?? URL(string: "https://github.com/\(owner)/\(name)/actions") {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .accessibilityLabel("Share \(workflow.name)")
                }
            }
        }
        .sheet(isPresented: $showDispatchSheet) {
            DispatchWorkflowSheet(
                owner: owner,
                name: name,
                workflow: workflow,
                branches: availableBranches.isEmpty ? ["main"] : availableBranches,
                inputs: dispatchConfig.inputs
            ) { _ in
                statusToast = "Workflow run was successfully requested."
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    await loadRuns(bypassCache: true)
                }
            }
        }
        .refreshable {
            await loadRuns(bypassCache: true)
        }
        .task(id: workflow.id) {
            async let runsTask: Void = loadRuns(bypassCache: false)
            async let branchesTask = GitHubAPIClient.shared.fetchRepoBranches(owner: owner, name: name)
            async let repoPermTask = try? GitHubAPIClient.shared.fetchRepository(owner: owner, name: name)
            _ = await runsTask
            let branches = await branchesTask
            let repoInfo = await repoPermTask
            viewerCanPush = repoInfo?.viewerCanPush ?? false
            availableBranches = branches
            if !workflow.path.isEmpty && viewerCanPush {
                let defaultRef = runs.first?.headBranch ?? branches.first ?? "main"
                dispatchConfig = await GitHubAPIClient.shared.inspectWorkflowDispatchConfig(
                    owner: owner,
                    name: name,
                    branch: defaultRef,
                    workflowPath: workflow.path
                )
            }
        }
    }

    private func loadRuns(bypassCache: Bool) async {
        isLoading = true
        do {
            runs = try await GitHubAPIClient.shared.fetchRepoWorkflowRuns(
                owner: owner,
                name: name,
                workflowID: workflow.id,
                bypassCache: bypassCache
            )
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct SingleWorkflowRunRowView: View {
    let run: RepositoryWorkflowRun

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            WorkflowRunStatusBadge(status: run.status, conclusion: run.conclusion, size: 20)

            VStack(alignment: .leading, spacing: 6) {
                Text(run.displayTitle)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                Text(verbatim: "\(run.name) \(run.runNumber) (\(run.triggerSummary))")
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .lineLimit(1)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let dur = run.durationSeconds {
                            workflowMetaCapsule(
                                octicon: "stopwatch",
                                text: RelativeTimeFormatter.durationString(seconds: dur)
                            )
                        }
                        if let created = run.createdAt {
                            workflowMetaCapsule(
                                octicon: "calendar",
                                text: RelativeTimeFormatter.spelledOutAgoString(from: created)
                            )
                        }
                        workflowMetaCapsule(
                            octicon: "git-branch",
                            text: run.headBranch
                        )
                    }
                }
                .scrollDisabled(true)
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .contentShape(.rect)
    }

    private func workflowMetaCapsule(octicon: String, text: String) -> some View {
        HStack(spacing: 6) {
            OcticonView(name: octicon, size: 13)
                .foregroundStyle(PrimerPalette.fgMuted)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PrimerPalette.fgMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(red: 0.059, green: 0.078, blue: 0.106), in: .capsule)
        .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }
}

struct WorkflowRunStatusBadge: View {
    let status: String
    let conclusion: String?
    var size: CGFloat = 20

    var body: some View {
        let st = status.lowercased()
        let conc = (conclusion ?? "").lowercased()

        if st != "completed" {
            ZStack {
                Circle()
                    .strokeBorder(PrimerPalette.fgAttention.opacity(0.45), lineWidth: 2)
                    .frame(width: size, height: size)
                Circle()
                    .fill(PrimerPalette.fgAttention)
                    .frame(width: size * 0.45, height: size * 0.45)
            }
        } else if conc == "success" {
            ZStack {
                Circle()
                    .fill(Color(red: 0.247, green: 0.725, blue: 0.314))
                    .frame(width: size, height: size)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.46, weight: .black))
                    .foregroundStyle(PrimerPalette.canvasPrimary)
            }
        } else if ["failure", "timed_out", "action_required", "startup_failure"].contains(conc) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.973, green: 0.318, blue: 0.286))
                    .frame(width: size, height: size)
                Image(systemName: "xmark")
                    .font(.system(size: size * 0.46, weight: .black))
                    .foregroundStyle(PrimerPalette.canvasPrimary)
            }
        } else if conc == "skipped" {
            OcticonView(name: "skip", size: size)
                .foregroundStyle(PrimerPalette.fgMuted)
        } else {
            // Cancelled / Neutral / Stale -> Exact gray octagon `!` (`octicon-stop`) matching `CI 23` in `Ảnh 9`!
            OcticonView(name: "stop", size: size)
                .foregroundStyle(PrimerPalette.fgMuted)
        }
    }
}

struct DispatchWorkflowSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let workflow: RepositoryWorkflowDefinition
    let branches: [String]
    let inputs: [WorkflowDispatchInputSpec]
    let onDispatched: (String) -> Void

    @State private var selectedBranch: String = "main"
    @State private var stringValues: [String: String] = [:]
    @State private var boolValues: [String: Bool] = [:]
    @State private var isDispatching: Bool = false
    @State private var errorMessage: String?
    @State private var didSeedDefaults: Bool = false

    private var missingRequiredInput: Bool {
        for spec in inputs where spec.required && spec.kind != .boolean {
            let v = (stringValues[spec.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { return true }
        }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Use workflow from") {
                    Picker("Branch", selection: $selectedBranch) {
                        ForEach(branches, id: \.self) { b in
                            Text(b).tag(b)
                        }
                    }
                }

                if !inputs.isEmpty {
                    Section("Workflow inputs") {
                        ForEach(inputs) { spec in
                            VStack(alignment: .leading, spacing: 6) {
                                switch spec.kind {
                                case .boolean:
                                    Toggle(
                                        spec.id,
                                        isOn: Binding(
                                            get: { boolValues[spec.id] ?? false },
                                            set: { boolValues[spec.id] = $0 }
                                        )
                                    )
                                case .choice:
                                    Picker(
                                        spec.id,
                                        selection: Binding(
                                            get: { stringValues[spec.id] ?? (spec.options.first ?? "") },
                                            set: { stringValues[spec.id] = $0 }
                                        )
                                    ) {
                                        ForEach(spec.options, id: \.self) { opt in
                                            Text(opt).tag(opt)
                                        }
                                    }
                                case .string, .number:
                                    HStack {
                                        Text(spec.id)
                                            .font(.subheadline.weight(.medium))
                                        if spec.required {
                                            Text("*")
                                                .foregroundStyle(PrimerPalette.fgDanger)
                                        }
                                    }
                                    TextField(
                                        spec.defaultValue.isEmpty ? "Enter value" : spec.defaultValue,
                                        text: Binding(
                                            get: { stringValues[spec.id] ?? "" },
                                            set: { stringValues[spec.id] = $0 }
                                        )
                                    )
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                }

                                if !spec.description.isEmpty {
                                    Text(spec.description)
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Run \(workflow.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await runNow() }
                    } label: {
                        if isDispatching {
                            ProgressView()
                        } else {
                            Text("Run")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isDispatching || missingRequiredInput)
                }
            }
            .onAppear {
                guard !didSeedDefaults else { return }
                didSeedDefaults = true
                if let first = branches.first {
                    selectedBranch = first
                }
                for spec in inputs {
                    switch spec.kind {
                    case .boolean:
                        boolValues[spec.id] = (spec.defaultValue.lowercased() == "true")
                    case .choice:
                        stringValues[spec.id] = spec.defaultValue.isEmpty ? (spec.options.first ?? "") : spec.defaultValue
                    case .string, .number:
                        stringValues[spec.id] = spec.defaultValue
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func runNow() async {
        isDispatching = true
        errorMessage = nil
        var payloadInputs: [String: String] = [:]
        for spec in inputs {
            switch spec.kind {
            case .boolean:
                payloadInputs[spec.id] = (boolValues[spec.id] ?? false) ? "true" : "false"
            case .choice, .string, .number:
                if let v = stringValues[spec.id], !v.isEmpty {
                    payloadInputs[spec.id] = v
                }
            }
        }

        do {
            try await GitHubAPIClient.shared.dispatchWorkflow(
                owner: owner,
                name: name,
                workflowID: workflow.id,
                ref: selectedBranch,
                inputs: payloadInputs
            )
            HapticFeedback.success()
            onDispatched(selectedBranch)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isDispatching = false
    }
}

// MARK: - `WorkflowSummaryViewController` (`WorkflowRunDetailView` — `Actions.framework` parity!)

struct WorkflowRunDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    @State var run: RepositoryWorkflowRun
    @Binding var navigationPath: NavigationPath

    @State private var jobs: [WorkflowJobItem] = []
    @State private var artifactsCount: Int = 0
    @State private var viewerCanPush: Bool = false
    @State private var showFailedJobsOnly: Bool = false
    @State private var showCancelConfirmation: Bool = false
    @State private var isLoadingJobs: Bool = true
    @State private var isMutatingRun: Bool = false
    @State private var bannerMessage: String?

    private var failedJobs: [WorkflowJobItem] {
        jobs.filter { ["failure", "timed_out", "startup_failure", "action_required"].contains(($0.conclusion ?? "").lowercased()) }
    }

    private var displayedJobs: [WorkflowJobItem] {
        showFailedJobsOnly ? failedJobs : jobs
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Header Block (`workflow.run.number.with.trigger = '%1$@ %2$@ (%3$@)'`)
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            navigationPath.append(ZitRoute.repositoryDetail(owner: owner, name: name))
                        } label: {
                            Text(verbatim: "\(owner) / \(name)")
                                .font(.system(size: 15))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        .buttonStyle(.plain)

                        Text(run.displayTitle)
                            .font(ZitTypography.title(22))
                            .foregroundStyle(PrimerPalette.fgDefault)

                        Text(verbatim: "\(run.name) \(run.runNumber) (\(run.triggerSummary))")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)

                        HStack(spacing: 8) {
                            BranchRefPill(refText: run.headBranch)

                            if let prNum = run.pullRequestNumber {
                                Button {
                                    navigationPath.append(ZitRoute.pullRequestDetail(owner: owner, repo: name, number: prNum))
                                } label: {
                                    HStack(spacing: 4) {
                                        OcticonView(name: "git-pull-request", size: 12)
                                        Text(verbatim: "#\(prNum)")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                    .foregroundStyle(PrimerPalette.fgAccent)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(PrimerPalette.bgAccentMuted, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            if run.runAttempt > 1 {
                                Text(verbatim: "Attempt #\(run.runAttempt)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(PrimerPalette.canvasCard, in: .capsule)
                            }
                        }
                    }
                    .padding(16)

                    if let bannerMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(PrimerPalette.fgAccent)
                            Text(bannerMessage)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(PrimerPalette.bgAccentMuted)
                    }

                    // `WorkflowSummaryViewController` 3-Column Summary Table (`Status` | `Duration` | `Artifacts`)
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Status")
                                .font(.system(size: 13))
                                .foregroundStyle(PrimerPalette.fgMuted)
                            HStack(spacing: 6) {
                                WorkflowRunStatusBadge(status: run.status, conclusion: run.conclusion, size: 16)
                                Text(run.humanStatusTitle)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Rectangle()
                            .fill(PrimerPalette.hairline)
                            .frame(width: 0.8, height: 36)
                            .padding(.horizontal, 10)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Duration")
                                .font(.system(size: 13))
                                .foregroundStyle(PrimerPalette.fgMuted)
                            Text(run.durationSeconds.map(WorkflowJobItem.formatDuration) ?? "—")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Rectangle()
                            .fill(PrimerPalette.hairline)
                            .frame(width: 0.8, height: 36)
                            .padding(.horizontal, 10)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Artifacts")
                                .font(.system(size: 13))
                                .foregroundStyle(PrimerPalette.fgMuted)
                            Text(verbatim: "\(artifactsCount)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                        }
                        .frame(width: 78, alignment: .leading)
                    }
                    .padding(14)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)

                    Rectangle()
                        .fill(Color.black.opacity(0.35))
                        .frame(height: 10)
                        .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
                        .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }

                    // Jobs Section (`label.actions.jobs`, `label.all.jobs.count`, `label.failed.jobs.count`)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Text("Jobs")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            Spacer()

                            if !failedJobs.isEmpty && failedJobs.count < jobs.count {
                                HStack(spacing: 6) {
                                    Button {
                                        HapticFeedback.selection()
                                        showFailedJobsOnly = false
                                    } label: {
                                        Text("All Jobs · \(jobs.count)")
                                            .font(.system(size: 12.5, weight: !showFailedJobsOnly ? .semibold : .regular))
                                            .foregroundStyle(!showFailedJobsOnly ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(!showFailedJobsOnly ? PrimerPalette.canvasCard : Color.clear, in: .capsule)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        HapticFeedback.selection()
                                        showFailedJobsOnly = true
                                    } label: {
                                        Text("Failed Jobs · \(failedJobs.count)")
                                            .font(.system(size: 12.5, weight: showFailedJobsOnly ? .semibold : .regular))
                                            .foregroundStyle(showFailedJobsOnly ? PrimerPalette.fgDanger : PrimerPalette.fgMuted)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(showFailedJobsOnly ? PrimerPalette.bgDangerMuted : Color.clear, in: .capsule)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else if !jobs.isEmpty {
                                Text("All Jobs · \(jobs.count)")
                                    .font(.subheadline)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        Divider().background(PrimerPalette.hairline)

                        if isLoadingJobs && jobs.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .padding(.vertical, 32)
                                Spacer()
                            }
                        } else if displayedJobs.isEmpty {
                            Text("No jobs reported for this workflow run.")
                                .font(.subheadline)
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .padding(16)
                        } else {
                            ForEach(Array(displayedJobs.enumerated()), id: \.element.id) { idx, job in
                                Button {
                                    HapticFeedback.tap()
                                    navigationPath.append(
                                        ZitRoute.workflowJobLogs(
                                            owner: owner,
                                            name: name,
                                            runTitle: run.name,
                                            job: job
                                        )
                                    )
                                } label: {
                                    jobRow(job)
                                }
                                .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                                if idx + 1 < displayedJobs.count {
                                    Divider().background(PrimerPalette.hairline).padding(.leading, 50)
                                }
                            }
                        }
                    }
                    .background(PrimerPalette.canvasElevated)

                    Rectangle()
                        .fill(Color.black.opacity(0.35))
                        .frame(height: 10)
                        .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
                        .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }

                    // Commit & Workflow File Section (`WorkflowSummaryViewController` bottom section)
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            let full = run.fullHeadSHA ?? ""
                            navigationPath.append(
                                ZitRoute.repoCommitDetail(
                                    owner: owner,
                                    name: name,
                                    sha: full.isEmpty ? run.headSHA : full
                                )
                            )
                        } label: {
                            HStack(spacing: 12) {
                                AsyncImage(url: run.actorAvatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 28, height: 28)
                                .clipShape(.circle)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(run.displayTitle)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                    Text(verbatim: "Commit \(run.headSHA) by \(run.actorLogin)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if let wfPath = run.workflowPath, !wfPath.isEmpty {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 56)
                            Button {
                                navigationPath.append(
                                    ZitRoute.repoCodeFile(owner: owner, name: name, branch: run.headBranch, path: wfPath)
                                )
                            } label: {
                                HStack(spacing: 12) {
                                    OcticonView(name: "file-code", size: 17)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .frame(width: 28)
                                    Text("View workflow file")
                                        .font(.system(size: 15.5))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Spacer()
                                    Text((wfPath as NSString).lastPathComponent)
                                        .font(ZitTypography.mono(13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(PrimerPalette.fgSubtle)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(PrimerPalette.canvasElevated)
                }
                .padding(.bottom, 110)
            }

            if run.status.lowercased() == "completed" && viewerCanPush {
                Menu {
                    Button {
                        Task { await rerunJobs(failedOnly: false) }
                    } label: {
                        Label("Re-run all jobs", systemImage: "arrow.clockwise")
                    }

                    if ["failure", "timed_out", "cancelled"].contains((run.conclusion ?? "").lowercased()) {
                        Button {
                            Task { await rerunJobs(failedOnly: true) }
                        } label: {
                            Label("Re-run failed jobs", systemImage: "exclamationmark.arrow.circlepath")
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Re-run")
                            .font(.system(size: 15.5, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.trailing, 16)
                .padding(.bottom, 16)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(verbatim: "\(run.name) \(run.runNumber)")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Text(verbatim: "\(owner)/\(name)")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if viewerCanPush {
                        if run.status.lowercased() != "completed" {
                            Button(role: .destructive) {
                                showCancelConfirmation = true
                            } label: {
                                Label("Cancel workflow", systemImage: "stop.circle")
                            }
                        } else {
                            Button {
                                Task { await rerunJobs(failedOnly: false) }
                            } label: {
                                Label("Re-run all jobs", systemImage: "arrow.clockwise")
                            }

                            if ["failure", "timed_out", "cancelled"].contains((run.conclusion ?? "").lowercased()) {
                                Button {
                                    Task { await rerunJobs(failedOnly: true) }
                                } label: {
                                    Label("Re-run failed jobs", systemImage: "exclamationmark.arrow.circlepath")
                                }
                            }
                        }
                    }

                    if let wfPath = run.workflowPath, !wfPath.isEmpty {
                        Button {
                            navigationPath.append(ZitRoute.repoCodeFile(owner: owner, name: name, branch: run.headBranch, path: wfPath))
                        } label: {
                            Label("View workflow file", systemImage: "doc.text")
                        }
                    }

                    if let url = run.htmlURL {
                        Divider()
                        ShareLink(item: url) {
                            Label("Share Workflow Run", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    if isMutatingRun {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .accessibilityLabel("Workflow Run Actions")
            }
        }
        .confirmationDialog(
            "Are you sure you want to cancel this workflow?",
            isPresented: $showCancelConfirmation,
            titleVisibility: .visible
        ) {
            Button("Cancel workflow", role: .destructive) {
                Task { await cancelRun() }
            }
            Button("Keep Running", role: .cancel) {}
        }
        .refreshable {
            await loadJobs()
        }
        .task(id: run.id) {
            await loadJobs()
        }
    }

    private func jobRow(_ job: WorkflowJobItem) -> some View {
        let failedStep = job.steps.first { ["failure", "timed_out"].contains(($0.conclusion ?? "").lowercased()) }

        return HStack(spacing: 14) {
            WorkflowRunStatusBadge(status: job.status, conclusion: job.conclusion, size: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(job.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .multilineTextAlignment(.leading)

                Text(job.humanSubtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(failedStep != nil ? PrimerPalette.fgDanger : PrimerPalette.fgMuted)

                if let failedStep {
                    Text("Failed step: \(failedStep.name)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PrimerPalette.fgSubtle)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }

    private var numericRunID: Int {
        run.databaseID ?? Int(run.id) ?? 0
    }

    private func loadJobs() async {
        isLoadingJobs = true
        async let jobsTask = (try? GitHubAPIClient.shared.fetchWorkflowRunJobs(owner: owner, name: name, runID: numericRunID, bypassCache: true)) ?? []
        async let artifactsTask = GitHubAPIClient.shared.fetchWorkflowRunArtifactsCount(owner: owner, name: name, runID: numericRunID)
        async let repoPermTask = try? GitHubAPIClient.shared.fetchRepository(owner: owner, name: name)
        jobs = await jobsTask
        artifactsCount = await artifactsTask
        viewerCanPush = (await repoPermTask)?.viewerCanPush ?? false
        isLoadingJobs = false
    }

    private func rerunJobs(failedOnly: Bool) async {
        isMutatingRun = true
        do {
            try await GitHubAPIClient.shared.rerunWorkflowRun(
                owner: owner,
                name: name,
                runID: numericRunID,
                failedJobsOnly: failedOnly
            )
            HapticFeedback.success()
            bannerMessage = failedOnly ? "Requested re-run of failed jobs." : "Requested re-run of all jobs."
            await loadJobs()
        } catch {
            bannerMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isMutatingRun = false
    }

    private func cancelRun() async {
        isMutatingRun = true
        do {
            try await GitHubAPIClient.shared.cancelWorkflowRun(owner: owner, name: name, runID: numericRunID)
            HapticFeedback.commit()
            bannerMessage = "Cancellation requested."
            await loadJobs()
        } catch {
            bannerMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isMutatingRun = false
    }
}

// MARK: - `CheckStepsViewController` (`WorkflowJobStepsAndLogsView` — `Ảnh 10` 100% parity!)

struct WorkflowJobStepsAndLogsView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let runTitle: String
    let job: WorkflowJobItem
    @Binding var navigationPath: NavigationPath

    @State private var isRerunning: Bool = false
    @State private var viewerCanPush: Bool = false
    @State private var statusBanner: String?

    init(
        owner: String,
        name: String,
        runTitle: String,
        job: WorkflowJobItem,
        navigationPath: Binding<NavigationPath> = .constant(NavigationPath())
    ) {
        self.owner = owner
        self.name = name
        self.runTitle = runTitle
        self.job = job
        self._navigationPath = navigationPath
    }

    private var principalHeadline: String {
        let cleanRun = runTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanRun.isEmpty || job.name.localizedCaseInsensitiveContains(cleanRun) {
            return job.name
        }
        return "\(cleanRun) / \(job.name)"
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(PrimerPalette.fgAccent)
                            Text(statusBanner)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(PrimerPalette.bgAccentMuted)
                    }

                    Divider().background(PrimerPalette.hairline)

                    if job.steps.isEmpty {
                        VStack(spacing: 14) {
                            ContentUnavailableView(
                                "This check has no steps",
                                systemImage: "terminal",
                                description: Text("Open full job logs to inspect output.")
                            )
                            Button {
                                navigationPath.append(
                                    ZitRoute.workflowStepLogs(
                                        owner: owner,
                                        name: name,
                                        runTitle: principalHeadline,
                                        job: job,
                                        focusedStep: nil
                                    )
                                )
                            } label: {
                                Text("View raw logs")
                                    .fontWeight(.semibold)
                            }
                            .buttonStyle(.glass)
                        }
                        .padding(.top, 50)
                        .frame(maxWidth: .infinity)
                    } else {
                        ForEach(job.steps) { step in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(
                                    ZitRoute.workflowStepLogs(
                                        owner: owner,
                                        name: name,
                                        runTitle: principalHeadline,
                                        job: job,
                                        focusedStep: step
                                    )
                                )
                            } label: {
                                HStack(spacing: 14) {
                                    WorkflowRunStatusBadge(status: step.status, conclusion: step.conclusion, size: 20)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(step.name)
                                            .font(ZitTypography.mono(15.5, weight: .regular))
                                            .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                                            .lineLimit(1)

                                        Text(stepDurationSubtitle(step))
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }

                                    Spacer(minLength: 8)

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgSubtle)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .contentShape(.rect)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                            Divider().background(PrimerPalette.hairline)
                        }
                    }
                }
                .padding(.bottom, 110)
            }

            // Floating bottom-right `[ ↻ Re-run ⌄ ]` Liquid Glass pill (`Ảnh 10`) — gated on repo write access (`isRerunnable`)
            if job.status.lowercased() == "completed" && viewerCanPush {
                Menu {
                    Button {
                        Task { await rerunThisJob() }
                    } label: {
                        Label("Re-run this job", systemImage: "arrow.clockwise")
                    }

                    if job.runID > 0 {
                        Button {
                            Task { await rerunParentRun(failedOnly: false) }
                        } label: {
                            Label("Re-run all jobs", systemImage: "arrow.triangle.2.circlepath")
                        }

                        if ["failure", "timed_out", "cancelled"].contains((job.conclusion ?? "").lowercased()) {
                            Button {
                                Task { await rerunParentRun(failedOnly: true) }
                            } label: {
                                Label("Re-run failed jobs", systemImage: "exclamationmark.arrow.circlepath")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isRerunning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        Text("Re-run")
                            .font(.system(size: 15.5, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.trailing, 16)
                .padding(.bottom, 16)
                .accessibilityLabel("Re-run")
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(principalHeadline)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Text(job.humanSubtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        navigationPath.append(
                            ZitRoute.workflowStepLogs(
                                owner: owner,
                                name: name,
                                runTitle: principalHeadline,
                                job: job,
                                focusedStep: nil
                            )
                        )
                    } label: {
                        Label("View raw logs", systemImage: "terminal")
                    }

                    if viewerCanPush {
                        Button {
                            Task { await rerunThisJob() }
                        } label: {
                            Label("Re-run this job", systemImage: "arrow.clockwise")
                        }
                    }

                    if let url = job.htmlURL {
                        Divider()
                        ShareLink(item: url) {
                            Label("Share Job", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Job Options")
            }
        }
        .task(id: "\(owner)/\(name)") {
            viewerCanPush = (try? await GitHubAPIClient.shared.fetchRepository(owner: owner, name: name))?.viewerCanPush ?? false
        }
    }

    private func stepDurationSubtitle(_ step: WorkflowStepItem) -> String {
        let st = step.status.lowercased()
        if st != "completed" {
            return switch st {
            case "in_progress": "Running..."
            case "queued", "pending": "Pending"
            default: step.status.capitalized
            }
        }
        if (step.conclusion ?? "").lowercased() == "skipped" {
            return "Skipped"
        }
        return RelativeTimeFormatter.durationString(seconds: step.durationSeconds ?? 0)
    }

    private func rerunThisJob() async {
        isRerunning = true
        do {
            try await GitHubAPIClient.shared.rerunSingleWorkflowJob(owner: owner, name: name, jobID: job.id)
            HapticFeedback.success()
            statusBanner = "Restarting Job"
        } catch {
            statusBanner = error.localizedDescription
            HapticFeedback.error()
        }
        isRerunning = false
    }

    private func rerunParentRun(failedOnly: Bool) async {
        guard job.runID > 0 else { return }
        isRerunning = true
        do {
            try await GitHubAPIClient.shared.rerunWorkflowRun(owner: owner, name: name, runID: job.runID, failedJobsOnly: failedOnly)
            HapticFeedback.success()
            statusBanner = "Restarting Workflow"
        } catch {
            statusBanner = error.localizedDescription
            HapticFeedback.error()
        }
        isRerunning = false
    }
}

// MARK: - `Actions.LogsViewController` (`WorkflowStepLogsView` — 100% `Ảnh 6` IPA Parity!)

struct WorkflowStepLogsView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    var runTitle: String = ""
    let job: WorkflowJobItem
    let focusedStep: WorkflowStepItem?

    @State private var rawLogs: String = ""
    @State private var cachedStepLogs: String = ""
    @State private var cachedProcessed: WorkflowLogProcessor.ProcessedLog = .init(lines: [], totalLineCount: 0, isTruncated: false, firstErrorLineID: nil)
    @State private var isLoadingLogs: Bool = true
    @State private var logsError: String?
    @State private var showFindBar: Bool = false
    @State private var logSearchQuery: String = ""
    @State private var showTimestamps: Bool = false
    @State private var wrapLines: Bool = false
    @State private var showLineNumbers: Bool = true
    @State private var showFullJobLogs: Bool = false
    @State private var expandedGroupIDs: Set<Int> = []

    private let logSurfaceColor = Color(red: 0.059, green: 0.078, blue: 0.118) // Exact `#0F141E` sampled from `Ảnh 6`
    private let gutterDividerColor = Color(red: 0.149, green: 0.173, blue: 0.212) // `#262C36`
    private let rowHeight: CGFloat = 26

    private var navSubtitle: String {
        let trimmed = runTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? job.name : trimmed
    }

    private func isLineVisible(_ entry: WorkflowLogLine, parentMap: [Int: Int?], hasQuery: Bool) -> Bool {
        if entry.isEndGroupDirective { return false }
        if hasQuery { return true }
        var curParent = entry.parentGroupID
        while let pid = curParent {
            if !expandedGroupIDs.contains(pid) {
                return false
            }
            curParent = parentMap[pid] ?? nil
        }
        return true
    }

    private func computeVisibleEntries() -> [WorkflowLogLine] {
        let proc = cachedProcessed
        let q = logSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var parentMap: [Int: Int?] = [:]
        for l in proc.lines where l.isGroupHeader {
            if let gid = l.groupID {
                parentMap[gid] = l.parentGroupID
            }
        }
        return proc.lines.filter { entry in
            guard isLineVisible(entry, parentMap: parentMap, hasQuery: !q.isEmpty) else { return false }
            if !q.isEmpty {
                return entry.content.lowercased().contains(q)
            }
            return true
        }
    }

    private func computeGutterWidth(for entries: [WorkflowLogLine]) -> CGFloat {
        let maxNum = entries.last?.lineNumber ?? 12
        let digits = max(2, String(maxNum).count)
        return CGFloat(max(36, digits * 8 + 18))
    }

    var body: some View {
        let entries = computeVisibleEntries()
        let currentGutterWidth = computeGutterWidth(for: entries)

        VStack(spacing: 0) {
            Divider().background(PrimerPalette.hairline)

            if showFindBar {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(PrimerPalette.fgMuted)
                    TextField("Find in File", text: $logSearchQuery)
                        .font(.system(size: 14.5))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !logSearchQuery.isEmpty {
                        Button {
                            logSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    Button("Done") {
                        logSearchQuery = ""
                        showFindBar = false
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgAccent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(logSurfaceColor)
                Divider().background(PrimerPalette.hairline)
            }

            if isLoadingLogs {
                Spacer()
                ProgressView()
                    .tint(.white)
                Spacer()
            } else if let logsError, rawLogs.isEmpty {
                Spacer()
                ContentUnavailableView("Logs Unavailable", systemImage: "terminal", description: Text(logsError))
                Spacer()
            } else if entries.isEmpty {
                Spacer()
                ContentUnavailableView("No Matching Log Lines", systemImage: "magnifyingglass")
                Spacer()
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            if wrapLines {
                                wrappedLogList(entries, gutterWidth: currentGutterWidth)
                            } else {
                                pinnedGutterScrollableLogList(entries, gutterWidth: currentGutterWidth)
                            }
                            Rectangle()
                                .fill(gutterDividerColor.opacity(0.65))
                                .frame(height: 0.6)
                        }
                        .padding(.bottom, 96)
                    }
                    .onAppear {
                        if logSearchQuery.isEmpty, let errID = cachedProcessed.firstErrorLineID {
                            Task {
                                try? await Task.sleep(for: .milliseconds(80))
                                withAnimation(FluidMotion.snappy) {
                                    scrollProxy.scrollTo(errID, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .background(Color.black)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1.5) {
                    Text(focusedStep?.name ?? job.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Text(navSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        withAnimation(FluidMotion.snappy) {
                            showFindBar.toggle()
                            if !showFindBar { logSearchQuery = "" }
                        }
                    } label: {
                        Label("Find in File", systemImage: "magnifyingglass")
                    }

                    Button {
                        showTimestamps.toggle()
                    } label: {
                        Label(showTimestamps ? "Hide Timestamps" : "Show Timestamps", systemImage: "clock")
                    }

                    Button {
                        wrapLines.toggle()
                    } label: {
                        Label("Line Wrapping", systemImage: wrapLines ? "checkmark" : "text.word.spacing")
                    }

                    Button {
                        showLineNumbers.toggle()
                    } label: {
                        Label("Show Line Numbers", systemImage: showLineNumbers ? "checkmark" : "list.number")
                    }

                    if focusedStep != nil {
                        Divider()
                        Button {
                            showFullJobLogs.toggle()
                            Task { await rebuildProcessedLog() }
                        } label: {
                            Label(showFullJobLogs ? "Scope to step" : "View raw logs", systemImage: "doc.plaintext")
                        }
                    }

                    if !rawLogs.isEmpty {
                        Button {
                            UIPasteboard.general.string = cachedStepLogs.isEmpty ? rawLogs : cachedStepLogs
                            HapticFeedback.selection()
                        } label: {
                            Label("Copy All Logs", systemImage: "doc.on.doc")
                        }
                    }

                    if let shareURL = job.htmlURL {
                        Divider()
                        ShareLink(item: shareURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Log Options")
            }
        }
        .task(id: "\(job.id)-\(focusedStep?.number ?? -1)") {
            isLoadingLogs = true
            logsError = nil
            do {
                let fetched = try await GitHubAPIClient.shared.fetchWorkflowJobLogs(owner: owner, name: name, jobID: job.id)
                rawLogs = fetched
                await rebuildProcessedLog()
            } catch {
                logsError = error.localizedDescription
            }
            isLoadingLogs = false
        }
    }

    private func rebuildProcessedLog() async {
        let currentRaw = rawLogs
        let currentStep = focusedStep
        let allSteps = job.steps
        let fullMode = showFullJobLogs

        let result = await Task.detached(priority: .userInitiated) { () -> (String, WorkflowLogProcessor.ProcessedLog, Set<Int>) in
            let scoped: String
            if !fullMode, let step = currentStep, !currentRaw.isEmpty {
                scoped = WorkflowLogProcessor.extractStepSlice(from: currentRaw, step: step, allSteps: allSteps)
            } else {
                scoped = currentRaw
            }
            let proc = WorkflowLogProcessor.process(scoped, limit: 2500, showAll: false)
            var errGroups = Set<Int>()
            for line in proc.lines where line.isError {
                if let pid = line.parentGroupID {
                    errGroups.insert(pid)
                }
            }
            return (scoped, proc, errGroups)
        }.value

        cachedStepLogs = result.0
        cachedProcessed = result.1
        expandedGroupIDs = result.2
    }

    /// Exact `ScrollableLogLineCell` (`Ảnh 6` 100% parity) with `LazyVStack` virtualization so 15,000-line `xcodebuild` logs NEVER hang!
    private func pinnedGutterScrollableLogList(_ entries: [WorkflowLogLine], gutterWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if showLineNumbers {
                LazyVStack(alignment: .trailing, spacing: 0) {
                    ForEach(entries) { entry in
                        Text(verbatim: "\(entry.lineNumber)")
                            .font(ZitTypography.mono(12.5))
                            .foregroundStyle(Color(red: 0.486, green: 0.525, blue: 0.580))
                            .padding(.trailing, 10)
                            .frame(width: gutterWidth, height: rowHeight, alignment: .trailing)
                            .background(entry.isError ? PrimerPalette.bgDangerMuted.opacity(0.45) : logSurfaceColor)
                            .id(entry.id)
                    }
                }
                .frame(width: gutterWidth)

                Rectangle()
                    .fill(gutterDividerColor)
                    .frame(width: 0.6)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in
                        logLineContentRow(entry)
                            .frame(height: rowHeight, alignment: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(entry.isError ? PrimerPalette.bgDangerMuted.opacity(0.45) : logSurfaceColor)
                    }
                }
                .frame(minWidth: 360, alignment: .leading)
            }
            .background(logSurfaceColor)
        }
        .background(logSurfaceColor)
    }

    private func wrappedLogList(_ entries: [WorkflowLogLine], gutterWidth: CGFloat) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { entry in
                HStack(alignment: .top, spacing: 0) {
                    if showLineNumbers {
                        Text(verbatim: "\(entry.lineNumber)")
                            .font(ZitTypography.mono(12.5))
                            .foregroundStyle(Color(red: 0.486, green: 0.525, blue: 0.580))
                            .padding(.trailing, 10)
                            .padding(.vertical, 4)
                            .frame(width: gutterWidth, alignment: .trailing)

                        Rectangle()
                            .fill(gutterDividerColor)
                            .frame(width: 0.6)
                    }

                    logLineContentRow(entry, allowWrap: true)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(entry.isError ? PrimerPalette.bgDangerMuted.opacity(0.45) : logSurfaceColor)
                .id(entry.id)
            }
        }
        .background(logSurfaceColor)
    }

    @ViewBuilder
    private func logLineContentRow(_ entry: WorkflowLogLine, allowWrap: Bool = false) -> some View {
        let fgColor: Color = entry.isError
            ? PrimerPalette.fgDanger
            : (entry.isWarning ? PrimerPalette.fgAttention : Color(red: 0.902, green: 0.929, blue: 0.953))

        if entry.isGroupHeader, let gid = entry.groupID {
            let isExpanded = expandedGroupIDs.contains(gid)
            Button {
                HapticFeedback.selection()
                if isExpanded {
                    expandedGroupIDs.remove(gid)
                } else {
                    expandedGroupIDs.insert(gid)
                }
            } label: {
                HStack(spacing: 8) {
                    if showTimestamps, let ts = entry.timestamp {
                        Text(verbatim: ts)
                            .font(ZitTypography.mono(12))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    Image(systemName: isExpanded ? "arrowtriangle.down.fill" : "arrowtriangle.right.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(fgColor)
                        .frame(width: 10)
                    Text(verbatim: entry.groupTitle ?? entry.content)
                        .font(ZitTypography.mono(13.5))
                        .foregroundStyle(fgColor)
                        .lineLimit(allowWrap ? nil : 1)
                }
                .padding(.horizontal, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 8) {
                if showTimestamps, let ts = entry.timestamp {
                    Text(verbatim: ts)
                        .font(ZitTypography.mono(12))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
                Text(verbatim: entry.content)
                    .font(ZitTypography.mono(13.5))
                    .foregroundStyle(fgColor)
                    .lineLimit(allowWrap ? nil : 1)
            }
            .padding(.horizontal, 12)
        }
    }
}

// MARK: - Stargazers / Watchers / Contributors / Forks (`photo_7_2026-12-01_01-37-59.jpg`)

struct RepoUsersListView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let kind: RepoUserListKind
    @Binding var navigationPath: NavigationPath

    @State private var users: [GitHubUserSummary] = []
    @State private var forks: [GitHubRepository] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && users.isEmpty && forks.isEmpty {
                ProgressView()
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity)
            } else if kind == .forks {
                if forks.isEmpty {
                    ContentUnavailableView("No Forks", systemImage: "tuningfork", description: Text("No public forks yet."))
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(forks.enumerated()), id: \.element.id) { idx, fork in
                            Button {
                                navigationPath.append(ZitRoute.repositoryDetail(owner: fork.ownerLogin, name: fork.name))
                            } label: {
                                HStack(spacing: 14) {
                                    AsyncImage(url: fork.ownerAvatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasCard)
                                        }
                                    }
                                    .frame(width: 42, height: 42)
                                    .clipShape(.circle)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(fork.ownerLogin)
                                            .font(.system(size: 14))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                        Text(fork.name)
                                            .font(.system(size: 16.5, weight: .bold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(PrimerPalette.fgSubtle)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            if idx + 1 < forks.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 72)
                            }
                        }
                    }
                }
            } else {
                if users.isEmpty {
                    ContentUnavailableView("Empty List", systemImage: "person.2", description: Text(errorMessage ?? "No users found."))
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(users.enumerated()), id: \.element.id) { idx, user in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(ZitRoute.profile(login: user.login))
                            } label: {
                                HStack(alignment: .top, spacing: 14) {
                                    AsyncImage(url: user.avatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasCard)
                                        }
                                    }
                                    .frame(width: 46, height: 46)
                                    .clipShape(.circle)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(user.name ?? user.login)
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)

                                        Text(user.login)
                                            .font(.system(size: 15))
                                            .foregroundStyle(PrimerPalette.fgMuted)

                                        if let bio = user.bio, !bio.isEmpty {
                                            Text(bio)
                                                .font(.system(size: 15))
                                                .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                                                .multilineTextAlignment(.leading)
                                                .padding(.top, 2)
                                        }

                                        if let contribs = user.contributionsCount, kind == .contributors {
                                            Text("\(contribs) \(contribs == 1 ? "commit" : "commits")")
                                                .font(.caption)
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            if idx + 1 < users.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 76)
                            }
                        }
                    }
                    .padding(.bottom, 100)
                }
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(kind.navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .refreshable {
            await loadData(bypassCache: true)
        }
        .task {
            await loadData(bypassCache: false)
        }
    }

    private func loadData(bypassCache: Bool) async {
        isLoading = true
        do {
            if kind == .forks {
                forks = try await GitHubAPIClient.shared.fetchRepoForks(owner: owner, name: name, bypassCache: bypassCache)
            } else {
                users = try await GitHubAPIClient.shared.fetchRepoUserList(owner: owner, name: name, kind: kind, bypassCache: bypassCache)
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Rich Followers & Following + Organizations View

/// Upgraded Followers & Following cards:
/// Displays Display Name, `@login`, Follow/Following button, Bio, Repository count, Starred count,
/// Location, Website/Home URL, and Current Local Time — cleanly omitting any optional field the user
/// has not enabled on GitHub!
struct OrganizationsAndFollowView: View {
    @Environment(SessionStore.self) private var sessionStore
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
        ScrollView {
            if isLoading && orgs.isEmpty && users.isEmpty {
                ProgressView()
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity)
            } else {
                switch mode {
                case .organizations:
                    if orgs.isEmpty {
                        ContentUnavailableView("No Organizations", systemImage: "building.2", description: Text("@\(login) has no public organization memberships."))
                            .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(orgs.enumerated()), id: \.element.id) { idx, org in
                                HStack(spacing: 14) {
                                    AsyncImage(url: org.avatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            RoundedRectangle(cornerRadius: 8).fill(PrimerPalette.canvasCard)
                                        }
                                    }
                                    .frame(width: 42, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(org.login)
                                            .font(.system(size: 16.5, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                        if let desc = org.description {
                                            Text(desc)
                                                .font(.system(size: 14))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                                .lineLimit(2)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)

                                if idx + 1 < orgs.count {
                                    Divider().background(PrimerPalette.hairline).padding(.leading, 72)
                                }
                            }
                        }
                    }

                case .follow:
                    if users.isEmpty {
                        ContentUnavailableView("No Users", systemImage: "person.2", description: Text("Nothing to display yet."))
                            .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(users.enumerated()), id: \.element.id) { idx, user in
                                richFollowUserCard(user, index: idx)

                                if idx + 1 < users.count {
                                    Divider()
                                        .background(PrimerPalette.hairline)
                                        .padding(.leading, 76)
                                }
                            }
                        }
                        .padding(.bottom, 100)
                    }
                }
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .refreshable {
            await loadItems(bypassCache: true)
        }
        .task(id: "\(login)-\(title)") {
            await loadItems(bypassCache: false)
        }
    }

    private func richFollowUserCard(_ u: GitHubUserSummary, index: Int) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Button {
                HapticFeedback.tap()
                navigationPath.append(ZitRoute.profile(login: u.login))
            } label: {
                AsyncImage(url: u.avatarURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Circle().fill(PrimerPalette.canvasCard)
                    }
                }
                .frame(width: 46, height: 46)
                .clipShape(.circle)
                .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 8) {
                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(ZitRoute.profile(login: u.login))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(u.name ?? u.login)
                                .font(.system(size: 16.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .lineLimit(1)

                            HStack(spacing: 4) {
                                Text("@\(u.login)")
                                if let pronouns = u.pronouns, !pronouns.isEmpty {
                                    Text("· \(pronouns)")
                                }
                            }
                            .font(.system(size: 14))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if sessionStore.isAuthenticated && !u.isViewer && u.login.caseInsensitiveCompare(sessionStore.activeLogin) != .orderedSame {
                        Button {
                            Task {
                                if let next = try? await GitHubAPIClient.shared.toggleFollowUser(login: u.login, currentlyFollowing: u.viewerIsFollowing) {
                                    HapticFeedback.commit()
                                    if users.indices.contains(index) {
                                        users[index].viewerIsFollowing = next
                                    }
                                }
                            }
                        } label: {
                            Text(u.viewerIsFollowing ? "Following" : "Follow")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                        }
                        .buttonStyle(TactilePressStyle())
                    }
                }

                // Bio — only if user set one
                if let bio = u.bio, !bio.isEmpty {
                    Text(bio)
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }

                // Compact Stats Row: Repositories count & Starred count
                if u.repositoriesCount != nil || u.starredCount != nil {
                    HStack(spacing: 14) {
                        if let reposCount = u.repositoriesCount {
                            HStack(spacing: 5) {
                                OcticonView(name: "repo", size: 13)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("\(reposCount.formatted())")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Text(reposCount == 1 ? "repo" : "repos")
                                    .font(.system(size: 13))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }

                        if let starredCount = u.starredCount {
                            HStack(spacing: 5) {
                                OcticonView(name: "star", size: 13)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("\(starredCount.formatted())")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Text("starred")
                                    .font(.system(size: 13))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                    }
                }

                // Optional Location, Website/Home, and Current Local Time — shown ONLY when enabled by that user!
                let cleanWeb = Self.cleanWebsiteLabel(u.websiteURL)
                let localTime = u.currentLocalTimeText
                if u.location != nil || cleanWeb != nil || localTime != nil {
                    FlowLabelLayout(spacing: 12) {
                        if let loc = u.location {
                            HStack(spacing: 4) {
                                OcticonView(name: "location", size: 13)
                                Text(loc)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        }

                        if let cleanWeb, let rawWeb = u.websiteURL,
                           let linkURL = URL(string: rawWeb.hasPrefix("http") ? rawWeb : "https://\(rawWeb)") {
                            Link(destination: linkURL) {
                                HStack(spacing: 4) {
                                    OcticonView(name: "link", size: 13)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(cleanWeb)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                        .lineLimit(1)
                                }
                            }
                        }

                        if let localTime {
                            HStack(spacing: 4) {
                                OcticonView(name: "clock", size: 13)
                                Text(localTime)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }

    private static func cleanWebsiteLabel(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let stripped = raw
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return stripped.isEmpty ? nil : stripped
    }

    private func loadItems(bypassCache: Bool) async {
        isLoading = true
        switch mode {
        case .organizations:
            orgs = (try? await GitHubAPIClient.shared.fetchUserOrganizations(login: login, bypassCache: bypassCache)) ?? []
        case .follow(let kind):
            users = (try? await GitHubAPIClient.shared.fetchFollowList(login: login, kind: kind, bypassCache: bypassCache)) ?? []
        }
        isLoading = false
    }

    private var title: String {
        switch mode {
        case .organizations: "Organizations"
        case .follow(let kind): kind.capitalized
        }
    }
}

// MARK: - Supporting Repo Sheets (Branch Picker & Add to Star List)

struct RepoBranchPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String
    let currentBranch: String
    let onSelectBranch: (String) -> Void

    @State private var branches: [String] = []
    @State private var searchQuery: String = ""
    @State private var isLoading: Bool = true

    private var visibleBranches: [String] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return branches }
        return branches.filter { $0.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView("Loading branches...")
                        Spacer()
                    }
                    .listRowBackground(PrimerPalette.canvasPrimary)
                } else {
                    ForEach(visibleBranches, id: \.self) { branch in
                        Button {
                            HapticFeedback.selection()
                            onSelectBranch(branch)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                OcticonView(name: "git-branch", size: 16)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(branch)
                                    .font(ZitTypography.mono(15, weight: branch == currentBranch ? .semibold : .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                if branch == currentBranch {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                        }
                        .listRowBackground(PrimerPalette.canvasPrimary)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(PrimerPalette.canvasPrimary)
            .searchable(text: $searchQuery, prompt: "Filter branches")
            .navigationTitle("Change branch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                branches = await GitHubAPIClient.shared.fetchRepoBranches(owner: owner, name: name)
                if !branches.contains(currentBranch) {
                    branches.insert(currentBranch, at: 0)
                }
                isLoading = false
            }
        }
    }
}

struct RepoStarListsSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss
    let repoFullName: String

    @State private var lists: [GitHubUserList] = []
    @State private var selectedIDs: Set<String> = []
    @State private var showCreateSheet: Bool = false
    @State private var isLoading: Bool = true

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView()
                        .listRowBackground(PrimerPalette.canvasPrimary)
                } else if lists.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Text("Create your first list")
                                .font(.headline)
                            Text("Organize starred repositories into curated collections.")
                                .font(.caption)
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .multilineTextAlignment(.center)
                            Button("Create a list") {
                                showCreateSheet = true
                            }
                            .buttonStyle(.glassProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .listRowBackground(PrimerPalette.canvasElevated)
                } else {
                    Section("Your Lists") {
                        ForEach(lists) { list in
                            let chosen = selectedIDs.contains(list.id)
                            Button {
                                HapticFeedback.selection()
                                if chosen { selectedIDs.remove(list.id) } else { selectedIDs.insert(list.id) }
                            } label: {
                                HStack {
                                    Text(list.name)
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Spacer()
                                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(chosen ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                                }
                            }
                            .listRowBackground(PrimerPalette.canvasElevated)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Add to list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("New List") { showCreateSheet = true }
                }
            }
            .sheet(isPresented: $showCreateSheet) {
                CreateUserListSheet { created in
                    lists.insert(created, at: 0)
                    selectedIDs.insert(created.id)
                }
            }
            .task {
                lists = await GitHubAPIClient.shared.fetchUserLists(login: sessionStore.activeLogin)
                isLoading = false
            }
        }
        .presentationDetents([.medium])
    }
}
