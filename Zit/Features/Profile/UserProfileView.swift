import SwiftUI

/// Exact match to Screenshot #1 (`Profile`: avatar, Name, `login · pronouns`, `Set your status` pill,
/// `location` + `website`, `Developer Program Member` CPU badge, `followers · following`, overlapping `AchievementPileView`,
/// `Repositories / Starred / Organizations` rows, `Pinned` horizontal cards) + Contribution Graph & Profile README.
struct UserProfileView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let login: String
    @Binding var navigationPath: NavigationPath

    @State private var profile: GitHubUserProfile?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var showStatusEditor: Bool = false
    @State private var showNewRepoSheet: Bool = false

    private var isActiveViewer: Bool {
        login.caseInsensitiveCompare(sessionStore.activeLogin) == .orderedSame
    }

    var body: some View {
        ScrollView {
            if isLoading && profile == nil {
                ProgressView()
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
            } else if let p = profile {
                VStack(alignment: .leading, spacing: 20) {
                    headerIdentitySection(p)

                    statusPillSection(p)

                    metadataAndBadgesSection(p)

                    Divider().background(PrimerPalette.hairline)

                    statsRowsSection(p)

                    if !p.pinnedRepositories.isEmpty {
                        Divider().background(PrimerPalette.hairline)
                        pinnedCarouselSection(p)
                    }

                    if !p.contributionWeeks.isEmpty {
                        Divider().background(PrimerPalette.hairline)
                        contributionHeatmapSection(p)
                    }

                    if let readme = p.profileReadmeMarkdown, !readme.isEmpty {
                        Divider().background(PrimerPalette.hairline)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                OcticonView(name: "book", size: 15)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("\(p.login) / README.md")
                                    .font(ZitTypography.mono(13, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            GitHubMarkdownView(markdown: readme, collapsible: true, collapsedMaxHeight: 280)
                                .padding(14)
                                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 100)
            } else if let errorMessage {
                ContentUnavailableView("Unable to Load Profile", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                    .padding(.top, 60)
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                // Grouped [ + | ⚙️ | ↑ ] Liquid Glass capsule matching Screenshot #1
                GlassEffectContainer(spacing: 0) {
                    HStack(spacing: 18) {
                        Button {
                            HapticFeedback.tap()
                            showNewRepoSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .accessibilityLabel("Create New")

                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.settings)
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .accessibilityLabel("Settings and Security")

                        if let shareURL = URL(string: "https://github.com/\(login)") {
                            ShareLink(item: shareURL) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 15.5, weight: .medium))
                            }
                            .accessibilityLabel("Share Profile")
                        }
                    }
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
        }
        .refreshable {
            await loadProfile(force: true)
        }
        .sheet(isPresented: $showStatusEditor) {
            StatusEditorSheetView(currentStatus: profile?.status) { updated in
                profile?.status = updated
            }
        }
        .sheet(isPresented: $showNewRepoSheet) {
            NewRepositorySheetView()
        }
        .task {
            await loadProfile(force: false)
        }
    }

    private func headerIdentitySection(_ p: GitHubUserProfile) -> some View {
        HStack(spacing: 16) {
            AsyncImage(url: p.avatarURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    Circle().fill(PrimerPalette.canvasCard)
                }
            }
            .frame(width: 68, height: 68)
            .clipShape(.circle)
            .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                Text(p.name ?? p.login)
                    .font(ZitTypography.title(22))
                    .foregroundStyle(PrimerPalette.fgDefault)

                HStack(spacing: 4) {
                    Text(p.login)
                    if let pronouns = p.pronouns, !pronouns.isEmpty {
                        Text("·")
                        Text(pronouns)
                    }
                }
                .font(.system(size: 15.5))
                .foregroundStyle(PrimerPalette.fgMuted)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func statusPillSection(_ p: GitHubUserProfile) -> some View {
        if isActiveViewer || p.status?.message != nil {
            Button {
                guard isActiveViewer else { return }
                HapticFeedback.tap()
                showStatusEditor = true
            } label: {
                HStack(spacing: 10) {
                    if let emoji = p.status?.emoji, !emoji.isEmpty {
                        Text(emoji)
                    } else {
                        OcticonView(name: "smiley", size: 18)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    Text(p.status?.message ?? "Set your status")
                        .font(.system(size: 15.5))
                        .foregroundStyle(p.status?.message != nil ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)

                    Spacer()

                    if isActiveViewer {
                        OcticonView(name: "pencil", size: 15)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(TactilePressStyle(pressedScale: 0.99))
            .padding(.horizontal, 16)
        }
    }

    private func metadataAndBadgesSection(_ p: GitHubUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            if let bio = p.bio, !bio.isEmpty {
                Text(bio)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }

            // Location + Website row (exact layout from Screenshot #1)
            if p.location != nil || p.websiteURL != nil {
                HStack(spacing: 14) {
                    if let location = p.location {
                        HStack(spacing: 6) {
                            OcticonView(name: "location", size: 15)
                                .foregroundStyle(PrimerPalette.fgMuted)
                            Text(location)
                                .font(.system(size: 15))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }

                    if let web = p.websiteURL {
                        let normalized = web.hasPrefix("http") ? web : "https://\(web)"
                        let cleanDisplay = web
                            .replacingOccurrences(of: "https://", with: "")
                            .replacingOccurrences(of: "http://", with: "")
                            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        if let linkURL = URL(string: normalized) {
                            Link(destination: linkURL) {
                                HStack(spacing: 6) {
                                    OcticonView(name: "link", size: 15)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(cleanDisplay)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }

            if let company = p.company {
                HStack(spacing: 7) {
                    OcticonView(name: "organization", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text(company)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
            }

            // Social Accounts with native extracted brand icons
            if !p.socialAccounts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(p.socialAccounts) { social in
                            if let sURL = URL(string: social.url) {
                                Link(destination: sURL) {
                                    HStack(spacing: 5) {
                                        NativeBrandIcon(name: social.provider.lowercased(), size: 14)
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                        Text(social.displayName)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Native GitHub Profile Badges (`Developer Program Member`, `PRO`, `GitHub Star`, etc.)
            ForEach(p.highlights, id: \.rawValue) { highlight in
                Button {
                    navigationPath.append(ZitRoute.achievementsVault(login: p.login, achievements: p.achievements, highlights: p.highlights))
                } label: {
                    HStack(spacing: 8) {
                        OcticonView(name: highlight.octicon, size: 16)
                            .foregroundStyle(highlight.tint)
                        Text(highlight.title)
                            .font(.system(size: 15))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .buttonStyle(.plain)
            }

            // Followers · Following row
            HStack(spacing: 6) {
                OcticonView(name: "people", size: 16)
                    .foregroundStyle(PrimerPalette.fgMuted)

                Button {
                    navigationPath.append(ZitRoute.followList(login: p.login, kind: "followers"))
                } label: {
                    HStack(spacing: 4) {
                        Text("\(p.followersCount)")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("followers")
                            .font(.system(size: 15.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .buttonStyle(.plain)

                Text("·")
                    .foregroundStyle(PrimerPalette.fgMuted)

                Button {
                    navigationPath.append(ZitRoute.followList(login: p.login, kind: "following"))
                } label: {
                    HStack(spacing: 4) {
                        Text("\(p.followingCount)")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("following")
                            .font(.system(size: 15.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .buttonStyle(.plain)
            }

            // Overlapping Native Achievement Badges Pile (Screenshot #1)
            if !p.achievements.isEmpty {
                AchievementPileView(achievements: p.achievements) {
                    navigationPath.append(
                        ZitRoute.achievementsVault(login: p.login, achievements: p.achievements, highlights: p.highlights)
                    )
                }
                .padding(.top, 2)
            } else {
                Button {
                    navigationPath.append(
                        ZitRoute.achievementsVault(login: p.login, achievements: [], highlights: p.highlights)
                    )
                } label: {
                    HStack(spacing: 8) {
                        OcticonView(name: "trophy", size: 16)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text("Inspect Native Badges & Octicons Codex")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    private func statsRowsSection(_ p: GitHubUserProfile) -> some View {
        let rows: [(title: String, octicon: String, bg: Color, count: Int, route: ZitRoute)] = [
            ("Repositories", "repo", Color(red: 0.216, green: 0.243, blue: 0.278), p.repositoriesCount, .repositories(login: p.login, title: "Repositories")),
            ("Starred", "star-fill", Color(red: 0.855, green: 0.655, blue: 0.165), p.starredCount, .starred(login: p.login)),
            ("Organizations", "organization", Color(red: 0.859, green: 0.455, blue: 0.180), p.organizationsCount, .organizations(login: p.login)),
        ]

        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.title) { idx, row in
                Button {
                    HapticFeedback.tap()
                    navigationPath.append(row.route)
                } label: {
                    HStack(spacing: 14) {
                        MyWorkIconBadge(octicon: row.octicon, background: row.bg, size: 34)
                        Text(row.title)
                            .font(.system(size: 17))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Spacer()
                        Text("\(row.count)")
                            .font(.system(size: 16))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .contentTransition(.numericText())
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .contentShape(.rect)
                }
                .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                if idx + 1 < rows.count {
                    Divider()
                        .background(PrimerPalette.hairline)
                        .padding(.leading, 64)
                }
            }
        }
    }

    private func pinnedCarouselSection(_ p: GitHubUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OcticonView(name: "pin", size: 16)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("Pinned")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(p.pinnedRepositories) { repo in
                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    AsyncImage(url: repo.ownerAvatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            Circle().fill(PrimerPalette.canvasPrimary)
                                        }
                                    }
                                    .frame(width: 22, height: 22)
                                    .clipShape(.circle)

                                    Text(repo.ownerLogin)
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(1)
                                }

                                Text(repo.name)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)

                                Text(repo.description ?? "No description provided.")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.88))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                Spacer(minLength: 4)

                                HStack(spacing: 14) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Color(red: 0.90, green: 0.70, blue: 0.18))
                                        Text("\(repo.stargazerCount)")
                                            .font(.system(size: 14))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }

                                    if let lang = repo.primaryLanguage {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(PrimerPalette.languageColor(for: lang, hex: repo.primaryLanguageHex))
                                                .frame(width: 10, height: 10)
                                            Text(lang)
                                                .font(.system(size: 14))
                                                .foregroundStyle(PrimerPalette.fgMuted)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                            .frame(width: 300, height: 162, alignment: .topLeading)
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(TactilePressStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func contributionHeatmapSection(_ p: GitHubUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                OcticonView(name: "graph", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("Contributions")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3.5) {
                    ForEach(p.contributionWeeks) { week in
                        VStack(spacing: 3.5) {
                            ForEach(week.days) { day in
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(contributionColor(for: day.level))
                                    .frame(width: 11, height: 11)
                            }
                        }
                    }
                }
                .padding(14)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 16)
            }
        }
    }

    private func contributionColor(for level: Int) -> Color {
        switch level {
        case 1: Color(red: 0.055, green: 0.267, blue: 0.161)
        case 2: Color(red: 0.000, green: 0.427, blue: 0.196)
        case 3: Color(red: 0.149, green: 0.651, blue: 0.255)
        case 4...: Color(red: 0.224, green: 0.827, blue: 0.325)
        default: PrimerPalette.canvasCard
        }
    }

    private func loadProfile(force: Bool) async {
        if !force, isActiveViewer, let cached = sessionStore.currentUserProfile, cached.login.caseInsensitiveCompare(login) == .orderedSame {
            self.profile = cached
            self.isLoading = false
            return
        }
        isLoading = true
        do {
            let fetched = try await GitHubAPIClient.shared.fetchUserProfile(login: login)
            self.profile = fetched
            self.errorMessage = nil
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct StatusEditorSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let currentStatus: GitHubUserStatus?
    let onSaved: (GitHubUserStatus?) -> Void

    @State private var emoji: String = "🎯"
    @State private var message: String = ""
    @State private var busy: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
                    HStack {
                        TextField("Emoji", text: $emoji)
                            .frame(width: 48)
                        TextField("What's happening?", text: $message)
                    }
                    Toggle("Busy (Limited availability)", isOn: $busy)
                }
                if let errorText {
                    Section {
                        Text(errorText)
                            .foregroundStyle(PrimerPalette.fgDanger)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Edit Status")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            do {
                                let updated = try await GitHubAPIClient.shared.updateUserStatus(
                                    emoji: emoji.isEmpty ? nil : emoji,
                                    message: message.isEmpty ? nil : message,
                                    limitedAvailability: busy
                                )
                                onSaved(updated)
                                HapticFeedback.success()
                                dismiss()
                            } catch {
                                errorText = error.localizedDescription
                            }
                            isSaving = false
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .onAppear {
                emoji = currentStatus?.emoji ?? "🚀"
                message = currentStatus?.message ?? ""
                busy = currentStatus?.indicatesLimitedAvailability ?? false
            }
        }
        .presentationDetents([.medium])
    }
}
