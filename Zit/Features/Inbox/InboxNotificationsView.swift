import SwiftUI

struct InboxNotificationsView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var unreadOnly: Bool = false
    @State private var participatingOnly: Bool = false
    @State private var threads: [GitHubNotificationThread] = []
    @State private var isLoading: Bool = false
    @State private var showAuthSheet: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Inbox")
                    .font(ZitTypography.display(30))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if !sessionStore.isAuthenticated {
                Spacer()
                VStack(spacing: 16) {
                    NativeBrandIcon(name: "ghui-illustration-inbox-filter", size: 96, tinted: false)
                    Text("Sign in for Live Notifications")
                        .font(ZitTypography.title(21))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("GitHub Inbox notifications require an authenticated Keychain token with `notifications` scope.")
                        .font(.subheadline)
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("Connect GitHub Token") {
                        showAuthSheet = true
                    }
                    .buttonStyle(.glassProminent)
                }
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            LiquidGlassFilterPill(title: "Unread", isActive: unreadOnly, hasDropdown: false) {
                                unreadOnly.toggle()
                            }
                            LiquidGlassFilterPill(title: "Participating", isActive: participatingOnly, hasDropdown: false) {
                                participatingOnly.toggle()
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }

                Divider().background(PrimerPalette.hairline)

                if isLoading && threads.isEmpty {
                    Spacer()
                    ProgressView()
                    Spacer()
                } else if threads.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        NativeBrandIcon(name: "ghui-illustration-done", size: 88, tinted: false)
                        Text("All caught up!")
                            .font(.headline)
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("Zero unread notifications matching your filters.")
                            .font(.subheadline)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(threads) { thread in
                            Button {
                                openThread(thread)
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Circle()
                                        .fill(thread.isUnread ? PrimerPalette.fgAccent : .clear)
                                        .frame(width: 8, height: 8)
                                        .padding(.top, 7)

                                    OcticonView(
                                        name: thread.subjectType == "PullRequest" ? "git-pull-request" : "issue-opened",
                                        size: 17
                                    )
                                    .foregroundStyle(PrimerPalette.fgOpen)
                                    .padding(.top, 2)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("\(thread.repoOwner)/\(thread.repoName)")
                                                .font(.caption)
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                            Spacer()
                                            Text(RelativeTimeFormatter.compactString(from: thread.updatedAt))
                                                .font(.caption)
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                        }
                                        Text(thread.subjectTitle)
                                            .font(.system(size: 15.5, weight: thread.isUnread ? .semibold : .regular))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                        Text(thread.reason.replacingOccurrences(of: "_", with: " ").capitalized)
                                            .font(.caption2)
                                            .foregroundStyle(PrimerPalette.fgSubtle)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Read") {
                                    Task {
                                        try? await GitHubAPIClient.shared.markNotificationThreadRead(threadID: thread.id)
                                        if let idx = threads.firstIndex(where: { $0.id == thread.id }) {
                                            threads[idx].isUnread = false
                                        }
                                    }
                                }
                                .tint(PrimerPalette.fgAccent)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await loadInbox()
                    }
                }
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAuthSheet) {
            AuthenticationSheetView()
        }
        .task(id: "\(sessionStore.isAuthenticated)-\(unreadOnly)-\(participatingOnly)") {
            guard sessionStore.isAuthenticated else { return }
            await loadInbox()
        }
    }

    private func loadInbox() async {
        isLoading = true
        threads = (try? await GitHubAPIClient.shared.fetchNotifications(all: !unreadOnly, participating: participatingOnly)) ?? []
        isLoading = false
    }

    private func openThread(_ t: GitHubNotificationThread) {
        if let num = t.subjectNumber {
            if t.subjectType == "PullRequest" {
                navigationPath.append(ZitRoute.pullRequestDetail(owner: t.repoOwner, repo: t.repoName, number: num))
            } else {
                navigationPath.append(ZitRoute.issueDetail(owner: t.repoOwner, repo: t.repoName, number: num))
            }
        } else {
            navigationPath.append(ZitRoute.repositoryDetail(owner: t.repoOwner, name: t.repoName))
        }
    }
}
