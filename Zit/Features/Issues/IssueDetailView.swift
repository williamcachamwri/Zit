import SwiftUI
import UIKit

/// 100% IPA-identical Issue Detail View:
/// Header + state pill (`Open`, `Closed`, `Not planned`), GFM `bodyHTML` description with inline Issue/PR unfurls,
/// interactive `NativeReactionBarView`, `Linked pull requests` (`closedByPullRequestsReferences`),
/// full interactive Timeline (tappable cross-reference cards, commit references, comment `•••` quote/edit/delete menu),
/// and `NativeCommentComposerSheet` with full Markdown formatting toolbar!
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
    @State private var errorMessage: String?
    @State private var composerRequest: ActiveCommentComposerRequest?
    @State private var showInfoSheet: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                if isLoading && issue == nil {
                    ProgressView()
                        .padding(.top, 90)
                        .frame(maxWidth: .infinity)
                } else if let issueData = issue {
                    VStack(alignment: .leading, spacing: 0) {
                        headerSection(issueData)

                        Divider().background(PrimerPalette.hairline)

                        descriptionCard(issueData)

                        if !issueData.linkedPullRequests.isEmpty {
                            thickSectionDivider
                            linkedPullRequestsSection(issueData.linkedPullRequests)
                        }

                        thickSectionDivider

                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(timeline.enumerated()), id: \.element.id) { idx, ev in
                                TimelineEventRowView(
                                    item: $timeline[idx],
                                    repoOwner: owner,
                                    repoName: repo,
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
                        .padding(16)
                    }
                    .padding(.bottom, 120)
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
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: false),
                            initialMarkdown: "",
                            editingTimelineItemID: nil
                        )
                    } label: {
                        Label("New Comment", systemImage: "bubble.left")
                    }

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
            if let issue {
                MetadataInspectorSheet(
                    title: "Issue #\(String(issue.number))",
                    labels: issue.labels,
                    author: issue.authorLogin,
                    createdAt: issue.createdAt,
                    linkedTargetsTitle: "Linked pull requests",
                    linkedTargets: issue.linkedPullRequests,
                    onSelectTarget: { target in
                        showInfoSheet = false
                        openCrossReferenceTarget(target)
                    }
                )
            }
        }
        .task(id: "\(owner)/\(repo)#\(number)") {
            await loadIssue(bypassCache: false)
        }
    }

    private var thickSectionDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.35))
            .frame(height: 10)
            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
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

                    Text(verbatim: "\(owner) / \(repo) #\(number)")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            .buttonStyle(.plain)

            Text(issueData.title)
                .font(ZitTypography.title(22))
                .foregroundStyle(PrimerPalette.fgDefault)

            IssuePRStatePill(kind: stateKind)
        }
        .padding(16)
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
                        Text("· \(RelativeTimeFormatter.compactString(from: issueData.createdAt))")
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
        .padding(16)
    }

    // MARK: - Linked Pull Requests (`closedByPullRequestsReferences` — `label.linkedPullRequestsTitle`)

    private func linkedPullRequestsSection(_ targets: [CrossReferenceTarget]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                OcticonView(name: "git-pull-request", size: 16)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("Linked pull requests")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text("(\(targets.count))")
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            Divider().background(PrimerPalette.hairline)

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
        if case .comment(let cID, let dbID, let nodeID, let author, let avatar, let assoc, _, _, let createdAt, let reactions, let canUpdate, let canDelete) = timeline[idx].payload {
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
                case .comment(_, _, _, _, _, _, let body, _, _, _, _, _):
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
                    updatedAt: .now
                )
            )
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
