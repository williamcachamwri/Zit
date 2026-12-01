import Foundation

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

struct GitHubNotificationThread: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let repoOwner: String
    let repoName: String
    let subjectTitle: String
    let subjectType: String // Issue, PullRequest, Release, Discussion, CheckSuite, Commit
    let subjectNumber: Int?
    let reason: String
    var isUnread: Bool
    var isSaved: Bool
    let updatedAt: Date?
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
    let providerBrandIcon: String
    let contextSummary: String

    static let catalog: [CopilotModelOption] = [
        CopilotModelOption(id: "openai/gpt-4.1", displayName: "GPT-4.1", providerBrandIcon: "openai", contextSummary: "OpenAI · Balanced coding & reasoning"),
        CopilotModelOption(id: "openai/o4-mini", displayName: "o4-mini", providerBrandIcon: "openai", contextSummary: "OpenAI · Fast multi-step reasoning"),
        CopilotModelOption(id: "deepseek/DeepSeek-R1", displayName: "DeepSeek R1", providerBrandIcon: "deepseek", contextSummary: "DeepSeek · Deep chain-of-thought"),
        CopilotModelOption(id: "xai/grok-3-mini", displayName: "Grok 3 Mini", providerBrandIcon: "xai", contextSummary: "xAI · Low-latency technical analysis"),
        CopilotModelOption(id: "microsoft/Phi-4", displayName: "Phi-4", providerBrandIcon: "microsoft", contextSummary: "Microsoft · Compact code specialist"),
    ]
}

struct CopilotChatMessage: Identifiable, Hashable, Sendable {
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
