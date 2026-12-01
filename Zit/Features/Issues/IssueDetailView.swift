import SwiftUI

struct IssueDetailView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let owner: String
    let repo: String
    let number: Int
    @Binding var navigationPath: NavigationPath

    @State private var issue: GitHubIssueSummary?
    @State private var timeline: [TimelineItem] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var showCommentSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                if isLoading && issue == nil {
                    ProgressView()
                        .padding(.top, 90)
                        .frame(maxWidth: .infinity)
                } else if let issue {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 14) {
                            Button {
                                navigationPath.append(ZitRoute.repositoryDetail(owner: owner, name: repo))
                            } label: {
                                HStack(spacing: 8) {
                                    AsyncImage(url: issue.repoOwnerAvatarURL) { phase in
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

                            Text(issue.title)
                                .font(ZitTypography.title(22))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            IssuePRStatePill(kind: issue.state == "CLOSED" ? .issueClosed : .issueOpen)
                        }
                        .padding(16)

                        Divider().background(PrimerPalette.hairline)

                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                AsyncImage(url: issue.authorAvatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 38, height: 38)
                                .clipShape(.circle)

                                HStack(spacing: 5) {
                                    Text(issue.authorLogin)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text("· \(RelativeTimeFormatter.compactString(from: issue.createdAt))")
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                Spacer()
                                AuthorAssociationPill(association: issue.authorAssociation)
                            }

                            if !issue.bodyMarkdown.isEmpty {
                                GitHubMarkdownView(markdown: issue.bodyMarkdown)
                            }

                            HStack(spacing: 8) {
                                ZStack {
                                    Circle()
                                        .fill(PrimerPalette.canvasCard)
                                        .frame(width: 32, height: 32)
                                    OcticonView(name: "smiley", size: 16)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                ForEach(issue.reactions) { reaction in
                                    Text("\(reaction.displayEmoji) \(reaction.count)")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(PrimerPalette.canvasCard, in: .capsule)
                                }
                            }
                        }
                        .padding(16)

                        Rectangle()
                            .fill(Color.black.opacity(0.35))
                            .frame(height: 10)
                            .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
                            .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }

                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(timeline) { ev in
                                TimelineEventRowView(item: ev)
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
                    Text(issue?.title ?? "#\(number)")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    Text("\(owner)/\(repo)")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let url = URL(string: "https://github.com/\(owner)/\(repo)/issues/\(number)") {
                    ShareLink(item: url) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
        .sheet(isPresented: $showCommentSheet) {
            CommentComposerSheet(owner: owner, repo: repo, number: number) { newItem in
                timeline.append(newItem)
            }
        }
        .sheet(isPresented: $showInfoSheet) {
            if let issue {
                MetadataInspectorSheet(
                    title: "Issue #\(issue.number)",
                    labels: issue.labels,
                    author: issue.authorLogin,
                    createdAt: issue.createdAt
                )
            }
        }
        .task(id: "\(owner)/\(repo)#\(number)") {
            await loadIssue(bypassCache: false)
        }
    }

    private func loadIssue(bypassCache: Bool) async {
        isLoading = true
        do {
            let res = try await GitHubAPIClient.shared.fetchIssueDetail(owner: owner, name: repo, number: number, bypassCache: bypassCache)
            self.issue = res.issue
            self.timeline = res.timeline
            self.errorMessage = nil
            sessionStore.recordRecentItem(
                RecentActivityItem(
                    id: "\(owner)/\(repo)#\(number)",
                    kind: res.issue.state == "CLOSED" ? .issueClosed : .issueOpen,
                    owner: owner,
                    repo: repo,
                    number: number,
                    title: res.issue.title,
                    subtitle: nil,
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
