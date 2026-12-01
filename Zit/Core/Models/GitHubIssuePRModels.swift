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

nonisolated struct GitHubIssueSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(repoOwner)/\(repoName)#\(number)" }
    let nodeID: String?
    let repoOwner: String
    let repoName: String
    let repoOwnerAvatarURL: URL?
    let number: Int
    var title: String
    var state: String // OPEN, CLOSED
    let stateReason: String?
    let authorLogin: String
    let authorAvatarURL: URL?
    let authorAssociation: String
    var bodyMarkdown: String
    var bodyHTML: String? = nil
    let labels: [GitHubLabel]
    let commentCount: Int
    let createdAt: Date?
    let updatedAt: Date?
    var reactions: [ReactionSummary]
    var linkedPullRequests: [CrossReferenceTarget] = []
    var viewerCanUpdate: Bool = false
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
    let isDraft: Bool
    let authorLogin: String
    let authorAvatarURL: URL?
    let authorAssociation: String
    var bodyMarkdown: String
    var bodyHTML: String? = nil
    let baseRefName: String
    let headRefName: String
    let headOwnerLogin: String?
    let labels: [GitHubLabel]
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
    case stateChange(actor: String, action: String, createdAt: Date?)
    case review(author: String, avatarURL: URL?, state: String, body: String, bodyHTML: String? = nil, createdAt: Date?)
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
