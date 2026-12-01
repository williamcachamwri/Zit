import SwiftUI

/// Exact match to Screenshot #3 (`Discussions`: `Created by me ⌄`, `Unanswered`, `Sort: New ⌄`,
/// speech bubble category icon, `owner / repo #number`, relative timestamp, bold Unicode title,
/// and `↑ 1` blue upvote pill + `💬 5` comment pill).
struct DiscussionsListView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    var repoScope: String? = nil
    @Binding var navigationPath: NavigationPath

    @State private var unansweredOnly: Bool = false
    @State private var sortMode: String = "New"
    @State private var discussions: [GitHubDiscussion] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        LiquidGlassFilterPill(title: "Created by me", isActive: true, hasDropdown: true) {}

                        LiquidGlassFilterPill(title: "Unanswered", isActive: unansweredOnly, hasDropdown: false) {
                            unansweredOnly.toggle()
                        }

                        Menu {
                            Button("New") { sortMode = "New" }
                            Button("Top") {
                                sortMode = "Top"
                                discussions.sort { $0.upvoteCount > $1.upvoteCount }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text("Sort: \(sortMode)")
                                    .font(.system(size: 14, weight: .medium))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }

            Divider().background(PrimerPalette.hairline)

            ScrollView {
                if isLoading && discussions.isEmpty {
                    ProgressView()
                        .padding(.top, 80)
                        .frame(maxWidth: .infinity)
                } else if discussions.isEmpty {
                    ContentUnavailableView(
                        "No Discussions",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(errorMessage ?? "No public discussions found across @\(login)'s repositories.")
                    )
                    .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(discussions.enumerated()), id: \.element.id) { idx, disc in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(ZitRoute.discussionDetail(discussion: disc))
                            } label: {
                                discussionRow(disc, index: idx)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                            if idx + 1 < discussions.count {
                                Divider()
                                    .background(PrimerPalette.hairline)
                                    .padding(.leading, 50)
                            }
                        }
                    }
                    .padding(.bottom, 100)
                }
            }
            .refreshable {
                await loadDiscussions(bypassCache: true)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Discussions")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .task(id: "\(unansweredOnly)-\(repoScope ?? "")") {
            await loadDiscussions(bypassCache: false)
        }
    }

    private func discussionRow(_ d: GitHubDiscussion, index: Int) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(d.categoryEmoji)
                .font(.system(size: 18))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: "\(d.repoOwner) / \(d.repoName) #\(d.number)")
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                    Spacer()
                    Text(RelativeTimeFormatter.compactString(from: d.updatedAt ?? d.createdAt))
                        .font(.system(size: 14))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text(d.title)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 8) {
                    DiscussionUpvotePill(count: d.upvoteCount, isUpvoted: d.viewerHasUpvoted) {
                        Task { await toggleUpvote(at: index) }
                    }
                    CommentCountRowPill(count: d.commentsCount)

                    if d.isAnswered {
                        ChecksStatusRowPill(label: "Answered", state: .passing)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }

    private func loadDiscussions(bypassCache: Bool) async {
        isLoading = true
        do {
            discussions = try await GitHubAPIClient.shared.fetchDiscussions(
                login: login,
                repoScope: repoScope,
                unansweredOnly: unansweredOnly,
                bypassCache: bypassCache
            )
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func toggleUpvote(at index: Int) async {
        guard discussions.indices.contains(index) else { return }
        let target = discussions[index]
        if let newCount = try? await GitHubAPIClient.shared.toggleDiscussionUpvote(
            nodeID: target.id,
            currentlyUpvoted: target.viewerHasUpvoted
        ) {
            discussions[index].viewerHasUpvoted.toggle()
            discussions[index].upvoteCount = newCount
        }
    }
}

struct DiscussionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State var discussion: GitHubDiscussion
    @Binding var navigationPath: NavigationPath
    @State private var comments: [GitHubDiscussionComment] = []
    @State private var isLoading: Bool = true
    @State private var showReplySheet: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("\(discussion.categoryEmoji) \(discussion.categoryName)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgAccent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(PrimerPalette.canvasElevated, in: .capsule)
                            Spacer()
                            DiscussionUpvotePill(count: discussion.upvoteCount, isUpvoted: discussion.viewerHasUpvoted)
                        }

                        Text(discussion.title)
                            .font(ZitTypography.title(22))
                            .foregroundStyle(PrimerPalette.fgDefault)

                        Text("Started by @\(discussion.authorLogin) in \(discussion.repoOwner)/\(discussion.repoName)")
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    Divider().background(PrimerPalette.hairline)

                    if !discussion.bodyMarkdown.isEmpty {
                        GitHubMarkdownView(
                            markdown: discussion.bodyMarkdown,
                            bodyHTML: discussion.bodyHTML,
                            owner: discussion.repoOwner,
                            repo: discussion.repoName,
                            onOpenRoute: { navigationPath.append($0) }
                        )
                    }

                    Divider().background(PrimerPalette.hairline)

                    Text("Replies (\(comments.count))")
                        .font(.headline)
                        .foregroundStyle(PrimerPalette.fgDefault)

                    if isLoading {
                        ProgressView()
                    } else {
                        ForEach(comments) { c in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("@\(c.authorLogin)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    if c.isAnswer {
                                        ChecksStatusRowPill(label: "Accepted Answer", state: .passing)
                                    }
                                    Spacer()
                                    Text(RelativeTimeFormatter.compactString(from: c.createdAt))
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                GitHubMarkdownView(
                                    markdown: c.bodyMarkdown,
                                    bodyHTML: c.bodyHTML,
                                    owner: discussion.repoOwner,
                                    repo: discussion.repoName,
                                    onOpenRoute: { navigationPath.append($0) }
                                )
                            }
                            .padding(14)
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 110)
            }

            Button {
                HapticFeedback.tap()
                showReplySheet = true
            } label: {
                HStack(spacing: 7) {
                    OcticonView(name: "comment", size: 16)
                    Text("Reply")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(TactilePressStyle())
            .padding(.trailing, 16)
            .padding(.bottom, 16)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(Text(verbatim: "#\(discussion.number)"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .sheet(isPresented: $showReplySheet) {
            NativeCommentComposerSheet(
                owner: discussion.repoOwner,
                repo: discussion.repoName,
                number: discussion.number,
                contextTitle: discussion.title,
                mode: .discussionReply(discussionNodeID: discussion.id),
                onPostedDiscussionComment: { reply in
                    comments.append(reply)
                }
            )
        }
        .refreshable {
            comments = await GitHubAPIClient.shared.fetchDiscussionComments(
                owner: discussion.repoOwner,
                name: discussion.repoName,
                number: discussion.number,
                bypassCache: true
            )
        }
        .task {
            comments = await GitHubAPIClient.shared.fetchDiscussionComments(
                owner: discussion.repoOwner,
                name: discussion.repoName,
                number: discussion.number
            )
            isLoading = false
        }
    }
}
