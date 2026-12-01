import Foundation

nonisolated struct GitHubExploreService: Sendable {
    enum Period: String, CaseIterable, Sendable {
        case daily = "daily"
        case weekly = "weekly"
        case monthly = "monthly"

        var displayTitle: String {
            switch self {
            case .daily: "Today"
            case .weekly: "This week"
            case .monthly: "This month"
            }
        }

        var starsSuffix: String {
            switch self {
            case .daily: "today"
            case .weekly: "this week"
            case .monthly: "this month"
            }
        }
    }

    private let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    func fetchTrending(period: Period, language: String?, spokenLanguage: String?) async throws -> [TrendingRepositoryItem] {
        var path = "https://github.com/trending"
        if let language, !language.isEmpty, language != "All" {
            let slug = language.lowercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? language.lowercased()
            path += "/\(slug)"
        }

        var comps = URLComponents(string: path)!
        var items = [URLQueryItem(name: "since", value: period.rawValue)]
        if let spokenLanguage, !spokenLanguage.isEmpty {
            items.append(URLQueryItem(name: "spoken_language_code", value: spokenLanguage))
        }
        comps.queryItems = items

        var request = URLRequest(url: comps.url!)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await session.data(for: request)
        let html = String(data: data, encoding: .utf8) ?? ""
        return Self.parseTrendingHTML(html, period: period)
    }

    static func parseTrendingHTML(_ html: String, period: Period) -> [TrendingRepositoryItem] {
        let parts = html.components(separatedBy: "<article")
        var results: [TrendingRepositoryItem] = []

        let repoHrefRegex = try? NSRegularExpression(pattern: #"<h2[\s\S]{0,400}?href="/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)""#)
        let descRegex = try? NSRegularExpression(pattern: #"<p[^>]*class="[^"]*col-9[^"]*"[^>]*>([\s\S]*?)</p>"#)
        let langRegex = try? NSRegularExpression(pattern: #"itemprop="programmingLanguage">([^<]+)<"#)
        let starsTotalRegex = try? NSRegularExpression(pattern: #"href="/[^"]+/stargazers"[^>]*>[\s\S]*?([\d,]+)\s*</a>"#)
        let forksRegex = try? NSRegularExpression(pattern: #"href="/[^"]+/forks"[^>]*>[\s\S]*?([\d,]+)\s*</a>"#)
        let periodStarsRegex = try? NSRegularExpression(pattern: #"([\d,]+)\s+stars\s+(?:today|this week|this month)"#)
        let avatarRegex = try? NSRegularExpression(pattern: #"<img[^>]*class="[^"]*avatar[^"]*"[^>]*src="([^"]+)""#)

        for article in parts.dropFirst() {
            let ns = article as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            guard let repoMatch = repoHrefRegex?.firstMatch(in: article, range: fullRange),
                  repoMatch.numberOfRanges >= 3 else {
                continue
            }

            let owner = ns.substring(with: repoMatch.range(at: 1))
            let name = ns.substring(with: repoMatch.range(at: 2))

            var desc: String?
            if let dm = descRegex?.firstMatch(in: article, range: fullRange), dm.numberOfRanges > 1 {
                desc = Self.stripHTML(ns.substring(with: dm.range(at: 1)))
            }

            var lang: String?
            if let lm = langRegex?.firstMatch(in: article, range: fullRange), lm.numberOfRanges > 1 {
                lang = ns.substring(with: lm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            var totalStars = 0
            if let sm = starsTotalRegex?.firstMatch(in: article, range: fullRange), sm.numberOfRanges > 1 {
                totalStars = Int(ns.substring(with: sm.range(at: 1)).replacingOccurrences(of: ",", with: "")) ?? 0
            }

            var forks = 0
            if let fm = forksRegex?.firstMatch(in: article, range: fullRange), fm.numberOfRanges > 1 {
                forks = Int(ns.substring(with: fm.range(at: 1)).replacingOccurrences(of: ",", with: "")) ?? 0
            }

            var periodStars = 0
            if let pm = periodStarsRegex?.firstMatch(in: article, range: fullRange), pm.numberOfRanges > 1 {
                periodStars = Int(ns.substring(with: pm.range(at: 1)).replacingOccurrences(of: ",", with: "")) ?? 0
            }

            let contributorCount = max(1, ns.components(separatedBy: "avatar-user").count - 1)
            var ownerAvatar = URL(string: "https://github.com/\(owner).png?size=128")
            if ownerAvatar == nil, let am = avatarRegex?.firstMatch(in: article, range: fullRange), am.numberOfRanges > 1 {
                ownerAvatar = URL(string: ns.substring(with: am.range(at: 1)))
            }

            let ogURL = URL(string: "https://opengraph.githubassets.com/1/\(owner)/\(name)")

            let repo = GitHubRepository(
                nodeID: nil,
                databaseID: nil,
                ownerLogin: owner,
                ownerAvatarURL: ownerAvatar,
                name: name,
                description: desc,
                stargazerCount: totalStars,
                forkCount: forks,
                watchersCount: totalStars,
                openIssuesCount: 0,
                openPullRequestsCount: 0,
                primaryLanguage: lang,
                primaryLanguageHex: nil,
                defaultBranch: "main",
                isPrivate: false,
                isFork: false,
                isArchived: false,
                parentFullName: nil,
                homepageURL: nil,
                licenseName: nil,
                openGraphImageURL: ogURL,
                contributorsCount: contributorCount * 42,
                updatedAt: .now,
                viewerHasStarred: false
            )

            results.append(
                TrendingRepositoryItem(
                    repository: repo,
                    starsInPeriod: periodStars,
                    periodLabel: "\(periodStars.formatted()) \(period.starsSuffix)",
                    contributorsCount: max(contributorCount, 1)
                )
            )
        }

        return results
    }

    private static func stripHTML(_ input: String) -> String {
        let withoutTags = input.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return withoutTags
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
