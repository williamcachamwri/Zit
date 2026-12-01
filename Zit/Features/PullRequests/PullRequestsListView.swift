import SwiftUI

/// Exact match to Screenshot #2 (`Pull Requests`: `<` back, `🔍` search, horizontal Liquid Glass filter pills
/// `Open ⌄`, `Created by me ⌄`, `Visibility ⌄`, `Organization ⌄`, green PR icon, `owner / repo #num`, `3d`, title,
/// and `✓ Checks` / `✕ Reviews` / `✕ Checks` / `💬 8` pills).
struct PullRequestsListView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    @Binding var navigationPath: NavigationPath

    @State private var stateFilter: String = "open" // open, closed, all
    @State private var roleFilter: RoleFilter = .created
    @State private var visibilityFilter: String = "all" // all, public, private
    @State private var searchKeyword: String = ""
    @State private var showSearchField: Bool = false
    @State private var pullRequests: [GitHubPullRequestSummary] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    enum RoleFilter: String, CaseIterable {
        case created = "Created by me"
        case assigned = "Assigned"
        case mentioned = "Mentioned"
        case reviewRequested = "Review requested"

        func qualifier(for login: String) -> String {
            switch self {
            case .created: "author:\(login)"
            case .assigned: "assignee:\(login)"
            case .mentioned: "mentions:\(login)"
            case .reviewRequested: "review-requested:\(login)"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar

            if showSearchField {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(PrimerPalette.fgMuted)
                    TextField("Filter pull requests...", text: $searchKeyword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            Task { await loadPullRequests() }
                        }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(PrimerPalette.canvasElevated, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            Divider().background(PrimerPalette.hairline)

            ScrollView {
                if isLoading && pullRequests.isEmpty {
                    ProgressView()
                        .padding(.top, 80)
                        .frame(maxWidth: .infinity)
                } else if pullRequests.isEmpty {
                    ContentUnavailableView(
                        "No Pull Requests",
                        systemImage: "arrow.triangle.pull",
                        description: Text(errorMessage ?? "No pull requests match the active filters for @\(login).")
                    )
                    .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(pullRequests.enumerated()), id: \.element.id) { idx, pr in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(
                                    ZitRoute.pullRequestDetail(owner: pr.repoOwner, repo: pr.repoName, number: pr.number)
                                )
                            } label: {
                                pullRequestRow(pr)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                            if idx + 1 < pullRequests.count {
                                Divider()
                                    .background(PrimerPalette.hairline)
                                    .padding(.leading, 48)
                            }
                        }
                    }
                    .padding(.bottom, 100)
                }
            }
            .refreshable {
                await loadPullRequests()
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Pull Requests")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                LiquidGlassIconButton(systemImage: "magnifyingglass", accessibilityTitle: "Filter Search", size: 40) {
                    withAnimation(FluidMotion.snappy) {
                        showSearchField.toggle()
                    }
                }
            }
        }
        .task(id: "\(stateFilter)-\(roleFilter.rawValue)-\(visibilityFilter)") {
            await loadPullRequests()
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Open") { stateFilter = "open" }
                        Button("Closed / Merged") { stateFilter = "closed" }
                        Button("All") { stateFilter = "all" }
                    } label: {
                        filterLabel(stateFilter.capitalized, active: stateFilter != "all")
                    }

                    Menu {
                        ForEach(RoleFilter.allCases, id: \.self) { role in
                            Button(role.rawValue) { roleFilter = role }
                        }
                    } label: {
                        filterLabel(roleFilter.rawValue, active: true)
                    }

                    Menu {
                        Button("All") { visibilityFilter = "all" }
                        Button("Public") { visibilityFilter = "public" }
                        Button("Private") { visibilityFilter = "private" }
                    } label: {
                        filterLabel(visibilityFilter == "all" ? "Visibility" : visibilityFilter.capitalized, active: visibilityFilter != "all")
                    }

                    LiquidGlassFilterPill(title: "Organization", isActive: false, hasDropdown: true) {}
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func filterLabel(_ text: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text(text)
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

    private func pullRequestRow(_ pr: GitHubPullRequestSummary) -> some View {
        HStack(alignment: .top, spacing: 14) {
            prIcon(for: pr)
                .padding(.top, 3)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(pr.repoOwner) / \(pr.repoName) #\(pr.number)")
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                    Spacer()
                    Text(RelativeTimeFormatter.compactString(from: pr.updatedAt ?? pr.createdAt))
                        .font(.system(size: 14))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text(pr.title)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                HStack(spacing: 6) {
                    if let review = pr.reviewDecision {
                        if review == "CHANGES_REQUESTED" {
                            ChecksStatusRowPill(label: "Reviews", state: .failing)
                        } else if review == "APPROVED" {
                            ChecksStatusRowPill(label: "Reviews", state: .passing)
                        }
                    }

                    if let checks = pr.checksState {
                        ChecksStatusRowPill(label: "Checks", state: checks)
                    }

                    if pr.commentCount > 0 {
                        CommentCountRowPill(count: pr.commentCount)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func prIcon(for pr: GitHubPullRequestSummary) -> some View {
        if pr.isDraft {
            OcticonView(name: "git-pull-request-draft", size: 18)
                .foregroundStyle(PrimerPalette.fgMuted)
        } else if pr.state == "MERGED" {
            OcticonView(name: "git-merge", size: 18)
                .foregroundStyle(PrimerPalette.fgDone)
        } else if pr.state == "CLOSED" {
            OcticonView(name: "git-pull-request-closed", size: 18)
                .foregroundStyle(PrimerPalette.fgDanger)
        } else {
            OcticonView(name: "git-pull-request", size: 18)
                .foregroundStyle(PrimerPalette.fgOpen)
        }
    }

    private func loadPullRequests() async {
        isLoading = true
        var q = "is:pr \(roleFilter.qualifier(for: login))"
        if stateFilter != "all" {
            q += " is:\(stateFilter)"
        }
        if visibilityFilter != "all" {
            q += " is:\(visibilityFilter)"
        }
        if !searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            q += " \(searchKeyword)"
        }
        do {
            pullRequests = try await GitHubAPIClient.shared.searchPullRequests(query: q)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
