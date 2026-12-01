import Foundation

enum ZitRoute: Hashable {
    case profile(login: String)
    case pullRequests(login: String, filterPreset: String? = nil)
    case pullRequestDetail(owner: String, repo: String, number: Int)
    case issues(login: String, filterPreset: String? = nil)
    case issueDetail(owner: String, repo: String, number: Int)
    case discussions(login: String)
    case discussionDetail(discussion: GitHubDiscussion)
    case repositories(login: String, title: String = "Top Repositories")
    case repositoryDetail(owner: String, name: String)
    case repoFileTree(owner: String, name: String, branch: String, path: String)
    case repoCodeFile(owner: String, name: String, branch: String, path: String)
    case starred(login: String)
    case organizations(login: String)
    case followList(login: String, kind: String)
    case achievementsVault(login: String, achievements: [GitHubAchievement], highlights: [ProfileHighlightKind])
    case trending
    case awesomeLists
    case settings
}
