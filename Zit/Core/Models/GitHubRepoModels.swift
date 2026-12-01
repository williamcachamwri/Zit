import Foundation

nonisolated struct GitHubRepository: Identifiable, Codable, Hashable, Sendable {
    var id: String { fullName }
    let nodeID: String?
    let databaseID: Int?
    let ownerLogin: String
    let ownerAvatarURL: URL?
    let name: String
    var fullName: String { "\(ownerLogin)/\(name)" }
    let description: String?
    var stargazerCount: Int
    var forkCount: Int
    var watchersCount: Int
    var openIssuesCount: Int
    var openPullRequestsCount: Int
    let primaryLanguage: String?
    let primaryLanguageHex: String?
    var defaultBranch: String
    let isPrivate: Bool
    let isFork: Bool
    let isArchived: Bool
    let parentFullName: String?
    let homepageURL: String?
    let licenseName: String?
    let openGraphImageURL: URL?
    var contributorsCount: Int?
    let updatedAt: Date?
    var viewerHasStarred: Bool
    var hasDiscussionsEnabled: Bool = false
    var commitsCount: Int? = nil
    var releasesCount: Int? = nil
    var latestRelease: RepositoryRelease? = nil
    var viewerSubscription: String = "UNSUBSCRIBED"
}

nonisolated struct TrendingRepositoryItem: Identifiable, Hashable, Sendable {
    var id: String { repository.fullName }
    var repository: GitHubRepository
    let starsInPeriod: Int
    let periodLabel: String
    let contributorsCount: Int
}

nonisolated struct GitHubUserList: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let slug: String
    let name: String
    let description: String?
    let isPrivate: Bool
    let itemsCount: Int
}

nonisolated struct FileTreeItem: Identifiable, Codable, Hashable, Sendable {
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

nonisolated struct RepositoryReleaseAsset: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let sizeBytes: Int
    let downloadCount: Int
    let browserDownloadURL: URL?
}

nonisolated struct RepositoryRelease: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let tagName: String
    let name: String
    let bodyMarkdown: String
    let bodyHTML: String?
    let authorLogin: String
    let authorAvatarURL: URL?
    let publishedAt: Date?
    let isPrerelease: Bool
    let isDraft: Bool
    let isLatest: Bool
    var assets: [RepositoryReleaseAsset] = []
    var htmlURL: URL? = nil
}

nonisolated struct RepositoryCommitSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { sha }
    let sha: String
    var shortSHA: String { String(sha.prefix(7)) }
    let headline: String
    let body: String?
    let authorLogin: String
    let authorName: String
    let authorAvatarURL: URL?
    let authoredDate: Date?
    var checkState: String? // SUCCESS, FAILURE, PENDING, nil
}

nonisolated struct RepositoryCommitDetail: Sendable {
    let summary: RepositoryCommitSummary
    let parentSHAs: [String]
    let changedFilesCount: Int
    let additions: Int
    let deletions: Int
    let files: [DiffFileItem]
}

nonisolated struct RepositoryWorkflowRun: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let displayTitle: String
    let headBranch: String
    let headSHA: String
    let event: String
    let status: String // completed, in_progress, queued
    let conclusion: String? // success, failure, cancelled, skipped
    let actorLogin: String
    let actorAvatarURL: URL?
    let runNumber: Int
    let createdAt: Date?
    let htmlURL: URL?
}

nonisolated struct GitHubActivityEvent: Identifiable, Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case starred = "WatchEvent"
        case forked = "ForkEvent"
        case createdRepo = "CreateEvent"
        case publishedRelease = "ReleaseEvent"
        case openedPR = "PullRequestEvent"
        case openedIssue = "IssuesEvent"
        case pushed = "PushEvent"
        case madePublic = "PublicEvent"

        var filterCategory: String {
            switch self {
            case .starred: "Stars"
            case .forked, .createdRepo, .madePublic: "Repositories"
            case .publishedRelease: "Releases"
            case .openedPR, .openedIssue, .pushed: "Code & PRs"
            }
        }
    }

    let id: String
    let kind: Kind
    let actorLogin: String
    let actorAvatarURL: URL?
    let repoOwner: String
    let repoName: String
    var repoFullName: String { "\(repoOwner)/\(repoName)" }
    let actionHeadline: String
    let detailTitle: String?
    let detailBody: String?
    let releaseTag: String?
    let targetNumber: Int?
    let createdAt: Date?
    var repository: GitHubRepository?
}
