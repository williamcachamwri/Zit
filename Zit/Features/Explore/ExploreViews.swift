import SwiftUI

/// Fixed `Ảnh 3`: Explore main hub features `Trending Repositories` + `Awesome Lists` followed by
/// the real GitHub **`Activity`** feed (`GET /users/{login}/received_events` + filter menu), 100% matching the official IPA!
struct ExploreHubView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var activityEvents: [GitHubActivityEvent] = []
    @State private var selectedFilter: String = "All"
    @State private var isLoading: Bool = true

    private let activityFilters = ["All", "Stars", "Repositories", "Releases", "Code & PRs"]

    private var visibleEvents: [GitHubActivityEvent] {
        guard selectedFilter != "All" else { return activityEvents }
        return activityEvents.filter { $0.kind.filterCategory == selectedFilter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Explore")
                    .font(ZitTypography.display(30))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.top, 8)

                VStack(spacing: 0) {
                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(ZitRoute.trending)
                    } label: {
                        HStack(spacing: 14) {
                            MyWorkIconBadge(octicon: "flame", background: Color(red: 0.92, green: 0.36, blue: 0.24), size: 36)
                            Text("Trending Repositories")
                                .font(.system(size: 17, weight: .regular))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(16)
                        .contentShape(.rect)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                    Divider().padding(.leading, 66)

                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(ZitRoute.awesomeLists)
                    } label: {
                        HStack(spacing: 14) {
                            MyWorkIconBadge(octicon: "star-fill", background: Color(red: 0.56, green: 0.34, blue: 0.90), size: 36)
                            Text("Awesome Lists")
                                .font(.system(size: 17, weight: .regular))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(16)
                        .contentShape(.rect)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Exact IPA Section: `Activity` + Filter Activity menu (`Ảnh 3` fixed!)
                HStack {
                    Text("Activity")
                        .font(ZitTypography.sectionHeader(21))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Menu {
                        ForEach(activityFilters, id: \.self) { f in
                            Button {
                                selectedFilter = f
                            } label: {
                                if selectedFilter == f {
                                    Label(f, systemImage: "checkmark")
                                } else {
                                    Text(f)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "line.3.horizontal.decrease")
                                .font(.system(size: 14, weight: .semibold))
                            if selectedFilter != "All" {
                                Text(selectedFilter)
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .foregroundStyle(selectedFilter == "All" ? PrimerPalette.fgMuted : PrimerPalette.fgAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .accessibilityLabel("Filter activity")
                }

                if isLoading && activityEvents.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if visibleEvents.isEmpty {
                    VStack(spacing: 12) {
                        OcticonView(name: "telescope", size: 32)
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Text("Explore GitHub")
                            .font(.headline)
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("Star repositories and follow contributors to receive personalized activity updates here.")
                            .font(.subheadline)
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    LazyVStack(spacing: 16) {
                        ForEach(visibleEvents) { event in
                            ExploreActivityCard(event: event, navigationPath: $navigationPath)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            activityEvents = await GitHubAPIClient.shared.fetchExploreActivityFeed(login: sessionStore.activeLogin, bypassCache: true)
        }
        .task(id: sessionStore.activeLogin) {
            isLoading = true
            activityEvents = await GitHubAPIClient.shared.fetchExploreActivityFeed(login: sessionStore.activeLogin, bypassCache: false)
            isLoading = false
        }
    }
}

private struct ExploreActivityCard: View {
    @State var event: GitHubActivityEvent
    @Binding var navigationPath: NavigationPath

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Actor header row (`@actor starred a repository · 3h`)
            HStack(spacing: 10) {
                Button {
                    navigationPath.append(ZitRoute.profile(login: event.actorLogin))
                } label: {
                    AsyncImage(url: event.actorAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .clipShape(.circle)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    (
                        Text(event.actorLogin)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        +
                        Text(" \(event.actionHeadline)")
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    )
                    .lineLimit(2)

                    Text(RelativeTimeFormatter.compactString(from: event.createdAt))
                        .font(.system(size: 12.5))
                        .foregroundStyle(PrimerPalette.fgSubtle)
                }

                Spacer()
            }

            // Inner payload card
            if let repo = event.repository {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        navigationPath.append(ZitRoute.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                AsyncImage(url: repo.ownerAvatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasPrimary)
                                    }
                                }
                                .frame(width: 20, height: 20)
                                .clipShape(.circle)

                                Text("\(repo.ownerLogin) / ")
                                    .font(.system(size: 14))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                +
                                Text(repo.name)
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }

                            if let desc = repo.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(3)
                            }

                            HStack(spacing: 14) {
                                HStack(spacing: 4) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Color(red: 0.94, green: 0.75, blue: 0.20))
                                    Text(repo.stargazerCount.formatted())
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                if let lang = repo.primaryLanguage {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(PrimerPalette.languageColor(for: lang, hex: repo.primaryLanguageHex))
                                            .frame(width: 10, height: 10)
                                        Text(lang)
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task {
                            if let next = try? await GitHubAPIClient.shared.toggleStar(
                                owner: repo.ownerLogin,
                                name: repo.name,
                                currentlyStarred: repo.viewerHasStarred
                            ) {
                                HapticFeedback.commit()
                                event.repository?.viewerHasStarred = next
                                event.repository?.stargazerCount += next ? 1 : -1
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: repo.viewerHasStarred ? "star.fill" : "star")
                                .foregroundStyle(repo.viewerHasStarred ? Color(red: 0.94, green: 0.75, blue: 0.20) : PrimerPalette.fgDefault)
                            Text(repo.viewerHasStarred ? "Starred" : "Star")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(TactilePressStyle())
                }
                .padding(14)
                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
            } else {
                Button {
                    if event.kind == .publishedRelease {
                        navigationPath.append(ZitRoute.repoReleases(owner: event.repoOwner, name: event.repoName))
                    } else if event.kind == .openedPR, let num = event.targetNumber {
                        navigationPath.append(ZitRoute.pullRequestDetail(owner: event.repoOwner, repo: event.repoName, number: num))
                    } else if event.kind == .openedIssue, let num = event.targetNumber {
                        navigationPath.append(ZitRoute.issueDetail(owner: event.repoOwner, repo: event.repoName, number: num))
                    } else {
                        navigationPath.append(ZitRoute.repositoryDetail(owner: event.repoOwner, name: event.repoName))
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            OcticonView(name: event.kind == .publishedRelease ? "tag" : "repo", size: 14)
                                .foregroundStyle(PrimerPalette.fgAccent)
                            Text(event.repoFullName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                        }
                        if let title = event.detailTitle {
                            Text(title)
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .multilineTextAlignment(.leading)
                        }
                        if let body = event.detailBody {
                            Text(body)
                                .font(.system(size: 13.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Exact match to Screenshot #7 (`Trending`: `Today ⌄`, `Language ⌄`, `Spoken Language ⌄`,
/// full-bleed OpenGraph banner, owner avatar + repo name, description, `☆ 535 today`, language dot,
/// `👤 N contributors >`, full-width `☆ Star` button).
struct TrendingRepositoriesView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var navigationPath: NavigationPath

    @State private var period: GitHubExploreService.Period = .daily
    @State private var language: String = "All"
    @State private var spokenLanguage: String = ""
    @State private var items: [TrendingRepositoryItem] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    private let popularLanguages = [
        "All", "Swift", "Rust", "TypeScript", "JavaScript", "Python", "Go",
        "C", "C++", "C#", "Java", "Kotlin", "Ruby", "PHP", "Shell", "Zig", "Dart",
    ]

    private let spokenLanguages: [(code: String, name: String)] = [
        ("", "Any"),
        ("en", "English"),
        ("vi", "Vietnamese"),
        ("zh", "Chinese"),
        ("ja", "Japanese"),
        ("ko", "Korean"),
        ("fr", "French"),
        ("de", "German"),
        ("es", "Spanish"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(GitHubExploreService.Period.allCases, id: \.self) { p in
                                Button(p.displayTitle) { period = p }
                            }
                        } label: {
                            pill(period.displayTitle, active: true)
                        }

                        Menu {
                            ForEach(popularLanguages, id: \.self) { lang in
                                Button(lang) { language = lang }
                            }
                        } label: {
                            pill(language == "All" ? "Language" : language, active: language != "All")
                        }

                        Menu {
                            ForEach(spokenLanguages, id: \.code) { sp in
                                Button(sp.name) { spokenLanguage = sp.code }
                            }
                        } label: {
                            let label = spokenLanguages.first(where: { $0.code == spokenLanguage })?.name ?? "Spoken Language"
                            pill(spokenLanguage.isEmpty ? "Spoken Language" : label, active: !spokenLanguage.isEmpty)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }

            ScrollView {
                if isLoading && items.isEmpty {
                    ProgressView()
                        .padding(.top, 80)
                        .frame(maxWidth: .infinity)
                } else if items.isEmpty {
                    ContentUnavailableView("Trending Unavailable", systemImage: "flame", description: Text(errorMessage ?? "Try using different filters."))
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 20) {
                        ForEach(items) { item in
                            TrendingHeroCard(
                                item: item,
                                onOpen: {
                                    navigationPath.append(
                                        ZitRoute.repositoryDetail(owner: item.repository.ownerLogin, name: item.repository.name)
                                    )
                                },
                                onOpenContributors: {
                                    navigationPath.append(
                                        ZitRoute.repoUsers(owner: item.repository.ownerLogin, name: item.repository.name, kind: .contributors)
                                    )
                                }
                            )
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.bottom, 100)
                }
            }
            .refreshable {
                await loadTrending()
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Trending")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .task(id: "\(period.rawValue)-\(language)-\(spokenLanguage)") {
            await loadTrending()
        }
    }

    private func pill(_ title: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 14, weight: active ? .semibold : .medium))
            Image(systemName: "chevron.down")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(PrimerPalette.fgMuted)
        }
        .foregroundStyle(PrimerPalette.fgDefault)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func loadTrending() async {
        isLoading = true
        do {
            items = try await GitHubAPIClient.shared.exploreService.fetchTrending(
                period: period,
                language: language == "All" ? nil : language,
                spokenLanguage: spokenLanguage.isEmpty ? nil : spokenLanguage
            )
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct TrendingHeroCard: View {
    @State var item: TrendingRepositoryItem
    let onOpen: () -> Void
    var onOpenContributors: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    AsyncImage(url: item.repository.openGraphImageURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(height: 190)
                                .clipped()
                        default:
                            ZStack {
                                PrimerPalette.canvasCard
                                OcticonView(name: "mark-github", size: 36)
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .frame(height: 180)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            AsyncImage(url: item.repository.ownerAvatarURL) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    RoundedRectangle(cornerRadius: 8).fill(PrimerPalette.canvasCard)
                                }
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.repository.ownerLogin)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                                Text(item.repository.name)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                            }
                        }

                        if let desc = item.repository.description, !desc.isEmpty {
                            Text(desc)
                                .font(.system(size: 15.5))
                                .foregroundStyle(PrimerPalette.fgDefault.opacity(0.92))
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                        }

                        HStack(spacing: 14) {
                            HStack(spacing: 5) {
                                Image(systemName: "star")
                                    .font(.system(size: 13.5))
                                Text(item.periodLabel)
                                    .font(.system(size: 14.5))
                            }
                            .foregroundStyle(PrimerPalette.fgMuted)

                            if let lang = item.repository.primaryLanguage {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(PrimerPalette.languageColor(for: lang, hex: item.repository.primaryLanguageHex))
                                        .frame(width: 11, height: 11)
                                    Text(lang)
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
            }
            .buttonStyle(.plain)

            if let onOpenContributors {
                Button(action: onOpenContributors) {
                    HStack(spacing: 6) {
                        OcticonView(name: "person", size: 14)
                        Text("\(max(item.contributorsCount, 1)) contributors")
                            .font(.system(size: 14.5))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
                .buttonStyle(.plain)
            }

            Button {
                Task {
                    if let next = try? await GitHubAPIClient.shared.toggleStar(
                        owner: item.repository.ownerLogin,
                        name: item.repository.name,
                        currentlyStarred: item.repository.viewerHasStarred
                    ) {
                        HapticFeedback.commit()
                        item.repository.viewerHasStarred = next
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: item.repository.viewerHasStarred ? "star.fill" : "star")
                        .foregroundStyle(item.repository.viewerHasStarred ? Color(red: 0.94, green: 0.75, blue: 0.20) : PrimerPalette.fgDefault)
                    Text(item.repository.viewerHasStarred ? "Starred" : "Star")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }
            .buttonStyle(TactilePressStyle())
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(PrimerPalette.canvasElevated)
    }
}

/// Exact match to Screenshot #8 (`Awesome Lists`: large bold `Awesome Lists` title,
/// OpenGraph banner, `owner / repo`, description, formatted star count, working `☆ Star` button).
struct AwesomeListsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var navigationPath: NavigationPath

    @State private var repos: [GitHubRepository] = []
    @State private var isLoading: Bool = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Awesome Lists")
                    .font(ZitTypography.display(32))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 16)

                if isLoading && repos.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    ForEach(Array(repos.enumerated()), id: \.element.id) { idx, repo in
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                navigationPath.append(ZitRoute.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    AsyncImage(url: repo.openGraphImageURL) { phase in
                                        if case .success(let image) = phase {
                                            image
                                                .resizable()
                                                .scaledToFill()
                                                .frame(height: 185)
                                                .clipped()
                                        } else {
                                            PrimerPalette.canvasCard.frame(height: 170)
                                        }
                                    }

                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(spacing: 8) {
                                            AsyncImage(url: repo.ownerAvatarURL) { phase in
                                                if case .success(let img) = phase {
                                                    img.resizable().scaledToFill()
                                                } else {
                                                    Circle().fill(PrimerPalette.canvasCard)
                                                }
                                            }
                                            .frame(width: 24, height: 24)
                                            .clipShape(.circle)

                                            HStack(spacing: 0) {
                                                Text("\(repo.ownerLogin) / ")
                                                    .foregroundStyle(PrimerPalette.fgMuted)
                                                Text(repo.name)
                                                    .fontWeight(.bold)
                                                    .foregroundStyle(PrimerPalette.fgDefault)
                                            }
                                            .font(.system(size: 15.5))
                                            .lineLimit(1)
                                        }

                                        if let desc = repo.description {
                                            Text(desc)
                                                .font(.system(size: 15.5))
                                                .foregroundStyle(PrimerPalette.fgDefault)
                                                .multilineTextAlignment(.leading)
                                        }

                                        HStack(spacing: 5) {
                                            Image(systemName: "star")
                                            Text(repo.stargazerCount.formatted())
                                        }
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    }
                                    .padding(16)
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                Task {
                                    if let next = try? await GitHubAPIClient.shared.toggleStar(
                                        owner: repo.ownerLogin,
                                        name: repo.name,
                                        currentlyStarred: repo.viewerHasStarred
                                    ) {
                                        HapticFeedback.commit()
                                        repos[idx].viewerHasStarred = next
                                        repos[idx].stargazerCount += next ? 1 : -1
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: repo.viewerHasStarred ? "star.fill" : "star")
                                        .foregroundStyle(repo.viewerHasStarred ? Color(red: 0.94, green: 0.75, blue: 0.20) : PrimerPalette.fgDefault)
                                    Text(repo.viewerHasStarred ? "Starred" : "Star")
                                        .fontWeight(.semibold)
                                }
                                .font(.system(size: 15.5))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(TactilePressStyle())
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                        }
                        .background(PrimerPalette.canvasElevated)
                    }
                }
            }
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarBackButtonHidden(true)
        .refreshable {
            repos = (try? await GitHubAPIClient.shared.fetchAwesomeLists(bypassCache: true)) ?? []
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .task {
            repos = (try? await GitHubAPIClient.shared.fetchAwesomeLists()) ?? []
            isLoading = false
        }
    }
}
