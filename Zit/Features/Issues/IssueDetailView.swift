import SwiftUI
import UIKit

/// 100% IPA-identical Issue Detail View:
/// - Seamless elevated Header + Description card (`Open` / `Closed` / `Not planned`, GFM `bodyHTML` with inline Issue/PR unfurls, reactions)
/// - `Linked pull requests` (`closedByPullRequestsReferences`)
/// - Full interactive Conversation Timeline (`Load N more items` wavy zig-zag break with cursor pagination, continuous `x = 30pt` timeline rail, full-width edge-to-edge comment cards)
/// - Floating `Comment` + `(ⓘ)` Liquid Glass cluster opening `IssuePRMetadataSheet`!
struct IssueDetailView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let number: Int
    @Binding var navigationPath: NavigationPath

    @State private var issue: GitHubIssueSummary?
    @State private var timeline: [TimelineItem] = []
    @State private var knownReferences: [CrossReferenceTarget] = []
    @State private var isLoading: Bool = true
    @State private var isLoadingEarlierTimeline: Bool = false
    @State private var loadedRawTimelineCount: Int = 1
    @State private var errorMessage: String?
    @State private var composerRequest: ActiveCommentComposerRequest?
    @State private var showInfoSheet: Bool = false

    private var hiddenTimelineItemsCount: Int {
        guard let issue, issue.timelineHasPreviousPage else { return 0 }
        let remaining = issue.totalTimelineCount - loadedRawTimelineCount
        return max(1, remaining)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                if isLoading && issue == nil {
                    ProgressView()
                        .padding(.top, 90)
                        .frame(maxWidth: .infinity)
                } else if let issueData = issue {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            headerSection(issueData)
                            descriptionCard(issueData)
                        }
                        .background(PrimerPalette.canvasElevated)
                        .overlay(alignment: .bottom) {
                            Divider().background(PrimerPalette.hairline)
                        }

                        if !issueData.linkedPullRequests.isEmpty {
                            linkedPullRequestsSection(issueData.linkedPullRequests)
                        }

                        conversationTimelineSection(issueData)
                    }
                    .padding(.bottom, 128)
                } else if let errorMessage {
                    ContentUnavailableView("Issue Unavailable", systemImage: "exclamationmark.circle", description: Text(errorMessage))
                        .padding(.top, 70)
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .refreshable {
                await loadIssue(bypassCache: true)
            }

            if issue != nil {
                FloatingDetailActionsCluster(
                    onComment: {
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: false),
                            initialMarkdown: "",
                            editingTimelineItemID: nil
                        )
                    },
                    onInfo: {
                        showInfoSheet = true
                    }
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
                    Text(verbatim: issue?.title ?? "#\(number)")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Text(verbatim: "\(owner)/\(repo)")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showInfoSheet = true
                    } label: {
                        Label("Issue Info", systemImage: "info.circle")
                    }

                    Button {
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: false),
                            initialMarkdown: "",
                            editingTimelineItemID: nil
                        )
                    } label: {
                        Label("New Comment", systemImage: "bubble.left")
                    }

                    Divider()

                    Button {
                        UIPasteboard.general.string = "https://github.com/\(owner)/\(repo)/issues/\(number)"
                        HapticFeedback.selection()
                    } label: {
                        Label("Copy Link", systemImage: "link")
                    }

                    if let url = URL(string: "https://github.com/\(owner)/\(repo)/issues/\(number)") {
                        ShareLink(item: url) {
                            Label("Share Issue", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Issue Options")
            }
        }
        .sheet(item: $composerRequest) { req in
            NativeCommentComposerSheet(
                owner: owner,
                repo: repo,
                number: number,
                contextTitle: issue?.title,
                mode: req.mode,
                initialMarkdown: req.initialMarkdown,
                onPostedTimelineItem: { newItem in
                    timeline.append(newItem)
                },
                onUpdatedComment: { updatedBody, updatedHTML in
                    if let targetID = req.editingTimelineItemID {
                        updateCommentInTimeline(id: targetID, newMarkdown: updatedBody, newBodyHTML: updatedHTML)
                    }
                }
            )
        }
        .sheet(isPresented: $showInfoSheet) {
            if let issueBinding = Binding($issue) {
                IssuePRMetadataSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    mode: .issue(issueBinding),
                    onSelectTarget: { target in
                        showInfoSheet = false
                        openCrossReferenceTarget(target)
                    },
                    onDidMutate: {
                        Task { await loadIssue(bypassCache: true) }
                    }
                )
            }
        }
        .task(id: "\(owner)/\(repo)#\(number)") {
            await loadIssue(bypassCache: false)
        }
    }

    private func headerSection(_ issueData: GitHubIssueSummary) -> some View {
        let stateKind: IssuePRStatePill.Kind = {
            if issueData.state == "CLOSED" {
                if (issueData.stateReason ?? "").uppercased() == "NOT_PLANNED" {
                    return .issueNotPlanned
                }
                return .issueClosed
            }
            return .issueOpen
        }()

        return VStack(alignment: .leading, spacing: 14) {
            Button {
                navigationPath.append(ZitRoute.repositoryDetail(owner: owner, name: repo))
            } label: {
                HStack(spacing: 8) {
                    AsyncImage(url: issueData.repoOwnerAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 22, height: 22)
                    .clipShape(.circle)

                    HStack(spacing: 4) {
                        Text(verbatim: "\(owner) / ")
                            .foregroundStyle(PrimerPalette.fgMuted)
                        + Text(verbatim: repo)
                            .fontWeight(.semibold)
                            .foregroundStyle(PrimerPalette.fgDefault)
                        + Text(verbatim: " #\(number)")
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .font(.system(size: 15))
                }
            }
            .buttonStyle(.plain)

            Text(issueData.title)
                .font(ZitTypography.title(22))
                .foregroundStyle(PrimerPalette.fgDefault)

            IssuePRStatePill(kind: stateKind)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private func descriptionCard(_ issueData: GitHubIssueSummary) -> some View {
        let reactionsBinding = Binding<[ReactionSummary]>(
            get: { self.issue?.reactions ?? issueData.reactions },
            set: { self.issue?.reactions = $0 }
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    navigationPath.append(ZitRoute.profile(login: issueData.authorLogin))
                } label: {
                    AsyncImage(url: issueData.authorAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(.circle)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(issueData.authorLogin)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("· \(RelativeTimeFormatter.compactString(from: issueData.createdAt))\(issueData.wasEdited ? " · edited" : "")")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    AuthorAssociationPill(association: issueData.authorAssociation)
                }

                Spacer()

                Menu {
                    if !issueData.bodyMarkdown.isEmpty {
                        Button {
                            openQuoteReply(from: issueData.bodyMarkdown)
                        } label: {
                            Label("Quote reply", systemImage: "text.quote")
                        }

                        Button {
                            UIPasteboard.general.string = issueData.bodyMarkdown
                            HapticFeedback.selection()
                        } label: {
                            Label("Copy text", systemImage: "doc.on.doc")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .frame(width: 30, height: 30)
                }
            }

            if issueData.bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (issueData.bodyHTML?.isEmpty ?? true) {
                Text("No description provided.")
                    .italic()
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
            } else {
                GitHubMarkdownView(
                    markdown: issueData.bodyMarkdown,
                    bodyHTML: issueData.bodyHTML,
                    owner: owner,
                    repo: repo,
                    knownReferences: knownReferences,
                    onOpenRoute: { route in
                        navigationPath.append(route)
                    }
                )
            }

            if !issueData.labels.isEmpty {
                FlowLabelLayout(spacing: 6) {
                    ForEach(issueData.labels) { lbl in
                        IssueLabelPill(name: lbl.name, colorHex: lbl.colorHex)
                    }
                }
            }

            NativeReactionBarView(
                subjectNodeID: issueData.nodeID,
                reactions: reactionsBinding
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    // MARK: - Linked Pull Requests (`closedByPullRequestsReferences` — `label.linkedPullRequestsTitle`)

    private func linkedPullRequestsSection(_ targets: [CrossReferenceTarget]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Linked pull requests")
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text("(\(targets.count))")
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 10)

            VStack(spacing: 0) {
                ForEach(Array(targets.enumerated()), id: \.element.id) { idx, target in
                    Button {
                        HapticFeedback.tap()
                        openCrossReferenceTarget(target)
                    } label: {
                        CrossReferenceCardRow(
                            target: target,
                            currentOwner: owner,
                            currentRepo: repo
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                    if idx + 1 < targets.count {
                        Divider().background(PrimerPalette.hairline).padding(.leading, 56)
                    }
                }
            }
            .background(PrimerPalette.canvasElevated)
            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
        }
    }

    private func conversationTimelineSection(_ issueData: GitHubIssueSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !timeline.isEmpty || issueData.timelineHasPreviousPage {
                Text("Activity")
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 10)
            }

            if issueData.timelineHasPreviousPage {
                WavyLoadMoreTimelineBreakView(
                    remainingCount: hiddenTimelineItemsCount,
                    isLoading: isLoadingEarlierTimeline,
                    onTap: {
                        Task { await loadEarlierTimeline() }
                    }
                )
            }

            if !timeline.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(timeline.enumerated()), id: \.element.id) { idx, ev in
                        TimelineEventRowView(
                            item: $timeline[idx],
                            repoOwner: owner,
                            repoName: repo,
                            subjectAuthorLogin: issueData.authorLogin,
                            knownReferences: knownReferences,
                            onNavigate: { route in
                                navigationPath.append(route)
                            },
                            onQuoteReply: { quotedBody in
                                openQuoteReply(from: quotedBody)
                            },
                            onEditComment: { commentDBID, currentMarkdown in
                                composerRequest = ActiveCommentComposerRequest(
                                    mode: .editIssueOrPRComment(commentDatabaseID: commentDBID, isPullRequest: false),
                                    initialMarkdown: currentMarkdown,
                                    editingTimelineItemID: ev.id
                                )
                            },
                            onDeleteComment: { commentDBID in
                                Task { await deleteComment(commentDatabaseID: commentDBID, timelineID: ev.id) }
                            }
                        )
                    }
                }
                .padding(.top, 6)
                .background(alignment: .leading) {
                    Rectangle()
                        .fill(PrimerPalette.hairline)
                        .frame(width: 1.5)
                        .padding(.leading, 29.25)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    private func loadEarlierTimeline() async {
        guard !isLoadingEarlierTimeline,
              let cursor = issue?.timelineStartCursor,
              !cursor.isEmpty else { return }
        isLoadingEarlierTimeline = true
        HapticFeedback.selection()
        do {
            let earlier = try await GitHubAPIClient.shared.fetchEarlierTimelineItems(
                owner: owner,
                name: repo,
                number: number,
                beforeCursor: cursor
            )
            let existingIDs = Set(timeline.map(\.id))
            let deduped = earlier.items.filter { !existingIDs.contains($0.id) }
            timeline.insert(contentsOf: deduped, at: 0)
            loadedRawTimelineCount += max(earlier.rawLoadedCount, deduped.count)
            self.issue?.timelineHasPreviousPage = earlier.hasPreviousPage
            self.issue?.timelineStartCursor = earlier.startCursor
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingEarlierTimeline = false
    }

    private func openQuoteReply(from rawMarkdown: String) {
        let quoted = rawMarkdown
            .components(separatedBy: "\n")
            .map { "> \($0)" }
            .joined(separator: "\n") + "\n\n"
        composerRequest = ActiveCommentComposerRequest(
            mode: .newIssueOrPRComment(isPullRequest: false),
            initialMarkdown: quoted,
            editingTimelineItemID: nil
        )
    }

    private func updateCommentInTimeline(id: String, newMarkdown: String, newBodyHTML: String?) {
        guard let idx = timeline.firstIndex(where: { $0.id == id }) else { return }
        if case .comment(let cID, let dbID, let nodeID, let author, let avatar, let assoc, _, _, let createdAt, _, let reactions, let canUpdate, let canDelete) = timeline[idx].payload {
            timeline[idx] = TimelineItem(
                id: id,
                payload: .comment(
                    id: cID,
                    databaseID: dbID,
                    nodeID: nodeID,
                    author: author,
                    avatarURL: avatar,
                    association: assoc,
                    body: newMarkdown,
                    bodyHTML: newBodyHTML,
                    createdAt: createdAt,
                    wasEdited: true,
                    reactions: reactions,
                    viewerCanUpdate: canUpdate,
                    viewerCanDelete: canDelete
                )
            )
        }
    }

    private func deleteComment(commentDatabaseID: Int, timelineID: String) async {
        do {
            try await GitHubAPIClient.shared.deleteIssueComment(
                owner: owner,
                name: repo,
                commentDatabaseID: commentDatabaseID
            )
            HapticFeedback.commit()
            timeline.removeAll { $0.id == timelineID }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openCrossReferenceTarget(_ target: CrossReferenceTarget) {
        if target.isPullRequest {
            navigationPath.append(ZitRoute.pullRequestDetail(owner: target.repoOwner, repo: target.repoName, number: target.number))
        } else {
            navigationPath.append(ZitRoute.issueDetail(owner: target.repoOwner, repo: target.repoName, number: target.number))
        }
    }

    private func loadIssue(bypassCache: Bool) async {
        isLoading = true
        do {
            let res = try await GitHubAPIClient.shared.fetchIssueDetail(owner: owner, name: repo, number: number, bypassCache: bypassCache)
            self.issue = res.issue
            self.timeline = res.timeline
            self.loadedRawTimelineCount = max(1, res.timeline.count)
            self.errorMessage = nil

            var seedRefs = res.issue.linkedPullRequests
            var allTexts = [res.issue.bodyMarkdown]
            for ev in res.timeline {
                switch ev.payload {
                case .crossReferenced(_, let srcRepo, let srcNum, let srcTitle, let isPR, let st, let isDr, _, _):
                    let p = srcRepo.split(separator: "/").map(String.init)
                    seedRefs.append(
                        CrossReferenceTarget(
                            repoOwner: p.first ?? owner,
                            repoName: p.dropFirst().first ?? repo,
                            number: srcNum,
                            title: srcTitle,
                            isPullRequest: isPR,
                            state: st,
                            stateReason: nil,
                            isDraft: isDr
                        )
                    )
                case .connectedReference(_, let target, _, _):
                    seedRefs.append(target)
                case .comment(_, _, _, _, _, _, let body, _, _, _, _, _, _):
                    allTexts.append(body)
                default:
                    break
                }
            }
            self.knownReferences = seedRefs
            let hydrated = await GitHubAPIClient.shared.hydrateReferencedTargets(
                in: allTexts,
                defaultOwner: owner,
                defaultRepo: repo,
                existing: seedRefs
            )
            self.knownReferences = hydrated
            sessionStore.recordRecentItem(
                RecentActivityItem(
                    id: "\(owner)/\(repo)#\(number)",
                    kind: res.issue.state == "CLOSED" ? .issueClosed : .issueOpen,
                    owner: owner,
                    repo: repo,
                    number: number,
                    title: res.issue.title,
                    subtitle: res.issue.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame ? "You created" : nil,
                    commentCount: res.issue.commentCount,
                    updatedAt: res.issue.updatedAt ?? .now
                )
            )
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
