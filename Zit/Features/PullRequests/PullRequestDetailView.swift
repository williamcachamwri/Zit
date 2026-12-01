import SwiftUI
import UIKit

/// Active presentation descriptor for `NativeCommentComposerSheet` (New Comment, Quote Reply, or Edit Comment).
struct ActiveCommentComposerRequest: Identifiable {
    let id = UUID()
    let mode: NativeCommentComposerSheet.ComposerMode
    let initialMarkdown: String
    let editingTimelineItemID: String?
}

/// 100% IPA-identical Pull Request Detail View (`GitHub.app` `PullRequestViewController` + `MergeBox` + `Timeline`):
/// - Seamless elevated Header + Description card (`owner:branch <- fork:branch`, collapsible GFM `bodyHTML` with `↓ Read more`, reactions)
/// - `Linked issues` (`closingIssuesReferences`)
/// - `Changes` (`73 files changed   +42,586 -4,541 >` -> `PullRequestFilesChangedView` + `2 commits   3 days ago >` -> `PullRequestCommitsListView`)
/// - `Status` (`Reviews` with accurate reviewer state icon & expandable list, `Checks` with proportional multi-segment `ChecksSummaryDonutView`, `Ready to merge` MergeBox + Merge method sheet)
/// - `Conversation` (`Load N more items` wavy zig-zag break with cursor pagination, continuous `x = 30pt` timeline rail, `28pt` red `±` / green `✓` `PullRequestReview` headers + full-width edge-to-edge review & comment cards, inline `PullRequestReviewThread` diff cards)
/// - Floating `Comment` + `(ⓘ)` Liquid Glass cluster opening `IssuePRMetadataSheet`!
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
    @State private var knownReferences: [CrossReferenceTarget] = []

    @State private var reviewsExpanded: Bool = false
    @State private var checksExpanded: Bool = false
    @State private var isDescriptionCollapsed: Bool = false
    @State private var isLoading: Bool = true
    @State private var isLoadingEarlierTimeline: Bool = false
    @State private var loadedRawTimelineCount: Int = 1
    @State private var errorMessage: String?

    @State private var composerRequest: ActiveCommentComposerRequest?
    @State private var showInfoSheet: Bool = false
    @State private var showMergeSheet: Bool = false
    @State private var showSubmitReviewSheet: Bool = false
    @State private var showRequestReviewersSheet: Bool = false
    @State private var activeThreadReplyTarget: PullRequestReviewThreadItem?

    private var effectiveChecksRollupState: ChecksStatusRowPill.State? {
        if !checks.isEmpty {
            let anyFailed = checks.contains {
                ["failure", "cancelled", "timed_out", "action_required", "startup_failure"].contains(($0.conclusion ?? "").lowercased())
            }
            if anyFailed { return .failing }
            let anyPending = checks.contains { $0.status.lowercased() != "completed" }
            if anyPending { return .pending }
            return .passing
        }
        return pr?.checksState
    }

    private var hiddenTimelineItemsCount: Int {
        guard let pr, pr.timelineHasPreviousPage else { return 0 }
        let remaining = pr.totalTimelineCount - loadedRawTimelineCount
        return max(1, remaining)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    if isLoading && pr == nil {
                        ProgressView()
                            .padding(.top, 90)
                            .frame(maxWidth: .infinity)
                    } else if let pr {
                        VStack(alignment: .leading, spacing: 0) {
                            // Top elevated header + description surface (`photo_9` exact match)
                            VStack(alignment: .leading, spacing: 0) {
                                headerBlock(pr)
                                descriptionCard(pr)
                            }
                            .background(PrimerPalette.canvasElevated)
                            .overlay(alignment: .bottom) {
                                Divider().background(PrimerPalette.hairline)
                            }

                            if !pr.closingIssues.isEmpty {
                                linkedIssuesSection(pr.closingIssues)
                            }

                            changesSection(pr)
                                .id("changes")

                            statusMergeBoxSection(pr)
                                .id("status")

                            conversationTimelineSection(pr)
                                .id("conversation")
                        }
                        .padding(.bottom, 128)
                    } else if let errorMessage {
                        ContentUnavailableView("Pull Request Unavailable", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                            .padding(.top, 70)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .zitDeepLinkScrollAnchor)) { note in
                    if let anchor = note.object as? String, ["changes", "status", "conversation"].contains(anchor) {
                        withAnimation(FluidMotion.snappy) {
                            scrollProxy.scrollTo(anchor, anchor: .top)
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .zitDeepLinkOpenDetailInfo)) { _ in
                    if pr != nil {
                        showInfoSheet = true
                    }
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .refreshable {
                await loadDetail(bypassCache: true)
            }

            if let pr {
                FloatingDetailActionsCluster(
                    onComment: {
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: true),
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
                .id("pr-actions-\(pr.number)")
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
                    Text(verbatim: pr?.title ?? "#\(number)")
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
                        Label("Pull Request Info", systemImage: "info.circle")
                    }

                    Button {
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: true),
                            initialMarkdown: "",
                            editingTimelineItemID: nil
                        )
                    } label: {
                        Label("New Comment", systemImage: "bubble.left")
                    }

                    if sessionStore.isAuthenticated,
                       let pr,
                       pr.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) != .orderedSame {
                        Button {
                            showSubmitReviewSheet = true
                        } label: {
                            Label("Submit Review…", systemImage: "checkmark.bubble")
                        }
                    }

                    Button {
                        navigationPath.append(ZitRoute.pullRequestFiles(owner: owner, repo: repo, number: number))
                    } label: {
                        Label("View Files Changed", systemImage: "doc.badge.plus")
                    }

                    Divider()

                    Button {
                        UIPasteboard.general.string = "https://github.com/\(owner)/\(repo)/pull/\(number)"
                        HapticFeedback.selection()
                    } label: {
                        Label("Copy Link", systemImage: "link")
                    }

                    if let url = URL(string: "https://github.com/\(owner)/\(repo)/pull/\(number)") {
                        ShareLink(item: url) {
                            Label("Share Pull Request", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Pull Request Options")
            }
        }
        .sheet(item: $composerRequest) { req in
            NativeCommentComposerSheet(
                owner: owner,
                repo: repo,
                number: number,
                contextTitle: pr?.title,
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
            if let prBinding = Binding($pr) {
                IssuePRMetadataSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    mode: .pullRequest(prBinding),
                    onSelectTarget: { target in
                        showInfoSheet = false
                        openCrossReferenceTarget(target)
                    },
                    onDidMutate: {
                        Task { await loadDetail(bypassCache: true) }
                    }
                )
            }
        }
        .sheet(isPresented: $showMergeSheet) {
            if let pr {
                PullRequestMergeSheet(
                    owner: owner,
                    repo: repo,
                    pr: pr,
                    onMerged: {
                        await loadDetail(bypassCache: true)
                    }
                )
            }
        }
        .sheet(isPresented: $showSubmitReviewSheet) {
            if let pr {
                SubmitPullRequestReviewSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    prTitle: pr.title,
                    isViewerAuthor: pr.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame,
                    onSubmitted: {
                        await loadDetail(bypassCache: true)
                    }
                )
            }
        }
        .sheet(isPresented: $showRequestReviewersSheet) {
            if let pr {
                ReviewerPickerSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    prAuthorLogin: pr.authorLogin,
                    existingReviewers: pr.reviewers.map(\.login),
                    onRequested: {
                        await loadDetail(bypassCache: true)
                    }
                )
            }
        }
        .sheet(item: $activeThreadReplyTarget) { thread in
            ReviewThreadReplySheet(
                owner: owner,
                repo: repo,
                pullRequestNodeID: pr?.nodeID ?? "",
                thread: thread,
                onReplied: { appendedComment in
                    appendReplyToThread(threadID: thread.id, comment: appendedComment)
                }
            )
        }
        .task(id: "\(owner)/\(repo)#\(number)") {
            await loadDetail(bypassCache: false)
        }
    }

    // MARK: - Header & Description (`photo_9` exact match)

    private func headerBlock(_ pr: GitHubPullRequestSummary) -> some View {
        let isCrossFork = pr.headOwnerLogin != nil
            && pr.headOwnerLogin?.caseInsensitiveCompare(owner) != .orderedSame
        let displayBaseRef = BranchRefPill.normalizedRefText(
            pr.baseRefName.contains(":")
                ? pr.baseRefName
                : (isCrossFork ? "\(owner):\(pr.baseRefName)" : pr.baseRefName)
        )
        let displayHeadRef = BranchRefPill.normalizedRefText(
            pr.headRefName.contains(":")
                ? pr.headRefName
                : (isCrossFork ? "\(pr.headOwnerLogin ?? owner):\(pr.headRefName)" : pr.headRefName)
        )

        return VStack(alignment: .leading, spacing: 14) {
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
                    .clipShape(
                        pr.repoIsOrganization
                            ? AnyShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            : AnyShape(Circle())
                    )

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

            Text(pr.title)
                .font(ZitTypography.title(22))
                .foregroundStyle(PrimerPalette.fgDefault)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    IssuePRStatePill(
                        kind: pr.isDraft ? .prDraft : (pr.state == "MERGED" ? .prMerged : (pr.state == "CLOSED" ? .prClosed : .prOpen))
                    )
                    BranchRefPill(refText: displayBaseRef)
                    Image(systemName: "arrow.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Button {
                        UIPasteboard.general.string = pr.headRefName
                        HapticFeedback.selection()
                    } label: {
                        BranchRefPill(refText: displayHeadRef)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private func descriptionCard(_ prData: GitHubPullRequestSummary) -> some View {
        let reactionsBinding = Binding<[ReactionSummary]>(
            get: { self.pr?.reactions ?? prData.reactions },
            set: { self.pr?.reactions = $0 }
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    navigationPath.append(ZitRoute.profile(login: prData.authorLogin))
                } label: {
                    AsyncImage(url: prData.authorAvatarURL) { phase in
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
                        Text(prData.authorLogin)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("· \(RelativeTimeFormatter.compactString(from: prData.createdAt))\(prData.wasEdited ? " · edited" : "")")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    AuthorAssociationPill(association: prData.authorAssociation)
                }

                Spacer()

                Menu {
                    if !prData.bodyMarkdown.isEmpty {
                        Button {
                            openQuoteReply(from: prData.bodyMarkdown)
                        } label: {
                            Label("Quote reply", systemImage: "text.quote")
                        }

                        Button {
                            UIPasteboard.general.string = prData.bodyMarkdown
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

            if prData.bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (prData.bodyHTML?.isEmpty ?? true) {
                Text("No description provided.")
                    .italic()
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
            } else {
                GitHubMarkdownView(
                    markdown: prData.bodyMarkdown,
                    bodyHTML: prData.bodyHTML,
                    owner: owner,
                    repo: repo,
                    collapsible: true,
                    collapsedMaxHeight: 280,
                    fadeColor: PrimerPalette.canvasElevated,
                    knownReferences: knownReferences,
                    onCollapsedStateChange: { collapsed in
                        isDescriptionCollapsed = collapsed
                    },
                    onOpenRoute: { route in
                        navigationPath.append(route)
                    }
                )
            }

            if !prData.labels.isEmpty {
                FlowLabelLayout(spacing: 6) {
                    ForEach(prData.labels) { lbl in
                        IssueLabelPill(name: lbl.name, colorHex: lbl.colorHex)
                    }
                }
            }

            if !isDescriptionCollapsed || !prData.reactions.isEmpty {
                NativeReactionBarView(
                    subjectNodeID: prData.nodeID,
                    reactions: reactionsBinding
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    // MARK: - Linked Issues (`closingIssuesReferences` — e.g. `Closes #821`)

    private func linkedIssuesSection(_ targets: [CrossReferenceTarget]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Linked issues")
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

    // MARK: - Changes (`Ảnh 4` & `photo_10` 100% parity)

    private func changesSection(_ pr: GitHubPullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Changes")
                .font(.system(size: 17.5, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 10)

            VStack(spacing: 0) {
                Button {
                    HapticFeedback.tap()
                    navigationPath.append(ZitRoute.pullRequestFiles(owner: owner, repo: repo, number: number))
                } label: {
                    HStack(spacing: 14) {
                        OcticonView(name: "file-diff", size: 18)
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .frame(width: 20)
                        Text("\(pr.changedFiles.formatted(.number)) \(pr.changedFiles == 1 ? "file" : "files") changed")
                            .font(.system(size: 16))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Spacer()
                        HStack(spacing: 6) {
                            Text("+\(pr.additions.formatted(.number))")
                                .font(.system(size: 15.5, weight: .regular))
                                .foregroundStyle(PrimerPalette.fgOpen)
                            Text("-\(pr.deletions.formatted(.number))")
                                .font(.system(size: 15.5, weight: .regular))
                                .foregroundStyle(PrimerPalette.fgDanger)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Divider().background(PrimerPalette.hairline).padding(.leading, 50)

                Button {
                    HapticFeedback.tap()
                    navigationPath.append(ZitRoute.pullRequestCommits(owner: owner, repo: repo, number: number))
                } label: {
                    HStack(spacing: 14) {
                        OcticonView(name: "git-commit", size: 18)
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .frame(width: 20)
                        Text("\(pr.commitsCount.formatted(.number)) \(pr.commitsCount == 1 ? "commit" : "commits")")
                            .font(.system(size: 16))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Spacer()
                        Text(RelativeTimeFormatter.spelledOutAgoString(from: pr.lastCommitAt ?? pr.updatedAt ?? pr.createdAt))
                            .font(.system(size: 15.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .background(PrimerPalette.canvasElevated)
            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
        }
    }

    // MARK: - Status / MergeBox (`Ảnh 4` & `photo_10` 100% parity)

    private func statusMergeBoxSection(_ pr: GitHubPullRequestSummary) -> some View {
        let rollup = effectiveChecksRollupState
        let reviewsSpec = Self.resolveReviewsSummary(pr: pr)
        let canRequestReview = sessionStore.isAuthenticated && pr.state == "OPEN" && pr.viewerCanRequestReview
        let canExpandReviews = !pr.reviewers.isEmpty || canRequestReview
        let checksSubtitle = Self.resolveChecksSubtitle(checks: checks, rollup: rollup)

        return VStack(alignment: .leading, spacing: 0) {
            Text("Status")
                .font(.system(size: 17.5, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 0) {
                // 1. Reviews Accordion Row (`Ảnh 4`: red `✕` + `Reviews` + chevron; `photo_10`: `person` + `Reviews · None requested`)
                Button {
                    guard canExpandReviews else { return }
                    HapticFeedback.selection()
                    withAnimation(FluidMotion.standard) {
                        reviewsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 14) {
                        reviewsSummaryIcon(reviewsSpec.kind)
                            .frame(width: 20, height: 20)

                        HStack(spacing: 5) {
                            Text("Reviews")
                                .font(.system(size: 16))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            if let subtitle = reviewsSpec.subtitle {
                                Text("· \(subtitle)")
                                    .font(.system(size: 15.5))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }

                        Spacer()

                        if canExpandReviews {
                            Image(systemName: reviewsExpanded ? "chevron.down" : "chevron.up")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if reviewsExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(pr.reviewers) { reviewer in
                            HStack(spacing: 10) {
                                AsyncImage(url: reviewer.avatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 24, height: 24)
                                .clipShape(.circle)

                                Text(reviewer.login)
                                    .font(.system(size: 14.5, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgDefault)

                                Spacer()

                                reviewerItemBadge(reviewer.state)
                            }
                            .padding(.leading, 50)
                            .padding(.trailing, 16)
                            .padding(.vertical, 3)
                        }

                        if canRequestReview {
                            Button {
                                showRequestReviewersSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 14))
                                    Text("Request Reviews")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundStyle(PrimerPalette.fgAccent)
                                .padding(.leading, 50)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 10)
                }

                Divider().background(PrimerPalette.hairline).padding(.leading, 50)

                // 2. Checks Accordion Row (`Ảnh 4`: proportional multi-segment donut + `Checks · 1 failed`; `photo_10`: green `✓` + `Checks`)
                Button {
                    guard !checks.isEmpty else { return }
                    HapticFeedback.selection()
                    withAnimation(FluidMotion.standard) {
                        checksExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 14) {
                        ChecksSummaryDonutView(checks: checks, fallbackRollup: rollup)
                            .frame(width: 20, height: 20)

                        HStack(spacing: 5) {
                            Text("Checks")
                                .font(.system(size: 16))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            if let checksSubtitle {
                                Text("· \(checksSubtitle)")
                                    .font(.system(size: 15.5))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }

                        Spacer()

                        if !checks.isEmpty {
                            Image(systemName: checksExpanded ? "chevron.down" : "chevron.up")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if checksExpanded {
                    VStack(spacing: 4) {
                        ForEach(checks) { run in
                            Button {
                                Task { await openCheckRun(run) }
                            } label: {
                                HStack(spacing: 10) {
                                    checkRunStatusIcon(run)
                                        .frame(width: 18)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(run.name)
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                            .lineLimit(1)
                                        if let wf = run.workflowName, !wf.isEmpty {
                                            Text(wf)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer()

                                    if run.isRequired {
                                        Text("Required")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(PrimerPalette.canvasCard, in: .capsule)
                                    }

                                    if let dur = run.durationSeconds {
                                        Text(RelativeTimeFormatter.durationString(seconds: dur))
                                            .font(ZitTypography.mono(12))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }

                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(PrimerPalette.fgSubtle)
                                }
                                .padding(.leading, 50)
                                .padding(.trailing, 16)
                                .padding(.vertical, 7)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 10)
                }

                Divider().background(PrimerPalette.hairline).padding(.leading, 50)

                // 3. MergeBox status row (`Ảnh 4` + `photo_10` + full Merge Options sheet)
                let mergeSpec = Self.resolveMergeBoxStatus(
                    pr: pr,
                    rollup: rollup,
                    isAuthenticated: sessionStore.isAuthenticated
                )
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: mergeSpec.iconName)
                        .font(.system(size: 18.5))
                        .foregroundStyle(mergeSpec.iconColor)
                        .frame(width: 20, height: 20)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(mergeSpec.title)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)

                        if let sub = mergeSpec.subtitle {
                            Text(sub)
                                .font(.system(size: 14.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if mergeSpec.showMergeButton && pr.viewerHasWriteAccess == true {
                            Button {
                                showMergeSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    OcticonView(name: "git-merge", size: 15)
                                    Text(defaultMergeButtonTitle(pr))
                                        .fontWeight(.semibold)
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.bold))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(PrimerPalette.fgOpen)
                            .padding(.top, 6)
                        } else if pr.viewerCanMergeAsAdmin && pr.viewerHasWriteAccess == true && pr.state == "OPEN" && !pr.isDraft {
                            Button {
                                showMergeSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    OcticonView(name: "shield-lock", size: 14)
                                    Text("Merge as administrator")
                                        .font(.system(size: 14.5, weight: .semibold))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.glass)
                            .padding(.top, 6)
                        } else if pr.isDraft
                            && pr.state == "OPEN"
                            && (pr.viewerHasWriteAccess == true || pr.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame),
                            let nodeID = pr.nodeID {
                            Button {
                                Task {
                                    if let updatedDraft = try? await GitHubAPIClient.shared.setPullRequestDraftState(pullRequestNodeID: nodeID, isDraft: false) {
                                        self.pr?.isDraft = updatedDraft
                                        HapticFeedback.success()
                                        await loadDetail(bypassCache: true)
                                    }
                                }
                            } label: {
                                Text("Ready for review")
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(.glass)
                            .padding(.top, 6)
                        }
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(PrimerPalette.canvasElevated)
            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
        }
    }

    private func defaultMergeButtonTitle(_ pr: GitHubPullRequestSummary) -> String {
        if pr.squashMergeAllowed && !pr.mergeCommitAllowed {
            return "Squash and Merge"
        }
        if pr.mergeCommitAllowed {
            return "Merge Pull Request"
        }
        if pr.squashMergeAllowed {
            return "Squash and Merge"
        }
        return "Rebase and Merge"
    }

    enum ReviewsSummaryKind: Equatable {
        case changesRequested
        case approved
        case awaitingReview
        case commented
        case noneRequested
    }

    static func resolveReviewsSummary(pr: GitHubPullRequestSummary) -> (kind: ReviewsSummaryKind, subtitle: String?) {
        let decision = (pr.reviewDecision ?? "").uppercased()
        if decision == "CHANGES_REQUESTED" || pr.reviewers.contains(where: { $0.state == .changesRequested }) {
            return (.changesRequested, nil)
        }
        if decision == "APPROVED" || (!pr.reviewers.isEmpty && pr.reviewers.contains(where: { $0.state == .approved }) && !pr.reviewers.contains(where: { $0.state == .awaitingReview })) {
            return (.approved, nil)
        }
        if decision == "REVIEW_REQUIRED" || pr.reviewers.contains(where: { $0.state == .awaitingReview }) {
            return (.awaitingReview, "Review required")
        }
        if !pr.reviewers.isEmpty {
            return (.commented, nil)
        }
        return (.noneRequested, "None requested")
    }

    static func resolveChecksSubtitle(checks: [GitHubCheckRun], rollup: ChecksStatusRowPill.State?) -> String? {
        if !checks.isEmpty {
            let failedCount = checks.filter {
                ["failure", "cancelled", "timed_out", "action_required", "startup_failure"].contains(($0.conclusion ?? "").lowercased())
            }.count
            let pendingCount = checks.filter { $0.status.lowercased() != "completed" }.count
            if failedCount > 0 {
                return "\(failedCount) failed"
            }
            if pendingCount > 0 {
                return "\(pendingCount) in progress"
            }
            return nil
        }
        switch rollup {
        case .failing:
            return "1 failed"
        case .pending:
            return "Pending"
        case .passing:
            return nil
        case nil:
            return "None"
        }
    }

    @ViewBuilder
    private func reviewsSummaryIcon(_ kind: ReviewsSummaryKind) -> some View {
        switch kind {
        case .changesRequested:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 18.5))
                .foregroundStyle(PrimerPalette.fgDanger)
        case .approved:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18.5))
                .foregroundStyle(PrimerPalette.fgOpen)
        case .awaitingReview:
            Image(systemName: "clock.fill")
                .font(.system(size: 18.5))
                .foregroundStyle(PrimerPalette.fgAttention)
        case .commented:
            OcticonView(name: "eye", size: 17)
                .foregroundStyle(PrimerPalette.fgMuted)
        case .noneRequested:
            OcticonView(name: "person", size: 17)
                .foregroundStyle(PrimerPalette.fgMuted)
        }
    }

    @ViewBuilder
    private func reviewerItemBadge(_ state: PullRequestReviewerItem.State) -> some View {
        switch state {
        case .changesRequested:
            HStack(spacing: 5) {
                Text("Changes requested")
                    .font(.system(size: 12.5))
                    .foregroundStyle(PrimerPalette.fgDanger)
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(PrimerPalette.fgDanger)
            }
        case .approved:
            HStack(spacing: 5) {
                Text("Approved")
                    .font(.system(size: 12.5))
                    .foregroundStyle(PrimerPalette.fgOpen)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(PrimerPalette.fgOpen)
            }
        case .awaitingReview:
            HStack(spacing: 5) {
                Text("Awaiting review")
                    .font(.system(size: 12.5))
                    .foregroundStyle(PrimerPalette.fgAttention)
                Circle()
                    .fill(PrimerPalette.fgAttention)
                    .frame(width: 9, height: 9)
            }
        case .commented:
            Text("Commented")
                .font(.system(size: 12.5))
                .foregroundStyle(PrimerPalette.fgMuted)
        case .dismissed:
            Text("Dismissed")
                .font(.system(size: 12.5))
                .foregroundStyle(PrimerPalette.fgSubtle)
        }
    }

    static func resolveMergeBoxStatus(
        pr: GitHubPullRequestSummary,
        rollup: ChecksStatusRowPill.State?,
        isAuthenticated: Bool
    ) -> (iconName: String, iconColor: Color, title: String, subtitle: String?, showMergeButton: Bool) {
        let st = pr.state.uppercased()
        if st == "MERGED" {
            return ("checkmark.circle.fill", PrimerPalette.fgDone, "Merged pull request", nil, false)
        }
        if st == "CLOSED" {
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Unable to merge", "This pull request is closed.", false)
        }
        if pr.isDraft {
            return ("xmark.circle.fill", PrimerPalette.fgMuted, "Unable to merge", "Draft pull requests can not be merged.", false)
        }
        let mergeState = (pr.mergeableState ?? "").uppercased()
        if mergeState == "DIRTY" || mergeState == "CONFLICTING" {
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Unable to merge", "Conflicts must be resolved before merging.", false)
        }
        // `Ảnh 1` & `media_1796136082184_40d0ba4d.png` exact IPA parity:
        // Whenever the viewer explicitly lacks repository write access (`viewerHasWriteAccess == false` and `!viewerCanMergeAsAdmin`),
        // `GitHub.app` ALWAYS displays "Ready to merge" / "Only those with write access to this repository can merge pull requests"
        // (even when reviewers requested changes or checks failed) and NEVER shows the green Merge button!
        if pr.viewerHasWriteAccess == false && !pr.viewerCanMergeAsAdmin {
            return (
                "xmark.circle.fill",
                PrimerPalette.fgDanger,
                "Ready to merge",
                "Only those with write access to this repository can merge pull requests",
                false
            )
        }
        if (pr.reviewDecision ?? "").uppercased() == "CHANGES_REQUESTED" {
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Merging is blocked", "Changes requested by reviewers.", false)
        }
        if (pr.reviewDecision ?? "").uppercased() == "REVIEW_REQUIRED" {
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Merging is blocked", "At least 1 approving review is required by reviewers with write access.", false)
        }
        if rollup == .failing {
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Checks failing", "Some checks did not pass.", false)
        }
        if rollup == .pending {
            return ("clock.fill", PrimerPalette.fgAttention, "Checks pending", "Waiting on checks to complete.", false)
        }
        if pr.viewerCanMerge && isAuthenticated && pr.viewerHasWriteAccess != false {
            return ("checkmark.circle.fill", PrimerPalette.fgOpen, "Ready to merge", nil, true)
        }
        return (
            "xmark.circle.fill",
            PrimerPalette.fgDanger,
            "Ready to merge",
            "Only those with write access to this repository can merge pull requests",
            false
        )
    }

    private func openCheckRun(_ run: GitHubCheckRun) async {
        HapticFeedback.tap()
        if let jobID = run.databaseID,
           let job = await GitHubAPIClient.shared.fetchSingleWorkflowJob(owner: owner, name: repo, jobID: jobID) {
            var workflowTitle = run.workflowName ?? ""
            if workflowTitle.isEmpty && job.runID > 0 {
                if let runs = try? await GitHubAPIClient.shared.fetchRepoWorkflowRuns(owner: owner, name: repo),
                   let matched = runs.first(where: { $0.databaseID == job.runID }) {
                    workflowTitle = matched.name
                }
            }
            navigationPath.append(
                ZitRoute.workflowJobLogs(
                    owner: owner,
                    name: repo,
                    runTitle: workflowTitle.isEmpty ? "Checks" : workflowTitle,
                    job: job
                )
            )
        } else {
            navigationPath.append(ZitRoute.repoActions(owner: owner, name: repo))
        }
    }

    @ViewBuilder
    private func checkRunStatusIcon(_ run: GitHubCheckRun) -> some View {
        let st = run.status.lowercased()
        let conc = (run.conclusion ?? "").lowercased()
        if st != "completed" {
            Image(systemName: "clock.fill")
                .foregroundStyle(PrimerPalette.fgAttention)
                .font(.system(size: 14.5))
        } else if conc == "cancelled" {
            OcticonView(name: "stop", size: 15, prefer24: true)
                .foregroundStyle(PrimerPalette.fgMuted)
        } else if ["failure", "timed_out", "action_required", "startup_failure"].contains(conc) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(PrimerPalette.fgDanger)
                .font(.system(size: 14.5))
        } else if conc == "success" {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(PrimerPalette.fgOpen)
                .font(.system(size: 14.5))
        } else {
            Image(systemName: "slash.circle")
                .foregroundStyle(PrimerPalette.fgMuted)
                .font(.system(size: 14.5))
        }
    }

    // MARK: - Conversation Timeline (`Ảnh 4` & `photo_11` 100% parity)

    private func conversationTimelineSection(_ pr: GitHubPullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Conversation")
                .font(.system(size: 17.5, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 10)

            if pr.timelineHasPreviousPage {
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
                    ForEach(Array(timeline.enumerated()), id: \.element.id) { idx, item in
                        TimelineEventRowView(
                            item: $timeline[idx],
                            repoOwner: owner,
                            repoName: repo,
                            subjectAuthorLogin: pr.authorLogin,
                            knownReferences: knownReferences,
                            onNavigate: { route in
                                navigationPath.append(route)
                            },
                            onQuoteReply: { quotedBody in
                                openQuoteReply(from: quotedBody)
                            },
                            onEditComment: { commentDBID, currentMarkdown in
                                composerRequest = ActiveCommentComposerRequest(
                                    mode: .editIssueOrPRComment(commentDatabaseID: commentDBID, isPullRequest: true),
                                    initialMarkdown: currentMarkdown,
                                    editingTimelineItemID: item.id
                                )
                            },
                            onDeleteComment: { commentDBID in
                                Task { await deleteComment(commentDatabaseID: commentDBID, timelineID: item.id) }
                            },
                            onToggleThreadResolved: { thread in
                                Task { await toggleReviewThreadResolved(thread) }
                            },
                            onReplyToThread: { thread in
                                activeThreadReplyTarget = thread
                            }
                        )
                    }
                }
                .padding(.top, 6)
                .background(alignment: .leading) {
                    // Continuous vertical timeline rail at `x = 30pt` (`16pt` leading inset + `14pt` half of `28pt` icon column)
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
              let cursor = pr?.timelineStartCursor,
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
            self.pr?.timelineHasPreviousPage = earlier.hasPreviousPage
            self.pr?.timelineStartCursor = earlier.startCursor

            if let threads = self.pr?.reviewThreads, !threads.isEmpty {
                let currentIDs = Set(timeline.map(\.id))
                let earliestLoaded = timeline.compactMap { GitHubAPIClient.timelineItemTimestamp($0) }.min()
                for thread in threads {
                    let tid = "rt-\(thread.id)"
                    guard !currentIDs.contains(tid) else { continue }
                    if let tc = thread.createdAt, let earliestLoaded, earlier.hasPreviousPage, tc < earliestLoaded {
                        continue
                    }
                    timeline.append(TimelineItem(id: tid, payload: .reviewThread(thread)))
                }
                timeline.sort { (GitHubAPIClient.timelineItemTimestamp($0) ?? .distantPast) < (GitHubAPIClient.timelineItemTimestamp($1) ?? .distantPast) }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingEarlierTimeline = false
    }

    private func toggleReviewThreadResolved(_ thread: PullRequestReviewThreadItem) async {
        let nextResolved = !thread.isResolved
        HapticFeedback.selection()
        for idx in timeline.indices {
            if case .reviewThread(var existing) = timeline[idx].payload, existing.id == thread.id {
                existing.isResolved = nextResolved
                timeline[idx].payload = .reviewThread(existing)
            }
        }
        if let confirmed = try? await GitHubAPIClient.shared.setReviewThreadResolved(threadNodeID: thread.id, resolved: nextResolved) {
            for idx in timeline.indices {
                if case .reviewThread(var existing) = timeline[idx].payload, existing.id == thread.id {
                    existing.isResolved = confirmed
                    timeline[idx].payload = .reviewThread(existing)
                }
            }
        }
    }

    private func appendReplyToThread(threadID: String, comment: PullRequestReviewCommentItem) {
        for idx in timeline.indices {
            if case .reviewThread(var existing) = timeline[idx].payload, existing.id == threadID {
                existing.comments.append(comment)
                timeline[idx].payload = .reviewThread(existing)
            }
        }
    }

    private func openQuoteReply(from rawMarkdown: String) {
        let quoted = rawMarkdown
            .components(separatedBy: "\n")
            .map { "> \($0)" }
            .joined(separator: "\n") + "\n\n"
        composerRequest = ActiveCommentComposerRequest(
            mode: .newIssueOrPRComment(isPullRequest: true),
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

    private func loadDetail(bypassCache: Bool) async {
        isLoading = true
        do {
            let bundle = try await GitHubAPIClient.shared.fetchPullRequestDetail(
                owner: owner,
                name: repo,
                number: number,
                bypassCache: bypassCache,
                includeDiffFiles: false
            )
            self.pr = bundle.pr
            self.checks = bundle.checks
            self.timeline = bundle.timeline
            self.diffFiles = bundle.files
            let nonThreadCount = bundle.timeline.filter {
                if case .reviewThread = $0.payload { return false }
                return true
            }.count
            self.loadedRawTimelineCount = max(1, nonThreadCount)
            self.errorMessage = nil

            var seedRefs = bundle.pr.closingIssues
            var allTexts = [bundle.pr.bodyMarkdown]
            for ev in bundle.timeline {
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
                case .review(_, _, _, _, _, let body, _, _, _, _):
                    if !body.isEmpty { allTexts.append(body) }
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
                    subtitle: bundle.pr.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame ? "You created" : nil,
                    commentCount: bundle.pr.commentCount,
                    updatedAt: bundle.pr.updatedAt ?? .now
                )
            )
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Proportional Multi-Segment Checks Donut (`Ảnh 4` `Checks · 1 failed` 100% parity)

struct ChecksSummaryDonutView: View {
    struct Segment: Equatable {
        let fraction: Double
        let kind: Kind

        enum Kind: Equatable {
            case passing
            case failing
            case pending
            case neutral
        }
    }

    let checks: [GitHubCheckRun]
    let fallbackRollup: ChecksStatusRowPill.State?

    static func computeSegments(checks: [GitHubCheckRun], fallbackRollup: ChecksStatusRowPill.State?) -> [Segment] {
        guard !checks.isEmpty else {
            switch fallbackRollup {
            case .passing: return [Segment(fraction: 1.0, kind: .passing)]
            case .failing: return [Segment(fraction: 1.0, kind: .failing)]
            case .pending: return [Segment(fraction: 1.0, kind: .pending)]
            case nil: return []
            }
        }
        var pass = 0
        var fail = 0
        var pending = 0
        var neutral = 0

        for run in checks {
            if run.status.lowercased() != "completed" {
                pending += 1
            } else {
                let conc = (run.conclusion ?? "").lowercased()
                if ["failure", "cancelled", "timed_out", "action_required", "startup_failure"].contains(conc) {
                    fail += 1
                } else if conc == "success" {
                    pass += 1
                } else {
                    neutral += 1
                }
            }
        }

        let total = Double(max(1, pass + fail + pending + neutral))
        var result: [Segment] = []
        if fail > 0 { result.append(Segment(fraction: Double(fail) / total, kind: .failing)) }
        if pending > 0 { result.append(Segment(fraction: Double(pending) / total, kind: .pending)) }
        if pass > 0 { result.append(Segment(fraction: Double(pass) / total, kind: .passing)) }
        if neutral > 0 { result.append(Segment(fraction: Double(neutral) / total, kind: .neutral)) }
        return result
    }

    var body: some View {
        let segments = Self.computeSegments(checks: checks, fallbackRollup: fallbackRollup)
        if segments.isEmpty {
            Image(systemName: "minus.circle")
                .font(.system(size: 18))
                .foregroundStyle(PrimerPalette.fgMuted)
        } else if segments.count == 1, segments[0].kind == .passing {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18.5))
                .foregroundStyle(PrimerPalette.fgOpen)
        } else if checks.isEmpty, segments.count == 1, segments[0].kind == .failing {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 18.5))
                .foregroundStyle(PrimerPalette.fgDanger)
        } else if checks.isEmpty, segments.count == 1, segments[0].kind == .pending {
            Image(systemName: "clock.fill")
                .font(.system(size: 18.5))
                .foregroundStyle(PrimerPalette.fgAttention)
        } else {
            Canvas { ctx, size in
                let lineWidth: CGFloat = 3.2
                let radius = (min(size.width, size.height) - lineWidth) / 2.0
                let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
                var startDeg: Double = -90.0
                let gapDeg: Double = segments.count > 1 ? 4.0 : 0.0

                for seg in segments {
                    let sweep = max(2.0, seg.fraction * 360.0 - gapDeg)
                    var path = Path()
                    path.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(startDeg + gapDeg / 2.0),
                        endAngle: .degrees(startDeg + gapDeg / 2.0 + sweep),
                        clockwise: false
                    )
                    let color: Color = switch seg.kind {
                    case .passing: PrimerPalette.fgOpen
                    case .failing: PrimerPalette.fgDanger
                    case .pending: PrimerPalette.fgAttention
                    case .neutral: PrimerPalette.fgMuted
                    }
                    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    startDeg += seg.fraction * 360.0
                }
            }
            .frame(width: 19, height: 19)
        }
    }
}

// MARK: - Wavy `Load N more items` Timeline Break (`Ảnh 4` 100% parity)

struct SawtoothWaveShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let step: CGFloat = 7.0
        let amplitude: CGFloat = 3.0
        let midY = rect.midY
        path.move(to: CGPoint(x: 0, y: midY))
        var x: CGFloat = 0
        var goingUp = true
        while x < rect.width {
            let nextX = min(rect.width, x + step)
            let targetY = goingUp ? (midY - amplitude) : (midY + amplitude)
            path.addLine(to: CGPoint(x: nextX, y: targetY))
            x = nextX
            goingUp.toggle()
        }
        return path
    }
}

struct WavyLoadMoreTimelineBreakView: View {
    let remainingCount: Int
    let isLoading: Bool
    let onTap: () -> Void

    var body: some View {
        ZStack {
            SawtoothWaveShape()
                .stroke(PrimerPalette.hairline, lineWidth: 1.15)
                .frame(height: 10)

            Button(action: onTap) {
                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text("Load \(remainingCount) more \(remainingCount == 1 ? "item" : "items")")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
                .padding(.horizontal, 34)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(red: 0.149, green: 0.176, blue: 0.208))
                )
            }
            .buttonStyle(TactilePressStyle(pressedScale: 0.98))
            .disabled(isLoading)
        }
        .padding(.vertical, 12)
    }
}

/// Reusable Cross-Reference Card Row used for `Linked issues`, `Linked pull requests`, and Timeline `referenced this` cards.
struct CrossReferenceCardRow: View {
    let target: CrossReferenceTarget
    let currentOwner: String
    let currentRepo: String
    var compactTimelineStyle: Bool = false

    private var badgeSpec: (octicon: String, bg: Color) {
        let st = target.state.uppercased()
        if target.isPullRequest {
            if target.isDraft {
                return ("git-pull-request-draft", Color(red: 0.431, green: 0.463, blue: 0.506))
            } else if st == "MERGED" {
                return ("git-merge", Color(red: 0.537, green: 0.341, blue: 0.898))
            } else if st == "CLOSED" {
                return ("git-pull-request-closed", Color(red: 0.855, green: 0.212, blue: 0.200))
            } else {
                return ("git-pull-request", Color(red: 0.176, green: 0.643, blue: 0.306))
            }
        } else {
            if st == "CLOSED" {
                return ("issue-closed", Color(red: 0.537, green: 0.341, blue: 0.898))
            } else {
                return ("issue-opened", Color(red: 0.176, green: 0.643, blue: 0.306))
            }
        }
    }

    private var isSameRepo: Bool {
        target.repoOwner.caseInsensitiveCompare(currentOwner) == .orderedSame
            && target.repoName.caseInsensitiveCompare(currentRepo) == .orderedSame
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(badgeSpec.bg)
                    .frame(width: 28, height: 28)
                OcticonView(name: badgeSpec.octicon, size: 14)
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(target.title)
                    .font(.system(size: 15, weight: compactTimelineStyle ? .regular : .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .lineLimit(compactTimelineStyle ? 1 : 2)
                    .multilineTextAlignment(.leading)

                if !compactTimelineStyle || !isSameRepo {
                    Text(verbatim: isSameRepo ? "#\(target.number)" : "\(target.repoFullName)#\(target.number)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }

            Spacer(minLength: 4)

            if !compactTimelineStyle {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            }
        }
        .contentShape(.rect)
    }
}

// MARK: - Shared Timeline Event Renderer (`Ảnh 4` + `photo_11` 100% parity)

struct TimelineEventRowView: View {
    @Binding var item: TimelineItem
    var repoOwner: String = ""
    var repoName: String = ""
    var subjectAuthorLogin: String = ""
    var knownReferences: [CrossReferenceTarget] = []
    var onNavigate: ((ZitRoute) -> Void)? = nil
    var onQuoteReply: ((String) -> Void)? = nil
    var onEditComment: ((Int, String) -> Void)? = nil
    var onDeleteComment: ((Int) -> Void)? = nil
    var onToggleThreadResolved: ((PullRequestReviewThreadItem) -> Void)? = nil
    var onReplyToThread: ((PullRequestReviewThreadItem) -> Void)? = nil

    private func timelineRailIcon(_ octicon: String, tint: Color = PrimerPalette.fgMuted) -> some View {
        ZStack {
            Circle()
                .fill(PrimerPalette.canvasPrimary)
                .frame(width: 28, height: 28)
            OcticonView(name: octicon, size: 15)
                .foregroundStyle(tint)
        }
        .frame(width: 28, height: 28)
    }

    var body: some View {
        switch item.payload {
        case .comment(
            let commentID,
            let databaseID,
            let nodeID,
            let author,
            let avatarURL,
            let association,
            let body,
            let bodyHTML,
            let createdAt,
            let wasEdited,
            let reactions,
            let viewerCanUpdate,
            let viewerCanDelete
        ):
            let commentReactionsBinding = Binding<[ReactionSummary]>(
                get: { reactions },
                set: { updated in
                    item = TimelineItem(
                        id: item.id,
                        payload: .comment(
                            id: commentID,
                            databaseID: databaseID,
                            nodeID: nodeID,
                            author: author,
                            avatarURL: avatarURL,
                            association: association,
                            body: body,
                            bodyHTML: bodyHTML,
                            createdAt: createdAt,
                            wasEdited: wasEdited,
                            reactions: updated,
                            viewerCanUpdate: viewerCanUpdate,
                            viewerCanDelete: viewerCanDelete
                        )
                    )
                }
            )

            fullWidthCommentOrReviewCard(
                author: author,
                avatarURL: avatarURL,
                association: association,
                createdAt: createdAt,
                wasEdited: wasEdited,
                bodyMarkdown: body,
                bodyHTML: bodyHTML,
                subjectNodeID: nodeID,
                reactionsBinding: commentReactionsBinding,
                databaseID: databaseID,
                viewerCanUpdate: viewerCanUpdate,
                viewerCanDelete: viewerCanDelete
            )

        case .review(
            let nodeID,
            let author,
            let avatarURL,
            let association,
            let state,
            let body,
            let bodyHTML,
            let createdAt,
            let wasEdited,
            let reactions
        ):
            let reviewReactionsBinding = Binding<[ReactionSummary]>(
                get: { reactions },
                set: { updated in
                    item = TimelineItem(
                        id: item.id,
                        payload: .review(
                            nodeID: nodeID,
                            author: author,
                            avatarURL: avatarURL,
                            association: association,
                            state: state,
                            body: body,
                            bodyHTML: bodyHTML,
                            createdAt: createdAt,
                            wasEdited: wasEdited,
                            reactions: updated
                        )
                    )
                }
            )
            let hasReviewBody = !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !(bodyHTML?.isEmpty ?? true)

            VStack(alignment: .leading, spacing: hasReviewBody ? 10 : 0) {
                HStack(spacing: 12) {
                    reviewStateCircleBadge(state)
                    Text(Self.actorActionAttributedText(actor: author, action: " \(Self.humanizeReviewVerb(state))"))
                        .font(.system(size: 15))
                    Spacer()
                    if !hasReviewBody, let createdAt {
                        Text(RelativeTimeFormatter.compactString(from: createdAt))
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                }
                .padding(.horizontal, 16)

                if hasReviewBody {
                    fullWidthCommentOrReviewCard(
                        author: author,
                        avatarURL: avatarURL,
                        association: association,
                        createdAt: createdAt,
                        wasEdited: wasEdited,
                        bodyMarkdown: body,
                        bodyHTML: bodyHTML,
                        subjectNodeID: nodeID,
                        reactionsBinding: reviewReactionsBinding,
                        databaseID: nil,
                        viewerCanUpdate: false,
                        viewerCanDelete: false
                    )
                }
            }

        case .reviewThread(let thread):
            inlineReviewThreadCard(thread)
                .padding(.horizontal, 16)

        case .renamedTitle(let actor, let prev, let curr, _):
            HStack(alignment: .top, spacing: 12) {
                timelineRailIcon("pencil")
                Text(Self.renamedTitleAttributedText(actor: actor, previousTitle: prev, currentTitle: curr))
                    .font(.system(size: 14.5))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)

        case .forcePushed(let actor, let branch, let beforeSHA, let afterSHA, _):
            HStack(alignment: .top, spacing: 12) {
                timelineRailIcon("repo-push")
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.actorActionAttributedText(actor: actor, action: " force-pushed the branch"))
                        .font(.system(size: 14.5))
                    BranchRefPill(refText: branch)
                    Text("from \(beforeSHA) to \(afterSHA)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
                .padding(.top, 3)
            }
            .padding(.horizontal, 16)

        case .commit(let sha, let fullSHA, let message, let authorAvatarURL, let checkState, _):
            Button {
                if !repoOwner.isEmpty && !repoName.isEmpty {
                    onNavigate?(.repoCommitDetail(owner: repoOwner, name: repoName, sha: fullSHA ?? sha))
                }
            } label: {
                HStack(spacing: 12) {
                    timelineRailIcon("git-commit")

                    AsyncImage(url: authorAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 20, height: 20)
                    .clipShape(.circle)

                    Text(message)
                        .font(ZitTypography.mono(13.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 6)

                    switch checkState {
                    case .passing:
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgOpen)
                    case .failing:
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgDanger)
                    case .pending:
                        Circle()
                            .fill(PrimerPalette.fgAttention)
                            .frame(width: 7, height: 7)
                    case nil:
                        EmptyView()
                    }
                }
                .padding(.horizontal, 16)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

        case .labeled(let actor, let label, let isRemoved, _):
            HStack(spacing: 12) {
                timelineRailIcon("tag")
                HStack(spacing: 6) {
                    Text(actor)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text(isRemoved ? "removed" : "added")
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    IssueLabelPill(name: label.name, colorHex: label.colorHex)
                }
                Spacer()
            }
            .padding(.horizontal, 16)

        case .assigned(let actor, let assignee, let isUnassigned, _):
            HStack(spacing: 12) {
                timelineRailIcon("person")
                if !isUnassigned && actor.caseInsensitiveCompare(assignee) == .orderedSame {
                    Text(Self.actorActionAttributedText(actor: actor, action: " self-assigned this"))
                        .font(.system(size: 14.5))
                } else {
                    Text(Self.actorActionAttributedText(actor: actor, action: isUnassigned ? " unassigned @\(assignee)" : " assigned @\(assignee)"))
                        .font(.system(size: 14.5))
                }
                Spacer()
            }
            .padding(.horizontal, 16)

        case .reviewRequested(let actor, let reviewer, let isRemoved, _):
            HStack(spacing: 12) {
                timelineRailIcon("eye")
                Text(
                    Self.actorActionAttributedText(
                        actor: actor,
                        action: isRemoved
                            ? " removed the review request for \(reviewer)"
                            : " requested a review from \(reviewer)"
                    )
                )
                .font(.system(size: 14.5))
                Spacer()
            }
            .padding(.horizontal, 16)

        case .reviewDismissed(let actor, let reviewAuthor, _):
            HStack(spacing: 12) {
                timelineRailIcon("x")
                Text(
                    Self.actorActionAttributedText(
                        actor: actor,
                        action: reviewAuthor.isEmpty ? " dismissed a stale review" : " dismissed \(reviewAuthor)’s stale review"
                    )
                )
                .font(.system(size: 14.5))
                Spacer()
            }
            .padding(.horizontal, 16)

        case .readyForReview(let actor, let isConvertToDraft, _):
            HStack(spacing: 12) {
                timelineRailIcon(isConvertToDraft ? "git-pull-request-draft" : "eye")
                Text(
                    Self.actorActionAttributedText(
                        actor: actor,
                        action: isConvertToDraft ? " marked this pull request as draft" : " marked this pull request as ready for review"
                    )
                )
                .font(.system(size: 14.5))
                Spacer()
            }
            .padding(.horizontal, 16)

        case .crossReferenced(let actor, let sourceRepo, let sourceNumber, let sourceTitle, let isPR, let state, let isDraft, let willCloseTarget, let createdAt):
            let parts = sourceRepo.split(separator: "/").map(String.init)
            let targetOwner = parts.first ?? repoOwner
            let targetRepo = parts.dropFirst().first ?? repoName
            let target = CrossReferenceTarget(
                repoOwner: targetOwner,
                repoName: targetRepo,
                number: sourceNumber,
                title: sourceTitle,
                isPullRequest: isPR,
                state: state,
                stateReason: nil,
                isDraft: isDraft
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    timelineRailIcon("cross-reference")
                    Text(Self.actorActionAttributedText(actor: actor, action: willCloseTarget ? " linked a pull request that will close this" : " referenced this"))
                        .font(.system(size: 14.5))
                    Spacer()
                    if let createdAt {
                        Text(RelativeTimeFormatter.compactString(from: createdAt))
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                }

                Button {
                    HapticFeedback.tap()
                    if isPR {
                        onNavigate?(.pullRequestDetail(owner: targetOwner, repo: targetRepo, number: sourceNumber))
                    } else {
                        onNavigate?(.issueDetail(owner: targetOwner, repo: targetRepo, number: sourceNumber))
                    }
                } label: {
                    CrossReferenceCardRow(
                        target: target,
                        currentOwner: repoOwner,
                        currentRepo: repoName,
                        compactTimelineStyle: true
                    )
                    .padding(12)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                }
                .buttonStyle(TactilePressStyle(pressedScale: 0.99))
                .padding(.leading, 40)
            }
            .padding(.horizontal, 16)

        case .connectedReference(let actor, let target, let isUnlinked, _):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    timelineRailIcon("cross-reference")
                    Text(
                        Self.actorActionAttributedText(
                            actor: actor,
                            action: isUnlinked
                                ? " removed a link to \(target.isPullRequest ? "a pull request" : "an issue")"
                                : " linked \(target.isPullRequest ? "a pull request" : "an issue")"
                        )
                    )
                    .font(.system(size: 14.5))
                }

                Button {
                    HapticFeedback.tap()
                    if target.isPullRequest {
                        onNavigate?(.pullRequestDetail(owner: target.repoOwner, repo: target.repoName, number: target.number))
                    } else {
                        onNavigate?(.issueDetail(owner: target.repoOwner, repo: target.repoName, number: target.number))
                    }
                } label: {
                    CrossReferenceCardRow(
                        target: target,
                        currentOwner: repoOwner,
                        currentRepo: repoName,
                        compactTimelineStyle: true
                    )
                    .padding(12)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                }
                .buttonStyle(TactilePressStyle(pressedScale: 0.99))
                .padding(.leading, 40)
            }
            .padding(.horizontal, 16)

        case .referencedByCommit(let actor, let commitSHA, let commitRepo, _):
            let parts = commitRepo.split(separator: "/").map(String.init)
            let cOwner = parts.first ?? repoOwner
            let cRepo = parts.dropFirst().first ?? repoName

            Button {
                if !cOwner.isEmpty && !cRepo.isEmpty {
                    onNavigate?(.repoCommitDetail(owner: cOwner, name: cRepo, sha: commitSHA))
                }
            } label: {
                HStack(spacing: 12) {
                    timelineRailIcon("cross-reference")
                    Text(Self.actorActionAttributedText(actor: actor, action: " referenced this in commit "))
                        .font(.system(size: 14.5))
                    Text(String(commitSHA.prefix(7)))
                        .font(ZitTypography.mono(13, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgAccent)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

        case .stateChange(let actor, let action, _):
            HStack(spacing: 12) {
                timelineRailIcon(
                    action == "merged" ? "git-merge" : (action == "reopened" ? "issue-reopened" : "issue-closed"),
                    tint: action == "merged" ? PrimerPalette.fgDone : (action == "reopened" ? PrimerPalette.fgOpen : PrimerPalette.fgDone)
                )
                Text(Self.actorActionAttributedText(actor: actor, action: " \(action) this"))
                    .font(.system(size: 14.5))
                Spacer()
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func reviewStateCircleBadge(_ rawState: String) -> some View {
        let up = rawState.uppercased()
        if up == "CHANGES_REQUESTED" {
            ZStack {
                Circle()
                    .fill(Color(red: 0.961, green: 0.318, blue: 0.286))
                    .frame(width: 28, height: 28)
                OcticonView(name: "diff", size: 15)
                    .foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)
        } else if up == "APPROVED" {
            ZStack {
                Circle()
                    .fill(PrimerPalette.fgOpen)
                    .frame(width: 28, height: 28)
                OcticonView(name: "check", size: 15)
                    .foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)
        } else {
            ZStack {
                Circle()
                    .fill(PrimerPalette.canvasCard)
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 0.9))
                OcticonView(name: "eye", size: 14)
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .frame(width: 28, height: 28)
        }
    }

    /// Full-width edge-to-edge elevated comment / review body card (`Ảnh 4` exact parity).
    private func fullWidthCommentOrReviewCard(
        author: String,
        avatarURL: URL?,
        association: String,
        createdAt: Date?,
        wasEdited: Bool,
        bodyMarkdown: String,
        bodyHTML: String?,
        subjectNodeID: String?,
        reactionsBinding: Binding<[ReactionSummary]>,
        databaseID: Int?,
        viewerCanUpdate: Bool,
        viewerCanDelete: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    onNavigate?(.profile(login: author))
                } label: {
                    AsyncImage(url: avatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(.circle)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(author)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("· \(RelativeTimeFormatter.compactString(from: createdAt))\(wasEdited ? " · edited" : "")")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    AuthorAssociationPill(
                        association: association,
                        isAuthor: !subjectAuthorLogin.isEmpty && author.caseInsensitiveCompare(subjectAuthorLogin) == .orderedSame
                    )
                }

                Spacer()

                Menu {
                    Button {
                        onQuoteReply?(bodyMarkdown)
                    } label: {
                        Label("Quote reply", systemImage: "text.quote")
                    }

                    Button {
                        UIPasteboard.general.string = bodyMarkdown
                        HapticFeedback.selection()
                    } label: {
                        Label("Copy text", systemImage: "doc.on.doc")
                    }

                    if viewerCanUpdate, let dbID = databaseID {
                        Button {
                            onEditComment?(dbID, bodyMarkdown)
                        } label: {
                            Label("Edit comment", systemImage: "pencil")
                        }
                    }

                    if viewerCanDelete, let dbID = databaseID {
                        Divider()
                        Button(role: .destructive) {
                            onDeleteComment?(dbID)
                        } label: {
                            Label("Delete comment", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .frame(width: 28, height: 28)
                }
            }

            GitHubMarkdownView(
                markdown: bodyMarkdown,
                bodyHTML: bodyHTML,
                owner: repoOwner,
                repo: repoName,
                knownReferences: knownReferences,
                onOpenRoute: onNavigate
            )

            NativeReactionBarView(subjectNodeID: subjectNodeID, reactions: reactionsBinding)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(PrimerPalette.canvasElevated)
        .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
        .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
    }

    private func inlineReviewThreadCard(_ thread: PullRequestReviewThreadItem) -> some View {
        let diffLines = Array(GitHubAPIClient.parseUnifiedPatch(thread.diffHunkPreview, fileKey: thread.path).suffix(6))

        return VStack(alignment: .leading, spacing: 0) {
            // File header bar
            HStack(spacing: 8) {
                ProgrammingLanguageIconView(languageOrPath: thread.path, size: 15)
                Text(thread.path)
                    .font(ZitTypography.mono(12.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if thread.isResolved {
                    Text("Resolved")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDone)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(PrimerPalette.fgDone.opacity(0.16), in: .capsule)
                } else if thread.isOutdated {
                    Text("Outdated")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(PrimerPalette.canvasCard, in: .capsule)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PrimerPalette.canvasCard)

            if !diffLines.isEmpty {
                Divider().background(PrimerPalette.hairline)
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(diffLines) { dl in
                            HStack(spacing: 8) {
                                Text(dl.newLineNumber.map(String.init) ?? dl.oldLineNumber.map(String.init) ?? "")
                                    .font(ZitTypography.mono(11))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                                    .frame(width: 34, alignment: .trailing)
                                Text(dl.content)
                                    .font(ZitTypography.mono(12))
                                    .foregroundStyle(
                                        dl.kind == .addition
                                            ? PrimerPalette.fgOpen
                                            : (dl.kind == .deletion ? PrimerPalette.fgDanger : PrimerPalette.fgDefault)
                                    )
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 2.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                dl.kind == .addition
                                    ? PrimerPalette.fgOpen.opacity(0.12)
                                    : (dl.kind == .deletion ? PrimerPalette.fgDanger.opacity(0.12) : Color.clear)
                            )
                        }
                    }
                }
                .background(PrimerPalette.canvasPrimary.opacity(0.65))
            }

            ForEach(thread.comments) { rc in
                Divider().background(PrimerPalette.hairline)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        AsyncImage(url: rc.authorAvatarURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(PrimerPalette.canvasCard)
                            }
                        }
                        .frame(width: 24, height: 24)
                        .clipShape(.circle)

                        Text(rc.authorLogin)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("· \(RelativeTimeFormatter.compactString(from: rc.createdAt))\(rc.wasEdited ? " · edited" : "")")
                            .font(.system(size: 13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Spacer()
                        AuthorAssociationPill(
                            association: rc.authorAssociation,
                            isAuthor: !subjectAuthorLogin.isEmpty && rc.authorLogin.caseInsensitiveCompare(subjectAuthorLogin) == .orderedSame
                        )
                    }

                    GitHubMarkdownView(
                        markdown: rc.bodyMarkdown,
                        bodyHTML: rc.bodyHTML,
                        owner: repoOwner,
                        repo: repoName,
                        knownReferences: knownReferences,
                        onOpenRoute: onNavigate
                    )
                }
                .padding(12)
            }

            Divider().background(PrimerPalette.hairline)

            HStack(spacing: 12) {
                if let onReplyToThread {
                    Button {
                        onReplyToThread(thread)
                    } label: {
                        Label("Reply…", systemImage: "arrowshape.turn.up.left")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if let onToggleThreadResolved {
                    Button {
                        onToggleThreadResolved(thread)
                    } label: {
                        Text(thread.isResolved ? "Unresolve conversation" : "Resolve conversation")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(PrimerPalette.canvasCard, in: .capsule)
                            .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private static func humanizeReviewVerb(_ state: String) -> String {
        switch state.uppercased() {
        case "APPROVED": "approved these changes"
        case "CHANGES_REQUESTED": "requested changes"
        case "COMMENTED": "reviewed"
        default: "reviewed (\(state.lowercased()))"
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

// MARK: - Full Push Screen: `PullRequestFilesChangedView` (`.pullRequestFiles`)

struct PullRequestFilesChangedView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let number: Int

    @State private var pr: GitHubPullRequestSummary?
    @State private var files: [DiffFileItem] = []
    @State private var viewedPaths: Set<String> = []
    @State private var collapsedPaths: Set<String> = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var showSubmitReviewSheet: Bool = false

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottom) {
                Group {
                    if isLoading && files.isEmpty {
                        ProgressView("Loading diff…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let errorMessage, files.isEmpty {
                        ContentUnavailableView("Diff Unavailable", systemImage: "doc.text", description: Text(errorMessage))
                    } else if files.isEmpty {
                        ContentUnavailableView("No Files Changed", systemImage: "doc.text")
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                summaryBanner
                                ForEach(files) { file in
                                    fileDiffCard(file)
                                        .id(file.id)
                                }
                            }
                            .padding(.vertical, 12)
                            .padding(.bottom, 76)
                        }
                    }
                }
                .background(PrimerPalette.canvasPrimary)

                if files.count > 1 {
                    Menu {
                        ForEach(files) { file in
                            Button {
                                HapticFeedback.selection()
                                withAnimation(FluidMotion.snappy) {
                                    proxy.scrollTo(file.id, anchor: .top)
                                }
                            } label: {
                                Label(
                                    "\((file.filename as NSString).lastPathComponent)  (+\(file.additions) -\(file.deletions))",
                                    systemImage: viewedPaths.contains(file.filename) ? "checkmark.circle.fill" : "doc.text"
                                )
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            OcticonView(name: "file-diff", size: 15)
                            Text("Jump to file (\(viewedPaths.count)/\(files.count) viewed)")
                                .font(.system(size: 14, weight: .semibold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.bottom, 14)
                }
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
                    Text("Files Changed (\(files.count))")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text(verbatim: "\(owner)/\(repo) #\(number)")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            if sessionStore.isAuthenticated {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSubmitReviewSheet = true
                    } label: {
                        Text("Review")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                }
            }
        }
        .sheet(isPresented: $showSubmitReviewSheet) {
            SubmitPullRequestReviewSheet(
                owner: owner,
                repo: repo,
                number: number,
                prTitle: pr?.title ?? "#\(number)",
                isViewerAuthor: pr?.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame,
                onSubmitted: {
                    await loadFiles(bypassCache: true)
                }
            )
        }
        .task(id: "\(owner)/\(repo)#\(number)-files") {
            await loadFiles(bypassCache: false)
        }
    }

    private var summaryBanner: some View {
        let totalAdd = pr?.additions ?? files.reduce(0) { $0 + $1.additions }
        let totalDel = pr?.deletions ?? files.reduce(0) { $0 + $1.deletions }
        return HStack(spacing: 10) {
            OcticonView(name: "file-diff", size: 16)
                .foregroundStyle(PrimerPalette.fgMuted)
            Text("\(files.count.formatted(.number)) \(files.count == 1 ? "file" : "files") changed")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(PrimerPalette.fgDefault)
            Spacer()
            Text("+\(totalAdd.formatted(.number))")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(PrimerPalette.fgOpen)
            Text("-\(totalDel.formatted(.number))")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(PrimerPalette.fgDanger)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func fileDiffCard(_ file: DiffFileItem) -> some View {
        let isViewed = viewedPaths.contains(file.filename)
        let isCollapsed = collapsedPaths.contains(file.filename)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    HapticFeedback.selection()
                    withAnimation(FluidMotion.snappy) {
                        if isCollapsed {
                            collapsedPaths.remove(file.filename)
                        } else {
                            collapsedPaths.insert(file.filename)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .frame(width: 14)

                        ProgrammingLanguageIconView(languageOrPath: file.filename, size: 16)

                        VStack(alignment: .leading, spacing: 1) {
                            Text((file.filename as NSString).lastPathComponent)
                                .font(ZitTypography.mono(13, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .lineLimit(1)
                            if (file.filename as NSString).deletingLastPathComponent != "" {
                                Text((file.filename as NSString).deletingLastPathComponent)
                                    .font(ZitTypography.mono(11))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 5) {
                    Text("+\(file.additions)")
                        .font(ZitTypography.mono(11.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgOpen)
                    Text("-\(file.deletions)")
                        .font(ZitTypography.mono(11.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDanger)
                }

                if sessionStore.isAuthenticated, let nodeID = pr?.nodeID {
                    Button {
                        Task { await toggleViewed(file: file, prNodeID: nodeID) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isViewed ? "checkmark.square.fill" : "square")
                                .font(.system(size: 14))
                                .foregroundStyle(isViewed ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                            Text("Viewed")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isViewed ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(PrimerPalette.canvasElevated)

            if !isCollapsed {
                Divider().background(PrimerPalette.hairline)
                if file.patchLines.isEmpty {
                    Text(file.status == "renamed" ? "File renamed without changes." : "Binary file or diff too large to display inline.")
                        .font(.footnote)
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(PrimerPalette.canvasPrimary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(file.patchLines.prefix(400)) { line in
                                diffLineRow(line)
                            }
                        }
                        .frame(minWidth: 390, alignment: .leading)
                    }
                    .background(PrimerPalette.canvasPrimary)
                }
            }
        }
        .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
        .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
    }

    private func diffLineRow(_ line: DiffLineItem) -> some View {
        let bg: Color = switch line.kind {
        case .addition: PrimerPalette.fgOpen.opacity(0.14)
        case .deletion: PrimerPalette.fgDanger.opacity(0.14)
        case .hunkHeader: PrimerPalette.fgAccent.opacity(0.12)
        case .context: .clear
        }
        let fg: Color = switch line.kind {
        case .addition: PrimerPalette.fgOpen
        case .deletion: PrimerPalette.fgDanger
        case .hunkHeader: PrimerPalette.fgAccent
        case .context: PrimerPalette.fgDefault
        }
        return HStack(spacing: 6) {
            Text(line.oldLineNumber.map(String.init) ?? "")
                .font(ZitTypography.mono(11))
                .foregroundStyle(PrimerPalette.fgSubtle)
                .frame(width: 34, alignment: .trailing)
            Text(line.newLineNumber.map(String.init) ?? "")
                .font(ZitTypography.mono(11))
                .foregroundStyle(PrimerPalette.fgSubtle)
                .frame(width: 34, alignment: .trailing)
            Text(verbatim: line.content)
                .font(ZitTypography.mono(12))
                .foregroundStyle(fg)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
    }

    private func toggleViewed(file: DiffFileItem, prNodeID: String) async {
        let nextViewed = !viewedPaths.contains(file.filename)
        HapticFeedback.selection()
        if nextViewed {
            viewedPaths.insert(file.filename)
            collapsedPaths.insert(file.filename)
        } else {
            viewedPaths.remove(file.filename)
            collapsedPaths.remove(file.filename)
        }
        try? await GitHubAPIClient.shared.togglePullRequestFileViewed(
            pullRequestNodeID: prNodeID,
            path: file.filename,
            viewed: nextViewed
        )
    }

    private func loadFiles(bypassCache: Bool) async {
        isLoading = true
        do {
            let bundle = try await GitHubAPIClient.shared.fetchPullRequestDetail(owner: owner, name: repo, number: number, bypassCache: bypassCache)
            self.pr = bundle.pr
            self.files = bundle.files
            self.viewedPaths = bundle.pr.viewedFilePaths
            self.collapsedPaths = bundle.pr.viewedFilePaths
            self.errorMessage = nil
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Full Push Screen: `PullRequestCommitsListView` (`.pullRequestCommits`)

struct PullRequestCommitsListView: View {
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let number: Int
    @Binding var navigationPath: NavigationPath

    @State private var commits: [RepositoryCommitSummary] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && commits.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, commits.isEmpty {
                ContentUnavailableView("Commits Unavailable", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
            } else if commits.isEmpty {
                ContentUnavailableView("No Commits", systemImage: "point.3.connected.trianglepath.dotted")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(commits.enumerated()), id: \.element.id) { idx, commit in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(ZitRoute.repoCommitDetail(owner: owner, name: repo, sha: commit.sha))
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    AsyncImage(url: commit.authorAvatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasCard)
                                        }
                                    }
                                    .frame(width: 28, height: 28)
                                    .clipShape(.circle)
                                    .padding(.top, 2)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(commit.headline)
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        HStack(spacing: 0) {
                                            Text(commit.authorLogin.isEmpty ? commit.authorName : commit.authorLogin)
                                                .font(.system(size: 13.5, weight: .medium))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                            + Text(" committed \(RelativeTimeFormatter.spelledOutAgoString(from: commit.authoredDate))")
                                                .font(.system(size: 13.5))
                                                .foregroundStyle(PrimerPalette.fgSubtle)
                                        }
                                        .lineLimit(1)
                                    }

                                    Spacer(minLength: 8)

                                    HStack(spacing: 6) {
                                        if let st = commit.checkState?.uppercased() {
                                            if st == "SUCCESS" {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 12.5, weight: .bold))
                                                    .foregroundStyle(PrimerPalette.fgOpen)
                                            } else if st == "FAILURE" || st == "ERROR" {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 12.5, weight: .bold))
                                                    .foregroundStyle(PrimerPalette.fgDanger)
                                            } else if st == "PENDING" {
                                                Circle()
                                                    .fill(PrimerPalette.fgAttention)
                                                    .frame(width: 7, height: 7)
                                            }
                                        }

                                        Text(commit.shortSHA)
                                            .font(ZitTypography.mono(12.5, weight: .medium))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            if idx + 1 < commits.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 56)
                            }
                        }
                    }
                    .background(PrimerPalette.canvasElevated)
                    .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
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
                VStack(spacing: 1) {
                    Text("Commits")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text(verbatim: "\(owner)/\(repo) #\(number)")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
        }
        .task(id: "\(owner)/\(repo)#\(number)-commits") {
            isLoading = true
            do {
                commits = try await GitHubAPIClient.shared.fetchPullRequestCommits(owner: owner, name: repo, number: number)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

// MARK: - Submit Pull Request Review Sheet (`Approve` / `Request changes` / `Comment`)

struct SubmitPullRequestReviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let number: Int
    let prTitle: String
    let isViewerAuthor: Bool
    var onSubmitted: () async -> Void

    enum ReviewEventChoice: String, CaseIterable, Identifiable {
        case comment = "COMMENT"
        case approve = "APPROVE"
        case requestChanges = "REQUEST_CHANGES"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .comment: "Comment"
            case .approve: "Approve"
            case .requestChanges: "Request changes"
            }
        }

        var subtitle: String {
            switch self {
            case .comment: "Submit general feedback without explicit approval."
            case .approve: "Submit feedback and approve merging these changes."
            case .requestChanges: "Submit feedback that must be addressed before merging."
            }
        }
    }

    @State private var selectedEvent: ReviewEventChoice = .comment
    @State private var reviewBody: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        if isSubmitting { return false }
        if selectedEvent != .approve && reviewBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Review Type") {
                    ForEach(ReviewEventChoice.allCases) { choice in
                        let disabled = isViewerAuthor && choice != .comment
                        Button {
                            guard !disabled else { return }
                            HapticFeedback.selection()
                            selectedEvent = choice
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: selectedEvent == choice ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 19))
                                    .foregroundStyle(selectedEvent == choice ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                                    .padding(.top, 1)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(choice.title)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(disabled ? PrimerPalette.fgSubtle : PrimerPalette.fgDefault)
                                    Text(disabled ? "Pull request authors cannot \(choice.title.lowercased()) their own pull request." : choice.subtitle)
                                        .font(.system(size: 13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(disabled)
                    }
                }

                Section(selectedEvent == .approve ? "Summary (Optional)" : "Summary (Required)") {
                    TextEditor(text: $reviewBody)
                        .frame(minHeight: 130)
                        .font(.system(size: 15.5))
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
            .navigationTitle("Submit Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Submit")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        do {
            try await GitHubAPIClient.shared.submitPullRequestReview(
                owner: owner,
                name: repo,
                number: number,
                event: selectedEvent.rawValue,
                body: reviewBody
            )
            HapticFeedback.success()
            await onSubmitted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isSubmitting = false
    }
}

// MARK: - Pull Request Merge Sheet (`Merge` / `Squash and Merge` / `Rebase and Merge`)

struct PullRequestMergeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let pr: GitHubPullRequestSummary
    var onMerged: () async -> Void

    enum MergeMethod: String, CaseIterable, Identifiable {
        case merge = "merge"
        case squash = "squash"
        case rebase = "rebase"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .merge: "Create a merge commit"
            case .squash: "Squash and merge"
            case .rebase: "Rebase and merge"
            }
        }

        var subtitle: String {
            switch self {
            case .merge: "All commits from this branch will be added to the base branch via a merge commit."
            case .squash: "The commits from this branch will be combined into one commit in the base branch."
            case .rebase: "The commits from this branch will be rebased and added to the base branch."
            }
        }
    }

    @State private var method: MergeMethod = .squash
    @State private var commitTitle: String = ""
    @State private var commitMessage: String = ""
    @State private var isMerging: Bool = false
    @State private var errorMessage: String?

    private var allowedMethods: [MergeMethod] {
        var list: [MergeMethod] = []
        if pr.mergeCommitAllowed { list.append(.merge) }
        if pr.squashMergeAllowed { list.append(.squash) }
        if pr.rebaseMergeAllowed { list.append(.rebase) }
        return list.isEmpty ? MergeMethod.allCases : list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Merge Method") {
                    ForEach(allowedMethods) { m in
                        Button {
                            HapticFeedback.selection()
                            method = m
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: method == m ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 19))
                                    .foregroundStyle(method == m ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(m.title)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text(m.subtitle)
                                        .font(.system(size: 13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                if method != .rebase {
                    Section("Commit Message") {
                        TextField("Commit title", text: $commitTitle)
                        TextEditor(text: $commitMessage)
                            .frame(minHeight: 90)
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
            .navigationTitle("Merge Pull Request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await confirmMerge() }
                    } label: {
                        if isMerging {
                            ProgressView()
                        } else {
                            Text("Merge")
                                .fontWeight(.semibold)
                        }
                    }
                    .tint(PrimerPalette.fgOpen)
                    .disabled(isMerging)
                }
            }
            .onAppear {
                if let first = allowedMethods.first, !allowedMethods.contains(method) {
                    method = first
                }
                commitTitle = "\(pr.title) (#\(pr.number))"
            }
        }
    }

    private func confirmMerge() async {
        isMerging = true
        errorMessage = nil
        do {
            try await GitHubAPIClient.shared.mergePullRequest(
                owner: owner,
                name: repo,
                number: pr.number,
                pullRequestNodeID: pr.nodeID,
                method: method.rawValue,
                commitTitle: method == .rebase ? nil : commitTitle,
                commitMessage: method == .rebase ? nil : commitMessage
            )
            HapticFeedback.success()
            await onMerged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isMerging = false
    }
}

// MARK: - Review Thread Reply Sheet

struct ReviewThreadReplySheet: View {
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let pullRequestNodeID: String
    let thread: PullRequestReviewThreadItem
    var onReplied: (PullRequestReviewCommentItem) -> Void

    @State private var replyText: String = ""
    @State private var isSending: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ProgrammingLanguageIconView(languageOrPath: thread.path, size: 15)
                    Text(thread.path)
                        .font(ZitTypography.mono(12.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(PrimerPalette.fgDanger)
                        .padding(.horizontal, 16)
                }

                TextEditor(text: $replyText)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)

                Spacer()
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Reply to Thread")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await sendReply() }
                    } label: {
                        if isSending {
                            ProgressView()
                        } else {
                            Text("Reply")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isSending || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pullRequestNodeID.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sendReply() async {
        isSending = true
        errorMessage = nil
        do {
            let created = try await GitHubAPIClient.shared.replyToPullRequestReviewThread(
                pullRequestNodeID: pullRequestNodeID,
                threadNodeID: thread.id,
                body: replyText
            )
            HapticFeedback.success()
            onReplied(created)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isSending = false
    }
}

// MARK: - Interactive `(ⓘ)` Issue & Pull Request Metadata Triage Sheet (`Ảnh 5` fix + 100% IPA parity)

struct IssuePRMetadataSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    enum Mode {
        case pullRequest(Binding<GitHubPullRequestSummary>)
        case issue(Binding<GitHubIssueSummary>)
    }

    let owner: String
    let repo: String
    let number: Int
    let mode: Mode
    var onSelectTarget: ((CrossReferenceTarget) -> Void)? = nil
    var onDidMutate: (() -> Void)? = nil

    @State private var showLabelPicker: Bool = false
    @State private var showAssigneePicker: Bool = false
    @State private var showReviewerPicker: Bool = false
    @State private var isMutatingState: Bool = false
    @State private var mutationError: String?

    private var isPullRequest: Bool {
        if case .pullRequest = mode { return true }
        return false
    }

    private var subjectNodeID: String? {
        switch mode {
        case .pullRequest(let b): b.wrappedValue.nodeID
        case .issue(let b): b.wrappedValue.nodeID
        }
    }

    private var viewerCanEditMetadata: Bool {
        guard sessionStore.isAuthenticated else { return false }
        switch mode {
        case .pullRequest(let b): return b.wrappedValue.viewerHasWriteAccess == true
        case .issue(let b): return b.wrappedValue.viewerHasWriteAccess
        }
    }

    private var viewerCanEditReviewers: Bool {
        guard sessionStore.isAuthenticated else { return false }
        if case .pullRequest(let b) = mode {
            return b.wrappedValue.viewerCanRequestReview && b.wrappedValue.state == "OPEN"
        }
        return false
    }

    private var viewerCanToggleOpenClose: Bool {
        guard sessionStore.isAuthenticated else { return false }
        switch mode {
        case .pullRequest(let b):
            let pr = b.wrappedValue
            if pr.state == "MERGED" { return false }
            return pr.viewerCanUpdate || pr.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame
        case .issue(let b):
            let iss = b.wrappedValue
            return iss.viewerCanUpdate || iss.authorLogin.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame
        }
    }

    private var currentLabels: [GitHubLabel] {
        switch mode {
        case .pullRequest(let b): b.wrappedValue.labels
        case .issue(let b): b.wrappedValue.labels
        }
    }

    private var currentAssignees: [GitHubActorChip] {
        switch mode {
        case .pullRequest(let b): b.wrappedValue.assignees
        case .issue(let b): b.wrappedValue.assignees
        }
    }

    private var currentMilestone: String? {
        switch mode {
        case .pullRequest(let b): b.wrappedValue.milestoneTitle
        case .issue(let b): b.wrappedValue.milestoneTitle
        }
    }

    private var currentSubscription: String {
        switch mode {
        case .pullRequest(let b): b.wrappedValue.viewerSubscription
        case .issue(let b): b.wrappedValue.viewerSubscription
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let mutationError {
                    Section {
                        Text(mutationError)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                    }
                }

                // 1. Reviewers (PR only)
                if case .pullRequest(let prBinding) = mode {
                    let pr = prBinding.wrappedValue
                    Section {
                        if pr.reviewers.isEmpty {
                            Text("No reviews")
                                .foregroundStyle(PrimerPalette.fgMuted)
                        } else {
                            ForEach(pr.reviewers) { rev in
                                HStack(spacing: 10) {
                                    AsyncImage(url: rev.avatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasCard)
                                        }
                                    }
                                    .frame(width: 24, height: 24)
                                    .clipShape(.circle)
                                    Text(rev.login)
                                        .font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    Text(rev.state.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                                        .font(.caption)
                                        .foregroundStyle(
                                            rev.state == .changesRequested
                                                ? PrimerPalette.fgDanger
                                                : (rev.state == .approved ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                                        )
                                }
                            }
                        }
                    } header: {
                        sectionHeaderWithEdit("Reviewers", canEdit: viewerCanEditReviewers) {
                            showReviewerPicker = true
                        }
                    }
                }

                // 2. Assignees
                Section {
                    if currentAssignees.isEmpty {
                        HStack {
                            Text("No one assigned")
                                .foregroundStyle(PrimerPalette.fgMuted)
                            Spacer()
                            if viewerCanEditMetadata && !sessionStore.activeLogin.isEmpty {
                                Button("Assign yourself") {
                                    Task { await assignSelf() }
                                }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgAccent)
                            }
                        }
                    } else {
                        ForEach(currentAssignees) { user in
                            HStack(spacing: 10) {
                                AsyncImage(url: user.avatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 24, height: 24)
                                .clipShape(.circle)
                                Text(user.login)
                                    .font(.system(size: 15, weight: .medium))
                            }
                        }
                    }
                } header: {
                    sectionHeaderWithEdit("Assignees", canEdit: viewerCanEditMetadata) {
                        showAssigneePicker = true
                    }
                }

                // 3. Labels
                Section {
                    if currentLabels.isEmpty {
                        Text("None yet")
                            .foregroundStyle(PrimerPalette.fgMuted)
                    } else {
                        FlowLabelLayout(spacing: 6) {
                            ForEach(currentLabels) { lbl in
                                IssueLabelPill(name: lbl.name, colorHex: lbl.colorHex)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    sectionHeaderWithEdit("Labels", canEdit: viewerCanEditMetadata) {
                        showLabelPicker = true
                    }
                }

                // 4. Milestone
                Section("Milestone") {
                    HStack {
                        OcticonView(name: "milestone", size: 16)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text(currentMilestone ?? "No milestone")
                            .foregroundStyle(currentMilestone == nil ? PrimerPalette.fgMuted : PrimerPalette.fgDefault)
                    }
                }

                // 5. Branch Info (PR only)
                if case .pullRequest(let prBinding) = mode {
                    let pr = prBinding.wrappedValue
                    Section("Branches") {
                        Button {
                            UIPasteboard.general.string = pr.headRefName
                            HapticFeedback.selection()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Head branch")
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(pr.headRefName)
                                        .font(ZitTypography.mono(13.5, weight: .medium))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                }
                                Spacer()
                                OcticonView(name: "copy", size: 15)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Base branch")
                                    .font(.caption)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(pr.baseRefName)
                                    .font(ZitTypography.mono(13.5, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }
                            Spacer()
                            if let sha = pr.headSHA {
                                Text(String(sha.prefix(7)))
                                    .font(ZitTypography.mono(12))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                    }
                }

                // 6. Linked Issues / Pull Requests
                let linkedItems: (title: String, targets: [CrossReferenceTarget]) = {
                    switch mode {
                    case .pullRequest(let b): ("Linked issues", b.wrappedValue.closingIssues)
                    case .issue(let b): ("Linked pull requests", b.wrappedValue.linkedPullRequests)
                    }
                }()
                if !linkedItems.targets.isEmpty {
                    Section(linkedItems.title) {
                        ForEach(linkedItems.targets) { target in
                            Button {
                                onSelectTarget?(target)
                            } label: {
                                CrossReferenceCardRow(target: target, currentOwner: owner, currentRepo: repo)
                            }
                        }
                    }
                }

                // 7. Notifications & State Actions
                if sessionStore.isAuthenticated {
                    Section("Actions") {
                        if let nodeID = subjectNodeID, !nodeID.isEmpty {
                            let isSub = currentSubscription.uppercased() == "SUBSCRIBED"
                            Button {
                                Task { await toggleSubscription(nodeID: nodeID, currentlySubscribed: isSub) }
                            } label: {
                                Label(
                                    isSub ? "Unsubscribe from notifications" : "Subscribe to notifications",
                                    systemImage: isSub ? "bell.slash" : "bell"
                                )
                            }
                        }

                        if case .pullRequest(let prBinding) = mode,
                           prBinding.wrappedValue.state == "OPEN",
                           prBinding.wrappedValue.viewerCanUpdate,
                           let nodeID = prBinding.wrappedValue.nodeID {
                            let isDraft = prBinding.wrappedValue.isDraft
                            Button {
                                Task { await toggleDraft(nodeID: nodeID, nextDraft: !isDraft) }
                            } label: {
                                Label(
                                    isDraft ? "Ready for review" : "Convert to draft",
                                    systemImage: isDraft ? "eye" : "doc.text"
                                )
                            }
                            .disabled(isMutatingState)
                        }

                        if viewerCanToggleOpenClose {
                            let isOpen: Bool = {
                                switch mode {
                                case .pullRequest(let b): b.wrappedValue.state == "OPEN"
                                case .issue(let b): b.wrappedValue.state == "OPEN"
                                }
                            }()
                            Button(role: isOpen ? .destructive : nil) {
                                Task { await toggleOpenClose(currentlyOpen: isOpen) }
                            } label: {
                                Label(
                                    isOpen
                                        ? "Close \(isPullRequest ? "Pull Request" : "Issue")"
                                        : "Reopen \(isPullRequest ? "Pull Request" : "Issue")",
                                    systemImage: isOpen ? "xmark.circle" : "arrow.uturn.backward.circle"
                                )
                            }
                            .disabled(isMutatingState)
                        }
                    }
                }
            }
            .navigationTitle("\(isPullRequest ? "Pull Request" : "Issue") #\(String(number))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .accessibilityLabel("Done")
                }
            }
            .sheet(isPresented: $showLabelPicker) {
                LabelPickerSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    selectedNames: Set(currentLabels.map(\.name)),
                    onSaved: { updatedLabels in
                        switch mode {
                        case .pullRequest(let b): b.wrappedValue.labels = updatedLabels
                        case .issue(let b): b.wrappedValue.labels = updatedLabels
                        }
                        onDidMutate?()
                    }
                )
            }
            .sheet(isPresented: $showAssigneePicker) {
                AssigneePickerSheet(
                    owner: owner,
                    repo: repo,
                    number: number,
                    selectedLogins: Set(currentAssignees.map(\.login)),
                    onSaved: { updatedAssignees in
                        switch mode {
                        case .pullRequest(let b): b.wrappedValue.assignees = updatedAssignees
                        case .issue(let b): b.wrappedValue.assignees = updatedAssignees
                        }
                        onDidMutate?()
                    }
                )
            }
            .sheet(isPresented: $showReviewerPicker) {
                if case .pullRequest(let prBinding) = mode {
                    ReviewerPickerSheet(
                        owner: owner,
                        repo: repo,
                        number: number,
                        prAuthorLogin: prBinding.wrappedValue.authorLogin,
                        existingReviewers: prBinding.wrappedValue.reviewers.map(\.login),
                        onRequested: {
                            onDidMutate?()
                        }
                    )
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sectionHeaderWithEdit(_ title: String, canEdit: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if canEdit {
                Button("Edit", action: action)
                    .font(.footnote.weight(.semibold))
                    .textCase(nil)
            }
        }
    }

    private func assignSelf() async {
        mutationError = nil
        do {
            let next = try await GitHubAPIClient.shared.updateIssueAssignees(
                owner: owner,
                name: repo,
                number: number,
                assignees: [sessionStore.activeLogin]
            )
            switch mode {
            case .pullRequest(let b): b.wrappedValue.assignees = next
            case .issue(let b): b.wrappedValue.assignees = next
            }
            HapticFeedback.success()
            onDidMutate?()
        } catch {
            mutationError = error.localizedDescription
        }
    }

    private func toggleSubscription(nodeID: String, currentlySubscribed: Bool) async {
        mutationError = nil
        do {
            let next = try await GitHubAPIClient.shared.setSubscribableState(
                subjectNodeID: nodeID,
                subscribed: !currentlySubscribed
            )
            switch mode {
            case .pullRequest(let b): b.wrappedValue.viewerSubscription = next
            case .issue(let b): b.wrappedValue.viewerSubscription = next
            }
            HapticFeedback.selection()
        } catch {
            mutationError = error.localizedDescription
        }
    }

    private func toggleDraft(nodeID: String, nextDraft: Bool) async {
        isMutatingState = true
        mutationError = nil
        do {
            let confirmed = try await GitHubAPIClient.shared.setPullRequestDraftState(
                pullRequestNodeID: nodeID,
                isDraft: nextDraft
            )
            if case .pullRequest(let b) = mode {
                b.wrappedValue.isDraft = confirmed
            }
            HapticFeedback.success()
            onDidMutate?()
        } catch {
            mutationError = error.localizedDescription
        }
        isMutatingState = false
    }

    private func toggleOpenClose(currentlyOpen: Bool) async {
        isMutatingState = true
        mutationError = nil
        do {
            try await GitHubAPIClient.shared.setIssueOrPullRequestOpenState(
                owner: owner,
                name: repo,
                number: number,
                isPR: isPullRequest,
                isOpen: !currentlyOpen
            )
            switch mode {
            case .pullRequest(let b): b.wrappedValue.state = currentlyOpen ? "CLOSED" : "OPEN"
            case .issue(let b): b.wrappedValue.state = currentlyOpen ? "CLOSED" : "OPEN"
            }
            HapticFeedback.success()
            onDidMutate?()
            dismiss()
        } catch {
            mutationError = error.localizedDescription
        }
        isMutatingState = false
    }
}

// MARK: - Picker Sheets for Labels, Assignees, and Reviewers

struct LabelPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repo: String
    let number: Int
    @State var selectedNames: Set<String>
    var onSaved: ([GitHubLabel]) -> Void

    @State private var allLabels: [GitHubLabel] = []
    @State private var isLoading: Bool = true
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                } else if allLabels.isEmpty {
                    ContentUnavailableView("No Labels", systemImage: "tag")
                } else {
                    List(allLabels) { lbl in
                        let selected = selectedNames.contains(lbl.name)
                        Button {
                            HapticFeedback.selection()
                            if selected { selectedNames.remove(lbl.name) }
                            else { selectedNames.insert(lbl.name) }
                        } label: {
                            HStack {
                                IssueLabelPill(name: lbl.name, colorHex: lbl.colorHex)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Edit Labels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            isSaving = true
                            if let updated = try? await GitHubAPIClient.shared.replaceIssueLabels(
                                owner: owner,
                                name: repo,
                                number: number,
                                labels: Array(selectedNames)
                            ) {
                                HapticFeedback.success()
                                onSaved(updated)
                                dismiss()
                            }
                            isSaving = false
                        }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .disabled(isSaving)
                }
            }
            .task {
                allLabels = await GitHubAPIClient.shared.fetchRepoLabels(owner: owner, name: repo)
                isLoading = false
            }
        }
    }
}

struct AssigneePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repo: String
    let number: Int
    @State var selectedLogins: Set<String>
    var onSaved: ([GitHubActorChip]) -> Void

    @State private var candidates: [GitHubActorChip] = []
    @State private var isLoading: Bool = true
    @State private var isSaving: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                } else if candidates.isEmpty {
                    ContentUnavailableView("No Assignable Users", systemImage: "person.2")
                } else {
                    List(candidates) { user in
                        let selected = selectedLogins.contains(user.login)
                        Button {
                            HapticFeedback.selection()
                            if selected { selectedLogins.remove(user.login) }
                            else { selectedLogins.insert(user.login) }
                        } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: user.avatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 26, height: 26)
                                .clipShape(.circle)
                                Text(user.login)
                                    .font(.system(size: 15, weight: .medium))
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Edit Assignees")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            isSaving = true
                            if let updated = try? await GitHubAPIClient.shared.updateIssueAssignees(
                                owner: owner,
                                name: repo,
                                number: number,
                                assignees: Array(selectedLogins)
                            ) {
                                HapticFeedback.success()
                                onSaved(updated)
                                dismiss()
                            }
                            isSaving = false
                        }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .disabled(isSaving)
                }
            }
            .task {
                candidates = await GitHubAPIClient.shared.fetchRepoAssignableUsers(owner: owner, name: repo)
                isLoading = false
            }
        }
    }
}

struct ReviewerPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repo: String
    let number: Int
    let prAuthorLogin: String
    let existingReviewers: [String]
    var onRequested: () async -> Void

    @State private var candidates: [GitHubActorChip] = []
    @State private var selectedLogins: Set<String> = []
    @State private var isLoading: Bool = true
    @State private var isSaving: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                } else if candidates.isEmpty {
                    ContentUnavailableView("No Eligible Reviewers", systemImage: "person.badge.plus")
                } else {
                    List(candidates) { user in
                        let selected = selectedLogins.contains(user.login)
                        Button {
                            HapticFeedback.selection()
                            if selected { selectedLogins.remove(user.login) }
                            else { selectedLogins.insert(user.login) }
                        } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: user.avatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 26, height: 26)
                                .clipShape(.circle)
                                Text(user.login)
                                    .font(.system(size: 15, weight: .medium))
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Request Reviewers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            isSaving = true
                            try? await GitHubAPIClient.shared.requestPullRequestReviewers(
                                owner: owner,
                                name: repo,
                                number: number,
                                reviewers: Array(selectedLogins)
                            )
                            HapticFeedback.success()
                            await onRequested()
                            isSaving = false
                            dismiss()
                        }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Request").fontWeight(.semibold) }
                    }
                    .disabled(isSaving || selectedLogins.isEmpty)
                }
            }
            .task {
                let raw = await GitHubAPIClient.shared.fetchRepoAssignableUsers(owner: owner, name: repo)
                candidates = raw.filter { $0.login.caseInsensitiveCompare(prAuthorLogin) != .orderedSame }
                selectedLogins = Set(existingReviewers)
                isLoading = false
            }
        }
    }
}
