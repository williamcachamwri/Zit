import SwiftUI

/// Exact match to Screenshot #15 (`Create a new issue` / `Choose a repository` + floating bottom Liquid Glass Search bar).
struct CreateIssueFlowView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var repositories: [GitHubRepository] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = true
    @State private var selectedRepo: GitHubRepository?

    private var filteredRepos: [GitHubRepository] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return repositories }
        return repositories.filter {
            $0.name.lowercased().contains(q) || $0.ownerLogin.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if isLoading {
                            ProgressView()
                                .padding(.top, 60)
                        } else {
                            ForEach(Array(filteredRepos.enumerated()), id: \.element.id) { index, repo in
                                Button {
                                    HapticFeedback.tap()
                                    selectedRepo = repo
                                } label: {
                                    HStack(spacing: 14) {
                                        AsyncImage(url: repo.ownerAvatarURL) { phase in
                                            if case .success(let img) = phase {
                                                img.resizable().scaledToFill()
                                            } else {
                                                Circle().fill(PrimerPalette.canvasCard)
                                            }
                                        }
                                        .frame(width: 38, height: 38)
                                        .clipShape(.circle)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(repo.ownerLogin)
                                                .font(.system(size: 14))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                            Text(repo.name)
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(PrimerPalette.fgDefault)
                                        }

                                        Spacer()

                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgSubtle)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                                if index + 1 < filteredRepos.count {
                                    Divider()
                                        .background(PrimerPalette.hairline)
                                        .padding(.leading, 68)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 90)
                }
                .background(PrimerPalette.canvasPrimary)

                // Floating bottom Liquid Glass Search capsule (Screenshot #15)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    TextField("Search", text: $searchText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(PrimerPalette.fgDefault)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("Create a new issue")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("Choose a repository")
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
            }
            .navigationDestination(item: $selectedRepo) { repo in
                IssueComposerView(repository: repo) {
                    dismiss()
                }
            }
            .task {
                async let owned = (try? GitHubAPIClient.shared.fetchUserRepositories(login: sessionStore.activeLogin, perPage: 35)) ?? []
                async let starred = (try? GitHubAPIClient.shared.fetchStarredRepositories(login: sessionStore.activeLogin, perPage: 15)) ?? []
                let combined = await owned + starred
                var unique: [GitHubRepository] = []
                var seen = Set<String>()
                for r in combined where !seen.contains(r.fullName) {
                    seen.insert(r.fullName)
                    unique.append(r)
                }
                repositories = unique
                isLoading = false
            }
        }
    }
}

struct IssueComposerView: View {
    let repository: GitHubRepository
    let onCreated: () -> Void

    @State private var title: String = ""
    @State private var bodyText: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    OcticonView(name: "repo", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text(repository.fullName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                TextField("Title", text: $title)
                    .font(.title3.weight(.semibold))
                    .padding(14)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))

                TextField("Leave a comment (Markdown supported)...", text: $bodyText, axis: .vertical)
                    .lineLimit(8...18)
                    .padding(14)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(PrimerPalette.fgDanger)
                }
            }
            .padding(18)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("New Issue")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await submitIssue() }
                } label: {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text("Submit")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
            }
        }
    }

    private func submitIssue() async {
        isSubmitting = true
        errorMessage = nil
        do {
            _ = try await GitHubAPIClient.shared.createIssue(
                owner: repository.ownerLogin,
                name: repository.name,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: bodyText
            )
            HapticFeedback.success()
            onCreated()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isSubmitting = false
    }
}
