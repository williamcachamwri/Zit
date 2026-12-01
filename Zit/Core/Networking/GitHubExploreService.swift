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

        var lookbackDays: Int {
            switch self {
            case .daily: 2
            case .weekly: 7
            case .monthly: 30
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
            let slug = language
                .lowercased()
                .replacingOccurrences(of: "c#", with: "c%23")
                .replacingOccurrences(of: "c++", with: "c++")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? language.lowercased()
            path += "/\(slug)"
        }

        var comps = URLComponents(string: path)!
        var items = [URLQueryItem(name: "since", value: period.rawValue)]
        if let spokenLanguage, !spokenLanguage.isEmpty {
            items.append(URLQueryItem(name: "spoken_language_code", value: spokenLanguage))
        }
        comps.queryItems = items

        var request = URLRequest(url: comps.url!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")

        if let (data, response) = try? await session.data(for: request),
           let http = response as? HTTPURLResponse,
           (200..<300).contains(http.statusCode),
           let html = String(data: data, encoding: .utf8) {
            let parsed = Self.parseTrendingHTML(html, period: period)
            if !parsed.isEmpty {
                return parsed
            }
        }

        // Resilient live GitHub REST fallback if github.com/trending HTML is unreachable
        return try await fetchTrendingFallbackViaSearchAPI(period: period, language: language)
    }

    private func fetchTrendingFallbackViaSearchAPI(period: Period, language: String?) async throws -> [TrendingRepositoryItem] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -period.lookbackDays * 3, to: .now) ?? .now
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        var q = "pushed:>\(df.string(from: cutoff)) stars:>25"
        if let language, !language.isEmpty, language != "All" {
            q += " language:\"\(language)\""
        }
        var comps = URLComponents(string: "https://api.github.com/search/repositories")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "sort", value: "stars"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "per_page", value: "25"),
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Zit-iOS/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: req)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["items"] as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { dict in
            guard let repo = GitHubAPIClient.parseRESTRepo(dict) else { return nil }
            let estStars = max(1, repo.stargazerCount / max(period.lookbackDays * 8, 1))
            return TrendingRepositoryItem(
                repository: repo,
                starsInPeriod: estStars,
                periodLabel: "\(repo.stargazerCount.formatted()) stars",
                contributorsCount: max(1, repo.forkCount > 0 ? min(repo.forkCount, 120) : 5)
            )
        }
    }

    static func parseTrendingHTML(_ html: String, period: Period) -> [TrendingRepositoryItem] {
        let parts = html.components(separatedBy: "<article")
        var results: [TrendingRepositoryItem] = []

        // Extract entire <h2>...</h2> block first so arbitrarily long data-hydro-click attributes NEVER truncate!
        let h2BlockRegex = try? NSRegularExpression(pattern: #"<h2[^>]*>([\s\S]*?)</h2>"#, options: [.caseInsensitive])
        let hrefInsideH2Regex = try? NSRegularExpression(pattern: #"href="/([^/"\s?#]+)/([^/"\s?#]+)""#)
        let mutedDescRegex = try? NSRegularExpression(pattern: #"<p[^>]*class="[^"]*color-fg-muted[^"]*"[^>]*>([\s\S]*?)</p>"#)
        let fallbackDescRegex = try? NSRegularExpression(pattern: #"<p[^>]*>([\s\S]*?)</p>"#)
        let langRegex = try? NSRegularExpression(pattern: #"itemprop="programmingLanguage">\s*([^<]+?)\s*<"#)
        let langColorRegex = try? NSRegularExpression(pattern: #"repo-language-color"[^>]*style="background-color:\s*(#[0-9a-fA-F]{6})""#)
        let starsTotalRegex = try? NSRegularExpression(pattern: #"/stargazers"[^>]*>[\s\S]*?([\d,]+)\s*</a>"#)
        let forksRegex = try? NSRegularExpression(pattern: #"/forks"[^>]*>[\s\S]*?([\d,]+)\s*</a>"#)
        let periodStarsRegex = try? NSRegularExpression(pattern: #"([\d,]+)\s+stars?\s+(?:today|this week|this month)"#, options: [.caseInsensitive])

        for article in parts.dropFirst() {
            let ns = article as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            guard let h2Match = h2BlockRegex?.firstMatch(in: article, range: fullRange),
                  h2Match.numberOfRanges > 1 else {
                continue
            }
            let h2Inner = ns.substring(with: h2Match.range(at: 1))
            let h2NS = h2Inner as NSString
            guard let hrefMatch = hrefInsideH2Regex?.firstMatch(in: h2Inner, range: NSRange(location: 0, length: h2NS.length)),
                  hrefMatch.numberOfRanges >= 3 else {
                continue
            }

            let owner = h2NS.substring(with: hrefMatch.range(at: 1))
            let name = h2NS.substring(with: hrefMatch.range(at: 2))
            guard owner != "sponsors" && owner != "login" else { continue }

            let afterH2Start = h2Match.range.location + h2Match.range.length
            let afterH2Range = NSRange(location: afterH2Start, length: max(0, ns.length - afterH2Start))

            var desc: String?
            if let dm = (mutedDescRegex?.firstMatch(in: article, range: afterH2Range)
                ?? fallbackDescRegex?.firstMatch(in: article, range: afterH2Range)),
               dm.numberOfRanges > 1 {
                let cleaned = Self.stripHTML(ns.substring(with: dm.range(at: 1)))
                if !cleaned.isEmpty { desc = cleaned }
            }

            var lang: String?
            if let lm = langRegex?.firstMatch(in: article, range: fullRange), lm.numberOfRanges > 1 {
                lang = ns.substring(with: lm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            var langHex: String?
            if let cm = langColorRegex?.firstMatch(in: article, range: fullRange), cm.numberOfRanges > 1 {
                langHex = ns.substring(with: cm.range(at: 1))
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

            let builtByAvatars = max(1, ns.components(separatedBy: "avatar-user").count - 1)
            let ownerAvatar = URL(string: "https://github.com/\(owner).png?size=128")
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
                primaryLanguageHex: langHex,
                defaultBranch: "main",
                isPrivate: false,
                isFork: false,
                isArchived: false,
                parentFullName: nil,
                homepageURL: nil,
                licenseName: nil,
                openGraphImageURL: ogURL,
                contributorsCount: builtByAvatars,
                updatedAt: .now,
                viewerHasStarred: false
            )

            let displayStars = periodStars > 0
                ? "\(periodStars.formatted()) \(period.starsSuffix)"
                : "\(totalStars.formatted()) stars"

            results.append(
                TrendingRepositoryItem(
                    repository: repo,
                    starsInPeriod: periodStars,
                    periodLabel: displayStars,
                    contributorsCount: builtByAvatars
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
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
