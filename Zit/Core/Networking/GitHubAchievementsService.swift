import Foundation

actor TimezoneOffsetCache {
    static let shared = TimezoneOffsetCache()
    private var entries: [String: Double?] = [:]

    func lookup(_ login: String) -> (found: Bool, value: Double?) {
        let key = login.lowercased()
        if let existing = entries[key] {
            return (true, existing)
        }
        return (false, nil)
    }

    func store(_ value: Double?, for login: String) {
        entries[login.lowercased()] = value
    }
}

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

    /// Fetches live Achievement unlock history (`Unlocked May 31`, `williamcachamwri/Snything#1 · Coauthored with @github-copilot-cli`,
    /// `ploglabs/molly-terminal#46 · 2nd pull request merged`, `williamcachamwri/zalo-tg · ⭐️ 128 stars`, etc.)
    /// PLUS upgrades to the crisp 512x512 OpenGraph / tier badge image URL when available!
    func fetchAchievementDetail(login: String, slug: String) async -> AchievementDetailSnapshot? {
        guard let encLogin = login.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let encSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let detailURL = URL(string: "https://github.com/users/\(encLogin)/achievements/\(encSlug)/detail") else {
            return nil
        }

        var request = URLRequest(url: detailURL)
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue("text/html, */*; q=0.01", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        async let detailTask = try? session.data(for: request)
        async let hiResURLTask = fetchHighResolutionBadgeURL(encLogin: encLogin, encSlug: encSlug)

        guard let (data, response) = await detailTask,
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        var snapshot = Self.parseAchievementDetailHTML(html, login: login)
        if let hiRes = await hiResURLTask {
            var mergedURLs = snapshot.tierImageURLs
            mergedURLs.append(hiRes)
            snapshot = AchievementDetailSnapshot(
                descriptionText: snapshot.descriptionText,
                unlockedDateLabel: snapshot.unlockedDateLabel,
                tierCount: snapshot.tierCount,
                tierImageURLs: mergedURLs,
                events: snapshot.events
            )
        }
        return snapshot
    }

    private func fetchHighResolutionBadgeURL(encLogin: String, encSlug: String) async -> URL? {
        guard let pageURL = URL(string: "https://github.com/\(encLogin)?achievement=\(encSlug)&tab=achievements") else {
            return nil
        }
        var req = URLRequest(url: pageURL)
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: req),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }
        // Extract `<meta property="og:image" content="https://github.githubassets.com/assets/pair-extraordinaire-default-2486837ff754.png" />` (512x512!)
        let ns = html as NSString
        let headRange = NSRange(location: 0, length: min(ns.length, 40_000))
        if let regex = try? NSRegularExpression(pattern: #"<meta[^>]+property="og:image"[^>]+content="([^"]+)""#, options: [.caseInsensitive]),
           let m = regex.firstMatch(in: html, range: headRange),
           m.numberOfRanges > 1 {
            let raw = ns.substring(with: m.range(at: 1))
            if raw.contains("githubassets.com/assets/") {
                return URL(string: raw)
            }
        }
        return nil
    }

    /// Parses ALL achievement unlock timeline entries — including `Pair Extraordinaire` where `<span>` contains
    /// nested `<a href="/apps/github-copilot-cli" class="user-mention">@github-copilot-cli</a>`!
    static func parseAchievementDetailHTML(_ html: String, login: String) -> AchievementDetailSnapshot {
        let ns = html as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        // 1. Tier badge URLs (`class="tier-badge..."`)
        var tierURLs: [URL] = []
        let tierImgRegex = try? NSRegularExpression(pattern: #"<img[^>]+src="([^"]+)"[^>]*class="[^"]*tier-badge"#)
        for m in (tierImgRegex?.matches(in: html, range: fullRange) ?? []) where m.numberOfRanges > 1 {
            if let u = URL(string: ns.substring(with: m.range(at: 1))), !tierURLs.contains(u) {
                tierURLs.append(u)
            }
        }

        // 2. Description (`<div class="mt-1">@williamcachamwri coauthored commits on merged pull requests.</div>`) & tier multiplier (`x4`)
        var descText: String?
        let descRegex = try? NSRegularExpression(pattern: #"</h3>[\s\S]{0,400}?<div[^>]*class="mt-1"[^>]*>([\s\S]*?)</div>"#)
        if let dm = descRegex?.firstMatch(in: html, range: fullRange), dm.numberOfRanges > 1 {
            let cleaned = stripHTML(ns.substring(with: dm.range(at: 1)))
            if !cleaned.isEmpty { descText = cleaned }
        }

        var detailTier: Int?
        let tierRegex = try? NSRegularExpression(pattern: #"achievement-tier-label[^>]*>\s*x(\d+)\s*<"#)
        if let tm = tierRegex?.firstMatch(in: html, range: fullRange), tm.numberOfRanges > 1 {
            detailTier = Int(ns.substring(with: tm.range(at: 1)))
        }

        // 3. First unlocked date (`<relative-time datetime="2026-05-31T13:52:56Z"...>`)
        var unlockedLabel: String?
        let dtRegex = try? NSRegularExpression(pattern: #"<relative-time[^>]*datetime="([^"]+)""#)
        if let tm = dtRegex?.firstMatch(in: html, range: fullRange), tm.numberOfRanges > 1 {
            let iso = ns.substring(with: tm.range(at: 1))
            if let date = RelativeTimeFormatter.parseISO8601(iso) {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.timeZone = TimeZone(secondsFromGMT: 0)
                df.dateFormat = "MMM d"
                unlockedLabel = "Unlocked \(df.string(from: date))"
            }
        }

        // 4. Tier history items (`achievement-history-tier` blocks)
        // Supports nested `<a>` tags inside `<span>` (e.g. `<span>Coauthored with <a href="...">@github-copilot-cli</a></span>`),
        // repo links (`<a class="Link" href="/williamcachamwri/zalo-tg">williamcachamwri/zalo-tg</a> · <span>⭐️ 128 stars</span>`),
        // and PR/issue/discussion links!
        var events: [AchievementUnlockEvent] = []
        let blocks = html.components(separatedBy: "achievement-history-tier")
        let linkRegex = try? NSRegularExpression(pattern: #"<a[^>]*href="([^"]+)"[^>]*>([\s\S]*?)</a>"#)
        let spanRegex = try? NSRegularExpression(pattern: #"<span>([\s\S]*?)</span>"#)

        for block in blocks.dropFirst() {
            // Trim block at next TimelineItem or closing history container
            let cutIndex = block.range(of: "TimelineItem ")?.lowerBound ?? block.endIndex
            let segment = String(block[..<cutIndex])
            let segNS = segment as NSString
            let segRange = NSRange(location: 0, length: segNS.length)

            guard let lm = linkRegex?.firstMatch(in: segment, range: segRange),
                  lm.numberOfRanges >= 3 else {
                continue
            }
            let href = segNS.substring(with: lm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let refLabel = stripHTML(segNS.substring(with: lm.range(at: 2)))
            guard !refLabel.isEmpty else { continue }

            let afterLinkStart = lm.range.location + lm.range.length
            let afterLinkRange = NSRange(location: afterLinkStart, length: max(0, segNS.length - afterLinkStart))
            var subtitle = ""
            if let sm = spanRegex?.firstMatch(in: segment, range: afterLinkRange), sm.numberOfRanges > 1 {
                subtitle = stripHTML(segNS.substring(with: sm.range(at: 1)))
            } else {
                // Fallback: strip remaining text after `·`
                let tail = segNS.substring(with: afterLinkRange)
                let cleanedTail = stripHTML(tail)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "·• \t\n"))
                subtitle = cleanedTail
            }

            events.append(AchievementUnlockEvent(referenceLabel: refLabel, referenceHref: href, subtitle: subtitle))
        }

        return AchievementDetailSnapshot(
            descriptionText: descText,
            unlockedDateLabel: unlockedLabel,
            tierCount: detailTier ?? (events.count > 1 ? events.count : nil),
            tierImageURLs: tierURLs,
            events: events
        )
    }

    /// Fetches `<profile-timezone data-hours-ahead-of-utc="...">` ONLY if the user opted in to displaying their local time on GitHub.
    func fetchUserTimezoneOffset(for login: String, bypassCache: Bool = false) async -> Double? {
        if !bypassCache {
            let cached = await TimezoneOffsetCache.shared.lookup(login)
            if cached.found {
                return cached.value
            }
        }
        guard let encoded = login.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://github.com/\(encoded)") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        let offset = Self.extractTimezoneOffsetHours(from: html)
        await TimezoneOffsetCache.shared.store(offset, for: login)
        return offset
    }

    static func extractTimezoneOffsetHours(from html: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"<profile-timezone[^>]*data-hours-ahead-of-utc="([-0-9.]+)""#),
              let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
              match.numberOfRanges > 1 else {
            return nil
        }
        let raw = (html as NSString).substring(with: match.range(at: 1))
        return Double(raw)
    }

    /// Parses live profile page HTML for pronouns, Developer Program badge, timezone, pinned repos, and full 52-week contribution calendar.
    func fetchPublicProfileSupplemental(for login: String) async -> (
        pronouns: String?,
        isDevProgramMember: Bool,
        utcOffsetHours: Double?,
        pinnedFullNames: [String],
        contributionWeeks: [ContributionWeek],
        totalContributions: Int
    ) {
        guard let encoded = login.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://github.com/\(encoded)") else {
            return (nil, false, nil, [], [], 0)
        }

        var request = URLRequest(url: url)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await session.data(for: request),
              let html = String(data: data, encoding: .utf8) else {
            return (nil, false, nil, [], [], 0)
        }

        var pronouns: String?
        if let range = html.range(of: #"itemprop="pronouns"[^>]*>([^<]+)<"#, options: .regularExpression) {
            let match = String(html[range])
            if let gt = match.firstIndex(of: ">"), let lt = match.lastIndex(of: "<"), gt < lt {
                let text = match[match.index(after: gt)..<lt].trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { pronouns = text }
            }
        }

        let isDevProgram = html.contains("Developer Program Member")
        let utcOffset = Self.extractTimezoneOffsetHours(from: html)
        await TimezoneOffsetCache.shared.store(utcOffset, for: login)

        var pinned: [String] = []
        let pinPattern = #"<span[^>]*class="[^"]*repo[^"]*"[^>]*>\s*([A-Za-z0-9._-]+)\s*</span>"#
        if let pinnedSectionRange = html.range(of: "js-pinned-items-reorder-container") {
            let tail = String(html[pinnedSectionRange.lowerBound...].prefix(24000))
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

        var weeks: [ContributionWeek] = []
        var totalContribs = 0
        if let contribURL = URL(string: "https://github.com/users/\(encoded)/contributions"),
           let (cData, _) = try? await session.data(from: contribURL),
           let cHTML = String(data: cData, encoding: .utf8) {
            weeks = Self.parseContributionsHTML(cHTML)
            if let totalRegex = try? NSRegularExpression(pattern: #"([\d,]+)\s+contributions?\s+in\s+the\s+last\s+year"#, options: .caseInsensitive),
               let tm = totalRegex.firstMatch(in: cHTML, range: NSRange(location: 0, length: (cHTML as NSString).length)),
               tm.numberOfRanges > 1 {
                totalContribs = Int((cHTML as NSString).substring(with: tm.range(at: 1)).replacingOccurrences(of: ",", with: "")) ?? 0
            }
        }

        return (pronouns, isDevProgram, utcOffset, Array(pinned.prefix(6)), weeks, totalContribs)
    }

    static func parseAchievementsHTML(_ html: String, login: String) -> [GitHubAchievement] {
        var results: [GitHubAchievement] = []
        var seen = Set<String>()

        let cardRegex = try? NSRegularExpression(
            pattern: #"achievement=([a-z0-9-]+)[\s\S]{0,1200}?<img[^>]+src="([^"]+)"[^>]*alt="Achievement:\s*([^"]+)""#,
            options: [.caseInsensitive]
        )
        let tierLabelRegex = try? NSRegularExpression(pattern: #"achievement-tier-label[^>]*>\s*x(\d+)\s*<"#, options: [.caseInsensitive])
        let ns = html as NSString
        let matches = cardRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []

        for (idx, match) in matches.enumerated() {
            let slug = ns.substring(with: match.range(at: 1)).lowercased()
            guard !seen.contains(slug) else { continue }
            seen.insert(slug)

            let imgRaw = ns.substring(with: match.range(at: 2))
            let titleRaw = ns.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
            let windowStart = match.range.location
            let nextStart = (idx + 1 < matches.count) ? matches[idx + 1].range.location : min(ns.length, windowStart + 1800)
            let cardWindow = NSRange(location: windowStart, length: max(0, min(nextStart - windowStart, 1800)))
            var tier = 1
            if let tm = tierLabelRegex?.firstMatch(in: html, range: cardWindow), tm.numberOfRanges > 1 {
                tier = Int(ns.substring(with: tm.range(at: 1))) ?? 1
            }

            let criteriaSuffix = GitHubAchievement.officialCatalogDefinitions.first(where: { $0.slug == slug })?.criteria
                ?? "unlocked this achievement on GitHub."

            results.append(
                GitHubAchievement(
                    slug: slug,
                    name: titleRaw,
                    tierCount: tier,
                    badgeImageURL: URL(string: imgRaw),
                    summary: "@\(login) \(criteriaSuffix)",
                    unlockedContext: "@\(login)",
                    unlockedURL: URL(string: "https://github.com/\(login)?achievement=\(slug)&tab=achievements")
                )
            )
        }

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
                let criteriaSuffix = GitHubAchievement.officialCatalogDefinitions.first(where: { $0.slug == slug })?.criteria
                    ?? "unlocked this achievement on GitHub."
                results.append(
                    GitHubAchievement(
                        slug: slug,
                        name: title,
                        tierCount: 1,
                        badgeImageURL: URL(string: img),
                        summary: "@\(login) \(criteriaSuffix)",
                        unlockedContext: "@\(login)",
                        unlockedURL: URL(string: "https://github.com/\(login)?achievement=\(slug)&tab=achievements")
                    )
                )
            }
        }

        return results
    }

    /// Parses ALL 52–53 weeks of the contribution calendar (never truncating to 28 weeks!).
    static func parseContributionsHTML(_ html: String) -> [ContributionWeek] {
        let dayRegex = try? NSRegularExpression(pattern: #"data-date="(\d{4}-\d{2}-\d{2})"[^>]*data-level="(\d)""#)
        let ns = html as NSString
        let matches = dayRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        var days: [ContributionDay] = []
        days.reserveCapacity(matches.count)
        var seenDates = Set<String>()
        for m in matches where m.numberOfRanges >= 3 {
            let d = ns.substring(with: m.range(at: 1))
            guard !seenDates.contains(d) else { continue }
            seenDates.insert(d)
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
        return weeks
    }

    private static func stripHTML(_ input: String) -> String {
        input
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&middot;", with: "·")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
