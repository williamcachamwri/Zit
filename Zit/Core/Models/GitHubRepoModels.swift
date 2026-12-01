import Foundation

struct GitHubRepository: Identifiable, Codable, Hashable, Sendable {
    var id: String { fullName }
    let nodeID: String?
    let databaseID: Int?
    let ownerLogin: String
    let ownerAvatarURL: URL?
    let name: String
    var fullName: String { "\(ownerLogin)/\(name)" }
    let description: String?
    var stargazerCount: Int
    let forkCount: Int
    let watchersCount: Int
    let openIssuesCount: Int
    let openPullRequestsCount: Int
    let primaryLanguage: String?
    let primaryLanguageHex: String?
    let defaultBranch: String
    let isPrivate: Bool
    let isFork: Bool
    let isArchived: Bool
    let parentFullName: String?
    let homepageURL: String?
    let licenseName: String?
    let openGraphImageURL: URL?
    let contributorsCount: Int?
    let updatedAt: Date?
    var viewerHasStarred: Bool
}

struct TrendingRepositoryItem: Identifiable, Hashable, Sendable {
    var id: String { repository.fullName }
    var repository: GitHubRepository
    let starsInPeriod: Int
    let periodLabel: String
    let contributorsCount: Int
}

struct GitHubUserList: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let slug: String
    let name: String
    let description: String?
    let isPrivate: Bool
    let itemsCount: Int
}

struct FileTreeItem: Identifiable, Codable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let type: EntryKind // tree or blob
    let size: Int?
    let sha: String?

    enum EntryKind: String, Codable, Hashable, Sendable {
        case tree
        case blob
        case submodule
    }
}

struct RepositoryRelease: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let tagName: String
    let name: String
    let bodyMarkdown: String
    let authorLogin: String
    let authorAvatarURL: URL?
    let publishedAt: Date?
    let isPrerelease: Bool
    let isDraft: Bool
    let isLatest: Bool
}
