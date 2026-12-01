import SwiftUI

/// Exact match to Screenshot #13 (`Search GitHub`: glass `🔍 Search GitHub` capsule + circular `✕`,
/// `"Find your stuff."` prompt, and docked keyboard qualifier bar `org | user | repo | path | symbol`).
struct GlobalSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let onSelectRoute: (ZitRoute) -> Void

    @State private var query: String = ""
    @State private var results = GitHubSearchResults()
    @State private var isSearching: Bool = false
    @FocusState private var isSearchFocused: Bool

    private let qualifiers = ["org:", "user:", "repo:", "path:", "symbol:", "language:", "is:open "]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Top Liquid Glass Search Bar + Circular Close (Screenshot #13)
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgMuted)

                        TextField("Search GitHub", text: $query)
                            .focused($isSearchFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                Task { await runSearch() }
                            }

                        if !query.isEmpty {
                            Button {
                                query = ""
                                results = GitHubSearchResults()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.interactive(), in: .capsule)

                    LiquidGlassIconButton(systemImage: "xmark", accessibilityTitle: "Close Search", size: 44) {
                        dismiss()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(PrimerPalette.hairline)

                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Text("Find your stuff.")
                            .font(ZitTypography.title(22))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("Search all of GitHub for People, Repositories,\nOrganizations, Issues, and Pull Requests.")
                            .font(.system(size: 15))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 28)
                    Spacer()
                } else if isSearching {
                    Spacer()
                    ProgressView("Searching GitHub...")
                    Spacer()
                } else {
                    searchResultsList
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .safeAreaInset(edge: .bottom) {
                // Qualifier pill bar right above the keyboard matching Screenshot #13
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(Array(qualifiers.enumerated()), id: \.element) { idx, qual in
                            Button {
                                HapticFeedback.selection()
                                query += qual
                            } label: {
                                Text(qual.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces))
                                    .font(ZitTypography.mono(14, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }
                            if idx + 1 < qualifiers.count {
                                Rectangle()
                                    .fill(PrimerPalette.hairline)
                                    .frame(width: 1, height: 18)
                            }
                        }
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
            .onAppear {
                isSearchFocused = true
            }
        }
    }

    private var searchResultsList: some View {
        List {
            if !results.repositories.isEmpty {
                Section("Repositories") {
                    ForEach(results.repositories) { repo in
                        Button {
                            onSelectRoute(.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(repo.fullName)
                                    .font(.headline)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                if let desc = repo.description {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }

            if !results.issues.isEmpty {
                Section("Issues") {
                    ForEach(results.issues) { issue in
                        Button {
                            onSelectRoute(.issueDetail(owner: issue.repoOwner, repo: issue.repoName, number: issue.number))
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "\(issue.repoOwner)/\(issue.repoName) #\(issue.number)")
                                    .font(.caption)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(issue.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }
                        }
                    }
                }
            }

            if !results.pullRequests.isEmpty {
                Section("Pull Requests") {
                    ForEach(results.pullRequests) { pr in
                        Button {
                            onSelectRoute(.pullRequestDetail(owner: pr.repoOwner, repo: pr.repoName, number: pr.number))
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "\(pr.repoOwner)/\(pr.repoName) #\(pr.number)")
                                    .font(.caption)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(pr.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }
                        }
                    }
                }
            }

            if !results.users.isEmpty {
                Section("People") {
                    ForEach(results.users) { u in
                        Button {
                            onSelectRoute(.profile(login: u.login))
                        } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: u.avatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 28, height: 28)
                                .clipShape(.circle)
                                Text(u.login)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func runSearch() async {
        isSearching = true
        results = (try? await GitHubAPIClient.shared.fetchGlobalSearch(query: query)) ?? GitHubSearchResults()
        isSearching = false
    }
}
