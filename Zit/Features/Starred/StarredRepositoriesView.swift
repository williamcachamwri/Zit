import SwiftUI

/// Exact match to Screenshot #6 (`Starred Repositories`: `My Lists` -> `Create your first list` card
/// with blue-tinted `Create a list` button + `Starred` rounded container cards with `•••` menu, gold `★`, and language dot).
struct StarredRepositoriesView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    @Binding var navigationPath: NavigationPath

    @State private var lists: [GitHubUserList] = []
    @State private var starredRepos: [GitHubRepository] = []
    @State private var filterText: String = ""
    @State private var showSearch: Bool = false
    @State private var showCreateListSheet: Bool = false
    @State private var isLoading: Bool = true

    private var visibleRepos: [GitHubRepository] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return starredRepos }
        return starredRepos.filter {
            $0.fullName.lowercased().contains(q) || ($0.description ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if showSearch {
                    TextField("Search starred repositories...", text: $filterText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(PrimerPalette.canvasElevated, in: .capsule)
                }

                myListsSection

                starredSection
            }
            .padding(16)
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Starred Repositories")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                LiquidGlassIconButton(systemImage: "magnifyingglass", accessibilityTitle: "Search Starred", size: 40) {
                    withAnimation(FluidMotion.snappy) { showSearch.toggle() }
                }
            }
        }
        .sheet(isPresented: $showCreateListSheet) {
            CreateUserListSheet { created in
                lists.insert(created, at: 0)
            }
        }
        .refreshable {
            await loadStarred()
        }
        .task {
            await loadStarred()
        }
    }

    private var myListsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("My Lists")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(PrimerPalette.fgMuted)
                .padding(.horizontal, 4)

            if lists.isEmpty {
                VStack(spacing: 12) {
                    Text("Create your first list")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    Text("Lists make it easier to organize and curate repositories you have starred.")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)

                    Button {
                        HapticFeedback.tap()
                        showCreateListSheet = true
                    } label: {
                        Text("Create a list")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(red: 0.05, green: 0.19, blue: 0.42))
                            )
                    }
                    .buttonStyle(TactilePressStyle())
                    .padding(.top, 4)
                }
                .padding(22)
                .frame(maxWidth: .infinity)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(lists.enumerated()), id: \.element.id) { idx, list in
                        HStack {
                            OcticonView(name: "list-unordered", size: 16)
                                .foregroundStyle(PrimerPalette.fgAccent)
                            Text(list.name)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            Text("\(list.itemsCount)")
                                .font(.subheadline)
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        .padding(15)
                        if idx + 1 < lists.count {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private var starredSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Starred")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(PrimerPalette.fgMuted)
                .padding(.horizontal, 4)

            if isLoading && starredRepos.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visibleRepos.enumerated()), id: \.element.id) { idx, repo in
                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
                        } label: {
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

                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                Text(repo.name)
                                    .font(.system(size: 17.5, weight: .bold))
                                    .foregroundStyle(PrimerPalette.fgDefault)

                                if let desc = repo.description, !desc.isEmpty {
                                    Text(desc)
                                        .font(.system(size: 15.5))
                                        .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                                        .lineLimit(3)
                                        .multilineTextAlignment(.leading)
                                }

                                HStack(spacing: 14) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(Color(red: 0.94, green: 0.75, blue: 0.20))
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
                            .padding(16)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.992))

                        if idx + 1 < visibleRepos.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                                .padding(.horizontal, 16)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func loadStarred() async {
        isLoading = true
        async let listsTask = GitHubAPIClient.shared.fetchUserLists(login: login)
        async let reposTask = (try? GitHubAPIClient.shared.fetchStarredRepositories(login: login)) ?? []
        self.lists = await listsTask
        self.starredRepos = await reposTask
        isLoading = false
    }
}

struct CreateUserListSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCreated: (GitHubUserList) -> Void

    @State private var name: String = ""
    @State private var desc: String = ""
    @State private var isPrivate: Bool = false
    @State private var errorMessage: String?
    @State private var isSaving: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("List Details") {
                    TextField("List name (e.g. SwiftUI Craft)", text: $name)
                    TextField("Description (optional)", text: $desc)
                    Toggle("Private list", isOn: $isPrivate)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                    }
                }
            }
            .navigationTitle("Create a List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isSaving = true
                            do {
                                let created = try await GitHubAPIClient.shared.createUserList(
                                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                    description: desc,
                                    isPrivate: isPrivate
                                )
                                onCreated(created)
                                HapticFeedback.success()
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                            isSaving = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
