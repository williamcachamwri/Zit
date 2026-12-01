import SwiftUI

struct ExploreHubView: View {
    @Binding var navigationPath: NavigationPath
    @State private var previewTrending: [TrendingRepositoryItem] = []
    @State private var isLoading: Bool = true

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
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Trending Repositories")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Text("See what the GitHub community is most excited about today")
                                    .font(.caption)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(16)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                    Divider().padding(.leading, 66)

                    Button {
                        HapticFeedback.tap()
                        navigationPath.append(ZitRoute.awesomeLists)
                    } label: {
                        HStack(spacing: 14) {
                            MyWorkIconBadge(octicon: "star-fill", background: Color(red: 0.92, green: 0.34, blue: 0.65), size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Awesome Lists")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Text("Community-curated collections across software engineering")
                                    .font(.caption)
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(16)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.99))
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                HStack {
                    Text("Today's Highlights")
                        .font(ZitTypography.sectionHeader(20))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Button("See all") {
                        navigationPath.append(ZitRoute.trending)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PrimerPalette.fgAccent)
                }

                if isLoading && previewTrending.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else {
                    ForEach(previewTrending.prefix(6)) { item in
                        TrendingHeroCard(item: item) {
                            navigationPath.append(
                                ZitRoute.repositoryDetail(owner: item.repository.ownerLogin, name: item.repository.name)
                            )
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
            previewTrending = (try? await GitHubAPIClient.shared.exploreService.fetchTrending(period: .daily, language: nil, spokenLanguage: nil)) ?? []
        }
        .task {
            previewTrending = (try? await GitHubAPIClient.shared.exploreService.fetchTrending(period: .daily, language: nil, spokenLanguage: nil)) ?? []
            isLoading = false
        }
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

    private let popularLanguages = ["All", "Swift", "Rust", "TypeScript", "Python", "Go", "C++", "Zig", "Kotlin"]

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
                            pill(period.displayTitle)
                        }

                        Menu {
                            ForEach(popularLanguages, id: \.self) { lang in
                                Button(lang) { language = lang }
                            }
                        } label: {
                            pill(language == "All" ? "Language" : language)
                        }

                        Menu {
                            Button("Any") { spokenLanguage = "" }
                            Button("English") { spokenLanguage = "en" }
                            Button("Vietnamese") { spokenLanguage = "vi" }
                            Button("Chinese") { spokenLanguage = "zh" }
                            Button("Japanese") { spokenLanguage = "ja" }
                        } label: {
                            pill(spokenLanguage.isEmpty ? "Spoken Language" : spokenLanguage.uppercased())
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
                    ContentUnavailableView("Trending Unavailable", systemImage: "flame", description: Text(errorMessage ?? "Could not fetch live trending feed."))
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 20) {
                        ForEach(items) { item in
                            TrendingHeroCard(item: item) {
                                navigationPath.append(
                                    ZitRoute.repositoryDetail(owner: item.repository.ownerLogin, name: item.repository.name)
                                )
                            }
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
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
        }
        .task(id: "\(period.rawValue)-\(language)-\(spokenLanguage)") {
            await loadTrending()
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
                                        .fill(PrimerPalette.languageColor(for: lang))
                                        .frame(width: 11, height: 11)
                                    Text(lang)
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            OcticonView(name: "person", size: 14)
                            Text("\(max(item.contributorsCount, 5)) contributors")
                                .font(.system(size: 14.5))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .padding(16)
                }
            }
            .buttonStyle(.plain)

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
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Exact match to Screenshot #8 (`Awesome Lists`: large bold `Awesome Lists` title,
/// OpenGraph banner, `owner / repo`, description, formatted star count `545,617`, `☆ Star` button).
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
                    ForEach(repos) { repo in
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

                            HStack(spacing: 6) {
                                Image(systemName: "star")
                                Text("Star")
                                    .fontWeight(.semibold)
                            }
                            .font(.system(size: 15.5))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                        }
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
        }
        .task {
            repos = (try? await GitHubAPIClient.shared.fetchAwesomeLists()) ?? []
            isLoading = false
        }
    }
}
