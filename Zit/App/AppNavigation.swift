import Foundation

enum RepoUserListKind: String, Codable, Hashable, Sendable {
    case stargazers
    case watchers
    case contributors
    case forks

    var navigationTitle: String {
        switch self {
        case .stargazers: "Stargazers"
        case .watchers: "Watchers"
        case .contributors: "Contributors"
        case .forks: "Forks"
        }
    }
}

enum ZitRoute: Hashable {
    case profile(login: String)
    case pullRequests(login: String, filterPreset: String? = nil, repoScope: String? = nil, customQuery: String? = nil, customTitle: String? = nil)
    case pullRequestDetail(owner: String, repo: String, number: Int)
    case pullRequestFiles(owner: String, repo: String, number: Int)
    case pullRequestCommits(owner: String, repo: String, number: Int)
    case issues(login: String, filterPreset: String? = nil, repoScope: String? = nil, customQuery: String? = nil, customTitle: String? = nil)
    case issueDetail(owner: String, repo: String, number: Int)
    case discussions(login: String, repoScope: String? = nil)
    case discussionDetail(discussion: GitHubDiscussion)
    case repositories(login: String, title: String = "Top Repositories")
    case repositoryDetail(owner: String, name: String)
    case repoFileTree(owner: String, name: String, branch: String, path: String)
    case repoCodeFile(owner: String, name: String, branch: String, path: String)
    case repoCommits(owner: String, name: String, branch: String)
    case repoCommitDetail(owner: String, name: String, sha: String)
    case repoReleases(owner: String, name: String)
    case repoActions(owner: String, name: String)
    case repoWorkflowRuns(owner: String, name: String, workflow: RepositoryWorkflowDefinition)
    case workflowRunDetail(owner: String, name: String, run: RepositoryWorkflowRun)
    case workflowJobLogs(owner: String, name: String, runTitle: String, job: WorkflowJobItem)
    case workflowStepLogs(owner: String, name: String, runTitle: String = "", job: WorkflowJobItem, focusedStep: WorkflowStepItem? = nil)
    case repoUsers(owner: String, name: String, kind: RepoUserListKind)
    case starred(login: String)
    case organizations(login: String)
    case followList(login: String, kind: String)
    case achievementsVault(login: String, achievements: [GitHubAchievement], highlights: [ProfileHighlightKind])
    case trending
    case awesomeLists
    case settings
}

extension Notification.Name {
    static let zitDeepLinkScrollAnchor = Notification.Name("com.zit.github.deepLinkScrollAnchor")
    static let zitDeepLinkOpenDetailInfo = Notification.Name("com.zit.github.deepLinkOpenDetailInfo")
    static let zitDeepLinkOpenAchievementSlug = Notification.Name("com.zit.github.deepLinkOpenAchievementSlug")
}
