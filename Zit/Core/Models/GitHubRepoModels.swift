import Foundation

nonisolated enum RepoForkAvailability: Equatable, Sendable {
    case canCreateFork
    case existingFork(fullName: String, canForkToOrganization: Bool)
    case disabledUnauthenticated
    case disabledOwnRepository
    case disabledEmptyRepository
    case disabledForkingNotAllowed

    var isButtonEnabled: Bool {
        switch self {
        case .canCreateFork, .existingFork:
            true
        case .disabledUnauthenticated, .disabledOwnRepository, .disabledEmptyRepository, .disabledForkingNotAllowed:
            false
        }
    }

    var disabledReason: String? {
        switch self {
        case .canCreateFork, .existingFork:
            nil
        case .disabledUnauthenticated:
            "Sign in to fork repositories."
        case .disabledOwnRepository:
            "You already own this repository."
        case .disabledEmptyRepository:
            "Cannot fork because repository is empty."
        case .disabledForkingNotAllowed:
            "Forking is disabled for this repository."
        }
    }
}

nonisolated struct GitHubRepository: Identifiable, Codable, Hashable, Sendable {
    var id: String { fullName }
    let nodeID: String?
    let databaseID: Int?
    let ownerLogin: String
    let ownerAvatarURL: URL?
    var ownerType: String = "User"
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
    var hasIssuesEnabled: Bool = true
    var hasProjectsEnabled: Bool = false
    var forkingAllowed: Bool = true
    var isEmptyRepo: Bool = false
    var viewerCanPush: Bool = false
    var viewerCanAdminister: Bool = false
    var viewerExistingForkFullName: String? = nil
    var commitsCount: Int? = nil
    var releasesCount: Int? = nil
    var latestRelease: RepositoryRelease? = nil
    var viewerSubscription: String = "UNSUBSCRIBED"

    var isOrganizationOwned: Bool {
        ownerType.caseInsensitiveCompare("Organization") == .orderedSame
    }

    var ownerIsOrganization: Bool {
        isOrganizationOwned
    }

    /// Reconstructs the exact `ForkButtonState` rules from `GitHub.app` (`CreateForkViewModel` & `RepoFragment`):
    /// 1. Empty repo -> disabled (`label.fork.repository.empty`)
    /// 2. `forkingAllowed == false` or private fork disallowed -> disabled (`label.fork.not.allowed`)
    /// 3. Unauthenticated viewer -> disabled
    /// 4. Viewer owns this repository AND belongs to 0 organizations -> disabled (matches `photo_4_2026-12-01_01-37-59.jpg` on `williamcachamwri/Qipao`!)
    /// 5. Viewer already owns a fork of this repository -> `.existingFork` (`label.view.existing.fork`)
    /// 6. Otherwise -> `.canCreateFork`
    func forkAvailability(
        viewerLogin: String,
        viewerOrganizationsCount: Int = 0,
        viewerOwnedRepoNamesLowercased: Set<String> = []
    ) -> RepoForkAvailability {
        if isEmptyRepo {
            return .disabledEmptyRepository
        }
        if !forkingAllowed {
            return .disabledForkingNotAllowed
        }
        let cleanViewer = viewerLogin.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanViewer.isEmpty {
            return .disabledUnauthenticated
        }
        if ownerLogin.caseInsensitiveCompare(cleanViewer) == .orderedSame {
            if viewerOrganizationsCount <= 0 {
                return .disabledOwnRepository
            }
            return .canCreateFork
        }
        if let existing = viewerExistingForkFullName, !existing.isEmpty {
            return .existingFork(fullName: existing, canForkToOrganization: viewerOrganizationsCount > 0)
        }
        if !cleanViewer.isEmpty, viewerOwnedRepoNamesLowercased.contains(name.lowercased()) {
            return .existingFork(fullName: "\(cleanViewer)/\(name)", canForkToOrganization: viewerOrganizationsCount > 0)
        }
        return .canCreateFork
    }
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
    var nodeID: String? = nil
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
    var reactions: [ReactionSummary] = []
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

// MARK: - GitHub Actions Models (`Actions.framework` parity)

nonisolated struct RepositoryWorkflowDefinition: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let nodeID: String?
    let name: String
    let path: String // e.g. ".github/workflows/ci.yml"
    let state: String // "active", "disabled_manually", "disabled_inactivity"
    let htmlURL: URL?

    var isEnabled: Bool {
        state.lowercased() == "active"
    }
}

nonisolated struct WorkflowDispatchInputSpec: Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    let description: String
    let required: Bool
    let defaultValue: String
    let type: InputKind // string, boolean, choice, environment
    let choices: [String]

    var kind: InputKind { type }
    var options: [String] { choices }

    enum InputKind: String, Hashable, Sendable {
        case string
        case boolean
        case choice
        case number
    }
}

nonisolated struct RepositoryWorkflowRun: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var databaseID: Int? = nil
    var workflowID: Int? = nil
    let name: String
    let displayTitle: String
    let headBranch: String
    let headSHA: String
    var fullHeadSHA: String? = nil
    let event: String
    let status: String // completed, in_progress, queued, waiting
    let conclusion: String? // success, failure, cancelled, skipped, timed_out, action_required, startup_failure
    let actorLogin: String
    let actorAvatarURL: URL?
    let runNumber: Int
    var runAttempt: Int = 1
    let createdAt: Date?
    var updatedAt: Date? = nil
    var durationSeconds: Int? = nil
    var workflowPath: String? = nil
    var pullRequestNumber: Int? = nil
    let htmlURL: URL?

    var triggerSummary: String {
        switch event.lowercased() {
        case "pull_request", "pull_request_target":
            "via pull request by \(actorLogin)"
        case "workflow_dispatch":
            "via manual request by \(actorLogin)"
        case "schedule":
            "via schedule"
        case "push":
            "via commit by \(actorLogin)"
        default:
            "triggered by \(actorLogin)"
        }
    }

    var humanStatusTitle: String {
        if status.lowercased() != "completed" {
            return switch status.lowercased() {
            case "in_progress": "In Progress"
            case "queued": "Queued"
            case "waiting": "Waiting"
            case "requested": "Requested"
            case "pending": "Pending"
            default: status.capitalized
            }
        }
        return switch (conclusion ?? "").lowercased() {
        case "success": "Success"
        case "failure": "Failure"
        case "cancelled": "Cancelled"
        case "skipped": "Skipped"
        case "timed_out": "Timed out"
        case "action_required": "Action Required"
        case "startup_failure": "Startup Failure"
        case "neutral": "Neutral"
        case "stale": "Stale"
        default: "Completed"
        }
    }
}

nonisolated struct WorkflowStepItem: Identifiable, Codable, Hashable, Sendable {
    var id: Int { number }
    let number: Int
    let name: String
    let status: String
    let conclusion: String?
    let durationSeconds: Int?
}

nonisolated struct WorkflowJobItem: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let runID: Int
    let name: String
    let status: String
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    let durationSeconds: Int?
    let runnerName: String?
    let steps: [WorkflowStepItem]
    let htmlURL: URL?
}

// MARK: - Explore `Activity` Feed Models (`FeedItemFragment` parity)

nonisolated struct GitHubActivityEvent: Identifiable, Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case publishedRelease
        case mergedPR
        case openedPR
        case recommendedRepo
        case starred
        case forked
        case createdRepo
        case createdDiscussion
        case openedIssue
        case pushed
        case madePublic

        var filterCategory: String {
            switch self {
            case .publishedRelease: "Releases"
            case .mergedPR, .openedPR, .pushed: "Pull Requests"
            case .recommendedRepo: "Recommendations"
            case .starred: "Stars"
            case .forked, .createdRepo, .madePublic: "Repositories"
            case .createdDiscussion, .openedIssue: "Discussions & Issues"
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
    var detailBodyHTML: String? = nil
    let releaseTag: String?
    let targetNumber: Int?
    let createdAt: Date?
    var repository: GitHubRepository? = nil
    var release: RepositoryRelease? = nil
    var pullRequest: GitHubPullRequestSummary? = nil
    var reactions: [ReactionSummary] = []

    var openGraphImageURL: URL? {
        if kind == .publishedRelease, let tag = releaseTag ?? release?.tagName, !tag.isEmpty {
            return URL(string: "https://opengraph.githubassets.com/1/\(repoFullName)/releases/tag/\(tag)")
        }
        return repository?.openGraphImageURL
    }

    var baseRefName: String? {
        pullRequest?.baseRefName
    }

    var headRefName: String? {
        pullRequest?.headRefName
    }

    var subjectNodeID: String? {
        if let prID = pullRequest?.id, prID.contains("_") || prID.count > 12 {
            return prID
        }
        if let relID = release?.id, relID.contains("_") || relID.count > 12 {
            return relID
        }
        return nil
    }
}
