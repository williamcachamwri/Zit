import Foundation
import SwiftUI

struct GitHubDiscussion: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let repoOwner: String
    let repoName: String
    let number: Int
    let title: String
    let bodyMarkdown: String
    let categoryName: String
    let categoryEmoji: String
    let authorLogin: String
    let authorAvatarURL: URL?
    var upvoteCount: Int
    var viewerHasUpvoted: Bool
    let commentsCount: Int
    let isAnswered: Bool
    let createdAt: Date?
    let updatedAt: Date?
}

struct GitHubDiscussionComment: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let authorLogin: String
    let authorAvatarURL: URL?
    let bodyMarkdown: String
    let createdAt: Date?
    let isAnswer: Bool
    let upvoteCount: Int
}

nonisolated struct GitHubNotificationThread: Identifiable, Codable, Hashable, Sendable {
    enum SubjectVisualState: String, Codable, Hashable, Sendable {
        case open
        case closed
        case closedNotPlanned
        case merged
        case draft
        case ciFailed
        case ciSucceeded
        case ciCancelled
        case ciPending
        case discussion
        case release
        case commit
        case securityAlert
        case invitation
    }

    let id: String
    let repoOwner: String
    let repoName: String
    var repoFullName: String { "\(repoOwner)/\(repoName)" }
    var repoOwnerAvatarURL: URL? = nil
    let subjectTitle: String
    let subjectType: String // Issue, PullRequest, Release, Discussion, CheckSuite, Commit, RepositoryVulnerabilityAlert
    let subjectURL: String?
    let subjectNumber: Int?
    let reason: String
    var isUnread: Bool
    var isSaved: Bool
    var isDone: Bool = false
    var visualState: SubjectVisualState = .open
    let updatedAt: Date?

    var isFocused: Bool {
        switch reason.lowercased() {
        case "assign", "mention", "team_mention", "review_requested", "author", "approval_requested", "ci_activity", "security_alert":
            true
        default:
            subjectType == "CheckSuite" && visualState == .ciFailed
        }
    }

    @MainActor
    var nativeIconSpec: (octicon: String, color: Color) {
        switch visualState {
        case .ciFailed:
            ("x-circle", PrimerPalette.fgDanger)
        case .ciSucceeded:
            ("check-circle", PrimerPalette.fgOpen)
        case .ciCancelled:
            ("x-circle", PrimerPalette.fgMuted)
        case .ciPending:
            ("workflow", PrimerPalette.fgAttention)
        case .merged:
            ("git-merge", PrimerPalette.fgDone)
        case .draft:
            (subjectType == "PullRequest" ? "git-pull-request-draft" : "issue-draft", PrimerPalette.fgMuted)
        case .closedNotPlanned:
            ("issue-closed", PrimerPalette.fgMuted)
        case .closed:
            if subjectType == "PullRequest" {
                ("git-pull-request-closed", PrimerPalette.fgDanger)
            } else {
                ("issue-closed", PrimerPalette.fgDone)
            }
        case .discussion:
            ("comment-discussion", PrimerPalette.fgDone)
        case .release:
            ("tag", PrimerPalette.fgAccent)
        case .commit:
            ("git-commit", PrimerPalette.fgMuted)
        case .securityAlert:
            ("alert", PrimerPalette.fgAttention)
        case .invitation:
            ("mail", PrimerPalette.fgAccent)
        case .open:
            switch subjectType {
            case "PullRequest":
                ("git-pull-request", PrimerPalette.fgOpen)
            case "CheckSuite":
                Self.inferCheckSuiteIcon(from: subjectTitle)
            case "Discussion":
                ("comment-discussion", PrimerPalette.fgOpen)
            case "Release":
                ("tag", PrimerPalette.fgAccent)
            case "Commit":
                ("git-commit", PrimerPalette.fgMuted)
            case "RepositoryVulnerabilityAlert", "RepositoryDependabotAlertsThread":
                ("alert", PrimerPalette.fgAttention)
            case "RepositoryInvitation":
                ("mail", PrimerPalette.fgAccent)
            default:
                ("issue-opened", PrimerPalette.fgOpen)
            }
        }
    }

    nonisolated static func inferCheckSuiteState(from title: String) -> SubjectVisualState {
        let lower = title.lowercased()
        if lower.contains("fail") || lower.contains("timed out") || lower.contains("error") || lower.contains("action required") {
            return .ciFailed
        }
        if lower.contains("cancel") || lower.contains("skip") {
            return .ciCancelled
        }
        if lower.contains("succeed") || lower.contains("pass") || lower.contains("success") {
            return .ciSucceeded
        }
        return .ciFailed // GitHub sends CheckSuite notifications by default when CI workflow runs fail
    }

    @MainActor
    private static func inferCheckSuiteIcon(from title: String) -> (String, Color) {
        switch inferCheckSuiteState(from: title) {
        case .ciSucceeded: ("check-circle", PrimerPalette.fgOpen)
        case .ciCancelled: ("x-circle", PrimerPalette.fgMuted)
        case .ciPending: ("workflow", PrimerPalette.fgAttention)
        default: ("x-circle", PrimerPalette.fgDanger)
        }
    }
}

struct HomeShortcutItem: Identifiable, Codable, Hashable, Sendable {
    enum TargetKind: String, Codable, Hashable, Sendable {
        case assignedIssues
        case mentionedIssues
        case createdIssues
        case reviewRequests
        case assignedPRs
        case createdPRs
        case discussions
        case trending
    }

    let id: String
    var title: String
    var subtitle: String
    var octicon: String
    var colorHex: String
    var target: TargetKind

    static let suggestedCatalog: [HomeShortcutItem] = [
        HomeShortcutItem(
            id: "sc-assigned-issues",
            title: "Assigned Issues",
            subtitle: "Open issues assigned to you",
            octicon: "issue-opened",
            colorHex: "2da44e",
            target: .assignedIssues
        ),
        HomeShortcutItem(
            id: "sc-review-requests",
            title: "Review Requests",
            subtitle: "Pull requests awaiting your review",
            octicon: "git-pull-request",
            colorHex: "2f81f7",
            target: .reviewRequests
        ),
        HomeShortcutItem(
            id: "sc-mentions",
            title: "Mentions",
            subtitle: "Issues mentioning you across GitHub",
            octicon: "mention",
            colorHex: "d29922",
            target: .mentionedIssues
        ),
        HomeShortcutItem(
            id: "sc-my-prs",
            title: "My Pull Requests",
            subtitle: "Open pull requests created by you",
            octicon: "git-pull-request",
            colorHex: "8957e5",
            target: .createdPRs
        ),
        HomeShortcutItem(
            id: "sc-discussions",
            title: "Discussions",
            subtitle: "Recent community discussions",
            octicon: "comment-discussion",
            colorHex: "8957e5",
            target: .discussions
        ),
    ]
}

struct RecentActivityItem: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case issueOpen
        case issueClosed
        case prOpen
        case prMerged
        case prClosed
        case prDraft
        case discussion
        case repository
    }

    let id: String
    let kind: Kind
    let owner: String
    let repo: String
    let number: Int?
    let title: String
    let subtitle: String?
    let commentCount: Int
    let updatedAt: Date
}

struct GitHubSearchResults: Sendable {
    var repositories: [GitHubRepository] = []
    var issues: [GitHubIssueSummary] = []
    var pullRequests: [GitHubPullRequestSummary] = []
    var users: [GitHubUserSummary] = []
    var organizations: [GitHubOrganizationSummary] = []
}

struct CopilotModelOption: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let shortSubtitle: String
    let providerBrandIcon: String
    let contextSummary: String

    static let catalog: [CopilotModelOption] = [
        CopilotModelOption(id: "openai/gpt-4.1", displayName: "Auto", shortSubtitle: "Auto", providerBrandIcon: "copilot", contextSummary: "Automatic model routing · GPT-4.1"),
        CopilotModelOption(id: "openai/gpt-4.1", displayName: "GPT-4.1", shortSubtitle: "GPT-4.1", providerBrandIcon: "openai", contextSummary: "OpenAI · Balanced coding & reasoning"),
        CopilotModelOption(id: "openai/o4-mini", displayName: "o4-mini", shortSubtitle: "o4-mini", providerBrandIcon: "openai", contextSummary: "OpenAI · Fast multi-step reasoning"),
        CopilotModelOption(id: "deepseek/DeepSeek-R1", displayName: "DeepSeek R1", shortSubtitle: "DeepSeek R1", providerBrandIcon: "deepseek", contextSummary: "DeepSeek · Deep chain-of-thought"),
        CopilotModelOption(id: "xai/grok-3-mini", displayName: "Grok 3 Mini", shortSubtitle: "Grok 3 Mini", providerBrandIcon: "xai", contextSummary: "xAI · Low-latency technical analysis"),
        CopilotModelOption(id: "microsoft/Phi-4", displayName: "Phi-4", shortSubtitle: "Phi-4", providerBrandIcon: "microsoft", contextSummary: "Microsoft · Compact code specialist"),
    ]
}

struct CopilotChatMessage: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let role: Role
    var content: String
    let createdAt: Date
    let contextLabel: String?

    enum Role: String, Codable, Hashable, Sendable {
        case user
        case assistant
        case system
    }
}

struct CopilotConversationThread: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var modelID: String
    var messages: [CopilotChatMessage]
    var updatedAt: Date
}

struct AlternateIconOption: Identifiable, Hashable, Sendable {
    var id: String { slug }
    let slug: String
    let displayName: String
    var assetName: String { "appicon-\(slug)" }

    static let allIcons: [AlternateIconOption] = [
        "primary-github", "holo", "copilot", "arctic-vibes", "solarwave", "ruby",
        "zen", "neon-nights", "midnight-fantasy", "midnight-matte", "galactic-purr",
        "nova-mona", "diffraction", "hyperspace", "polar-sunrise", "berry-smoothie",
        "frozen-melon", "honeydew", "karaoke-fantasy", "life-on-mars",
        "metaphorical-technology", "g1-chip", "driver", "early-bird", "find",
        "flow", "leaf", "navigator", "nostalgia", "pebble", "quack",
        "rainbow-black", "rainbow-primary", "rainbow-white", "replace", "white",
    ].map { slug in
        let title = slug == "primary-github"
            ? "Classic Octocat"
            : slug.split(separator: "-").map { $0.capitalized }.joined(separator: " ")
        return AlternateIconOption(slug: slug, displayName: title)
    }
}
