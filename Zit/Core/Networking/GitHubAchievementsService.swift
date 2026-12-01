import Foundation

nonisolated struct GitHubAchievementsService: Sendable {
    private let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    /// Fetches real unlocked GitHub Achievements from `https://github.com/<login>?tab=achievements`
    func fetchAchievements(for login: String) async -> [GitHubAchievement] {
        guard let encoded = login.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://github.com/\(encoded)?tab=achievements") else {
            return []
        }

        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return []
        }

        return Self.parseAchievementsHTML(html, login: login)
    }

    /// Parses live profile page HTML for pronouns, Developer Program badge, pinned repos, and contribution calendar when unauthenticated.
    func fetchPublicProfileSupplemental(for login: String) async -> (
        pronouns: String?,
        isDevProgramMember: Bool,
        pinnedFullNames: [String],
        contributionWeeks: [ContributionWeek]
    ) {
        guard let encoded = login.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://github.com/\(encoded)") else {
            return (nil, false, [], [])
        }

        var request = URLRequest(url: url)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await session.data(for: request),
              let html = String(data: data, encoding: .utf8) else {
            return (nil, false, [], [])
        }

        // Pronouns
        var pronouns: String?
        if let range = html.range(of: #"itemprop="pronouns"[^>]*>([^<]+)<"#, options: .regularExpression) {
            let match = String(html[range])
            if let gt = match.firstIndex(of: ">"), let lt = match.lastIndex(of: "<"), gt < lt {
                let text = match[match.index(after: gt)..<lt].trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { pronouns = text }
            }
        }

        let isDevProgram = html.contains("Developer Program Member")

        // Pinned items
        var pinned: [String] = []
        let pinPattern = #"<span[^>]*class="[^"]*repo[^"]*"[^>]*>\s*([A-Za-z0-9._-]+)\s*</span>"#
        if let pinnedSectionRange = html.range(of: "js-pinned-items-reorder-container") {
            let tail = String(html[pinnedSectionRange.lowerBound...].prefix(24000))
            // Extract href="/owner/repo" inside pinned-item-list-item
            let hrefRegex = try? NSRegularExpression(pattern: #"pinned-item-list-item[\s\S]{0,900}?href="/([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)""#)
            let ns = tail as NSString
            let matches = hrefRegex?.matches(in: tail, range: NSRange(location: 0, length: ns.length)) ?? []
            for m in matches where m.numberOfRanges > 1 {
                let repoFull = ns.substring(with: m.range(at: 1))
                if !pinned.contains(repoFull) { pinned.append(repoFull) }
            }
            if pinned.isEmpty, let fallbackRegex = try? NSRegularExpression(pattern: pinPattern) {
                let fMatches = fallbackRegex.matches(in: tail, range: NSRange(location: 0, length: ns.length))
                for m in fMatches where m.numberOfRanges > 1 {
                    let rName = ns.substring(with: m.range(at: 1))
                    let full = "\(login)/\(rName)"
                    if !pinned.contains(full) { pinned.append(full) }
                }
            }
        }

        // Also fetch contribution calendar fragment
        var weeks: [ContributionWeek] = []
        if let contribURL = URL(string: "https://github.com/users/\(encoded)/contributions"),
           let (cData, _) = try? await session.data(from: contribURL),
           let cHTML = String(data: cData, encoding: .utf8) {
            weeks = Self.parseContributionsHTML(cHTML)
        }

        return (pronouns, isDevProgram, Array(pinned.prefix(6)), weeks)
    }

    static func parseAchievementsHTML(_ html: String, login: String) -> [GitHubAchievement] {
        var results: [GitHubAchievement] = []
        var seen = Set<String>()

        // Match achievement cards containing ?achievement=<slug>&tab=achievements and img src + alt
        let cardRegex = try? NSRegularExpression(
            pattern: #"achievement=([a-z0-9-]+)[\s\S]{0,1200}?<img[^>]+src="([^"]+)"[^>]*alt="Achievement:\s*([^"]+)"[\s\S]{0,800}?(?:achievement-tier-label[^>]*>\s*x(\d+)\s*<)?"#,
            options: [.caseInsensitive]
        )
        let ns = html as NSString
        let matches = cardRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []

        for match in matches {
            let slug = ns.substring(with: match.range(at: 1)).lowercased()
            guard !seen.contains(slug) else { continue }
            seen.insert(slug)

            let imgRaw = ns.substring(with: match.range(at: 2))
            let titleRaw = ns.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
            var tier = 1
            if match.numberOfRanges > 4, match.range(at: 4).location != NSNotFound {
                tier = Int(ns.substring(with: match.range(at: 4))) ?? 1
            }

            let criteria = GitHubAchievement.officialCatalogDefinitions.first(where: { $0.slug == slug })?.criteria
                ?? "Unlocked on GitHub by @\(login)."

            results.append(
                GitHubAchievement(
                    slug: slug,
                    name: titleRaw,
                    tierCount: tier,
                    badgeImageURL: URL(string: imgRaw),
                    summary: criteria,
                    unlockedContext: "@\(login)",
                    unlockedURL: URL(string: "https://github.com/\(login)?achievement=\(slug)&tab=achievements")
                )
            )
        }

        // Secondary fallback regex if GitHub swapped src/alt attribute order
        if results.isEmpty {
            let altFirstRegex = try? NSRegularExpression(
                pattern: #"achievement=([a-z0-9-]+)[\s\S]{0,1200}?alt="Achievement:\s*([^"]+)"[^>]*src="([^"]+)""#,
                options: [.caseInsensitive]
            )
            let m2 = altFirstRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
            for match in m2 {
                let slug = ns.substring(with: match.range(at: 1)).lowercased()
                guard !seen.contains(slug) else { continue }
                seen.insert(slug)
                let title = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let img = ns.substring(with: match.range(at: 3))
                let criteria = GitHubAchievement.officialCatalogDefinitions.first(where: { $0.slug == slug })?.criteria
                    ?? "Unlocked on GitHub by @\(login)."
                results.append(
                    GitHubAchievement(
                        slug: slug,
                        name: title,
                        tierCount: 1,
                        badgeImageURL: URL(string: img),
                        summary: criteria,
                        unlockedContext: "@\(login)",
                        unlockedURL: URL(string: "https://github.com/\(login)?achievement=\(slug)&tab=achievements")
                    )
                )
            }
        }

        return results
    }

    static func parseContributionsHTML(_ html: String) -> [ContributionWeek] {
        let dayRegex = try? NSRegularExpression(pattern: #"data-date="(\d{4}-\d{2}-\d{2})"[^>]*data-level="(\d)""#)
        let ns = html as NSString
        let matches = dayRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        var days: [ContributionDay] = []
        days.reserveCapacity(matches.count)
        for m in matches where m.numberOfRanges >= 3 {
            let d = ns.substring(with: m.range(at: 1))
            let lvl = Int(ns.substring(with: m.range(at: 2))) ?? 0
            days.append(ContributionDay(date: d, level: min(max(lvl, 0), 4), count: lvl * 3))
        }
        days.sort { $0.date < $1.date }
        var weeks: [ContributionWeek] = []
        var idx = 0
        var weekID = 0
        while idx < days.count {
            let end = min(idx + 7, days.count)
            weeks.append(ContributionWeek(id: weekID, days: Array(days[idx..<end])))
            idx = end
            weekID += 1
        }
        return Array(weeks.suffix(28))
    }
}
