import SwiftUI
import UIKit

/// Active presentation descriptor for `NativeCommentComposerSheet` (New Comment, Quote Reply, or Edit Comment).
struct ActiveCommentComposerRequest: Identifiable {
    let id = UUID()
    let mode: NativeCommentComposerSheet.ComposerMode
    let initialMarkdown: String
    let editingTimelineItemID: String?
}

/// 100% IPA-identical Pull Request Detail View:
/// Header + state & copyable branch pills, GFM `bodyHTML` description with inline Issue/PR unfurls & reactions,
/// `Linked issues` (`Closes #821`), `Changes` diff viewer, accurate `Checks` status & MergeBox,
/// full interactive Conversation Timeline (accurate commit check states, tappable cross-reference cards,
/// comment `•••` quote/edit/delete menu), and `NativeCommentComposerSheet` with full Markdown toolbar!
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
    @State private var checksExpanded: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    @State private var showDiffSheet: Bool = false
    @State private var composerRequest: ActiveCommentComposerRequest?
    @State private var showInfoSheet: Bool = false
    @State private var isMerging: Bool = false

    private var effectiveChecksRollupState: ChecksStatusRowPill.State? {
        if let explicit = pr?.checksState {
            return explicit
        }
        guard !checks.isEmpty else { return nil }
        let anyFailed = checks.contains { ["failure", "cancelled", "timed_out", "action_required", "startup_failure"].contains(($0.conclusion ?? "").lowercased()) }
        if anyFailed { return .failing }
        let anyPending = checks.contains { $0.status.lowercased() != "completed" }
        if anyPending { return .pending }
        return .passing
    }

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

                        if !pr.closingIssues.isEmpty {
                            thickSectionDivider
                            linkedIssuesSection(pr.closingIssues)
                        }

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

            if let pr {
                FloatingDetailActionsCluster(
                    onComment: {
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: true),
                            initialMarkdown: "",
                            editingTimelineItemID: nil
                        )
                    },
                    onInfo: { showInfoSheet = true }
                )
                .padding(.trailing, 16)
                .padding(.bottom, 16)
                .accessibilityElement(children: .contain)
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
                        composerRequest = ActiveCommentComposerRequest(
                            mode: .newIssueOrPRComment(isPullRequest: true),
                            initialMarkdown: "",
                            editingTimelineItemID: nil
                        )
                    } label: {
                        Label("New Comment", systemImage: "bubble.left")
                    }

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
        .sheet(isPresented: $showDiffSheet) {
            PullRequestDiffBrowserSheet(owner: owner, repo: repo, number: number, files: diffFiles)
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
            if let pr {
                MetadataInspectorSheet(
                    title: "Pull Request #\(String(pr.number))",
                    labels: pr.labels,
                    author: pr.authorLogin,
                    createdAt: pr.createdAt,
                    linkedTargetsTitle: "Linked issues",
                    linkedTargets: pr.closingIssues,
                    onSelectTarget: { target in
                        showInfoSheet = false
                        openCrossReferenceTarget(target)
                    }
                )
            }
        }
        .task(id: "\(owner)/\(repo)#\(number)") {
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

                    Text(verbatim: "\(owner) / \(repo) #\(number)")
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
                    Button {
                        UIPasteboard.general.string = pr.headRefName
                        HapticFeedback.selection()
                    } label: {
                        HStack(spacing: 5) {
                            Text(pr.headRefName)
                                .font(ZitTypography.mono(13, weight: .medium))
                                .lineLimit(1)
                            OcticonView(name: "copy", size: 12)
                        }
                        .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color(red: 0.122, green: 0.435, blue: 0.922).opacity(0.16))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color(red: 0.122, green: 0.435, blue: 0.922).opacity(0.28), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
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
                        Text("· \(RelativeTimeFormatter.compactString(from: prData.createdAt))")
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
                    knownReferences: knownReferences,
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

            NativeReactionBarView(
                subjectNodeID: prData.nodeID,
                reactions: reactionsBinding
            )
        }
        .padding(16)
    }

    // MARK: - Linked Issues (`closingIssuesReferences` — e.g. `Closes #821`)

    private func linkedIssuesSection(_ targets: [CrossReferenceTarget]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                OcticonView(name: "issue-opened", size: 16)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("Linked issues")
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
        let rollup = effectiveChecksRollupState
        return VStack(alignment: .leading, spacing: 0) {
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

            // Checks Accordion Row — strictly reflects real `rollup` state (never fake green!)
            Button {
                guard !checks.isEmpty else { return }
                HapticFeedback.selection()
                withAnimation(FluidMotion.standard) {
                    checksExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    switch rollup {
                    case .failing:
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(PrimerPalette.fgDanger)
                    case .pending:
                        Image(systemName: "clock.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(PrimerPalette.fgAttention)
                    case .passing:
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(PrimerPalette.fgOpen)
                    case nil:
                        Image(systemName: "minus.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    Text("Checks")
                        .font(.system(size: 16))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    if !checks.isEmpty {
                        Text("(\(checks.count))")
                            .font(.subheadline)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    } else if rollup == nil {
                        Text("· None")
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
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if checksExpanded {
                VStack(spacing: 6) {
                    ForEach(checks) { run in
                        Button {
                            Task { await openCheckRun(run) }
                        } label: {
                            HStack(spacing: 10) {
                                checkRunStatusIcon(run)
                                Text(run.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)
                                Spacer()
                                if let dur = run.durationSeconds {
                                    Text(RelativeTimeFormatter.durationString(seconds: dur))
                                        .font(ZitTypography.mono(12))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 28)
                            .padding(.vertical, 6)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 10)
            }

            Divider().background(PrimerPalette.hairline).padding(.leading, 45)

            // MergeBox status row (`GitHubUI.framework` `Localizable.strings` + `photo_10_22-33-50.jpg` parity)
            let mergeSpec = Self.resolveMergeBoxStatus(
                pr: pr,
                rollup: rollup,
                isAuthenticated: sessionStore.isAuthenticated
            )
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: mergeSpec.iconName)
                    .font(.system(size: 18))
                    .foregroundStyle(mergeSpec.iconColor)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(mergeSpec.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    if let sub = mergeSpec.subtitle {
                        Text(sub)
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    if mergeSpec.showMergeButton {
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
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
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
        if (pr.reviewDecision ?? "").uppercased() == "CHANGES_REQUESTED" {
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Merging is blocked", "Changes requested by reviewers.", false)
        }
        if rollup == .failing {
            let sub = pr.viewerCanMerge
                ? "Some checks did not pass."
                : "Some checks did not pass."
            return ("xmark.circle.fill", PrimerPalette.fgDanger, "Checks failing", sub, false)
        }
        if rollup == .pending {
            return ("clock.fill", PrimerPalette.fgAttention, "Checks pending", "Waiting on checks to complete.", false)
        }
        if pr.viewerCanMerge && isAuthenticated {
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
            navigationPath.append(
                ZitRoute.workflowJobLogs(
                    owner: owner,
                    name: repo,
                    runTitle: run.workflowName ?? pr?.title ?? repo,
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
                .font(.system(size: 14))
        } else if ["failure", "cancelled", "timed_out", "action_required"].contains(conc) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(PrimerPalette.fgDanger)
                .font(.system(size: 14))
        } else if conc == "success" {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(PrimerPalette.fgOpen)
                .font(.system(size: 14))
        } else {
            Image(systemName: "slash.circle")
                .foregroundStyle(PrimerPalette.fgMuted)
                .font(.system(size: 14))
        }
    }

    private var conversationTimelineSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Conversation")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.top, 16)

            ForEach(Array(timeline.enumerated()), id: \.element.id) { idx, item in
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
                            mode: .editIssueOrPRComment(commentDatabaseID: commentDBID, isPullRequest: true),
                            initialMarkdown: currentMarkdown,
                            editingTimelineItemID: item.id
                        )
                    },
                    onDeleteComment: { commentDBID in
                        Task { await deleteComment(commentDatabaseID: commentDBID, timelineID: item.id) }
                    }
                )
            }
        }
        .padding(.horizontal, 16)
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

    private func loadDetail(bypassCache: Bool) async {
        isLoading = true
        do {
            let bundle = try await GitHubAPIClient.shared.fetchPullRequestDetail(owner: owner, name: repo, number: number, bypassCache: bypassCache)
            self.pr = bundle.pr
            self.checks = bundle.checks
            self.timeline = bundle.timeline
            self.diffFiles = bundle.files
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

/// Shared Timeline Event renderer matching `github.ipa` (`photo_10`, `photo_11`, `photo_16` of `22-33-50`).
struct TimelineEventRowView: View {
    @Binding var item: TimelineItem
    var repoOwner: String = ""
    var repoName: String = ""
    var knownReferences: [CrossReferenceTarget] = []
    var onNavigate: ((ZitRoute) -> Void)? = nil
    var onQuoteReply: ((String) -> Void)? = nil
    var onEditComment: ((Int, String) -> Void)? = nil
    var onDeleteComment: ((Int) -> Void)? = nil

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
                            reactions: updated,
                            viewerCanUpdate: viewerCanUpdate,
                            viewerCanDelete: viewerCanDelete
                        )
                    )
                }
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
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
                        .frame(width: 32, height: 32)
                        .clipShape(.circle)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(author)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Text("· \(RelativeTimeFormatter.compactString(from: createdAt))")
                                .font(.system(size: 14))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        AuthorAssociationPill(association: association)
                    }

                    Spacer()

                    Menu {
                        Button {
                            onQuoteReply?(body)
                        } label: {
                            Label("Quote reply", systemImage: "text.quote")
                        }

                        Button {
                            UIPasteboard.general.string = body
                            HapticFeedback.selection()
                        } label: {
                            Label("Copy text", systemImage: "doc.on.doc")
                        }

                        if viewerCanUpdate, let dbID = databaseID {
                            Button {
                                onEditComment?(dbID, body)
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
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .frame(width: 28, height: 28)
                    }
                }

                GitHubMarkdownView(
                    markdown: body,
                    bodyHTML: bodyHTML,
                    owner: repoOwner,
                    repo: repoName,
                    knownReferences: knownReferences,
                    onOpenRoute: onNavigate
                )

                NativeReactionBarView(subjectNodeID: nodeID, reactions: commentReactionsBinding)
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

        case .commit(let sha, let fullSHA, let message, let authorAvatarURL, let checkState, _):
            Button {
                if !repoOwner.isEmpty && !repoName.isEmpty {
                    onNavigate?(.repoCommitDetail(owner: repoOwner, name: repoName, sha: fullSHA ?? sha))
                }
            } label: {
                HStack(spacing: 10) {
                    OcticonView(name: "git-commit", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)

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
                .padding(.vertical, 5)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

        case .labeled(let actor, let label, let isRemoved, _):
            HStack(spacing: 8) {
                OcticonView(name: "tag", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text(actor)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text(isRemoved ? "removed" : "added")
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
                IssueLabelPill(name: label.name, colorHex: label.colorHex)
                Spacer()
            }
            .padding(.vertical, 3)

        case .assigned(let actor, let assignee, let isUnassigned, _):
            HStack(spacing: 10) {
                OcticonView(name: "person", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                if !isUnassigned && actor.caseInsensitiveCompare(assignee) == .orderedSame {
                    Text(Self.actorActionAttributedText(actor: actor, action: " self-assigned this"))
                        .font(.system(size: 14.5))
                } else {
                    Text(Self.actorActionAttributedText(actor: actor, action: isUnassigned ? " unassigned @\(assignee)" : " assigned @\(assignee)"))
                        .font(.system(size: 14.5))
                }
                Spacer()
            }
            .padding(.vertical, 3)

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
                HStack(spacing: 10) {
                    OcticonView(name: "cross-reference", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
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
                .padding(.leading, 24)
            }
            .padding(.vertical, 4)

        case .connectedReference(let actor, let target, let isUnlinked, _):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    OcticonView(name: "cross-reference", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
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
                .padding(.leading, 24)
            }
            .padding(.vertical, 4)

        case .referencedByCommit(let actor, let commitSHA, let commitRepo, _):
            let parts = commitRepo.split(separator: "/").map(String.init)
            let cOwner = parts.first ?? repoOwner
            let cRepo = parts.dropFirst().first ?? repoName

            Button {
                if !cOwner.isEmpty && !cRepo.isEmpty {
                    onNavigate?(.repoCommitDetail(owner: cOwner, name: cRepo, sha: commitSHA))
                }
            } label: {
                HStack(spacing: 10) {
                    OcticonView(name: "cross-reference", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text(Self.actorActionAttributedText(actor: actor, action: " referenced this in commit "))
                        .font(.system(size: 14.5))
                    Text(String(commitSHA.prefix(7)))
                        .font(ZitTypography.mono(13, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgAccent)
                    Spacer()
                }
                .padding(.vertical, 4)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

        case .review(let author, _, let state, let body, let bodyHTML, _):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    OcticonView(
                        name: state == "APPROVED" ? "check" : (state == "CHANGES_REQUESTED" ? "file-diff" : "eye"),
                        size: 15
                    )
                    .foregroundStyle(
                        state == "APPROVED"
                            ? PrimerPalette.fgOpen
                            : (state == "CHANGES_REQUESTED" ? PrimerPalette.fgDanger : PrimerPalette.fgMuted)
                    )
                    Text("\(author) \(Self.humanizeReviewVerb(state))")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
                if !body.isEmpty || !(bodyHTML?.isEmpty ?? true) {
                    GitHubMarkdownView(
                        markdown: body,
                        bodyHTML: bodyHTML,
                        owner: repoOwner,
                        repo: repoName,
                        onOpenRoute: onNavigate
                    )
                    .padding(.leading, 22)
                }
            }
            .padding(.vertical, 4)

        case .stateChange(let actor, let action, _):
            HStack(spacing: 10) {
                OcticonView(
                    name: action == "merged" ? "git-merge" : (action == "reopened" ? "issue-reopened" : "issue-closed"),
                    size: 15
                )
                .foregroundStyle(
                    action == "merged"
                        ? PrimerPalette.fgDone
                        : (action == "reopened" ? PrimerPalette.fgOpen : PrimerPalette.fgDone)
                )
                Text(Self.actorActionAttributedText(actor: actor, action: " \(action) this"))
                    .font(.system(size: 14.5))
                Spacer()
            }
            .padding(.vertical, 3)
        }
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

struct MetadataInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let labels: [GitHubLabel]
    let author: String
    let createdAt: Date?
    var linkedTargetsTitle: String = "Linked Items"
    var linkedTargets: [CrossReferenceTarget] = []
    var onSelectTarget: ((CrossReferenceTarget) -> Void)? = nil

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
                if !linkedTargets.isEmpty {
                    Section(linkedTargetsTitle) {
                        ForEach(linkedTargets) { target in
                            Button {
                                onSelectTarget?(target)
                            } label: {
                                HStack(spacing: 10) {
                                    OcticonView(
                                        name: target.isPullRequest ? "git-pull-request" : "issue-opened",
                                        size: 16
                                    )
                                    .foregroundStyle(target.state == "OPEN" ? PrimerPalette.fgOpen : PrimerPalette.fgDone)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(target.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                        Text(verbatim: "\(target.repoFullName)#\(target.number)")
                                            .font(.caption)
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }
                                    Spacer()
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
        .presentationDetents([.medium, .large])
    }
}
