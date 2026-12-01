import SwiftUI

struct IssuesListView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    var filterPreset: String? = nil
    var repoScope: String? = nil
    var customQuery: String? = nil
    var customTitle: String? = nil
    @Binding var navigationPath: NavigationPath

    @State private var stateFilter: String = "open"
    @State private var roleFilter: String = "author" // all, author, assignee, mentions
    @State private var visibilityFilter: String = "all" // all, public, private
    @State private var issues: [GitHubIssueSummary] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var showNewIssueSheet: Bool = false
    @State private var showFilterSearch: Bool = false
    @State private var keyword: String = ""
    @State private var didApplyPreset: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            filterBar

            if showFilterSearch {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(PrimerPalette.fgMuted)
                    TextField("Search issues...", text: $keyword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            Task { await loadIssues(bypassCache: true) }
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
                if isLoading && issues.isEmpty {
                    ProgressView()
                        .padding(.top, 80)
                        .frame(maxWidth: .infinity)
                } else if issues.isEmpty {
                    ContentUnavailableView(
                        "No issues found",
                        systemImage: "smallcircle.filled.circle",
                        description: Text(errorMessage ?? "Use fewer filters or reset all filters.")
                    )
                    .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(issues.enumerated()), id: \.element.id) { idx, issue in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(
                                    ZitRoute.issueDetail(owner: issue.repoOwner, repo: issue.repoName, number: issue.number)
                                )
                            } label: {
                                issueRow(issue)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                            if idx + 1 < issues.count {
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
                await loadIssues(bypassCache: true)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(customTitle ?? "Issues")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    HapticFeedback.tap()
                    showNewIssueSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("New Issue")

                Button {
                    HapticFeedback.tap()
                    withAnimation(FluidMotion.snappy) { showFilterSearch.toggle() }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15.5, weight: .semibold))
                }
                .accessibilityLabel("Search Issues")
            }
        }
        .sheet(isPresented: $showNewIssueSheet) {
            CreateIssueFlowView()
        }
        .onAppear {
            guard !didApplyPreset else { return }
            didApplyPreset = true
            if repoScope != nil {
                roleFilter = "all"
            } else if let preset = filterPreset {
                if ["author", "assignee", "mentions"].contains(preset) {
                    roleFilter = preset
                }
            }
        }
        .task(id: "\(stateFilter)-\(roleFilter)-\(visibilityFilter)-\(repoScope ?? "")") {
            await loadIssues(bypassCache: false)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Open") { stateFilter = "open" }
                        Button("Closed") { stateFilter = "closed" }
                        Button("All") { stateFilter = "all" }
                    } label: {
                        pill(stateFilter.capitalized)
                    }

                    Menu {
                        Button("All") { roleFilter = "all" }
                        Button("Created by me") { roleFilter = "author" }
                        Button("Assigned to me") { roleFilter = "assignee" }
                        Button("Mentions me") { roleFilter = "mentions" }
                    } label: {
                        let label: String = switch roleFilter {
                        case "author": "Created by me"
                        case "assignee": "Assigned"
                        case "mentions": "Mentioned"
                        default: "Author"
                        }
                        pill(label)
                    }

                    if repoScope == nil {
                        Menu {
                            Button("All") { visibilityFilter = "all" }
                            Button("Public") { visibilityFilter = "public" }
                            Button("Private") { visibilityFilter = "private" }
                        } label: {
                            pill(visibilityFilter == "all" ? "Visibility" : visibilityFilter.capitalized)
                        }
                    } else if let repoScope {
                        pill(repoScope)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func pill(_ title: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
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

    private func issueRow(_ issue: GitHubIssueSummary) -> some View {
        HStack(alignment: .top, spacing: 14) {
            OcticonView(
                name: issue.state == "CLOSED" ? "issue-closed" : "issue-opened",
                size: 19
            )
            .foregroundStyle(issue.state == "CLOSED" ? PrimerPalette.fgDone : PrimerPalette.fgOpen)
            .padding(.top, 3)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: "\(issue.repoOwner) / \(issue.repoName) #\(issue.number)")
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                    Spacer()
                    Text(RelativeTimeFormatter.compactString(from: issue.updatedAt ?? issue.createdAt))
                        .font(.system(size: 14))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text(issue.title)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .multilineTextAlignment(.leading)

                if !issue.labels.isEmpty {
                    FlowLabelLayout(spacing: 6) {
                        ForEach(issue.labels) { lbl in
                            IssueLabelPill(name: lbl.name, colorHex: lbl.colorHex)
                        }
                    }
                    .padding(.top, 2)
                }

                if issue.commentCount > 0 {
                    CommentCountRowPill(count: issue.commentCount)
                        .padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }

    private func loadIssues(bypassCache: Bool) async {
        isLoading = true
        var q = "is:issue"
        if let repoScope, !repoScope.isEmpty {
            q += " repo:\(repoScope)"
        }
        if let customQuery, !customQuery.isEmpty {
            q += " \(customQuery)"
        } else {
            if roleFilter != "all" && !login.isEmpty {
                q += " \(roleFilter):\(login)"
            } else if repoScope == nil && !login.isEmpty {
                q += " involves:\(login)"
            }
            if stateFilter != "all" {
                q += " is:\(stateFilter)"
            }
            if visibilityFilter != "all" && repoScope == nil {
                q += " is:\(visibilityFilter)"
            }
        }
        if !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            q += " \(keyword)"
        }
        do {
            issues = try await GitHubAPIClient.shared.searchIssues(query: q, bypassCache: bypassCache)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct FlowLabelLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
