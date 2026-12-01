import Foundation

struct GitHubLabel: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(name)-\(colorHex)" }
    let nodeID: String?
    let name: String
    let colorHex: String
}

struct ReactionSummary: Identifiable, Codable, Hashable, Sendable {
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
}

struct GitHubIssueSummary: Identifiable, Codable, Hashable, Sendable {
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
    let labels: [GitHubLabel]
    let commentCount: Int
    let createdAt: Date?
    let updatedAt: Date?
    var reactions: [ReactionSummary]
}

struct GitHubPullRequestSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(repoOwner)/\(repoName)#\(number)" }
    let nodeID: String?
    let repoOwner: String
    let repoName: String
    let repoOwnerAvatarURL: URL?
    let number: Int
    var title: String
    var state: String // OPEN, CLOSED, MERGED
    let isDraft: Bool
    let authorLogin: String
    let authorAvatarURL: URL?
    let authorAssociation: String
    var bodyMarkdown: String
    let baseRefName: String
    let headRefName: String
    let headOwnerLogin: String?
    let labels: [GitHubLabel]
    let commentCount: Int
    let changedFiles: Int
    let additions: Int
    let deletions: Int
    let commitsCount: Int
    let checksState: ChecksStatusRowPill.State?
    let reviewDecision: String? // APPROVED, CHANGES_REQUESTED, REVIEW_REQUIRED
    let mergeableState: String? // CLEAN, BLOCKED, DIRTY, UNKNOWN
    let viewerCanMerge: Bool
    let createdAt: Date?
    let updatedAt: Date?
    var reactions: [ReactionSummary]
}

struct GitHubCheckRun: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let workflowName: String?
    let status: String
    let conclusion: String?
    let detailsURL: URL?
    let durationSeconds: Int?
}

enum TimelineEventPayload: Hashable, Sendable {
    case comment(id: String, author: String, avatarURL: URL?, association: String, body: String, createdAt: Date?, reactions: [ReactionSummary])
    case renamedTitle(actor: String, previousTitle: String, currentTitle: String, createdAt: Date?)
    case forcePushed(actor: String, branchName: String, beforeSHA: String, afterSHA: String, createdAt: Date?)
    case commit(sha: String, message: String, authorAvatarURL: URL?, passedChecks: Bool, createdAt: Date?)
    case labeled(actor: String, label: GitHubLabel, createdAt: Date?)
    case crossReferenced(actor: String, sourceRepo: String, sourceNumber: Int, sourceTitle: String, isPR: Bool, isOpen: Bool, createdAt: Date?)
    case stateChange(actor: String, action: String, createdAt: Date?)
    case review(author: String, avatarURL: URL?, state: String, body: String, createdAt: Date?)
}

struct TimelineItem: Identifiable, Hashable, Sendable {
    let id: String
    let payload: TimelineEventPayload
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
