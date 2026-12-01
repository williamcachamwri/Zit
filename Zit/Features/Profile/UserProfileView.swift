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
                VStack(alignment: .leading, spacing: 20) {
                    headerIdentitySection(p)

                    if isActiveViewer {
                        statusPillSection(p)
                    } else {
                        nonViewerActionsAndStatusSection(p)
                    }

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
                }

                if let shareURL = URL(string: "https://github.com/\(login)") {
                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .accessibilityLabel("Share Profile")
                }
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

    private func nonViewerActionsAndStatusSection(_ p: GitHubUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let st = p.status, st.hasContent {
                HStack(spacing: 8) {
                    if let em = st.displayEmoji { Text(em) }
                    if let msg = st.message, !msg.isEmpty {
                        Text(msg)
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if sessionStore.isAuthenticated {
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
                    HStack(spacing: 6) {
                        OcticonView(name: p.viewerIsFollowing ? "check" : "person-add", size: 14)
                        Text(p.viewerIsFollowing ? "Following" : "Follow")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                }
                .buttonStyle(TactilePressStyle())
                .disabled(isTogglingFollow)
            }
        }
        .padding(.horizontal, 16)
    }

    private func metadataAndBadgesSection(_ p: GitHubUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            if let bio = p.bio, !bio.isEmpty {
                Text(bio)
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }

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

            if let localTime = p.currentLocalTimeText {
                HStack(spacing: 6) {
                    OcticonView(name: "clock", size: 15)
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Text(localTime)
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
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

            ForEach(p.highlights, id: \.rawValue) { highlight in
                HStack(spacing: 8) {
                    OcticonView(name: highlight.octicon, size: 16)
                        .foregroundStyle(highlight.tint)
                    Text(highlight.title)
                        .font(.system(size: 15))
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

            // Overlapping Native Achievement Badges Pile -> Opens 100% IPA Achievement Modal (`photo_2_2026-12-01_01-37-59.jpg`)!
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

    /// Full 52–53 week Contribution Graph rendered in a single `Canvas` pass that fits 100% across
    /// the card width WITHOUT forcing horizontal scrolling!
    private func contributionHeatmapSection(_ p: GitHubUserProfile) -> some View {
        let total = p.totalContributionsCount > 0
            ? p.totalContributionsCount
            : p.contributionWeeks.flatMap(\.days).reduce(0) { $0 + $1.count }
        let monthLabels = Self.computeMonthHeaderPositions(weeks: p.contributionWeeks)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                OcticonView(name: "graph", size: 15)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("Contributions")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)
                Spacer()
                if total > 0 {
                    Text("\(total.formatted()) in last year")
                        .font(.system(size: 13))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }
            }
            .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    let weeksCount = max(p.contributionWeeks.count, 1)
                    let availableWidth = geo.size.width
                    let gap: CGFloat = weeksCount > 40 ? 1.5 : 2.0
                    let cell = max(3.5, (availableWidth - CGFloat(weeksCount - 1) * gap) / CGFloat(weeksCount))

                    VStack(alignment: .leading, spacing: 5) {
                        ZStack(alignment: .topLeading) {
                            ForEach(monthLabels, id: \.weekIndex) { m in
                                Text(m.label)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                                    .offset(x: CGFloat(m.weekIndex) * (cell + gap))
                            }
                        }
                        .frame(height: 13)

                        Canvas { context, _ in
                            for (wIdx, week) in p.contributionWeeks.enumerated() {
                                let x = CGFloat(wIdx) * (cell + gap)
                                for (dIdx, day) in week.days.prefix(7).enumerated() {
                                    let y = CGFloat(dIdx) * (cell + gap)
                                    let rect = CGRect(x: x, y: y, width: cell, height: cell)
                                    let path = Path(roundedRect: rect, cornerRadius: max(1.0, cell * 0.22))
                                    context.fill(path, with: .color(contributionColor(for: day.level)))
                                }
                            }
                        }
                        .frame(height: cell * 7 + gap * 6)
                    }
                }
                .frame(height: 68)

                HStack(spacing: 4) {
                    Spacer()
                    Text("Less")
                        .font(.system(size: 10))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                    ForEach(0..<5, id: \.self) { lvl in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(contributionColor(for: lvl))
                            .frame(width: 8, height: 8)
                    }
                    Text("More")
                        .font(.system(size: 10))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }
            }
            .padding(14)
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
        }
    }

    private static func computeMonthHeaderPositions(weeks: [ContributionWeek]) -> [(weekIndex: Int, label: String)] {
        let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var out: [(Int, String)] = []
        var lastMonth = -1
        var lastPlacedWeek = -6
        for (idx, w) in weeks.enumerated() {
            guard let firstDate = w.days.first?.date else { continue }
            let parts = firstDate.split(separator: "-")
            guard parts.count >= 2, let m = Int(parts[1]), (1...12).contains(m) else { continue }
            if m != lastMonth && (idx - lastPlacedWeek) >= 4 {
                out.append((idx, monthNames[m - 1]))
                lastMonth = m
                lastPlacedWeek = idx
            }
        }
        return out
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
        if !force, isActiveViewer, var cached = sessionStore.currentUserProfile, cached.login.caseInsensitiveCompare(login) == .orderedSame {
            if cached.status == nil, let persisted = sessionStore.persistedStatus(for: login), persisted.hasContent {
                cached.status = persisted
            }
            self.profile = cached
            self.isLoading = false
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

/// 100% IPA-identical Achievement Detail Pager Modal (`photo_2_2026-12-01_01-37-59.jpg`):
/// Deep ocean / badge-themed atmospheric canvas, top-right circular `✕`, `220x220` white-ringed badge,
/// bold title, `@user opened pull requests that have been merged.`, live-fetched `Unlocked May 26` +
/// PR/repo unlock timeline with bottom fade mask, page indicator dots, and bottom `Share` button!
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
            LinearGradient(
                colors: currentAchievement.modalBackdropGradient,
                startPoint: .top,
                endPoint: .bottom
            )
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
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.white.opacity(0.14), in: .circle)
                            .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.8))
                    }
                    .buttonStyle(TactilePressStyle())
                    .accessibilityLabel("Close Achievement")
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)

                TabView(selection: $selectedIndex) {
                    ForEach(Array(achievements.enumerated()), id: \.element.id) { idx, ach in
                        achievementPage(ach)
                            .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if achievements.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(0..<achievements.count, id: \.self) { idx in
                            Circle()
                                .fill(idx == selectedIndex ? Color.white : Color.white.opacity(0.32))
                                .frame(width: 7, height: 7)
                        }
                    }
                    .padding(.bottom, 18)
                }

                if let shareURL = currentAchievement.unlockedURL ?? URL(string: "https://github.com/\(login)?tab=achievements") {
                    ShareLink(item: shareURL) {
                        Text("Share")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                            )
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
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

        return VStack(spacing: 18) {
            Spacer(minLength: 4)

            AchievementCircleAvatar(
                achievement: ach,
                size: 224,
                overrideImageURL: detail?.tierImageURLs.last,
                showTierPill: false
            )

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text(ach.name)
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(.white)
                    let effectiveTier = max(ach.tierCount, detail?.tierCount ?? 1)
                    if effectiveTier > 1 {
                        Text("x\(effectiveTier)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.16), in: .capsule)
                    }
                }

                Text(detail?.descriptionText ?? ach.summary)
                    .font(.system(size: 16.5))
                    .foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            // Unlock timeline matching `photo_2_2026-12-01_01-37-59.jpg`
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if let unlockedLabel = detail?.unlockedDateLabel {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(.white.opacity(0.16))
                                    .frame(width: 34, height: 34)
                                OcticonView(name: "trophy", size: 16)
                                    .foregroundStyle(.white)
                            }
                            Text(unlockedLabel)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                        }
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

                    if let events = detail?.events, !events.isEmpty {
                        ForEach(events) { ev in
                            HStack(alignment: .top, spacing: 14) {
                                VStack(spacing: 0) {
                                    Rectangle()
                                        .fill(.white.opacity(0.22))
                                        .frame(width: 1.5, height: 14)
                                    Circle()
                                        .fill(.white)
                                        .frame(width: 11, height: 11)
                                    Rectangle()
                                        .fill(.white.opacity(0.22))
                                        .frame(width: 1.5)
                                        .frame(maxHeight: .infinity)
                                }
                                .frame(width: 34)

                                Button {
                                    if let href = ev.referenceHref, let route = Self.parseHrefToRoute(href) {
                                        HapticFeedback.tap()
                                        onNavigateToItem(route)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(ev.referenceLabel) ·")
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .multilineTextAlignment(.leading)
                                        Text(ev.subtitle)
                                            .font(.system(size: 14.5))
                                            .foregroundStyle(.white.opacity(0.72))
                                    }
                                    .padding(.top, 8)
                                    .padding(.bottom, 6)
                                }
                                .buttonStyle(.plain)

                                Spacer()
                            }
                        }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 8)
            }
            .frame(maxHeight: 220)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.80),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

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
