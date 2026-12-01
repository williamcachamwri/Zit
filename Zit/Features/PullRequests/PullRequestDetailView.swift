import SwiftUI

/// Exact match to Screenshots #9, #10, #11 (`Pull Request Detail`: header, `Open` pill + monospace branch pills,
/// `Contributor` badge, collapsible GFM Markdown with `↓ Read more` glass pill, `Changes` `+X -Y` opening UIKit Diff Viewer,
/// `Status` Reviews + expandable `Checks` + `Ready to merge` MergeBox, full Conversation Timeline with strikethrough title
/// renames & force-push branch pills, and floating `[ 💬 Comment ]` + `[ ⓘ ]` Liquid Glass cluster).
struct PullRequestDetailView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let number: Int
    @Binding var navigationPath: NavigationPath

    @State private var pr: GitHubPullRequestSummary?
    @State private var checks: [GitHubCheckRun] = []
    @State private var timeline: [TimelineItem] = []
    @State private var diffFiles: [DiffFileItem] = []
    @State private var checksExpanded: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    @State private var showDiffSheet: Bool = false
    @State private var showCommentSheet: Bool = false
    @State private var showInfoSheet: Bool = false
    @State private var isMerging: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                if isLoading && pr == nil {
                    ProgressView()
                        .padding(.top, 90)
                        .frame(maxWidth: .infinity)
                } else if let pr {
                    VStack(alignment: .leading, spacing: 0) {
                        headerBlock(pr)

                        Divider().background(PrimerPalette.hairline)

                        descriptionCard(pr)

                        thickSectionDivider

                        changesSection(pr)

                        thickSectionDivider

                        statusMergeBoxSection(pr)

                        thickSectionDivider

                        conversationTimelineSection
                    }
                    .padding(.bottom, 120)
                } else if let errorMessage {
                    ContentUnavailableView("Pull Request Unavailable", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                        .padding(.top, 70)
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .refreshable {
                await loadDetail(bypassCache: true)
            }

            if pr != nil {
                FloatingDetailActionsCluster(
                    onComment: { showCommentSheet = true },
                    onInfo: { showInfoSheet = true }
                )
                .padding(.trailing, 16)
                .padding(.bottom, 16)
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(pr?.title ?? "#\(number)")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Text("\(owner)/\(repo)")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let url = URL(string: "https://github.com/\(owner)/\(repo)/pull/\(number)") {
                    ShareLink(item: url) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
        .sheet(isPresented: $showDiffSheet) {
            PullRequestDiffBrowserSheet(owner: owner, repo: repo, number: number, files: diffFiles)
        }
        .sheet(isPresented: $showCommentSheet) {
            CommentComposerSheet(owner: owner, repo: repo, number: number) { newItem in
                timeline.append(newItem)
            }
        }
        .sheet(isPresented: $showInfoSheet) {
            if let pr {
                MetadataInspectorSheet(
                    title: "Pull Request #\(pr.number)",
                    labels: pr.labels,
                    author: pr.authorLogin,
                    createdAt: pr.createdAt
                )
            }
        }
        .task {
            await loadDetail(bypassCache: false)
        }
    }

    private var thickSectionDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.35))
            .frame(height: 10)
            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
    }

    private func headerBlock(_ pr: GitHubPullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                navigationPath.append(ZitRoute.repositoryDetail(owner: owner, name: repo))
            } label: {
                HStack(spacing: 8) {
                    AsyncImage(url: pr.repoOwnerAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 22, height: 22)
                    .clipShape(.circle)

                    Text("\(owner) / \(repo) #\(number)")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            .buttonStyle(.plain)

            Text(pr.title)
                .font(ZitTypography.title(22))
                .foregroundStyle(PrimerPalette.fgDefault)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    IssuePRStatePill(
                        kind: pr.isDraft ? .prDraft : (pr.state == "MERGED" ? .prMerged : (pr.state == "CLOSED" ? .prClosed : .prOpen))
                    )
                    BranchRefPill(refText: pr.baseRefName)
                    Image(systemName: "arrow.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    BranchRefPill(refText: pr.headRefName)
                }
            }
        }
        .padding(16)
    }

    private func descriptionCard(_ pr: GitHubPullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AsyncImage(url: pr.authorAvatarURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Circle().fill(PrimerPalette.canvasCard)
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(.circle)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(pr.authorLogin)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("· \(RelativeTimeFormatter.compactString(from: pr.createdAt))")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    AuthorAssociationPill(association: pr.authorAssociation)
                }
                Spacer()
            }

            if pr.bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("No description provided.")
                    .italic()
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
            } else {
                GitHubMarkdownView(markdown: pr.bodyMarkdown, collapsible: true, collapsedMaxHeight: 260)
            }
        }
        .padding(16)
    }

    private func changesSection(_ pr: GitHubPullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Changes")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

            Divider().background(PrimerPalette.hairline)

            Button {
                HapticFeedback.tap()
                showDiffSheet = true
            } label: {
                HStack(spacing: 12) {
                    OcticonView(name: "file-diff", size: 17)
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text("\(pr.changedFiles) \(pr.changedFiles == 1 ? "file" : "files") changed")
                        .font(.system(size: 16))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Text("+\(pr.additions)")
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                        .foregroundStyle(PrimerPalette.fgOpen)
                    Text("-\(pr.deletions)")
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                        .foregroundStyle(PrimerPalette.fgDanger)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(.rect)
            }
            .buttonStyle(TactilePressStyle(pressedScale: 0.99))

            Divider().background(PrimerPalette.hairline).padding(.leading, 45)

            HStack(spacing: 12) {
                OcticonView(name: "git-commit", size: 17)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("\(pr.commitsCount) \(pr.commitsCount == 1 ? "commit" : "commits")")
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
                Text(RelativeTimeFormatter.compactString(from: pr.updatedAt ?? pr.createdAt))
                    .font(.system(size: 15))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    private func statusMergeBoxSection(_ pr: GitHubPullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Status")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

            Divider().background(PrimerPalette.hairline)

            // Reviews Row
            HStack(spacing: 12) {
                OcticonView(name: "person", size: 17)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("Reviews")
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text("· \(pr.reviewDecision?.replacingOccurrences(of: "_", with: " ").capitalized ?? "None requested")")
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().background(PrimerPalette.hairline).padding(.leading, 45)

            // Checks Accordion Row (Screenshot #10)
            Button {
                guard !checks.isEmpty else { return }
                HapticFeedback.selection()
                withAnimation(FluidMotion.standard) {
                    checksExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: pr.checksState == .failing ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(pr.checksState == .failing ? PrimerPalette.fgDanger : PrimerPalette.fgOpen)
                    Text("Checks")
                        .font(.system(size: 16))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    if !checks.isEmpty {
                        Text("(\(checks.count))")
                            .font(.subheadline)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    Spacer()
                    if !checks.isEmpty {
                        Image(systemName: checksExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)

            if checksExpanded {
                VStack(spacing: 8) {
                    ForEach(checks) { run in
                        HStack(spacing: 10) {
                            let failed = ["failure", "cancelled", "timed_out"].contains((run.conclusion ?? "").lowercased())
                            Image(systemName: failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(failed ? PrimerPalette.fgDanger : PrimerPalette.fgOpen)
                                .font(.system(size: 14))
                            Text(run.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .lineLimit(1)
                            Spacer()
                            if let dur = run.durationSeconds {
                                Text("\(dur)s")
                                    .font(ZitTypography.mono(12))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 4)
                    }
                }
                .padding(.bottom, 10)
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 45)

            // Ready to merge row (Screenshot #10)
            HStack(alignment: .top, spacing: 12) {
                let canMerge = pr.viewerCanMerge && sessionStore.isAuthenticated && pr.state == "OPEN"
                Image(systemName: canMerge ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(canMerge ? PrimerPalette.fgOpen : PrimerPalette.fgDanger)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(pr.state == "MERGED" ? "Pull request merged" : "Ready to merge")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    if pr.state == "OPEN" {
                        if canMerge {
                            Button {
                                Task { await performMerge() }
                            } label: {
                                if isMerging {
                                    ProgressView()
                                } else {
                                    Text("Squash and Merge")
                                        .fontWeight(.semibold)
                                }
                            }
                            .buttonStyle(.glassProminent)
                            .tint(PrimerPalette.fgOpen)
                        } else {
                            Text("Only those with write access to this repository can merge pull requests")
                                .font(.system(size: 14.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    private var conversationTimelineSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Conversation")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.top, 16)

            ForEach(timeline) { item in
                TimelineEventRowView(item: item)
            }
        }
        .padding(.horizontal, 16)
    }

    private func loadDetail(bypassCache: Bool) async {
        isLoading = true
        do {
            let bundle = try await GitHubAPIClient.shared.fetchPullRequestDetail(owner: owner, name: repo, number: number, bypassCache: bypassCache)
            self.pr = bundle.pr
            self.checks = bundle.checks
            self.timeline = bundle.timeline
            self.diffFiles = bundle.files
            self.errorMessage = nil
            let kind: RecentActivityItem.Kind = bundle.pr.isDraft
                ? .prDraft
                : (bundle.pr.state == "MERGED" ? .prMerged : (bundle.pr.state == "CLOSED" ? .prClosed : .prOpen))
            sessionStore.recordRecentItem(
                RecentActivityItem(
                    id: "\(owner)/\(repo)#\(number)",
                    kind: kind,
                    owner: owner,
                    repo: repo,
                    number: number,
                    title: bundle.pr.title,
                    subtitle: nil,
                    commentCount: bundle.pr.commentCount,
                    updatedAt: .now
                )
            )
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func performMerge() async {
        isMerging = true
        do {
            try await GitHubAPIClient.shared.mergePullRequest(owner: owner, name: repo, number: number)
            HapticFeedback.success()
            await loadDetail(bypassCache: true)
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isMerging = false
    }
}

/// Shared Timeline Event renderer matching Screenshots #10, #11, #16.
struct TimelineEventRowView: View {
    let item: TimelineItem

    var body: some View {
        switch item.payload {
        case .comment(_, let author, let avatarURL, let association, let body, let createdAt, let reactions):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    AsyncImage(url: avatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 32, height: 32)
                    .clipShape(.circle)

                    Text(author)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("· \(RelativeTimeFormatter.compactString(from: createdAt))")
                        .font(.system(size: 14))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Spacer()
                    AuthorAssociationPill(association: association)
                }

                GitHubMarkdownView(markdown: body)

                if !reactions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(reactions) { r in
                            Text("\(r.displayEmoji) \(r.count)")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(PrimerPalette.canvasCard, in: .capsule)
                        }
                    }
                }
            }
            .padding(14)
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))

        case .renamedTitle(let actor, let prev, let curr, _):
            HStack(alignment: .top, spacing: 12) {
                OcticonView(name: "pencil", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.top, 3)
                Text(Self.renamedTitleAttributedText(actor: actor, previousTitle: prev, currentTitle: curr))
                    .font(.system(size: 14.5))
            }
            .padding(.vertical, 4)

        case .forcePushed(let actor, let branch, let beforeSHA, let afterSHA, _):
            HStack(alignment: .top, spacing: 12) {
                OcticonView(name: "repo-push", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.top, 3)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.actorActionAttributedText(actor: actor, action: " force-pushed the branch"))
                        .font(.system(size: 14.5))

                    BranchRefPill(refText: branch)

                    Text("from \(beforeSHA) to \(afterSHA)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            .padding(.vertical, 4)

        case .commit(_, let message, _, let passedChecks, _):
            HStack(spacing: 12) {
                OcticonView(name: "git-commit", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text(message)
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .lineLimit(1)
                Spacer()
                if passedChecks {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgOpen)
                }
            }
            .padding(.vertical, 4)

        case .labeled(let actor, let label, _):
            HStack(spacing: 10) {
                OcticonView(name: "tag", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text(actor)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text("added the")
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
                IssueLabelPill(name: label.name, colorHex: label.colorHex)
                Text("label")
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.vertical, 3)

        case .crossReferenced(let actor, _, let sourceNumber, let sourceTitle, let isPR, let isOpen, _):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    OcticonView(name: "cross-reference", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text(Self.actorActionAttributedText(actor: actor, action: " referenced this"))
                        .font(.system(size: 14.5))
                }

                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isOpen ? Color(red: 0.176, green: 0.643, blue: 0.306) : Color(red: 0.537, green: 0.341, blue: 0.898))
                            .frame(width: 26, height: 26)
                        OcticonView(name: isPR ? "git-pull-request" : "issue-opened", size: 14)
                            .foregroundStyle(.white)
                    }
                    Text("\(sourceTitle) #\(sourceNumber)")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(12)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.leading, 24)
            }
            .padding(.vertical, 4)

        case .review(let author, _, let state, let body, _):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    OcticonView(name: state == "APPROVED" ? "check" : "eye", size: 15)
                        .foregroundStyle(state == "APPROVED" ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                    Text("\(author) reviewed (\(state.lowercased()))")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
                if !body.isEmpty {
                    GitHubMarkdownView(markdown: body)
                        .padding(.leading, 22)
                }
            }
            .padding(.vertical, 4)

            case .stateChange(let actor, let action, _):
            HStack(spacing: 10) {
                OcticonView(name: action == "merged" ? "git-merge" : "issue-closed", size: 15)
                    .foregroundStyle(action == "merged" ? PrimerPalette.fgDone : PrimerPalette.fgClosed)
                Text("\(actor) \(action) this")
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.vertical, 3)
        }
    }

    private static func actorActionAttributedText(actor: String, action: String) -> AttributedString {
        var result = AttributedString(actor)
        result.inlinePresentationIntent = .stronglyEmphasized
        result.foregroundColor = PrimerPalette.fgDefault

        var suffix = AttributedString(action)
        suffix.foregroundColor = PrimerPalette.fgMuted
        result.append(suffix)
        return result
    }

    private static func renamedTitleAttributedText(actor: String, previousTitle: String, currentTitle: String) -> AttributedString {
        var result = actorActionAttributedText(actor: actor, action: " changed the title ")

        var prev = AttributedString(previousTitle)
        prev.strikethroughStyle = .single
        prev.foregroundColor = PrimerPalette.fgDefault
        result.append(prev)

        result.append(AttributedString(" "))

        var curr = AttributedString(currentTitle)
        curr.inlinePresentationIntent = .stronglyEmphasized
        curr.foregroundColor = PrimerPalette.fgDefault
        result.append(curr)
        return result
    }
}

struct PullRequestDiffBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repo: String
    let number: Int
    let files: [DiffFileItem]

    @State private var selectedFile: DiffFileItem?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(files) { file in
                            let active = (selectedFile ?? files.first)?.id == file.id
                            Button {
                                HapticFeedback.selection()
                                selectedFile = file
                            } label: {
                                HStack(spacing: 6) {
                                    ProgrammingLanguageIconView(languageOrPath: file.filename, size: 16)
                                    Text((file.filename as NSString).lastPathComponent)
                                        .font(ZitTypography.mono(12.5, weight: .semibold))
                                    Text("+\(file.additions) -\(file.deletions)")
                                        .font(ZitTypography.mono(11))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .glassEffect(
                                    active ? .regular.tint(PrimerPalette.bgAccentMuted).interactive() : .regular.interactive(),
                                    in: .capsule
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                Divider().background(PrimerPalette.hairline)

                if let current = selectedFile ?? files.first {
                    let lang = ProgrammingLanguageDescriptor.resolve(languageOrPath: current.filename)
                    NativeDiffCollectionRepresentable(lines: current.patchLines, language: lang.id)
                } else {
                    ContentUnavailableView("No Diff Available", systemImage: "doc.text")
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Files Changed (\(files.count))")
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

struct CommentComposerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repo: String
    let number: Int
    let onPosted: (TimelineItem) -> Void

    @State private var bodyText: String = ""
    @State private var isPosting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Leave a comment (GitHub Markdown)...", text: $bodyText, axis: .vertical)
                    .lineLimit(6...16)
                    .padding(14)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(PrimerPalette.fgDanger)
                }
                Spacer()
            }
            .padding(16)
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("New Comment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        Task {
                            isPosting = true
                            do {
                                let item = try await GitHubAPIClient.shared.postComment(
                                    owner: owner,
                                    name: repo,
                                    number: number,
                                    body: bodyText
                                )
                                onPosted(item)
                                HapticFeedback.success()
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                            isPosting = false
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPosting)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct MetadataInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let labels: [GitHubLabel]
    let author: String
    let createdAt: Date?

    var body: some View {
        NavigationStack {
            List {
                Section("Author") {
                    Text("@\(author)")
                    if let createdAt {
                        Text("Created \(createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                }
                if !labels.isEmpty {
                    Section("Labels") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(labels) { lbl in
                                    IssueLabelPill(name: lbl.name, colorHex: lbl.colorHex)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
