import SwiftUI

/// Exact match to Screenshot #5 (`Top Repositories`: `<` back, `🔍` search, `Type ⌄` filter pill,
/// owner circular avatar + `ownerLogin`, bold repo name, 3-line description, `☆ 0` / gold `★ 2`,
/// language color dot + language name).
struct RepositoriesListView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    let screenTitle: String
    @Binding var navigationPath: NavigationPath

    @State private var typeFilter: String = "owner" // all, owner, member
    @State private var searchQuery: String = ""
    @State private var showSearch: Bool = false
    @State private var repositories: [GitHubRepository] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    private var displayedRepos: [GitHubRepository] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return repositories }
        return repositories.filter {
            $0.name.lowercased().contains(q) || ($0.description ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Menu {
                    Button("Owner") { typeFilter = "owner" }
                    Button("All") { typeFilter = "all" }
                    Button("Member") { typeFilter = "member" }
                } label: {
                    HStack(spacing: 5) {
                        Text(typeFilter == "owner" ? "Type" : typeFilter.capitalized)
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
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if showSearch {
                TextField("Filter repositories...", text: $searchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(PrimerPalette.canvasElevated, in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            Divider().background(PrimerPalette.hairline)

            ScrollView {
                if isLoading && repositories.isEmpty {
                    ProgressView()
                        .padding(.top, 80)
                        .frame(maxWidth: .infinity)
                } else if displayedRepos.isEmpty {
                    ContentUnavailableView("No Repositories", systemImage: "book.closed", description: Text(errorMessage ?? "No repositories found."))
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(displayedRepos.enumerated()), id: \.element.id) { idx, repo in
                            Button {
                                HapticFeedback.tap()
                                navigationPath.append(ZitRoute.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
                            } label: {
                                repositoryRow(repo)
                            }
                            .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                            if idx + 1 < displayedRepos.count {
                                Divider()
                                    .background(PrimerPalette.hairline)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.bottom, 100)
                }
            }
            .refreshable {
                await loadRepos()
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle(screenTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                LiquidGlassIconButton(systemImage: "magnifyingglass", accessibilityTitle: "Filter", size: 40) {
                    withAnimation(FluidMotion.snappy) { showSearch.toggle() }
                }
            }
        }
        .task(id: typeFilter) {
            await loadRepos()
        }
    }

    private func repositoryRow(_ repo: GitHubRepository) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AsyncImage(url: repo.ownerAvatarURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Circle().fill(PrimerPalette.canvasCard)
                    }
                }
                .frame(width: 22, height: 22)
                .clipShape(.circle)

                Text(repo.ownerLogin)
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
                Spacer()
            }

            Text(repo.name)
                .font(.system(size: 17.5, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)

            if let desc = repo.description, !desc.isEmpty {
                Text(desc)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    Image(systemName: repo.stargazerCount > 0 ? "star.fill" : "star")
                        .font(.system(size: 13.5))
                        .foregroundStyle(repo.stargazerCount > 0 ? Color(red: 0.90, green: 0.70, blue: 0.18) : PrimerPalette.fgMuted)
                    Text("\(repo.stargazerCount)")
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                if let lang = repo.primaryLanguage {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(PrimerPalette.languageColor(for: lang, hex: repo.primaryLanguageHex))
                            .frame(width: 11, height: 11)
                        Text(lang)
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .contentShape(.rect)
    }

    private func loadRepos() async {
        isLoading = true
        do {
            repositories = try await GitHubAPIClient.shared.fetchUserRepositories(login: login, typeFilter: typeFilter)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
