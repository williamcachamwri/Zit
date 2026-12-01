import Foundation

struct GitHubUserStatus: Codable, Hashable, Sendable {
    let emoji: String?
    let message: String?
    let indicatesLimitedAvailability: Bool
}

struct GitHubSocialAccount: Identifiable, Codable, Hashable, Sendable {
    var id: String { url }
    let provider: String
    let displayName: String
    let url: String
}

struct ContributionDay: Identifiable, Codable, Hashable, Sendable {
    var id: String { date }
    let date: String
    let level: Int // 0...4
    let count: Int
}

struct ContributionWeek: Identifiable, Codable, Hashable, Sendable {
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
    let name: String?
    let bio: String?
    let avatarURL: URL?
    var viewerIsFollowing: Bool = false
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
    let followersCount: Int
    let followingCount: Int
    let repositoriesCount: Int
    let starredCount: Int
    let organizationsCount: Int
    let sponsoringCount: Int
    var status: GitHubUserStatus?
    let highlights: [ProfileHighlightKind]
    var achievements: [GitHubAchievement]
    var pinnedRepositories: [GitHubRepository]
    var contributionWeeks: [ContributionWeek]
    var socialAccounts: [GitHubSocialAccount]
    var profileReadmeMarkdown: String?
    var viewerIsFollowing: Bool
    var isViewer: Bool
}
