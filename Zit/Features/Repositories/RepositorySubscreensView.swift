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

                        if !hero.bodyMarkdown.isEmpty {
                            GitHubMarkdownView(
                                markdown: hero.bodyMarkdown,
                                collapsible: !expandHeroNotes,
                                collapsedMaxHeight: 280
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

// MARK: - GitHub Actions Workflow Runs

struct RepoActionsListView: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let name: String

    @State private var runs: [RepositoryWorkflowRun] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && runs.isEmpty {
                ProgressView()
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity)
            } else if runs.isEmpty {
                ContentUnavailableView("No Workflow Runs", systemImage: "bolt.horizontal.circle", description: Text(errorMessage ?? "No GitHub Actions runs recorded for \(owner)/\(name)."))
                    .padding(.top, 60)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(runs.enumerated()), id: \.element.id) { idx, run in
                        HStack(alignment: .top, spacing: 12) {
                            workflowIcon(for: run)
                                .padding(.top, 3)

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text("\(run.name) #\(run.runNumber)")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Spacer()
                                    Text(RelativeTimeFormatter.compactString(from: run.createdAt))
                                        .font(.system(size: 13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                Text(run.displayTitle)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)

                                HStack(spacing: 8) {
                                    BranchRefPill(refText: run.headBranch)
                                    Text("by \(run.actorLogin) · \(run.headSHA)")
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(.rect)
                        .onTapGesture {
                            if let u = run.htmlURL { UIApplication.shared.open(u) }
                        }

                        if idx + 1 < runs.count {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 46)
                        }
                    }
                }
                .padding(.bottom, 100)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Actions")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .refreshable {
            await loadRuns(bypassCache: true)
        }
        .task {
            await loadRuns(bypassCache: false)
        }
    }

    @ViewBuilder
    private func workflowIcon(for run: RepositoryWorkflowRun) -> some View {
        let conc = (run.conclusion ?? "").lowercased()
        if run.status.lowercased() != "completed" {
            OcticonView(name: "dot-fill", size: 18)
                .foregroundStyle(PrimerPalette.fgAttention)
        } else if conc == "success" {
            OcticonView(name: "check-circle-fill", size: 18)
                .foregroundStyle(PrimerPalette.fgOpen)
        } else if ["failure", "timed_out", "action_required"].contains(conc) {
            OcticonView(name: "x-circle-fill", size: 18)
                .foregroundStyle(PrimerPalette.fgDanger)
        } else {
            OcticonView(name: "skip", size: 18)
                .foregroundStyle(PrimerPalette.fgMuted)
        }
    }

    private func loadRuns(bypassCache: Bool) async {
        isLoading = true
        do {
            runs = try await GitHubAPIClient.shared.fetchRepoWorkflowRuns(owner: owner, name: name, bypassCache: bypassCache)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
