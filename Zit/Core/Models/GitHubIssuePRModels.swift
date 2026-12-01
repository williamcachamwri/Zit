import Foundation

nonisolated struct GitHubLabel: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(name)-\(colorHex)" }
    let nodeID: String?
    let name: String
    let colorHex: String
}

nonisolated struct ReactionSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { content }
    let content: String
    var count: Int
    var viewerHasReacted: Bool

    var displayEmoji: String {
        switch content.uppercased() {
        case "THUMBS_UP", "+1": "👍"
        case "THUMBS_DOWN", "-1": "👎"
        case "LAUGH": "😄"
        case "HOORAY": "🎉"
        case "CONFUSED": "😕"
        case "HEART": "❤️"
        case "ROCKET": "🚀"
        case "EYES": "👀"
        default: "👍"
        }
    }

    var restReactionContent: String {
        switch content.uppercased() {
        case "THUMBS_UP", "+1": "+1"
        case "THUMBS_DOWN", "-1": "-1"
        case "LAUGH": "laugh"
        case "HOORAY": "hooray"
        case "CONFUSED": "confused"
        case "HEART": "heart"
        case "ROCKET": "rocket"
        case "EYES": "eyes"
        default: "+1"
        }
    }

    static let allCatalog: [(code: String, rest: String, emoji: String, label: String)] = [
        ("THUMBS_UP", "+1", "👍", "Thumbs up"),
        ("THUMBS_DOWN", "-1", "👎", "Thumbs down"),
        ("LAUGH", "laugh", "😄", "Laugh"),
        ("HOORAY", "hooray", "🎉", "Hooray"),
        ("CONFUSED", "confused", "😕", "Confused"),
        ("HEART", "heart", "❤️", "Heart"),
        ("ROCKET", "rocket", "🚀", "Rocket"),
        ("EYES", "eyes", "👀", "Eyes"),
    ]
}

nonisolated struct CrossReferenceTarget: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(repoOwner)/\(repoName)#\(number)-\(isPullRequest ? "pr" : "issue")" }
    let repoOwner: String
    let repoName: String
    var repoFullName: String { "\(repoOwner)/\(repoName)" }
    let number: Int
    let title: String
    let isPullRequest: Bool
    let state: String // OPEN, CLOSED, MERGED
    let stateReason: String?
    let isDraft: Bool
}

nonisolated struct GitHubActorChip: Identifiable, Codable, Hashable, Sendable {
    var id: String { login }
    let login: String
    let avatarURL: URL?
}

nonisolated struct PullRequestReviewerItem: Identifiable, Codable, Hashable, Sendable {
    enum State: String, Codable, Hashable, Sendable {
        case approved = "APPROVED"
        case changesRequested = "CHANGES_REQUESTED"
        case commented = "COMMENTED"
        case dismissed = "DISMISSED"
        case awaitingReview = "AWAITING"
    }

    var id: String { "\(login)-\(isTeam)" }
    let login: String
    let avatarURL: URL?
    var isTeam: Bool = false
    var authorAssociation: String = "NONE"
    var state: State
    var submittedAt: Date? = nil
}

nonisolated struct PullRequestReviewCommentItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let databaseID: Int?
    let authorLogin: String
    let authorAvatarURL: URL?
    let authorAssociation: String
    var bodyMarkdown: String
    var bodyHTML: String? = nil
    let diffHunk: String
    let createdAt: Date?
    var wasEdited: Bool = false
    var reactions: [ReactionSummary] = []
    var viewerCanUpdate: Bool = false
    var viewerCanDelete: Bool = false
}

nonisolated struct PullRequestReviewThreadItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let path: String
    let line: Int?
    var isResolved: Bool
    var isOutdated: Bool
    var comments: [PullRequestReviewCommentItem]

    var createdAt: Date? {
        comments.first?.createdAt
    }

    var diffHunkPreview: String {
        comments.first?.diffHunk ?? ""
    }
}

nonisolated struct GitHubIssueSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(repoOwner)/\(repoName)#\(number)" }
    let nodeID: String?
    let repoOwner: String
    let repoName: String
    let repoOwnerAvatarURL: URL?
    let number: Int
    var title: String
    var state: String // OPEN, CLOSED
    var stateReason: String?
    let authorLogin: String
    let authorAvatarURL: URL?
    let authorAssociation: String
    var bodyMarkdown: String
    var bodyHTML: String? = nil
    var labels: [GitHubLabel]
    let commentCount: Int
    let createdAt: Date?
    let updatedAt: Date?
    var reactions: [ReactionSummary]
    var linkedPullRequests: [CrossReferenceTarget] = []
    var viewerCanUpdate: Bool = false
    var viewerHasWriteAccess: Bool = false
    var assignees: [GitHubActorChip] = []
    var milestoneTitle: String? = nil
    var projectTitles: [String] = []
    var viewerSubscription: String = "UNSUBSCRIBED"
    var isLocked: Bool = false
    var wasEdited: Bool = false
    var totalTimelineCount: Int = 0
    var timelineStartCursor: String? = nil
    var timelineHasPreviousPage: Bool = false
}

nonisolated struct GitHubPullRequestSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(repoOwner)/\(repoName)#\(number)" }
    let nodeID: String?
    let repoOwner: String
    let repoName: String
    let repoOwnerAvatarURL: URL?
    var repoIsOrganization: Bool = false
    let number: Int
    var title: String
    var state: String // OPEN, CLOSED, MERGED
    var isDraft: Bool
    let authorLogin: String
    let authorAvatarURL: URL?
    let authorAssociation: String
    var bodyMarkdown: String
    var bodyHTML: String? = nil
    let baseRefName: String
    let headRefName: String
    let headOwnerLogin: String?
    var labels: [GitHubLabel]
    let commentCount: Int
    let changedFiles: Int
    let additions: Int
    let deletions: Int
    let commitsCount: Int
    var checksState: ChecksStatusRowPill.State?
    var reviewDecision: String? // APPROVED, CHANGES_REQUESTED, REVIEW_REQUIRED
    let mergeableState: String? // CLEAN, BLOCKED, DIRTY, UNKNOWN
    let viewerCanMerge: Bool
    let createdAt: Date?
    let updatedAt: Date?
    var mergedAt: Date? = nil
    var reactions: [ReactionSummary]
    var closingIssues: [CrossReferenceTarget] = []
    var viewerCanUpdate: Bool = false
    var headSHA: String? = nil
    var lastCommitAt: Date? = nil
    var viewerHasWriteAccess: Bool? = nil
    var viewerCanRequestReview: Bool = false
    var viewerCanMergeAsAdmin: Bool = false
    var mergeCommitAllowed: Bool = true
    var squashMergeAllowed: Bool = true
    var rebaseMergeAllowed: Bool = true
    var reviewers: [PullRequestReviewerItem] = []
    var assignees: [GitHubActorChip] = []
    var milestoneTitle: String? = nil
    var projectTitles: [String] = []
    var viewerSubscription: String = "UNSUBSCRIBED"
    var isLocked: Bool = false
    var wasEdited: Bool = false
    var reviewThreads: [PullRequestReviewThreadItem] = []
    var viewedFilePaths: Set<String> = []
    var totalTimelineCount: Int = 0
    var timelineStartCursor: String? = nil
    var timelineHasPreviousPage: Bool = false
}

nonisolated struct GitHubCheckRun: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var databaseID: Int? = nil
    let name: String
    let workflowName: String?
    let status: String
    let conclusion: String?
    let detailsURL: URL?
    let durationSeconds: Int?
    var isRequired: Bool = false
    var steps: [WorkflowStepItem] = []
}

nonisolated enum TimelineEventPayload: Hashable, Sendable {
    case comment(
        id: String,
        databaseID: Int? = nil,
        nodeID: String? = nil,
        author: String,
        avatarURL: URL?,
        association: String,
        body: String,
        bodyHTML: String? = nil,
        createdAt: Date?,
        wasEdited: Bool = false,
        reactions: [ReactionSummary],
        viewerCanUpdate: Bool = false,
        viewerCanDelete: Bool = false
    )
    case renamedTitle(actor: String, previousTitle: String, currentTitle: String, createdAt: Date?)
    case forcePushed(actor: String, branchName: String, beforeSHA: String, afterSHA: String, createdAt: Date?)
    case commit(sha: String, fullSHA: String? = nil, message: String, authorAvatarURL: URL?, checkState: ChecksStatusRowPill.State?, createdAt: Date?)
    case labeled(actor: String, label: GitHubLabel, isRemoved: Bool = false, createdAt: Date?)
    case crossReferenced(
        actor: String,
        sourceRepo: String,
        sourceNumber: Int,
        sourceTitle: String,
        isPR: Bool,
        state: String,
        isDraft: Bool = false,
        willCloseTarget: Bool = false,
        createdAt: Date?
    )
    case connectedReference(actor: String, target: CrossReferenceTarget, isUnlinked: Bool, createdAt: Date?)
    case referencedByCommit(actor: String, commitSHA: String, repoFullName: String, createdAt: Date?)
    case assigned(actor: String, assignee: String, isUnassigned: Bool, createdAt: Date?)
    case reviewRequested(actor: String, reviewer: String, isRemoved: Bool = false, createdAt: Date?)
    case reviewDismissed(actor: String, reviewAuthor: String, createdAt: Date?)
    case readyForReview(actor: String, isConvertToDraft: Bool = false, createdAt: Date?)
    case stateChange(actor: String, action: String, createdAt: Date?)
    case review(
        nodeID: String? = nil,
        author: String,
        avatarURL: URL?,
        association: String = "NONE",
        state: String,
        body: String,
        bodyHTML: String? = nil,
        createdAt: Date?,
        wasEdited: Bool = false,
        reactions: [ReactionSummary] = []
    )
    case reviewThread(PullRequestReviewThreadItem)
}

nonisolated struct TimelineItem: Identifiable, Hashable, Sendable {
    let id: String
    var payload: TimelineEventPayload
}

nonisolated struct DiffLineItem: Identifiable, Hashable, Sendable {
    let id: String
    let kind: LineKind
    let oldLineNumber: Int?
    let newLineNumber: Int?
    let content: String

    enum LineKind: String, Hashable, Sendable {
        case context
        case addition
        case deletion
        case hunkHeader
    }
}

nonisolated struct DiffFileItem: Identifiable, Hashable, Sendable {
    var id: String { filename }
    let filename: String
    let status: String // modified, added, removed, renamed
    let additions: Int
    let deletions: Int
    let patchLines: [DiffLineItem]
}
