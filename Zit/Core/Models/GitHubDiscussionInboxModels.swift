import Foundation
import SwiftUI

nonisolated struct GitHubDiscussion: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let repoOwner: String
    let repoName: String
    let number: Int
    let title: String
    let bodyMarkdown: String
    var bodyHTML: String? = nil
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

nonisolated struct GitHubDiscussionComment: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let authorLogin: String
    let authorAvatarURL: URL?
    let bodyMarkdown: String
    var bodyHTML: String? = nil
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
    var latestCommentURL: String? = nil
    let subjectNumber: Int?
    let reason: String
    var isUnread: Bool
    var isSaved: Bool
    var isDone: Bool = false
    var visualState: SubjectVisualState = .open
    var summaryActorAvatarURL: URL? = nil
    var summarySubtitle: String? = nil
    let updatedAt: Date?

    var isFocused: Bool {
        switch reason.lowercased() {
        case "assign", "mention", "team_mention", "review_requested", "author", "approval_requested", "ci_activity", "security_alert":
            true
        default:
            subjectType == "CheckSuite" && visualState == .ciFailed
        }
    }

    /// Generates the native GitHub iOS 3rd-line summary (`photo_6_2026-12-01_03-13-41.jpg`:
    /// `"The run for main has failed."` / `"The run for v0.2.2 has failed."` / hydrated comment body).
    var effectiveSummaryLine: String {
        if let summarySubtitle, !summarySubtitle.isEmpty {
            return summarySubtitle
        }
        if subjectType == "CheckSuite" {
            return Self.inferCheckSuiteSummary(from: subjectTitle)
        }
        return switch reason.lowercased() {
        case "review_requested": "Review requested"
        case "team_mention": "Team mentioned"
        case "security_alert": "Security alert"
        case "assign": "Assigned to you"
        case "mention": "Mentioned you"
        case "author": "Activity on your thread"
        case "state_change": "State changed"
        case "comment": "New comment"
        default: reason.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    nonisolated static func inferCheckSuiteSummary(from title: String) -> String {
        let lower = title.lowercased()
        // e.g. "CI workflow run failed for main branch" -> "The run for main has failed."
        // e.g. "Release workflow run failed for v0.2.2 branch" -> "The run for v0.2.2 has failed."
        if let forRange = title.range(of: " for ", options: .caseInsensitive) {
            var branchPart = String(title[forRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if branchPart.lowercased().hasSuffix(" branch") {
                branchPart = String(branchPart.dropLast(" branch".count)).trimmingCharacters(in: .whitespaces)
            }
            if !branchPart.isEmpty {
                if lower.contains("fail") {
                    return "The run for \(branchPart) has failed."
                } else if lower.contains("succeed") || lower.contains("pass") {
                    return "The run for \(branchPart) succeeded."
                } else if lower.contains("cancel") {
                    return "The run for \(branchPart) was cancelled."
                }
            }
        }
        if lower.contains("fail") {
            return "The workflow run has failed."
        }
        return "CI workflow activity"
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
        return .ciFailed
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

/// Exact `Shortcuts.framework` model supporting both Suggested Shortcuts (`photo_5`) and Custom Shortcuts (`photo_7`).
nonisolated struct HomeShortcutItem: Identifiable, Codable, Hashable, Sendable {
    enum TargetKind: String, Codable, Hashable, Sendable {
        case assignedIssues
        case mentionedIssues
        case createdIssues
        case reviewRequests
        case assignedPRs
        case createdPRs
        case discussions
        case trending
        case customSearch
    }

    enum SearchType: String, Codable, CaseIterable, Hashable, Sendable {
        case issues = "Issues"
        case pullRequests = "Pull Requests"
        case discussions = "Discussions"
    }

    let id: String
    var title: String
    var subtitle: String // Shown above Title in `photo_5` & `photo_7` (e.g. "Issues", "Pull Requests", "ploglabs/molly-terminal")
    var octicon: String
    var colorHex: String // Foreground icon tint hex
    var bgHex: String? = nil // Tinted dark badge container hex matching `photo_5` & `photo_7`
    var target: TargetKind
    var searchType: SearchType = .issues
    var scopeRepo: String? = nil // nil = All Repositories, or "owner/repo"
    var customQuery: String? = nil // e.g. "is:open author:@me"

    /// Exact 7 color swatches in `Create Shortcut` (`photo_7_2026-12-01_03-13-41.jpg`).
    static let nativeColorSwatches: [(name: String, fgHex: String, bgHex: String)] = [
        ("Neutral", "9198a1", "262b33"),
        ("Blue", "4493f8", "122643"),
        ("Green", "3fb950", "12311d"),
        ("Orange", "f0883e", "372110"),
        ("Red", "f85149", "39171b"),
        ("Purple", "a371f7", "291b45"),
        ("Violet", "db61a2", "351833"),
    ]

    /// Exact 45 Octicons (7 columns × 6 rows + 3) in `Create Shortcut` (`photo_7_2026-12-01_03-13-41.jpg`).
    static let nativeOcticonGrid: [String] = [
        "zap", "issue-opened", "git-pull-request", "comment-discussion", "organization", "person", "people",
        "briefcase", "file-diff", "code-review", "file-code", "terminal", "tools", "beaker",
        "alert", "eye", "telescope", "bookmark", "calendar", "meter", "moon",
        "sun", "flame", "bug", "north-star", "rocket", "squirrel", "hubot",
        "dependabot", "clock", "mention", "smiley", "archive", "gear", "home",
        "link", "repo", "repo-forked", "lock", "repo-template", "star", "comment",
        "copilot", "globe", "inbox",
    ]

    /// Exact Suggested Shortcuts matching `photo_5_2026-12-01_03-13-41.jpg`, enriched dynamically with viewer's real repos!
    static func buildSuggestedShortcuts(recentRepos: [String] = []) -> [HomeShortcutItem] {
        var items: [HomeShortcutItem] = [
            HomeShortcutItem(
                id: "sc-mentioned-issues",
                title: "Mentioned",
                subtitle: "Issues",
                octicon: "eye",
                colorHex: "3fb950",
                bgHex: "12311d",
                target: .mentionedIssues,
                searchType: .issues
            ),
            HomeShortcutItem(
                id: "sc-assigned-issues",
                title: "Assigned",
                subtitle: "Issues",
                octicon: "tools",
                colorHex: "f85149",
                bgHex: "39171b",
                target: .assignedIssues,
                searchType: .issues
            ),
            HomeShortcutItem(
                id: "sc-review-requests",
                title: "Review requested",
                subtitle: "Pull Requests",
                octicon: "code-review",
                colorHex: "4493f8",
                bgHex: "122643",
                target: .reviewRequests,
                searchType: .pullRequests
            ),
        ]

        if let firstRepo = recentRepos.first, !firstRepo.isEmpty {
            items.append(
                HomeShortcutItem(
                    id: "sc-repo-prs-\(firstRepo)",
                    title: "",
                    subtitle: firstRepo,
                    octicon: "git-pull-request",
                    colorHex: "4493f8",
                    bgHex: "122643",
                    target: .customSearch,
                    searchType: .pullRequests,
                    scopeRepo: firstRepo,
                    customQuery: "is:open"
                )
            )
            items.append(
                HomeShortcutItem(
                    id: "sc-repo-closed-issues-\(firstRepo)",
                    title: "Closed",
                    subtitle: firstRepo,
                    octicon: "issue-opened",
                    colorHex: "3fb950",
                    bgHex: "12311d",
                    target: .customSearch,
                    searchType: .issues,
                    scopeRepo: firstRepo,
                    customQuery: "is:closed"
                )
            )
        }
        return items
    }

    static let suggestedCatalog: [HomeShortcutItem] = buildSuggestedShortcuts()
}

nonisolated struct RecentActivityItem: Identifiable, Codable, Hashable, Sendable {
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
    let subtitle: String? // e.g. "You created", "You commented" (`photo_1_2026-12-01_03-13-41.jpg`)
    let commentCount: Int
    let updatedAt: Date
}

nonisolated struct GitHubCodeSearchResultItem: Identifiable, Hashable, Sendable {
    let id: String
    let repoOwner: String
    let repoName: String
    let repoAvatarURL: URL?
    let path: String
    let branch: String
    let fragments: [String]

    var repoFullName: String { "\(repoOwner)/\(repoName)" }
    var fileName: String { (path as NSString).lastPathComponent }
}

struct GitHubSearchResults: Sendable {
    var codeItems: [GitHubCodeSearchResultItem] = []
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
        CopilotModelOption(id: "auto", displayName: "Auto", shortSubtitle: "Auto", providerBrandIcon: "copilot", contextSummary: "Automatic Copilot model routing"),
        CopilotModelOption(id: "gpt-4.1", displayName: "GPT-4.1", shortSubtitle: "GPT-4.1", providerBrandIcon: "openai", contextSummary: "OpenAI · General coding & reasoning"),
        CopilotModelOption(id: "gpt-4o", displayName: "GPT-4o", shortSubtitle: "GPT-4o", providerBrandIcon: "openai", contextSummary: "OpenAI · Fast multimodal assistant"),
        CopilotModelOption(id: "claude-sonnet-4", displayName: "Claude Sonnet 4", shortSubtitle: "Claude Sonnet 4", providerBrandIcon: "anthropic", contextSummary: "Anthropic · Deep code synthesis"),
        CopilotModelOption(id: "gemini-2.5-pro", displayName: "Gemini 2.5 Pro", shortSubtitle: "Gemini 2.5 Pro", providerBrandIcon: "gemini", contextSummary: "Google · Long-context architecture"),
        CopilotModelOption(id: "o4-mini", displayName: "o4-mini", shortSubtitle: "o4-mini", providerBrandIcon: "openai", contextSummary: "OpenAI · Fast multi-step reasoning"),
        CopilotModelOption(id: "deepseek/DeepSeek-R1", displayName: "DeepSeek R1", shortSubtitle: "DeepSeek R1", providerBrandIcon: "deepseek", contextSummary: "DeepSeek · Chain-of-thought"),
        CopilotModelOption(id: "xai/grok-3-mini", displayName: "Grok 3 Mini", shortSubtitle: "Grok 3 Mini", providerBrandIcon: "xai", contextSummary: "xAI · Low-latency technical analysis"),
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
    var remoteThreadID: String? = nil
}

struct AlternateIconOption: Identifiable, Hashable, Sendable {
    var id: String { slug }
    let slug: String
    let displayName: String
    var assetName: String { "appicon-\(slug)" }
    /// `nil` resets `UIApplication.shared.setAlternateIconName(nil)` to the primary official GitHub AppIcon.
    var alternateIconBundleName: String? {
        slug == "primary-github" ? nil : slug
    }

    static let allIcons: [AlternateIconOption] = [
        "primary-github", "holo", "copilot", "arctic-vibes", "solarwave", "ruby",
        "zen", "neon-nights", "midnight-fantasy", "midnight-matte", "galactic-purr",
        "nova-mona", "diffraction", "hyperspace", "polar-sunrise", "berry-smoothie",
        "frozen-melon", "honeydew", "karaoke-fantasy", "life-on-mars",
        "metaphorical-technology", "g1-chip", "driver", "early-bird", "find",
        "flow", "leaf", "navigator", "nostalgia", "pebble", "quack",
        "rainbow-black", "rainbow-primary", "rainbow-white", "replace", "white",
    ].map { slug in
        let title: String = switch slug {
        case "primary-github": "Default"
        case "g1-chip": "G1 Chip"
        case "rainbow-primary": "Rainbow"
        default: slug.split(separator: "-").map { $0.capitalized }.joined(separator: " ")
        }
        return AlternateIconOption(slug: slug, displayName: title)
    }
}
