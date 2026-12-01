import SwiftUI
import UIKit

/// 100% IPA-identical Explore Hub (`photo_2`, `photo_3`, `photo_4`, `photo_8` of `03-13-41`):
/// Top-right circular Liquid Glass `🔍` search button, `Explore` large header, `Discover` section
/// (`Trending Repositories` purple flame + `Awesome Lists` coral-red smiley), and personalized `Activity` feed
/// with Release OpenGraph cards, Contributed/Merged PR cards with branch pills + Markdown + reactions,
/// and `Recommended for you` repository cards.
struct ExploreHubView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var activityEvents: [GitHubActivityEvent] = []
    @State private var selectedFilter: String = "All"
    @State private var isLoading: Bool = true
    @State private var showGlobalSearch: Bool = false

    private let activityFilters = ["All", "Releases", "Pull Requests", "Repositories", "Stars", "Recommendations"]

    private var visibleEvents: [GitHubActivityEvent] {
        guard selectedFilter != "All" else { return activityEvents }
        return activityEvents.filter { $0.kind.filterCategory == selectedFilter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Spacer()
                    LiquidGlassIconButton(systemImage: "magnifyingglass", accessibilityTitle: "Search GitHub", size: 40) {
                        showGlobalSearch = true
                    }
                }
                .padding(.top, 4)

                Text("Explore")
                    .font(ZitTypography.display(34))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.top, -6)

                // `Discover` section (`photo_3_2026-12-01_03-13-41.jpg`)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Discover")
                        .font(ZitTypography.sectionHeader(20))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    VStack(spacing: 0) {
                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.trending)
                        } label: {
                            HStack(spacing: 14) {
                                MyWorkIconBadge(
                                    octicon: "flame",
                                    background: Color(red: 0.537, green: 0.341, blue: 0.898),
                                    size: 34
                                )
                                Text("Trending Repositories")
                                    .font(.system(size: 17, weight: .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.99))

                        Divider()
                            .background(PrimerPalette.hairline)
                            .padding(.leading, 64)

                        Button {
                            HapticFeedback.tap()
                            navigationPath.append(ZitRoute.awesomeLists)
                        } label: {
                            HStack(spacing: 14) {
                                MyWorkIconBadge(
                                    octicon: "smiley",
                                    background: Color(red: 0.922, green: 0.325, blue: 0.290),
                                    size: 34
                                )
                                Text("Awesome Lists")
                                    .font(.system(size: 17, weight: .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(.rect)
                        }
                        .buttonStyle(TactilePressStyle(pressedScale: 0.99))
                    }
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                // `Activity` header + Filter menu (`photo_3_2026-12-01_03-13-41.jpg`)
                HStack {
                    Text("Activity")
                        .font(ZitTypography.sectionHeader(20))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Menu {
                        ForEach(activityFilters, id: \.self) { f in
                            Button {
                                HapticFeedback.selection()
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
                                .font(.system(size: 16, weight: .semibold))
                            if selectedFilter != "All" {
                                Text(selectedFilter)
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .foregroundStyle(selectedFilter == "All" ? PrimerPalette.fgAccent : PrimerPalette.fgAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    }
                    .accessibilityLabel("Filter activity")
                }
                .padding(.top, 4)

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
                        Text("Star repositories and follow contributors to receive personalized releases, pull requests, and recommendations here.")
                            .font(.subheadline)
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    LazyVStack(spacing: 24) {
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
        .fullScreenCover(isPresented: $showGlobalSearch) {
            GlobalSearchView { selectedRoute in
                showGlobalSearch = false
                navigationPath.append(selectedRoute)
            }
        }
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

struct ExploreActivityCard: View {
    @State var event: GitHubActivityEvent
    @Binding var navigationPath: NavigationPath

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            actorHeaderOnCanvas

            switch event.kind {
            case .publishedRelease:
                releasePayloadCard
            case .mergedPR, .openedPR, .openedIssue, .createdDiscussion:
                pullRequestOrIssuePayloadCard
            case .recommendedRepo, .starred, .forked, .createdRepo, .pushed, .madePublic:
                repositoryPayloadCard
            }
        }
    }

    // MARK: - Actor Row Directly on Canvas (`photo_2`, `photo_3`, `photo_4`, `photo_8`)

    private var actorHeaderOnCanvas: some View {
        HStack(spacing: 12) {
            if event.kind == .recommendedRepo {
                ZStack {
                    Circle()
                        .fill(PrimerPalette.canvasCard)
                        .frame(width: 36, height: 36)
                    OcticonView(name: "telescope", size: 17)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text("Recommended for you")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)

                Spacer()
            } else {
                Button {
                    if event.actorLogin.contains("/") {
                        navigationPath.append(ZitRoute.repositoryDetail(owner: event.repoOwner, name: event.repoName))
                    } else {
                        let cleanLogin = event.actorLogin.replacingOccurrences(of: "[bot]", with: "")
                        navigationPath.append(ZitRoute.profile(login: cleanLogin))
                    }
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        AsyncImage(url: event.actorAvatarURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(PrimerPalette.canvasCard)
                                    .overlay(OcticonView(name: "mark-github", size: 16).foregroundStyle(PrimerPalette.fgMuted))
                            }
                        }
                        .frame(width: 36, height: 36)
                        .clipShape(.circle)

                        actorCornerBadge
                            .offset(x: 3, y: 3)
                    }
                }
                .buttonStyle(.plain)

                Text(
                    Self.actorHeadlineAttributed(
                        actor: event.actorLogin,
                        headline: event.actionHeadline,
                        targetRepoDisplay: (event.kind == .mergedPR || event.kind == .openedPR)
                            ? "\(event.repoOwner) / \(event.repoName)"
                            : nil
                    )
                )
                    .font(.system(size: 15))
                    .lineLimit(2)

                Spacer(minLength: 6)

                Text(RelativeTimeFormatter.compactString(from: event.createdAt))
                    .font(.system(size: 14))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
        }
    }

    @ViewBuilder
    private var actorCornerBadge: some View {
        switch event.kind {
        case .publishedRelease:
            ZStack {
                Circle()
                    .fill(Color(red: 0.137, green: 0.525, blue: 0.212))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(PrimerPalette.canvasPrimary, lineWidth: 2))
                OcticonView(name: "tag", size: 9.5)
                    .foregroundStyle(.white)
            }
        case .mergedPR:
            ZStack {
                Circle()
                    .fill(Color(red: 0.537, green: 0.341, blue: 0.898))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(PrimerPalette.canvasPrimary, lineWidth: 2))
                OcticonView(name: "git-merge", size: 9.5)
                    .foregroundStyle(.white)
            }
        case .openedPR:
            ZStack {
                Circle()
                    .fill(Color(red: 0.137, green: 0.525, blue: 0.212))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(PrimerPalette.canvasPrimary, lineWidth: 2))
                OcticonView(name: "git-pull-request", size: 9.5)
                    .foregroundStyle(.white)
            }
        case .starred:
            ZStack {
                Circle()
                    .fill(Color(red: 0.85, green: 0.62, blue: 0.14))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(PrimerPalette.canvasPrimary, lineWidth: 2))
                Image(systemName: "star.fill")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
            }
        default:
            EmptyView()
        }
    }

    // MARK: - 1. Published Release Card (`photo_3` & `photo_8` of `03-13-41`)

    private var releasePayloadCard: some View {
        let bannerURL = event.openGraphImageURL
            ?? URL(string: "https://opengraph.githubassets.com/1/\(event.repoFullName)/releases/tag/\(event.releaseTag ?? "latest")")

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                navigationPath.append(ZitRoute.repoReleases(owner: event.repoOwner, name: event.repoName))
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    AsyncImage(url: bannerURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(height: 178)
                                .clipped()
                        default:
                            ZStack {
                                PrimerPalette.canvasCard
                                OcticonView(name: "tag", size: 30)
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .frame(height: 164)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        repoOwnerHeaderRow(avatarURL: event.repository?.ownerAvatarURL ?? URL(string: "https://github.com/\(event.repoOwner).png?size=96"))

                        Text(event.detailTitle ?? event.releaseTag ?? "Release")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            if let body = event.detailBody, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                GitHubMarkdownView(
                    markdown: body,
                    bodyHTML: event.detailBodyHTML,
                    owner: event.repoOwner,
                    repo: event.repoName,
                    collapsible: true,
                    collapsedMaxHeight: 200,
                    onOpenRoute: { route in
                        navigationPath.append(route)
                    }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }

            NativeReactionBarView(subjectNodeID: event.subjectNodeID, reactions: $event.reactions)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }

    // MARK: - 2. Contributed / Merged PR Card (`photo_2_2026-12-01_03-13-41.jpg`)

    private var pullRequestOrIssuePayloadCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if let num = event.targetNumber {
                    if event.kind == .openedIssue {
                        navigationPath.append(ZitRoute.issueDetail(owner: event.repoOwner, repo: event.repoName, number: num))
                    } else {
                        navigationPath.append(ZitRoute.pullRequestDetail(owner: event.repoOwner, repo: event.repoName, number: num))
                    }
                } else {
                    navigationPath.append(ZitRoute.repositoryDetail(owner: event.repoOwner, name: event.repoName))
                }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    repoOwnerHeaderRow(
                        avatarURL: event.pullRequest?.repoOwnerAvatarURL ?? URL(string: "https://github.com/\(event.repoOwner).png?size=96"),
                        isOrganization: event.pullRequest?.repoIsOrganization ?? false
                    )

                    if let title = event.detailTitle {
                        Text(title)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            // `[ ⑂ Merged ]` + `[ main ] ← [ feat/branch ❐ ]` (`photo_2_2026-12-01_03-13-41.jpg`)
            if event.kind == .mergedPR || event.kind == .openedPR {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        IssuePRStatePill(kind: event.kind == .mergedPR ? .prMerged : .prOpen)

                        if let base = event.baseRefName, !base.isEmpty {
                            BranchRefPill(refText: base)
                        }
                        if let head = event.headRefName, !head.isEmpty {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgMuted)

                            Button {
                                UIPasteboard.general.string = head
                                HapticFeedback.selection()
                            } label: {
                                HStack(spacing: 5) {
                                    Text(head)
                                        .font(ZitTypography.mono(13, weight: .medium))
                                        .lineLimit(1)
                                    OcticonView(name: "copy", size: 12)
                                }
                                .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color(red: 0.122, green: 0.435, blue: 0.922).opacity(0.16))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color(red: 0.122, green: 0.435, blue: 0.922).opacity(0.28), lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let body = event.detailBody, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                GitHubMarkdownView(
                    markdown: body,
                    bodyHTML: event.detailBodyHTML,
                    owner: event.repoOwner,
                    repo: event.repoName,
                    collapsible: true,
                    collapsedMaxHeight: 190,
                    onOpenRoute: { route in
                        navigationPath.append(route)
                    }
                )
            }

            NativeReactionBarView(subjectNodeID: event.subjectNodeID, reactions: $event.reactions)
        }
        .padding(16)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }

    // MARK: - 3. Recommended / Starred Repository Card (`photo_4_2026-12-01_03-13-41.jpg`)

    private var repositoryPayloadCard: some View {
        let repo = event.repository
        let showBanner = (event.kind == .recommendedRepo)
        let bannerURL = event.openGraphImageURL ?? repo?.openGraphImageURL

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                navigationPath.append(ZitRoute.repositoryDetail(owner: event.repoOwner, name: event.repoName))
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if showBanner, let bannerURL {
                        AsyncImage(url: bannerURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(height: 182)
                                    .clipped()
                            default:
                                PrimerPalette.canvasCard.frame(height: 170)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        repoOwnerHeaderRow(
                            avatarURL: repo?.ownerAvatarURL ?? URL(string: "https://github.com/\(event.repoOwner).png?size=96"),
                            isOrganization: repo?.ownerIsOrganization ?? false
                        )

                        if let desc = repo?.description ?? event.detailBody, !desc.isEmpty {
                            Text(desc)
                                .font(.system(size: 15.5))
                                .foregroundStyle(PrimerPalette.fgDefault.opacity(0.94))
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                        }

                        if let repo {
                            HStack(spacing: 14) {
                                HStack(spacing: 5) {
                                    Image(systemName: "star")
                                        .font(.system(size: 13.5))
                                    Text(repo.stargazerCount.formatted())
                                        .font(.system(size: 14.5))
                                }
                                .foregroundStyle(PrimerPalette.fgMuted)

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
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            if let repo {
                Button {
                    navigationPath.append(ZitRoute.repoUsers(owner: repo.ownerLogin, name: repo.name, kind: .contributors))
                } label: {
                    HStack(spacing: 6) {
                        OcticonView(name: "person", size: 14)
                        if let count = repo.contributorsCount, count > 0 {
                            Text("\(count) \(count == 1 ? "contributor" : "contributors")")
                                .font(.system(size: 14.5))
                        } else {
                            Text("Contributors")
                                .font(.system(size: 14.5))
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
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
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                }
                .buttonStyle(TactilePressStyle())
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }

    private func repoOwnerHeaderRow(avatarURL: URL?, isOrganization: Bool = false) -> some View {
        HStack(spacing: 8) {
            AsyncImage(url: avatarURL) { phase in
                if case .success(let img) = phase {
                    img.resizable().scaledToFill()
                } else {
                    PrimerPalette.canvasCard
                }
            }
            .frame(width: 22, height: 22)
            .clipShape(
                isOrganization
                    ? AnyShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    : AnyShape(Circle())
            )

            HStack(spacing: 0) {
                Text("\(event.repoOwner) / ")
                    .font(.system(size: 15))
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text(event.repoName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }
            .lineLimit(1)
        }
    }

    static func actorHeadlineAttributed(
        actor: String,
        headline: String,
        targetRepoDisplay: String? = nil
    ) -> AttributedString {
        var out = AttributedString(actor)
        out.inlinePresentationIntent = .stronglyEmphasized
        out.foregroundColor = PrimerPalette.fgDefault
        var mid = AttributedString(" \(headline)")
        mid.foregroundColor = PrimerPalette.fgMuted
        out.append(mid)
        if let targetRepoDisplay, !targetRepoDisplay.isEmpty {
            var space = AttributedString(" ")
            space.foregroundColor = PrimerPalette.fgMuted
            out.append(space)
            var repoAttr = AttributedString(targetRepoDisplay)
            repoAttr.inlinePresentationIntent = .stronglyEmphasized
            repoAttr.foregroundColor = PrimerPalette.fgDefault
            out.append(repoAttr)
        }
        return out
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
/// OpenGraph banner, `owner / repo`, description, formatted star count, `👤 N contributors >`, working `☆ Star` button).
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
                                    .padding(.horizontal, 16)
                                    .padding(.top, 16)
                                    .padding(.bottom, 8)
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                navigationPath.append(ZitRoute.repoUsers(owner: repo.ownerLogin, name: repo.name, kind: .contributors))
                            } label: {
                                HStack(spacing: 6) {
                                    OcticonView(name: "person", size: 14)
                                    if let count = repo.contributorsCount, count > 0 {
                                        Text("\(count) contributors")
                                            .font(.system(size: 14.5))
                                    } else {
                                        Text("Contributors")
                                            .font(.system(size: 14.5))
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 12)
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
