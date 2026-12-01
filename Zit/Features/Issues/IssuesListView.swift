import SwiftUI

/// Exact match to Screenshot #4 (`Issues`: `<` back, `Issues` title, `[ + | 🔍 ]` Liquid Glass capsule,
/// Filter Bar `Open ⌄`, `Created by me ⌄`, `Visibility ⌄`, `Organization ⌄`, green target icon,
/// `owner / repo #number`, `3d`, title, and multi-color wrapping `IssueLabelPill`s).
struct IssuesListView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    @Binding var navigationPath: NavigationPath

    @State private var stateFilter: String = "open"
    @State private var roleFilter: String = "author" // author, assignee, mentions
    @State private var issues: [GitHubIssueSummary] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var showNewIssueSheet: Bool = false
    @State private var showFilterSearch: Bool = false
    @State private var keyword: String = ""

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
                            Task { await loadIssues() }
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
                        "No Issues",
                        systemImage: "smallcircle.filled.circle",
                        description: Text(errorMessage ?? "No matching issues found for @\(login).")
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
                await loadIssues()
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                HStack(spacing: 12) {
                    LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                        dismiss()
                    }
                    Text("Issues")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                GlassEffectContainer(spacing: 0) {
                    HStack(spacing: 18) {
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
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
        }
        .sheet(isPresented: $showNewIssueSheet) {
            CreateIssueFlowView()
        }
        .task(id: "\(stateFilter)-\(roleFilter)") {
            await loadIssues()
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
                        Button("Created by me") { roleFilter = "author" }
                        Button("Assigned") { roleFilter = "assignee" }
                        Button("Mentioned") { roleFilter = "mentions" }
                    } label: {
                        let label = roleFilter == "author" ? "Created by me" : roleFilter.capitalized
                        pill(label)
                    }

                    pill("Visibility")
                    pill("Organization")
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
                    Text("\(issue.repoOwner) / \(issue.repoName) #\(issue.number)")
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

    private func loadIssues() async {
        isLoading = true
        var q = "is:issue \(roleFilter):\(login)"
        if stateFilter != "all" {
            q += " is:\(stateFilter)"
        }
        if !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            q += " \(keyword)"
        }
        do {
            issues = try await GitHubAPIClient.shared.searchIssues(query: q)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

/// Custom SwiftUI `Layout` for wrapping multi-color GitHub labels cleanly (`Screenshot #4`).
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
