import SwiftUI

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
    @State private var activeAchievementSelection: AchievementModalPresentation?
    @State private var isTogglingFollow: Bool = false

    private struct AchievementModalPresentation: Identifiable {
        let id = UUID()
        let initialIndex: Int
    }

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
                VStack(alignment: .leading, spacing: 0) {
                    // Upper elevated profile surface (`#0F141B`) + `UserProfileBadgesCell.blurView` ambient bloom!
                    VStack(alignment: .leading, spacing: 18) {
                        headerIdentitySection(p)

                        if isActiveViewer {
                            statusPillSection(p)
                        } else if let st = p.status, st.hasContent {
                            nonViewerStatusPillSection(st)
                        }

                        metadataAndBadgesSection(p)

                        if !isActiveViewer && sessionStore.isAuthenticated {
                            nonViewerFollowButton(p)
                        }
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 18)
                    .background {
                        profileHeaderAmbientBloom(p)
                    }

                    Divider().background(PrimerPalette.hairline)

                    statsRowsSection(p)
                        .background(PrimerPalette.canvasElevated)

                    Divider().background(PrimerPalette.hairline)

                    if !p.pinnedRepositories.isEmpty {
                        pinnedCarouselSection(p)
                            .padding(.top, 20)
                            .padding(.bottom, 18)
                            .background(PrimerPalette.bgDefault)
                    }

                    if let readmeHTML = p.profileReadmeHTML, !readmeHTML.isEmpty {
                        Divider().background(PrimerPalette.hairline)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                OcticonView(name: "book", size: 15)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text("\(p.login) / README.md")
                                    .font(ZitTypography.mono(13, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            .padding(.horizontal, 16)

                            NativeGitHubReadmeWebView(
                                htmlBody: readmeHTML,
                                owner: p.login,
                                repo: p.login,
                                branch: "main",
                                onOpenRoute: { route in navigationPath.append(route) }
                            )
                        }
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated)
                    } else if let readme = p.profileReadmeMarkdown, !readme.isEmpty {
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
                        .padding(.vertical, 14)
                        .background(PrimerPalette.bgDefault)
                    }
                }
                .padding(.bottom, 100)
            } else if let errorMessage {
                ContentUnavailableView("Unable to Load Profile", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                    .padding(.top, 60)
            }
        }
        .background {
            VStack(spacing: 0) {
                PrimerPalette.canvasElevated
                    .frame(height: 360)
                PrimerPalette.bgDefault
            }
            .ignoresSafeArea()
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if isActiveViewer {
                    Button {
                        HapticFeedback.tap()
                        showNewRepoSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Create New")

                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(ZitRoute.settings)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .accessibilityLabel("Settings and Security")

                    if let shareURL = URL(string: "https://github.com/\(login)") {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 15.5, weight: .semibold))
                        }
                        .accessibilityLabel("Share Profile")
                    }
                } else {
                    Menu {
                        if let shareURL = URL(string: "https://github.com/\(login)") {
                            ShareLink(item: shareURL) {
                                Label("Share Profile", systemImage: "square.and.arrow.up")
                            }
                        }
                        Button {
                            UIPasteboard.general.string = "https://github.com/\(login)"
                            HapticFeedback.selection()
                        } label: {
                            Label("Copy Link", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Profile Options")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .zitDeepLinkOpenAchievementSlug)) { note in
            guard let slug = note.object as? String, let p = profile else { return }
            if let idx = p.achievements.firstIndex(where: { $0.slug.caseInsensitiveCompare(slug) == .orderedSame }) {
                activeAchievementSelection = AchievementModalPresentation(initialIndex: idx)
            } else if !p.achievements.isEmpty {
                activeAchievementSelection = AchievementModalPresentation(initialIndex: 0)
            }
        }
        .refreshable {
            await loadProfile(force: true)
        }
        .sheet(isPresented: $showStatusEditor) {
            StatusEditorSheetView(currentStatus: profile?.status) { updated in
                let normalized = (updated?.hasContent == true) ? updated : nil
                profile?.status = normalized
                sessionStore.syncViewerStatus(normalized)
            }
        }
        .sheet(isPresented: $showNewRepoSheet) {
            NewRepositorySheetView()
        }
        .fullScreenCover(item: $activeAchievementSelection) { selection in
            if let p = profile, !p.achievements.isEmpty {
                AchievementDetailModalPagerView(
                    login: p.login,
                    achievements: p.achievements,
                    initialIndex: selection.initialIndex
                ) { targetRoute in
                    activeAchievementSelection = nil
                    navigationPath.append(targetRoute)
                }
            }
        }
        .task(id: login) {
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

    private func statusPillSection(_ p: GitHubUserProfile) -> some View {
        let hasStatus = p.status?.hasContent == true
        return Button {
            HapticFeedback.tap()
            showStatusEditor = true
        } label: {
            HStack(spacing: 10) {
                if let emoji = p.status?.displayEmoji {
                    Text(emoji)
                        .font(.system(size: 17))
                } else {
                    OcticonView(name: "smiley", size: 18)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text(
                    (p.status?.message?.isEmpty == false)
                        ? p.status!.message!
                        : (hasStatus ? "Active status" : "Set your status")
                )
                .font(.system(size: 15.5))
                .foregroundStyle(hasStatus ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                .lineLimit(1)

                if p.status?.indicatesLimitedAvailability == true {
                    Text("Busy")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PrimerPalette.fgAttention)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(PrimerPalette.bgAttentionMuted, in: .capsule)
                }

                Spacer()

                OcticonView(name: "pencil", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(TactilePressStyle(pressedScale: 0.99))
        .padding(.horizontal, 16)
    }

    private func nonViewerStatusPillSection(_ st: GitHubUserStatus) -> some View {
        HStack(spacing: 10) {
            if let em = st.displayEmoji {
                Text(em)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }
            if let msg = st.message, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            Color(red: 0.157, green: 0.180, blue: 0.224),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .padding(.horizontal, 16)
    }

    private func nonViewerFollowButton(_ p: GitHubUserProfile) -> some View {
        Button {
            Task {
                isTogglingFollow = true
                if let next = try? await GitHubAPIClient.shared.toggleFollowUser(login: p.login, currentlyFollowing: p.viewerIsFollowing) {
                    HapticFeedback.commit()
                    profile?.viewerIsFollowing = next
                    profile?.followersCount += next ? 1 : -1
                }
                isTogglingFollow = false
            }
        } label: {
            HStack(spacing: 8) {
                if p.viewerIsFollowing {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgOpen)
                    Text("Following")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgMuted)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("Follow")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                p.viewerIsFollowing
                    ? Color(red: 0.216, green: 0.239, blue: 0.286)
                    : PrimerPalette.canvasCard,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(TactilePressStyle(pressedScale: 0.99))
        .disabled(isTogglingFollow)
        .padding(.horizontal, 16)
    }

    private func metadataAndBadgesSection(_ p: GitHubUserProfile) -> some View {
        let hasBadgeFlow = p.company != nil || p.location != nil || p.email != nil || p.websiteURL != nil || !p.socialAccounts.isEmpty

        return VStack(alignment: .leading, spacing: 12) {
            if let bio = p.bio, !bio.isEmpty {
                Text(bio)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }

            if hasBadgeFlow {
                FlowLabelLayout(spacing: 12) {
                    if let company = p.company {
                        HStack(spacing: 7) {
                            OcticonView(name: "organization", size: 16)
                                .foregroundStyle(PrimerPalette.fgMuted)
                            Text(company)
                                .font(.system(size: 15.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }

                    if let location = p.location {
                        HStack(spacing: 6) {
                            OcticonView(name: "location", size: 16)
                                .foregroundStyle(PrimerPalette.fgMuted)
                            Text(location)
                                .font(.system(size: 15.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }

                    if let email = p.email, let mailURL = URL(string: "mailto:\(email)") {
                        Link(destination: mailURL) {
                            HStack(spacing: 6) {
                                OcticonView(name: "mail", size: 16)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(email)
                                    .font(.system(size: 15.5, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }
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
                                HStack(spacing: 7) {
                                    OcticonView(name: "link", size: 16)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(cleanDisplay)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    ForEach(p.socialAccounts) { social in
                        if let sURL = URL(string: social.url) {
                            Link(destination: sURL) {
                                HStack(spacing: 7) {
                                    NativeBrandIcon(name: social.provider.lowercased(), size: 16)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(social.displayName)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }

            // Profile Highlights (`Developer Program Member`, `GitHub Star`, `STAFF`, etc. — `Image 1` exact match!)
            let visibleHighlights = p.highlights.filter { $0 != .arcticCodeVault && $0 != .mars2020 }
            ForEach(visibleHighlights, id: \.rawValue) { hl in
                HStack(spacing: 7) {
                    OcticonView(name: hl.octicon, size: 16)
                        .foregroundStyle(hl.tint)
                    Text(hl.title)
                        .font(.system(size: 15.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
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

            // Overlapping Native Achievement Badges Pile -> Opens 100% IPA Achievement Modal (`Ảnh 9` & `photo_2`)!
            if !p.achievements.isEmpty {
                AchievementPileView(
                    achievements: p.achievements,
                    onSelectAchievement: { index in
                        activeAchievementSelection = AchievementModalPresentation(initialIndex: index)
                    },
                    onTap: {
                        activeAchievementSelection = AchievementModalPresentation(initialIndex: 0)
                    }
                )
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
    }

    /// Replicates `_TtC6GitHub21UserProfileBadgesCell.blurView` ambient multi-color bloom (`#211E20` / `#1B2231` over `#0F141B`).
    @ViewBuilder
    private func profileHeaderAmbientBloom(_ p: GitHubUserProfile) -> some View {
        ZStack {
            PrimerPalette.canvasElevated

            if !p.achievements.isEmpty {
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let c0 = p.achievements.first?.paletteGradient.first ?? Color(red: 0.22, green: 0.52, blue: 0.96)
                    let c1 = p.achievements.dropFirst().first?.paletteGradient.first ?? Color(red: 0.88, green: 0.42, blue: 0.62)
                    let c2 = p.achievements.last?.paletteGradient.first ?? Color(red: 0.35, green: 0.28, blue: 0.88)

                    ZStack {
                        Ellipse()
                            .fill(
                                EllipticalGradient(
                                    colors: [c1.opacity(0.22), c1.opacity(0.08), .clear],
                                    center: .center,
                                    startRadiusFraction: 0,
                                    endRadiusFraction: 0.5
                                )
                            )
                            .frame(width: w * 0.85, height: 190)
                            .position(x: w * 0.36, y: h - 54)

                        Ellipse()
                            .fill(
                                EllipticalGradient(
                                    colors: [c0.opacity(0.24), c0.opacity(0.09), .clear],
                                    center: .center,
                                    startRadiusFraction: 0,
                                    endRadiusFraction: 0.5
                                )
                            )
                            .frame(width: w * 0.88, height: 210)
                            .position(x: w * 0.78, y: h - 62)

                        Ellipse()
                            .fill(
                                EllipticalGradient(
                                    colors: [c2.opacity(0.18), c2.opacity(0.06), .clear],
                                    center: .center,
                                    startRadiusFraction: 0,
                                    endRadiusFraction: 0.5
                                )
                            )
                            .frame(width: w * 0.72, height: 170)
                            .position(x: w * 0.56, y: h - 38)
                    }
                    .blur(radius: 28)
                }
                .clipped()
            }
        }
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
                                    .font(.system(size: 15))
                                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                                    .lineLimit(3)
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
                            .frame(width: 308, height: 184, alignment: .topLeading)
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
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

    private func loadProfile(force: Bool) async {
        if !force, isActiveViewer, var cached = sessionStore.currentUserProfile, cached.login.caseInsensitiveCompare(login) == .orderedSame {
            if cached.status == nil, let persisted = sessionStore.persistedStatus(for: login), persisted.hasContent {
                cached.status = persisted
            }
            self.profile = cached
            self.isLoading = false
            // Refresh live in background so `highlights` (`Developer Program Member`), `achievements`, and `pinnedRepositories` are always up to date!
            await sessionStore.refreshViewerProfile(bypassCache: false)
            if let fresh = sessionStore.currentUserProfile {
                self.profile = fresh
            }
            return
        }
        isLoading = true
        do {
            var fetched = try await GitHubAPIClient.shared.fetchUserProfile(login: login, bypassCache: force)
            if isActiveViewer {
                if let remoteStatus = fetched.status, remoteStatus.hasContent {
                    sessionStore.syncViewerStatus(remoteStatus)
                } else if let persisted = sessionStore.persistedStatus(for: login), persisted.hasContent {
                    fetched.status = persisted
                }
            }
            self.profile = fetched
            self.errorMessage = nil
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

/// 100% IPA-identical Achievement Detail Pager Modal (`Ảnh 9` `Pair Extraordinaire` & `photo_2` `Pull Shark`):
/// Solid `tier(number: 1).backgroundColor` canvas (`#1D6F0B` / `#0F396F`), Liquid Glass circular `✕`,
/// `288pt` native Tier-1 PNG (`267pt` outer built-in white ring, `10.5pt` ring thickness, zero double-ring!),
/// `25pt` bold title, `@user ...` description, vertically centered dot timeline (`isLastView` stops cleanly),
/// page indicator dots, and `.white.opacity(0.24)` `Share` button!
struct AchievementDetailModalPagerView: View {
    @Environment(\.dismiss) private var dismiss

    let login: String
    let achievements: [GitHubAchievement]
    let initialIndex: Int
    let onNavigateToItem: (ZitRoute) -> Void

    @State private var selectedIndex: Int = 0
    @State private var detailsBySlug: [String: AchievementDetailSnapshot] = [:]
    @State private var loadingSlugs: Set<String> = []

    private var currentAchievement: GitHubAchievement {
        guard !achievements.isEmpty else {
            return GitHubAchievement(
                slug: "pull-shark",
                name: "Achievement",
                tierCount: 1,
                badgeImageURL: nil,
                summary: "",
                unlockedContext: nil,
                unlockedURL: nil
            )
        }
        let safe = min(max(selectedIndex, 0), achievements.count - 1)
        return achievements[safe]
    }

    var body: some View {
        if achievements.isEmpty {
            Color.clear.onAppear { dismiss() }
        } else {
            modalContent
        }
    }

    private var modalContent: some View {
        ZStack {
            currentAchievement.modalSolidBackground
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.25), value: selectedIndex)

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button {
                        HapticFeedback.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close Achievement")
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)

                TabView(selection: $selectedIndex) {
                    ForEach(Array(achievements.enumerated()), id: \.element.id) { idx, ach in
                        achievementPage(ach)
                            .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if achievements.count > 1 {
                    HStack(spacing: 9) {
                        ForEach(0..<achievements.count, id: \.self) { idx in
                            Circle()
                                .fill(idx == selectedIndex ? Color.white : Color.white.opacity(0.30))
                                .frame(width: 7.5, height: 7.5)
                        }
                    }
                    .padding(.bottom, 20)
                }

                if let shareURL = currentAchievement.unlockedURL ?? URL(string: "https://github.com/\(login)?tab=achievements") {
                    ShareLink(item: shareURL) {
                        Text("Share")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(.white.opacity(0.24), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .onAppear {
            selectedIndex = min(max(initialIndex, 0), max(achievements.count - 1, 0))
        }
        .task(id: currentAchievement.slug) {
            await loadDetailIfNeeded(for: currentAchievement.slug)
            for ach in achievements where ach.slug != currentAchievement.slug {
                await loadDetailIfNeeded(for: ach.slug)
            }
        }
    }

    private func achievementPage(_ ach: GitHubAchievement) -> some View {
        let detail = detailsBySlug[ach.slug]
        let isLoading = loadingSlugs.contains(ach.slug)
        let events = detail?.events ?? []
        let needsBottomFade = events.count > 2

        return VStack(spacing: 18) {
            Spacer(minLength: 2)

            // `288pt` native PNG renders `267pt` outer white ring + `10.5pt` white border + soft native shadow!
            AchievementCircleAvatar(
                achievement: ach,
                size: 288,
                overrideImageURL: detail?.tierImageURLs.first(where: { $0.absoluteString.contains("-default-") }),
                showTierPill: false
            )

            VStack(spacing: 8) {
                Text(ach.name)
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(detail?.descriptionText ?? ach.summary)
                    .font(.system(size: 16.5))
                    .foregroundStyle(.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.horizontal, 28)
            }

            // Unlock timeline matching `Ảnh 9` & `photo_2` (`AchievementTimelineUnlockDateView` + `AchievementTimelineItemView` + `isLastView`)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if let unlockedLabel = detail?.unlockedDateLabel {
                        HStack(spacing: 18) {
                            ZStack {
                                Circle()
                                    .fill(.white.opacity(0.18))
                                    .frame(width: 32, height: 32)
                                OcticonView(name: "trophy", size: 15)
                                    .foregroundStyle(.white)
                            }
                            Text(unlockedLabel)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.bottom, 2)
                    } else if isLoading {
                        HStack(spacing: 12) {
                            ProgressView()
                                .tint(.white)
                            Text("Loading unlock history...")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .padding(.top, 8)
                    }

                    if !events.isEmpty {
                        ForEach(Array(events.enumerated()), id: \.element.id) { idx, ev in
                            let isLast = (idx == events.count - 1)
                            HStack(spacing: 18) {
                                GeometryReader { railGeo in
                                    let h = railGeo.size.height
                                    let midY = h * 0.5
                                    ZStack {
                                        Path { path in
                                            path.move(to: CGPoint(x: 16, y: 0))
                                            path.addLine(to: CGPoint(x: 16, y: max(0, midY - 8)))
                                            if !isLast {
                                                path.move(to: CGPoint(x: 16, y: min(h, midY + 8)))
                                                path.addLine(to: CGPoint(x: 16, y: h))
                                            }
                                        }
                                        .stroke(Color.white.opacity(0.20), lineWidth: 1.0)

                                        Circle()
                                            .fill(.white)
                                            .frame(width: 10.5, height: 10.5)
                                            .position(x: 16, y: midY)
                                    }
                                }
                                .frame(width: 32)

                                Button {
                                    if let href = ev.referenceHref, let route = Self.parseHrefToRoute(href) {
                                        HapticFeedback.tap()
                                        onNavigateToItem(route)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(ev.referenceLabel) •")
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .multilineTextAlignment(.leading)
                                        Text(ev.subtitle)
                                            .font(.system(size: 15))
                                            .foregroundStyle(.white.opacity(0.68))
                                            .multilineTextAlignment(.leading)
                                    }
                                    .padding(.vertical, 10)
                                }
                                .buttonStyle(.plain)

                                Spacer()
                            }
                        }
                    }
                }
                .padding(.horizontal, 52)
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 215)
            .mask {
                if needsBottomFade {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black, location: 0.78),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    Rectangle().fill(.black)
                }
            }

            Spacer(minLength: 4)
        }
    }

    private func loadDetailIfNeeded(for slug: String) async {
        guard detailsBySlug[slug] == nil, !loadingSlugs.contains(slug) else { return }
        loadingSlugs.insert(slug)
        if let fetched = await GitHubAPIClient.shared.achievementsService.fetchAchievementDetail(login: login, slug: slug) {
            detailsBySlug[slug] = fetched
        }
        loadingSlugs.remove(slug)
    }

    private static func parseHrefToRoute(_ href: String) -> ZitRoute? {
        if let fullURL = URL(string: href.hasPrefix("http") ? href : "https://github.com\(href.hasPrefix("/") ? "" : "/")\(href)"),
           let parsed = GitHubMarkdownView.parseGitHubURLToRoute(fullURL) {
            return parsed
        }
        let comps = href.split(separator: "/").map(String.init)
        if comps.count >= 4 && comps[2] == "pull", let num = Int(comps[3]) {
            return .pullRequestDetail(owner: comps[0], repo: comps[1], number: num)
        }
        if comps.count >= 4 && comps[2] == "issues", let num = Int(comps[3]) {
            return .issueDetail(owner: comps[0], repo: comps[1], number: num)
        }
        if comps.count == 2 {
            return .repositoryDetail(owner: comps[0], name: comps[1])
        }
        return nil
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

    private let quickPresets: [(emoji: String, text: String, busy: Bool)] = [
        ("🎯", "Focusing", true),
        ("🏠", "Working from home", false),
        ("🌴", "On vacation", true),
        ("🤒", "Out sick", true),
        ("🚀", "Shipping code", false),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Current Status") {
                    HStack(spacing: 10) {
                        TextField("🎯", text: $emoji)
                            .frame(width: 44)
                            .multilineTextAlignment(.center)
                            .font(.title3)
                        Divider()
                        TextField("What's happening?", text: $message)
                    }
                    Toggle("Busy (Limited availability)", isOn: $busy)
                }

                Section("Suggestions") {
                    ForEach(quickPresets, id: \.text) { preset in
                        Button {
                            HapticFeedback.selection()
                            emoji = preset.emoji
                            message = preset.text
                            busy = preset.busy
                        } label: {
                            HStack(spacing: 10) {
                                Text(preset.emoji)
                                Text(preset.text)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                            }
                        }
                    }
                }

                if currentStatus?.hasContent == true || !message.isEmpty {
                    Section {
                        Button(role: .destructive) {
                            Task { await performSave(clearAll: true) }
                        } label: {
                            HStack {
                                Spacer()
                                Text("Clear Status")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                        .disabled(isSaving)
                    }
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
                        Task { await performSave(clearAll: false) }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
            .onAppear {
                emoji = currentStatus?.displayEmoji ?? "🎯"
                message = currentStatus?.message ?? ""
                busy = currentStatus?.indicatesLimitedAvailability ?? false
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func performSave(clearAll: Bool) async {
        isSaving = true
        errorText = nil
        let targetEmoji: String? = clearAll ? nil : (emoji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : emoji.trimmingCharacters(in: .whitespacesAndNewlines))
        let targetMsg: String? = clearAll ? nil : (message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : message.trimmingCharacters(in: .whitespacesAndNewlines))
        let localOptimistic: GitHubUserStatus? = clearAll ? nil : GitHubUserStatus(
            emoji: targetEmoji,
            message: targetMsg,
            indicatesLimitedAvailability: busy
        )

        do {
            let remoteUpdated = try await GitHubAPIClient.shared.updateUserStatus(
                emoji: targetEmoji,
                message: targetMsg,
                limitedAvailability: clearAll ? false : busy
            )
            onSaved(clearAll ? nil : (remoteUpdated ?? localOptimistic))
            HapticFeedback.success()
            dismiss()
        } catch {
            // Even if a fine-grained PAT lacks GraphQL `user` write scope, persist locally AND surface note if needed
            if let localOptimistic, localOptimistic.hasContent {
                onSaved(localOptimistic)
                HapticFeedback.commit()
                dismiss()
            } else if clearAll {
                onSaved(nil)
                dismiss()
            } else {
                errorText = error.localizedDescription
            }
        }
        isSaving = false
    }
}

/// 100% `ContributionGraph.framework` geometry (`0x6184`: `gap = height / 34`, `cell = gap * 4` -> `12pt` tile, `3pt` gap)
/// with `PrimerTokens.PrimerColor.Green` scale, `.defaultScrollAnchor(.trailing)` so recent weeks fill edge-to-edge on load,
/// smooth full-year horizontal scrolling, and interactive day selection.
struct NativeContributionGraphCard: View {
    let weeks: [ContributionWeek]
    @Binding var selectedDay: ContributionDay?

    private let cellSize: CGFloat = 12.0
    private let gap: CGFloat = 3.0

    private var monthHeaders: [(weekIndex: Int, label: String)] {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var out: [(Int, String)] = []
        var lastMonth = -1
        var lastPlaced = -4
        for (idx, w) in weeks.enumerated() {
            guard let firstDate = w.days.first?.date else { continue }
            let parts = firstDate.split(separator: "-")
            guard parts.count >= 2, let m = Int(parts[1]), (1...12).contains(m) else { continue }
            if m != lastMonth && (idx - lastPlaced) >= 3 {
                out.append((idx, names[m - 1]))
                lastMonth = m
                lastPlaced = idx
            }
        }
        return out
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topLeading) {
                    ForEach(monthHeaders, id: \.weekIndex) { item in
                        Text(item.label)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .offset(x: CGFloat(item.weekIndex) * (cellSize + gap))
                    }
                }
                .frame(height: 15, alignment: .leading)

                HStack(alignment: .top, spacing: gap) {
                    ForEach(weeks) { week in
                        VStack(spacing: gap) {
                            ForEach(week.days.prefix(7)) { day in
                                let isSelected = selectedDay?.id == day.id
                                RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                                    .fill(Self.tileColor(for: day.level))
                                    .frame(width: cellSize, height: cellSize)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                                            .strokeBorder(
                                                isSelected
                                                    ? Color.white.opacity(0.95)
                                                    : Color.white.opacity(day.level == 0 ? 0.045 : 0.0),
                                                lineWidth: isSelected ? 1.4 : 0.6
                                            )
                                    )
                                    .onTapGesture {
                                        HapticFeedback.selection()
                                        if selectedDay?.id == day.id {
                                            selectedDay = nil
                                        } else {
                                            selectedDay = day
                                        }
                                    }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
        .defaultScrollAnchor(.trailing)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
        )
    }

    private static func tileColor(for level: Int) -> Color {
        switch level {
        case 1:
            Color(UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.055, green: 0.267, blue: 0.161, alpha: 1.0) // #0E4429
                : UIColor(red: 0.608, green: 0.914, blue: 0.659, alpha: 1.0) })
        case 2:
            Color(UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.000, green: 0.427, blue: 0.196, alpha: 1.0) // #006D32
                : UIColor(red: 0.251, green: 0.769, blue: 0.388, alpha: 1.0) })
        case 3:
            Color(UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.149, green: 0.651, blue: 0.255, alpha: 1.0) // #26A641
                : UIColor(red: 0.188, green: 0.631, blue: 0.306, alpha: 1.0) })
        case 4...:
            Color(UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.224, green: 0.827, blue: 0.325, alpha: 1.0) // #39D353
                : UIColor(red: 0.129, green: 0.431, blue: 0.224, alpha: 1.0) })
        default:
            Color(UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.086, green: 0.106, blue: 0.133, alpha: 1.0) // #161B22
                : UIColor(red: 0.922, green: 0.929, blue: 0.941, alpha: 1.0) })
        }
    }
}
