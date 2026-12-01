import Foundation

nonisolated struct GitHubUserStatus: Codable, Hashable, Sendable {
    let emoji: String?
    let message: String?
    let indicatesLimitedAvailability: Bool
    var emojiHTML: String? = nil

    var displayEmoji: String? {
        if let raw = emoji?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if !raw.hasPrefix(":") {
                return raw
            }
            if let mapped = Self.shortcodeMap[raw.lowercased()] {
                return mapped
            }
            // Custom GitHub non-Unicode shortcodes (e.g. `:dependabot:`) render literally in `GitHub.app` (`Ảnh 7`)
            return raw
        }
        if let html = emojiHTML {
            let stripped = html
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty {
                return stripped
            }
        }
        return nil
    }

    var hasContent: Bool {
        let hasMsg = !(message?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasEmj = displayEmoji != nil
        return hasMsg || hasEmj
    }

    private static let shortcodeMap: [String: String] = [
        ":dart:": "🎯",
        ":rocket:": "🚀",
        ":palm_tree:": "🌴",
        ":face_with_thermometer:": "🤒",
        ":house:": "🏠",
        ":thought_balloon:": "💭",
        ":speech_balloon:": "💬",
        ":sparkles:": "✨",
        ":fire:": "🔥",
        ":zap:": "⚡️",
        ":computer:": "💻",
        ":laptop:": "💻",
        ":coffee:": "☕️",
        ":sleeping:": "😴",
        ":zzz:": "💤",
        ":ship:": "🚢",
        ":bug:": "🐛",
        ":headphones:": "🎧",
        ":books:": "📚",
        ":construction:": "🚧",
        ":heart:": "❤️",
        ":100:": "💯",
        ":tada:": "🎉",
        ":eyes:": "👀",
        ":wave:": "👋",
        ":pray:": "🙏",
        ":bulb:": "💡",
        ":wrench:": "🔧",
        ":hammer_and_wrench:": "🛠️",
        ":package:": "📦",
        ":memo:": "📝",
        ":art:": "🎨",
        ":globe_with_meridians:": "🌐",
        ":sunny:": "☀️",
        ":moon:": "🌙",
        ":star:": "⭐️",
        ":white_check_mark:": "✅",
    ]
}

struct GitHubSocialAccount: Identifiable, Codable, Hashable, Sendable {
    var id: String { url }
    let provider: String
    let displayName: String
    let url: String
}

nonisolated struct ContributionDay: Identifiable, Codable, Hashable, Sendable {
    var id: String { date }
    let date: String
    let level: Int // 0...4
    let count: Int
}

nonisolated struct ContributionWeek: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let days: [ContributionDay]
}

struct GitHubOrganizationSummary: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let login: String
    let name: String?
    let description: String?
    let avatarURL: URL?
}

struct GitHubUserSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { login }
    let login: String
    var name: String?
    var pronouns: String? = nil
    var bio: String?
    let avatarURL: URL?
    var location: String? = nil
    var websiteURL: String? = nil
    var repositoriesCount: Int? = nil
    var starredCount: Int? = nil
    var utcOffsetHours: Double? = nil
    var contributionsCount: Int? = nil
    var viewerIsFollowing: Bool = false
    var isViewer: Bool = false

    nonisolated static func formattedLocalTime(utcOffsetHours: Double?, now: Date = .now) -> String? {
        guard let hours = utcOffsetHours else { return nil }
        let seconds = Int((hours * 3600.0).rounded())
        guard let tz = TimeZone(secondsFromGMT: seconds) else { return nil }
        let formatter = DateFormatter()
        formatter.timeZone = tz
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        let sign = seconds >= 0 ? "+" : "-"
        let absMinutes = abs(seconds) / 60
        let hh = absMinutes / 60
        let mm = absMinutes % 60
        let offsetLabel = mm == 0 ? "UTC\(sign)\(hh)" : String(format: "UTC%@%d:%02d", sign, hh, mm)
        return "\(formatter.string(from: now)) (\(offsetLabel))"
    }

    var currentLocalTimeText: String? {
        Self.formattedLocalTime(utcOffsetHours: utcOffsetHours)
    }
}

struct GitHubUserProfile: Identifiable, Codable, Hashable, Sendable {
    var id: String { login }
    let nodeID: String?
    let login: String
    let name: String?
    let pronouns: String?
    let avatarURL: URL?
    let bio: String?
    let company: String?
    let location: String?
    let websiteURL: String?
    let email: String?
    var followersCount: Int
    var followingCount: Int
    let repositoriesCount: Int
    let starredCount: Int
    let organizationsCount: Int
    let sponsoringCount: Int
    var status: GitHubUserStatus?
    let highlights: [ProfileHighlightKind]
    var achievements: [GitHubAchievement]
    var pinnedRepositories: [GitHubRepository]
    var contributionWeeks: [ContributionWeek]
    var totalContributionsCount: Int = 0
    var socialAccounts: [GitHubSocialAccount]
    var profileReadmeMarkdown: String?
    var profileReadmeHTML: String? = nil
    var utcOffsetHours: Double? = nil
    var viewerIsFollowing: Bool
    var isViewer: Bool

    var currentLocalTimeText: String? {
        GitHubUserSummary.formattedLocalTime(utcOffsetHours: utcOffsetHours)
    }
}
