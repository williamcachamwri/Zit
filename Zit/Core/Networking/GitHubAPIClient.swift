import Foundation
import OSLog

nonisolated enum GitHubNetworkError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case authenticationRequired(String)
    case rateLimited(resetAt: Date?)
    case httpError(statusCode: Int, message: String)
    case graphQLError(String)
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            "Invalid GitHub URL: \(url)"
        case .authenticationRequired(let action):
            "Sign in with a GitHub Personal Access Token or OAuth account to \(action)."
        case .rateLimited(let resetAt):
            if let resetAt {
                "GitHub API rate limit reached (resets \(RelativeTimeFormatter.compactString(from: .now, now: resetAt))). Sign in with a token for 5,000 requests/hour."
            } else {
                "GitHub API rate limit reached. Sign in with a token for 5,000 requests/hour."
            }
        case .httpError(let code, let message):
            "GitHub API HTTP \(code): \(message)"
        case .graphQLError(let msg):
            "GraphQL error: \(msg)"
        case .decodingFailed(let detail):
            "Could not parse GitHub response: \(detail)"
        }
    }
}

nonisolated struct RateLimitSnapshot: Sendable, Equatable {
    let limit: Int
    let remaining: Int
    let resetDate: Date?
}

actor GitHubAPIClient {
    static let shared = GitHubAPIClient()

    let urlSession: URLSession
    let achievementsService: GitHubAchievementsService
    let exploreService: GitHubExploreService
    let deviceAuthService: GitHubDeviceAuthService
    let copilotClient: CopilotAPIClient

    private var baseAPIURLString: String = "https://api.github.com"
    private var authToken: String?
    private(set) var latestRateLimit = RateLimitSnapshot(limit: 60, remaining: 60, resetDate: nil)

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 45
        config.waitsForConnectivity = true
        let session = URLSession(configuration: config, delegate: CertificateTrustEvaluator.shared, delegateQueue: nil)
        self.urlSession = session
        self.achievementsService = GitHubAchievementsService(session: session)
        self.exploreService = GitHubExploreService(session: session)
        self.deviceAuthService = GitHubDeviceAuthService(session: session)
        self.copilotClient = CopilotAPIClient(session: session)
    }

    func configure(token: String?, enterpriseBaseURL: String? = nil) {
        self.authToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let enterpriseBaseURL, !enterpriseBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.baseAPIURLString = enterpriseBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        } else {
            self.baseAPIURLString = "https://api.github.com"
        }
    }

    func currentToken() -> String? {
        authToken
    }

    // MARK: - Core HTTP + Encrypted ETag Cache

    func performREST(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        accept: String = "application/vnd.github+json",
        bypassCache: Bool = false
    ) async throws -> Data {
        let fullURLString = path.hasPrefix("http") ? path : "\(baseAPIURLString)\(path.hasPrefix("/") ? path : "/\(path)")"
        guard var components = URLComponents(string: fullURLString) else {
            throw GitHubNetworkError.invalidURL(fullURLString)
        }
        if !queryItems.isEmpty {
            components.queryItems = (components.queryItems ?? []) + queryItems
        }
        guard let url = components.url else {
            throw GitHubNetworkError.invalidURL(fullURLString)
        }

        let correlationID = UUID().uuidString.prefix(8)
        let cacheKey = "\(method):\(url.absoluteString):\(accept):\(authToken != nil ? "auth" : "anon")"

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Zit-iOS/1.0", forHTTPHeaderField: "User-Agent")

        if let token = authToken, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        var cachedEntry: (etag: String?, data: Data)?
        if method == "GET" && !bypassCache {
            cachedEntry = await EncryptedDiskCache.shared.lookup(for: cacheKey)
            if let etag = cachedEntry?.etag {
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            }
        }

        AppLogger.network.debug("[\(correlationID, privacy: .public)] \(method, privacy: .public) \(url.path, privacy: .public)")

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            return data
        }

        updateRateLimit(from: http)

        if http.statusCode == 304, let cachedData = cachedEntry?.data {
            return cachedData
        }

        if http.statusCode == 403 || http.statusCode == 429 {
            if latestRateLimit.remaining == 0 {
                if let cachedData = cachedEntry?.data {
                    return cachedData
                }
                throw GitHubNetworkError.rateLimited(resetAt: latestRateLimit.resetDate)
            }
        }

        guard (200..<300).contains(http.statusCode) else {
            let msg = Self.extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw GitHubNetworkError.httpError(statusCode: http.statusCode, message: msg)
        }

        if method == "GET" {
            let etag = http.value(forHTTPHeaderField: "ETag")
            await EncryptedDiskCache.shared.store(data: data, etag: etag, for: cacheKey)
        }

        return data
    }

    func performGraphQL(query: String, variables: [String: Any] = [:]) async throws -> [String: Any] {
        guard let token = authToken, !token.isEmpty else {
            throw GitHubNetworkError.authenticationRequired("execute GraphQL queries")
        }

        let endpoint = URL(string: "\(baseAPIURLString)/graphql")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Zit-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let payload: [String: Any] = ["query": query, "variables": variables]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await urlSession.data(for: request)
        if let http = response as? HTTPURLResponse {
            updateRateLimit(from: http)
            guard (200..<300).contains(http.statusCode) else {
                let msg = Self.extractErrorMessage(from: data) ?? "GraphQL HTTP \(http.statusCode)"
                throw GitHubNetworkError.httpError(statusCode: http.statusCode, message: msg)
            }
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid GraphQL JSON root")
        }

        if let errors = root["errors"] as? [[String: Any]],
           let firstMsg = errors.first?["message"] as? String,
           root["data"] == nil {
            throw GitHubNetworkError.graphQLError(firstMsg)
        }

        return (root["data"] as? [String: Any]) ?? [:]
    }

    private func updateRateLimit(from http: HTTPURLResponse) {
        let limit = Int(http.value(forHTTPHeaderField: "x-ratelimit-limit") ?? "") ?? latestRateLimit.limit
        let rem = Int(http.value(forHTTPHeaderField: "x-ratelimit-remaining") ?? "") ?? latestRateLimit.remaining
        let resetEpoch = TimeInterval(http.value(forHTTPHeaderField: "x-ratelimit-reset") ?? "")
        let resetDate = resetEpoch.map { Date(timeIntervalSince1970: $0) }
        latestRateLimit = RateLimitSnapshot(limit: limit, remaining: rem, resetDate: resetDate)
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["message"] as? String
    }

    // MARK: - Authenticated Viewer & User Profile

    func fetchAuthenticatedViewerLogin() async throws -> String {
        let data = try await performREST(path: "/user", bypassCache: true)
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let login = dict["login"] as? String else {
            throw GitHubNetworkError.decodingFailed("Missing viewer login")
        }
        return login
    }

    func fetchUserProfile(login: String) async throws -> GitHubUserProfile {
        async let liveAchievements = achievementsService.fetchAchievements(for: login)
        async let readmeTask = fetchProfileReadme(login: login)

        if authToken != nil {
            if let gqlProfile = try? await fetchUserProfileViaGraphQL(login: login) {
                var enriched = gqlProfile
                enriched.achievements = await liveAchievements
                enriched.profileReadmeMarkdown = await readmeTask
                return enriched
            }
        }

        // Public REST + Live HTML Supplemental Hydrator (100% live, zero mock)
        async let userRESTData = performREST(path: "/users/\(login)")
        async let starredCheckData = try? performREST(path: "/users/\(login)/starred", queryItems: [URLQueryItem(name: "per_page", value: "100")])
        async let orgsData = try? performREST(path: "/users/\(login)/orgs")
        async let supplemental = achievementsService.fetchPublicProfileSupplemental(for: login)
        async let socialData = try? performREST(path: "/users/\(login)/social_accounts")

        let uData = try await userRESTData
        guard let dict = try JSONSerialization.jsonObject(with: uData) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid /users/\(login) payload")
        }

        let supp = await supplemental
        let orgsCount = ((try? JSONSerialization.jsonObject(with: await orgsData ?? Data())) as? [[String: Any]])?.count ?? 0
        let starredCount = ((try? JSONSerialization.jsonObject(with: await starredCheckData ?? Data())) as? [[String: Any]])?.count ?? 0
        let socialsRaw = ((try? JSONSerialization.jsonObject(with: await socialData ?? Data())) as? [[String: Any]]) ?? []

        let socials: [GitHubSocialAccount] = socialsRaw.compactMap { item in
            guard let provider = item["provider"] as? String, let url = item["url"] as? String else { return nil }
            let display = URL(string: url)?.lastPathComponent ?? url
            return GitHubSocialAccount(provider: provider, displayName: display, url: url)
        }

        var pinnedRepos: [GitHubRepository] = []
        for fullName in supp.pinnedFullNames.prefix(6) {
            let parts = fullName.split(separator: "/")
            if parts.count == 2, let repo = try? await fetchRepository(owner: String(parts[0]), name: String(parts[1])) {
                pinnedRepos.append(repo)
            }
        }
        if pinnedRepos.isEmpty {
            let top = (try? await fetchUserRepositories(login: login, perPage: 6)) ?? []
            pinnedRepos = Array(top.prefix(4))
        }

        var highlights: [ProfileHighlightKind] = []
        if supp.isDevProgramMember { highlights.append(.developerProgramMember) }
        if (dict["site_admin"] as? Bool) == true { highlights.append(.staff) }

        let achievements = await liveAchievements
        if achievements.contains(where: { $0.slug == "arctic-code-vault-contributor" }) {
            highlights.append(.arcticCodeVault)
        }
        if achievements.contains(where: { $0.slug == "mars-2020-contributor" }) {
            highlights.append(.mars2020)
        }

        return GitHubUserProfile(
            nodeID: dict["node_id"] as? String,
            login: (dict["login"] as? String) ?? login,
            name: dict["name"] as? String,
            pronouns: supp.pronouns,
            avatarURL: (dict["avatar_url"] as? String).flatMap(URL.init(string:)),
            bio: dict["bio"] as? String,
            company: dict["company"] as? String,
            location: dict["location"] as? String,
            websiteURL: Self.nonEmpty(dict["blog"] as? String),
            email: Self.nonEmpty(dict["email"] as? String),
            followersCount: (dict["followers"] as? Int) ?? 0,
            followingCount: (dict["following"] as? Int) ?? 0,
            repositoriesCount: (dict["public_repos"] as? Int) ?? 0,
            starredCount: starredCount,
            organizationsCount: orgsCount,
            sponsoringCount: 0,
            status: nil,
            highlights: highlights,
            achievements: achievements,
            pinnedRepositories: pinnedRepos,
            contributionWeeks: supp.contributionWeeks,
            socialAccounts: socials,
            profileReadmeMarkdown: await readmeTask,
            viewerIsFollowing: false,
            isViewer: false
        )
    }

    private func fetchUserProfileViaGraphQL(login: String) async throws -> GitHubUserProfile? {
        let data = try await performGraphQL(query: GitHubGraphQLCatalog.userProfileQuery, variables: ["login": login])
        guard let u = data["user"] as? [String: Any] else { return nil }

        var highlights: [ProfileHighlightKind] = []
        if (u["isDeveloperProgramMember"] as? Bool) == true { highlights.append(.developerProgramMember) }
        if (u["isGitHubStar"] as? Bool) == true { highlights.append(.githubStar) }
        if (u["isEmployee"] as? Bool) == true { highlights.append(.staff) }
        if (u["isBountyHunter"] as? Bool) == true { highlights.append(.bountyHunter) }
        if (u["isCampusExpert"] as? Bool) == true { highlights.append(.campusExpert) }
        let sponsorCount = ((u["sponsorshipsAsSponsor"] as? [String: Any])?["totalCount"] as? Int) ?? 0
        if sponsorCount > 0 { highlights.append(.sponsor) }

        var statusModel: GitHubUserStatus?
        if let st = u["status"] as? [String: Any] {
            statusModel = GitHubUserStatus(
                emoji: st["emoji"] as? String,
                message: st["message"] as? String,
                indicatesLimitedAvailability: (st["indicatesLimitedAvailability"] as? Bool) ?? false
            )
        }

        let pinnedNodes = (((u["pinnedItems"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? [])
        let pinnedRepos = pinnedNodes.compactMap(Self.parseGraphQLRepo)

        let socialNodes = (((u["socialAccounts"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? [])
        let socials = socialNodes.compactMap { s -> GitHubSocialAccount? in
            guard let provider = s["provider"] as? String, let url = s["url"] as? String else { return nil }
            let disp = (s["displayName"] as? String) ?? url
            return GitHubSocialAccount(provider: provider, displayName: disp, url: url)
        }

        let rawWeeks = ((((u["contributionsCollection"] as? [String: Any])?["contributionCalendar"] as? [String: Any])?["weeks"] as? [[String: Any]]) ?? [])
        let weeks: [ContributionWeek] = rawWeeks.suffix(28).enumerated().map { index, w in
            let dNodes = (w["contributionDays"] as? [[String: Any]]) ?? []
            let days: [ContributionDay] = dNodes.map { d in
                let lvlStr = (d["contributionLevel"] as? String) ?? "NONE"
                let lvl: Int = switch lvlStr {
                case "FIRST_QUARTILE": 1
                case "SECOND_QUARTILE": 2
                case "THIRD_QUARTILE": 3
                case "FOURTH_QUARTILE": 4
                default: 0
                }
                return ContributionDay(
                    date: (d["date"] as? String) ?? "",
                    level: lvl,
                    count: (d["contributionCount"] as? Int) ?? 0
                )
            }
            return ContributionWeek(id: index, days: days)
        }

        return GitHubUserProfile(
            nodeID: u["id"] as? String,
            login: (u["login"] as? String) ?? login,
            name: Self.nonEmpty(u["name"] as? String),
            pronouns: Self.nonEmpty(u["pronouns"] as? String),
            avatarURL: (u["avatarUrl"] as? String).flatMap(URL.init(string:)),
            bio: Self.nonEmpty(u["bio"] as? String),
            company: Self.nonEmpty(u["company"] as? String),
            location: Self.nonEmpty(u["location"] as? String),
            websiteURL: Self.nonEmpty(u["websiteUrl"] as? String),
            email: Self.nonEmpty(u["email"] as? String),
            followersCount: ((u["followers"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            followingCount: ((u["following"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            repositoriesCount: ((u["repositories"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            starredCount: ((u["starredRepositories"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            organizationsCount: ((u["organizations"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            sponsoringCount: sponsorCount,
            status: statusModel,
            highlights: highlights,
            achievements: [],
            pinnedRepositories: pinnedRepos,
            contributionWeeks: weeks,
            socialAccounts: socials,
            profileReadmeMarkdown: nil,
            viewerIsFollowing: (u["viewerIsFollowing"] as? Bool) ?? false,
            isViewer: (u["isViewer"] as? Bool) ?? false
        )
    }

    func fetchProfileReadme(login: String) async -> String? {
        guard let data = try? await performREST(
            path: "/repos/\(login)/\(login)/readme",
            accept: "application/vnd.github.raw+json"
        ) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Repositories, File Tree, Code & Releases

    func fetchUserRepositories(login: String, typeFilter: String = "owner", perPage: Int = 40) async throws -> [GitHubRepository] {
        let path = (authToken != nil && typeFilter == "affiliated") ? "/user/repos" : "/users/\(login)/repos"
        var q: [URLQueryItem] = [
            URLQueryItem(name: "sort", value: "pushed"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
        ]
        if path.hasPrefix("/users/") {
            q.append(URLQueryItem(name: "type", value: typeFilter == "all" ? "all" : typeFilter))
        }
        let data = try await performREST(path: path, queryItems: q)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap(Self.parseRESTRepo)
    }

    func fetchStarredRepositories(login: String, perPage: Int = 40) async throws -> [GitHubRepository] {
        let data = try await performREST(
            path: "/users/\(login)/starred",
            queryItems: [
                URLQueryItem(name: "sort", value: "created"),
                URLQueryItem(name: "direction", value: "desc"),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ]
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { item in
            var repo = Self.parseRESTRepo(item)
            repo?.viewerHasStarred = true
            return repo
        }
    }

    func fetchUserLists(login: String) async -> [GitHubUserList] {
        guard authToken != nil,
              let data = try? await performGraphQL(query: GitHubGraphQLCatalog.userListsQuery, variables: ["login": login]),
              let nodes = (((data["user"] as? [String: Any])?["lists"] as? [String: Any])?["nodes"] as? [[String: Any]]) else {
            return []
        }
        return nodes.compactMap { n in
            guard let id = n["id"] as? String,
                  let slug = n["slug"] as? String,
                  let name = n["name"] as? String else { return nil }
            let count = ((n["items"] as? [String: Any])?["totalCount"] as? Int) ?? 0
            return GitHubUserList(
                id: id,
                slug: slug,
                name: name,
                description: Self.nonEmpty(n["description"] as? String),
                isPrivate: (n["isPrivate"] as? Bool) ?? false,
                itemsCount: count
            )
        }
    }

    func createUserList(name: String, description: String?, isPrivate: Bool) async throws -> GitHubUserList {
        var vars: [String: Any] = ["name": name, "isPrivate": isPrivate]
        if let description, !description.isEmpty { vars["description"] = description }
        let data = try await performGraphQL(query: GitHubGraphQLCatalog.createUserListMutation, variables: vars)
        guard let l = ((data["createUserList"] as? [String: Any])?["list"] as? [String: Any]),
              let id = l["id"] as? String,
              let slug = l["slug"] as? String,
              let listName = l["name"] as? String else {
            throw GitHubNetworkError.decodingFailed("Could not decode created list")
        }
        let count = ((l["items"] as? [String: Any])?["totalCount"] as? Int) ?? 0
        return GitHubUserList(id: id, slug: slug, name: listName, description: description, isPrivate: isPrivate, itemsCount: count)
    }

    func fetchRepository(owner: String, name: String) async throws -> GitHubRepository {
        let data = try await performREST(path: "/repos/\(owner)/\(name)")
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var repo = Self.parseRESTRepo(dict) else {
            throw GitHubNetworkError.decodingFailed("Invalid repository payload")
        }
        if authToken != nil {
            let starred = (try? await performREST(path: "/user/starred/\(owner)/\(name)", bypassCache: true)) != nil
            repo.viewerHasStarred = starred
        }
        return repo
    }

    func fetchRepoReadme(owner: String, name: String, branch: String? = nil) async -> String? {
        var q: [URLQueryItem] = []
        if let branch, !branch.isEmpty { q.append(URLQueryItem(name: "ref", value: branch)) }
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/readme",
            queryItems: q,
            accept: "application/vnd.github.raw+json"
        ) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func fetchRepoContents(owner: String, name: String, path: String = "", ref: String? = nil) async throws -> [FileTreeItem] {
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpoint = cleanPath.isEmpty ? "/repos/\(owner)/\(name)/contents" : "/repos/\(owner)/\(name)/contents/\(cleanPath)"
        var q: [URLQueryItem] = []
        if let ref, !ref.isEmpty { q.append(URLQueryItem(name: "ref", value: ref)) }
        let data = try await performREST(path: endpoint, queryItems: q)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { item -> FileTreeItem? in
            guard let itemName = item["name"] as? String,
                  let itemPath = item["path"] as? String,
                  let rawType = item["type"] as? String else { return nil }
            let kind: FileTreeItem.EntryKind = switch rawType {
            case "dir": .tree
            case "submodule": .submodule
            default: .blob
            }
            return FileTreeItem(
                name: itemName,
                path: itemPath,
                type: kind,
                size: item["size"] as? Int,
                sha: item["sha"] as? String
            )
        }
        .sorted { lhs, rhs in
            if lhs.type != rhs.type { return lhs.type == .tree }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func fetchRawFile(owner: String, name: String, path: String, ref: String? = nil) async throws -> String {
        var q: [URLQueryItem] = []
        if let ref, !ref.isEmpty { q.append(URLQueryItem(name: "ref", value: ref)) }
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/contents/\(path)",
            queryItems: q,
            accept: "application/vnd.github.raw+json"
        )
        return String(data: data, encoding: .utf8) ?? "<Binary or non-UTF8 file (\(data.count.formatted()) bytes)>"
    }

    func fetchAwesomeLists() async throws -> [GitHubRepository] {
        let data = try await performREST(
            path: "/search/repositories",
            queryItems: [
                URLQueryItem(name: "q", value: "topic:awesome stars:>5000"),
                URLQueryItem(name: "sort", value: "stars"),
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "per_page", value: "25"),
            ]
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        return items.compactMap(Self.parseRESTRepo)
    }

    func toggleStar(owner: String, name: String, currentlyStarred: Bool) async throws -> Bool {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("star or unstar repositories")
        }
        _ = try await performREST(
            path: "/user/starred/\(owner)/\(name)",
            method: currentlyStarred ? "DELETE" : "PUT",
            bypassCache: true
        )
        return !currentlyStarred
    }

    func createRepository(name: String, description: String, isPrivate: Bool, autoInit: Bool) async throws -> GitHubRepository {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("create a repository")
        }
        let body: [String: Any] = [
            "name": name,
            "description": description,
            "private": isPrivate,
            "auto_init": autoInit,
        ]
        let data = try await performREST(path: "/user/repos", method: "POST", body: body, bypassCache: true)
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let repo = Self.parseRESTRepo(dict) else {
            throw GitHubNetworkError.decodingFailed("Could not parse created repository")
        }
        return repo
    }

    // MARK: - Pull Requests & Issues

    func searchPullRequests(query: String, perPage: Int = 30) async throws -> [GitHubPullRequestSummary] {
        let data = try await performREST(
            path: "/search/issues",
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "sort", value: "updated"),
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ]
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        return items.compactMap(Self.parseSearchPRItem)
    }

    func searchIssues(query: String, perPage: Int = 30) async throws -> [GitHubIssueSummary] {
        let data = try await performREST(
            path: "/search/issues",
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "sort", value: "updated"),
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ]
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { Self.parseRESTIssue($0) }
    }

    func fetchPullRequestDetail(owner: String, name: String, number: Int) async throws -> (
        pr: GitHubPullRequestSummary,
        checks: [GitHubCheckRun],
        timeline: [TimelineItem],
        files: [DiffFileItem]
    ) {
        async let prDataTask = performREST(path: "/repos/\(owner)/\(name)/pulls/\(number)")
        async let timelineDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/timeline",
            queryItems: [URLQueryItem(name: "per_page", value: "60")],
            accept: "application/vnd.github.mockingbird-preview+json, application/vnd.github+json"
        )
        async let filesDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/pulls/\(number)/files",
            queryItems: [URLQueryItem(name: "per_page", value: "50")]
        )

        let prData = try await prDataTask
        guard let dict = try JSONSerialization.jsonObject(with: prData) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid PR detail")
        }

        let headSHA = ((dict["head"] as? [String: Any])?["sha"] as? String) ?? ""
        var checkRuns: [GitHubCheckRun] = []
        if !headSHA.isEmpty,
           let checksData = try? await performREST(path: "/repos/\(owner)/\(name)/commits/\(headSHA)/check-runs"),
           let checksRoot = try? JSONSerialization.jsonObject(with: checksData) as? [String: Any],
           let runs = checksRoot["check_runs"] as? [[String: Any]] {
            checkRuns = runs.compactMap(Self.parseCheckRun)
        }

        let checksPillState: ChecksStatusRowPill.State? = {
            if checkRuns.isEmpty { return nil }
            if checkRuns.contains(where: { ["failure", "cancelled", "timed_out", "action_required"].contains(($0.conclusion ?? "").lowercased()) }) {
                return .failing
            }
            if checkRuns.contains(where: { $0.status.lowercased() != "completed" }) {
                return .pending
            }
            return .passing
        }()

        let prSummary = Self.parseFullRESTPullRequest(dict, ownerFallback: owner, repoFallback: name, checksState: checksPillState)
        let timeline = Self.parseTimelineEvents(from: await timelineDataTask)
        let diffFiles = Self.parseDiffFiles(from: await filesDataTask)

        return (prSummary, checkRuns, timeline, diffFiles)
    }

    func fetchIssueDetail(owner: String, name: String, number: Int) async throws -> (
        issue: GitHubIssueSummary,
        timeline: [TimelineItem]
    ) {
        async let issueDataTask = performREST(path: "/repos/\(owner)/\(name)/issues/\(number)")
        async let timelineDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/timeline",
            queryItems: [URLQueryItem(name: "per_page", value: "60")],
            accept: "application/vnd.github.mockingbird-preview+json, application/vnd.github+json"
        )

        let iData = try await issueDataTask
        guard let dict = try JSONSerialization.jsonObject(with: iData) as? [String: Any],
              let issue = Self.parseRESTIssue(dict, defaultOwner: owner, defaultRepo: name) else {
            throw GitHubNetworkError.decodingFailed("Invalid issue payload")
        }

        let timeline = Self.parseTimelineEvents(from: await timelineDataTask)
        return (issue, timeline)
    }

    func createIssue(owner: String, name: String, title: String, body: String) async throws -> GitHubIssueSummary {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("create an issue")
        }
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/issues",
            method: "POST",
            body: ["title": title, "body": body],
            bypassCache: true
        )
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let issue = Self.parseRESTIssue(dict, defaultOwner: owner, defaultRepo: name) else {
            throw GitHubNetworkError.decodingFailed("Could not parse created issue")
        }
        return issue
    }

    func postComment(owner: String, name: String, number: Int, body: String) async throws -> TimelineItem {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("post a comment")
        }
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/comments",
            method: "POST",
            body: ["body": body],
            bypassCache: true
        )
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid comment response")
        }
        let user = dict["user"] as? [String: Any]
        let id = "\(dict["id"] ?? UUID().uuidString)"
        return TimelineItem(
            id: id,
            payload: .comment(
                id: id,
                author: (user?["login"] as? String) ?? "you",
                avatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
                association: (dict["author_association"] as? String) ?? "NONE",
                body: (dict["body"] as? String) ?? body,
                createdAt: RelativeTimeFormatter.parseISO8601(dict["created_at"] as? String) ?? .now,
                reactions: []
            )
        )
    }

    func mergePullRequest(owner: String, name: String, number: Int, method: String = "squash") async throws {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("merge a pull request")
        }
        _ = try await performREST(
            path: "/repos/\(owner)/\(name)/pulls/\(number)/merge",
            method: "PUT",
            body: ["merge_method": method],
            bypassCache: true
        )
    }

    // MARK: - Discussions (GraphQL + Public Repository REST Discussions API)

    func fetchDiscussions(login: String, unansweredOnly: Bool = false) async throws -> [GitHubDiscussion] {
        if authToken != nil {
            let q = "author:\(login)\(unansweredOnly ? " is:unanswered" : "") sort:updated-desc"
            if let data = try? await performGraphQL(
                query: GitHubGraphQLCatalog.discussionsSearchQuery,
                variables: ["query": q, "first": 30]
            ),
               let nodes = ((data["search"] as? [String: Any])?["nodes"] as? [[String: Any]]) {
                return nodes.compactMap(Self.parseGraphQLDiscussion)
            }
        }

        // Public REST fallback: inspect user's top repositories that have discussions enabled
        let repos = (try? await fetchUserRepositories(login: login, perPage: 12)) ?? []
        var collected: [GitHubDiscussion] = []
        for repo in repos.prefix(8) {
            if let dData = try? await performREST(
                path: "/repos/\(repo.ownerLogin)/\(repo.name)/discussions",
                queryItems: [URLQueryItem(name: "per_page", value: "15")]
            ),
               let arr = try? JSONSerialization.jsonObject(with: dData) as? [[String: Any]] {
                let parsed = arr.compactMap { Self.parseRESTDiscussion($0, owner: repo.ownerLogin, repo: repo.name) }
                collected.append(contentsOf: parsed)
            }
        }
        if unansweredOnly {
            collected = collected.filter { !$0.isAnswered }
        }
        return collected.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }

    func fetchDiscussionComments(owner: String, name: String, number: Int) async -> [GitHubDiscussionComment] {
        if authToken != nil,
           let data = try? await performGraphQL(
               query: GitHubGraphQLCatalog.discussionDetailQuery,
               variables: ["owner": owner, "name": name, "number": number]
           ),
           let nodes = ((((data["repository"] as? [String: Any])?["discussion"] as? [String: Any])?["comments"] as? [String: Any])?["nodes"] as? [[String: Any]]) {
            return nodes.compactMap { n in
                guard let id = n["id"] as? String else { return nil }
                let author = (n["author"] as? [String: Any])
                return GitHubDiscussionComment(
                    id: id,
                    authorLogin: (author?["login"] as? String) ?? "ghost",
                    authorAvatarURL: (author?["avatarUrl"] as? String).flatMap(URL.init(string:)),
                    bodyMarkdown: (n["body"] as? String) ?? "",
                    createdAt: RelativeTimeFormatter.parseISO8601(n["createdAt"] as? String),
                    isAnswer: (n["isAnswer"] as? Bool) ?? false,
                    upvoteCount: (n["upvoteCount"] as? Int) ?? 0
                )
            }
        }

        guard let data = try? await performREST(path: "/repos/\(owner)/\(name)/discussions/\(number)/comments"),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            let user = item["user"] as? [String: Any]
            return GitHubDiscussionComment(
                id: "\(item["id"] ?? UUID().uuidString)",
                authorLogin: (user?["login"] as? String) ?? "ghost",
                authorAvatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
                bodyMarkdown: (item["body"] as? String) ?? "",
                createdAt: RelativeTimeFormatter.parseISO8601(item["created_at"] as? String),
                isAnswer: false,
                upvoteCount: ((item["reactions"] as? [String: Any])?["+1"] as? Int) ?? 0
            )
        }
    }

    func toggleDiscussionUpvote(nodeID: String, currentlyUpvoted: Bool) async throws -> Int {
        let query = currentlyUpvoted ? GitHubGraphQLCatalog.removeUpvoteMutation : GitHubGraphQLCatalog.addUpvoteMutation
        let data = try await performGraphQL(query: query, variables: ["subjectId": nodeID])
        let key = currentlyUpvoted ? "removeUpvote" : "addUpvote"
        let count = (((data[key] as? [String: Any])?["subject"] as? [String: Any])?["upvoteCount"] as? Int) ?? 0
        return count
    }

    // MARK: - Inbox Notifications, Organizations, Followers & Global Search

    func fetchNotifications(all: Bool = true, participating: Bool = false) async throws -> [GitHubNotificationThread] {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("access your GitHub Inbox notifications")
        }
        let data = try await performREST(
            path: "/notifications",
            queryItems: [
                URLQueryItem(name: "all", value: all ? "true" : "false"),
                URLQueryItem(name: "participating", value: participating ? "true" : "false"),
                URLQueryItem(name: "per_page", value: "40"),
            ],
            bypassCache: true
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { item in
            guard let id = item["id"] as? String,
                  let repo = item["repository"] as? [String: Any],
                  let subj = item["subject"] as? [String: Any] else { return nil }
            let owner = ((repo["owner"] as? [String: Any])?["login"] as? String) ?? ""
            let rName = (repo["name"] as? String) ?? ""
            let subjURL = (subj["url"] as? String) ?? ""
            let num = Int(subjURL.split(separator: "/").last ?? "")
            return GitHubNotificationThread(
                id: id,
                repoOwner: owner,
                repoName: rName,
                subjectTitle: (subj["title"] as? String) ?? "Notification",
                subjectType: (subj["type"] as? String) ?? "Issue",
                subjectNumber: num,
                reason: (item["reason"] as? String) ?? "subscribed",
                isUnread: (item["unread"] as? Bool) ?? false,
                isSaved: false,
                updatedAt: RelativeTimeFormatter.parseISO8601(item["updated_at"] as? String)
            )
        }
    }

    func markNotificationThreadRead(threadID: String) async throws {
        _ = try await performREST(path: "/notifications/threads/\(threadID)", method: "PATCH", bypassCache: true)
    }

    func updateUserStatus(emoji: String?, message: String?, limitedAvailability: Bool) async throws -> GitHubUserStatus? {
        let data = try await performGraphQL(
            query: GitHubGraphQLCatalog.changeUserStatusMutation,
            variables: [
                "emoji": emoji as Any,
                "message": message as Any,
                "limitedAvailability": limitedAvailability,
            ]
        )
        guard let st = ((data["changeUserStatus"] as? [String: Any])?["status"] as? [String: Any]) else {
            return nil
        }
        return GitHubUserStatus(
            emoji: st["emoji"] as? String,
            message: st["message"] as? String,
            indicatesLimitedAvailability: (st["indicatesLimitedAvailability"] as? Bool) ?? false
        )
    }

    func fetchGlobalSearch(query: String) async throws -> GitHubSearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return GitHubSearchResults() }

        async let reposTask = try? performREST(
            path: "/search/repositories",
            queryItems: [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "per_page", value: "10")]
        )
        async let issuesTask = try? searchIssues(query: "\(trimmed) is:issue", perPage: 10)
        async let prsTask = try? searchPullRequests(query: "\(trimmed) is:pr", perPage: 10)
        async let usersTask = try? performREST(
            path: "/search/users",
            queryItems: [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "per_page", value: "12")]
        )

        var results = GitHubSearchResults()
        if let rData = await reposTask,
           let root = try? JSONSerialization.jsonObject(with: rData) as? [String: Any],
           let items = root["items"] as? [[String: Any]] {
            results.repositories = items.compactMap(Self.parseRESTRepo)
        }
        results.issues = (await issuesTask) ?? []
        results.pullRequests = (await prsTask) ?? []

        if let uData = await usersTask,
           let root = try? JSONSerialization.jsonObject(with: uData) as? [String: Any],
           let items = root["items"] as? [[String: Any]] {
            for item in items {
                let login = (item["login"] as? String) ?? ""
                let avatar = (item["avatar_url"] as? String).flatMap(URL.init(string:))
                let type = (item["type"] as? String) ?? "User"
                if type == "Organization" {
                    results.organizations.append(
                        GitHubOrganizationSummary(id: login, login: login, name: login, description: nil, avatarURL: avatar)
                    )
                } else {
                    results.users.append(
                        GitHubUserSummary(login: login, name: nil, bio: nil, avatarURL: avatar)
                    )
                }
            }
        }
        return results
    }

    func fetchUserOrganizations(login: String) async throws -> [GitHubOrganizationSummary] {
        let data = try await performREST(path: "/users/\(login)/orgs")
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { item in
            guard let orgLogin = item["login"] as? String else { return nil }
            return GitHubOrganizationSummary(
                id: "\(item["id"] ?? orgLogin)",
                login: orgLogin,
                name: orgLogin,
                description: Self.nonEmpty(item["description"] as? String),
                avatarURL: (item["avatar_url"] as? String).flatMap(URL.init(string:))
            )
        }
    }

    func fetchFollowList(login: String, kind: String) async throws -> [GitHubUserSummary] {
        let data = try await performREST(
            path: "/users/\(login)/\(kind)",
            queryItems: [URLQueryItem(name: "per_page", value: "50")]
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { item in
            guard let l = item["login"] as? String else { return nil }
            return GitHubUserSummary(
                login: l,
                name: nil,
                bio: nil,
                avatarURL: (item["avatar_url"] as? String).flatMap(URL.init(string:))
            )
        }
    }

    // MARK: - Parsers

    nonisolated private static func nonEmpty(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    nonisolated static func parseGraphQLRepo(_ n: [String: Any]) -> GitHubRepository? {
        guard let name = n["name"] as? String,
              let owner = (n["owner"] as? [String: Any]),
              let ownerLogin = owner["login"] as? String else { return nil }
        let lang = n["primaryLanguage"] as? [String: Any]
        return GitHubRepository(
            nodeID: n["id"] as? String,
            databaseID: n["databaseId"] as? Int,
            ownerLogin: ownerLogin,
            ownerAvatarURL: (owner["avatarUrl"] as? String).flatMap(URL.init(string:)),
            name: name,
            description: nonEmpty(n["description"] as? String),
            stargazerCount: (n["stargazerCount"] as? Int) ?? 0,
            forkCount: (n["forkCount"] as? Int) ?? 0,
            watchersCount: ((n["watchers"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            openIssuesCount: ((n["issues"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            openPullRequestsCount: ((n["pullRequests"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            primaryLanguage: lang?["name"] as? String,
            primaryLanguageHex: lang?["color"] as? String,
            defaultBranch: ((n["defaultBranchRef"] as? [String: Any])?["name"] as? String) ?? "main",
            isPrivate: (n["isPrivate"] as? Bool) ?? false,
            isFork: (n["isFork"] as? Bool) ?? false,
            isArchived: (n["isArchived"] as? Bool) ?? false,
            parentFullName: nil,
            homepageURL: nonEmpty(n["homepageUrl"] as? String),
            licenseName: nil,
            openGraphImageURL: (n["openGraphImageUrl"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://opengraph.githubassets.com/1/\(ownerLogin)/\(name)"),
            contributorsCount: nil,
            updatedAt: RelativeTimeFormatter.parseISO8601(n["updatedAt"] as? String),
            viewerHasStarred: (n["viewerHasStarred"] as? Bool) ?? false
        )
    }

    nonisolated static func parseRESTRepo(_ d: [String: Any]) -> GitHubRepository? {
        guard let name = d["name"] as? String,
              let owner = d["owner"] as? [String: Any],
              let ownerLogin = owner["login"] as? String else { return nil }
        let license = (d["license"] as? [String: Any])?["spdx_id"] as? String
        let parent = (d["parent"] as? [String: Any])?["full_name"] as? String
        return GitHubRepository(
            nodeID: d["node_id"] as? String,
            databaseID: d["id"] as? Int,
            ownerLogin: ownerLogin,
            ownerAvatarURL: (owner["avatar_url"] as? String).flatMap(URL.init(string:)),
            name: name,
            description: nonEmpty(d["description"] as? String),
            stargazerCount: (d["stargazers_count"] as? Int) ?? 0,
            forkCount: (d["forks_count"] as? Int) ?? 0,
            watchersCount: (d["subscribers_count"] as? Int) ?? (d["watchers_count"] as? Int) ?? 0,
            openIssuesCount: (d["open_issues_count"] as? Int) ?? 0,
            openPullRequestsCount: 0,
            primaryLanguage: nonEmpty(d["language"] as? String),
            primaryLanguageHex: nil,
            defaultBranch: (d["default_branch"] as? String) ?? "main",
            isPrivate: (d["private"] as? Bool) ?? false,
            isFork: (d["fork"] as? Bool) ?? false,
            isArchived: (d["archived"] as? Bool) ?? false,
            parentFullName: parent,
            homepageURL: nonEmpty(d["homepage"] as? String),
            licenseName: license == "NOASSERTION" ? nil : license,
            openGraphImageURL: URL(string: "https://opengraph.githubassets.com/1/\(ownerLogin)/\(name)"),
            contributorsCount: nil,
            updatedAt: RelativeTimeFormatter.parseISO8601(d["pushed_at"] as? String ?? d["updated_at"] as? String),
            viewerHasStarred: false
        )
    }

    nonisolated static func parseLabels(_ raw: Any?) -> [GitHubLabel] {
        guard let arr = raw as? [[String: Any]] else { return [] }
        return arr.compactMap { l in
            guard let name = l["name"] as? String else { return nil }
            let color = (l["color"] as? String) ?? "2f81f7"
            return GitHubLabel(nodeID: l["node_id"] as? String, name: name, colorHex: color)
        }
    }

    nonisolated static func parseReactions(_ raw: Any?) -> [ReactionSummary] {
        guard let dict = raw as? [String: Any] else { return [] }
        let mapping: [(String, String)] = [
            ("+1", "THUMBS_UP"), ("-1", "THUMBS_DOWN"), ("laugh", "LAUGH"),
            ("hooray", "HOORAY"), ("confused", "CONFUSED"), ("heart", "HEART"),
            ("rocket", "ROCKET"), ("eyes", "EYES"),
        ]
        var list: [ReactionSummary] = []
        for (jsonKey, code) in mapping {
            if let c = dict[jsonKey] as? Int, c > 0 {
                list.append(ReactionSummary(content: code, count: c, viewerHasReacted: false))
            }
        }
        return list
    }

    nonisolated static func parseOwnerAndRepo(from repoURL: String?, defaultOwner: String = "", defaultRepo: String = "") -> (String, String) {
        guard let repoURL, let range = repoURL.range(of: "/repos/") else {
            return (defaultOwner, defaultRepo)
        }
        let tail = repoURL[range.upperBound...]
        let parts = tail.split(separator: "/")
        guard parts.count >= 2 else { return (defaultOwner, defaultRepo) }
        return (String(parts[0]), String(parts[1]))
    }

    nonisolated static func parseRESTIssue(_ d: [String: Any], defaultOwner: String = "", defaultRepo: String = "") -> GitHubIssueSummary? {
        if d["pull_request"] != nil && defaultOwner.isEmpty { return nil }
        guard let number = d["number"] as? Int,
              let title = d["title"] as? String else { return nil }
        let (owner, repo) = parseOwnerAndRepo(from: d["repository_url"] as? String, defaultOwner: defaultOwner, defaultRepo: defaultRepo)
        let user = d["user"] as? [String: Any]
        return GitHubIssueSummary(
            nodeID: d["node_id"] as? String,
            repoOwner: owner,
            repoName: repo,
            repoOwnerAvatarURL: URL(string: "https://github.com/\(owner).png?size=96"),
            number: number,
            title: title,
            state: ((d["state"] as? String) ?? "open").uppercased(),
            stateReason: d["state_reason"] as? String,
            authorLogin: (user?["login"] as? String) ?? "ghost",
            authorAvatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (d["author_association"] as? String) ?? "NONE",
            bodyMarkdown: (d["body"] as? String) ?? "",
            labels: parseLabels(d["labels"]),
            commentCount: (d["comments"] as? Int) ?? 0,
            createdAt: RelativeTimeFormatter.parseISO8601(d["created_at"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String),
            reactions: parseReactions(d["reactions"])
        )
    }

    nonisolated static func parseSearchPRItem(_ d: [String: Any]) -> GitHubPullRequestSummary? {
        guard let number = d["number"] as? Int,
              let title = d["title"] as? String else { return nil }
        let (owner, repo) = parseOwnerAndRepo(from: d["repository_url"] as? String)
        let user = d["user"] as? [String: Any]
        let prMeta = d["pull_request"] as? [String: Any]
        let mergedAt = prMeta?["merged_at"] as? String
        let rawState = ((d["state"] as? String) ?? "open").uppercased()
        let finalState = mergedAt != nil ? "MERGED" : rawState

        return GitHubPullRequestSummary(
            nodeID: d["node_id"] as? String,
            repoOwner: owner,
            repoName: repo,
            repoOwnerAvatarURL: URL(string: "https://github.com/\(owner).png?size=96"),
            number: number,
            title: title,
            state: finalState,
            isDraft: (d["draft"] as? Bool) ?? false,
            authorLogin: (user?["login"] as? String) ?? "ghost",
            authorAvatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (d["author_association"] as? String) ?? "NONE",
            bodyMarkdown: (d["body"] as? String) ?? "",
            baseRefName: "main",
            headRefName: "head",
            headOwnerLogin: user?["login"] as? String,
            labels: parseLabels(d["labels"]),
            commentCount: (d["comments"] as? Int) ?? 0,
            changedFiles: 0,
            additions: 0,
            deletions: 0,
            commitsCount: 1,
            checksState: .passing,
            reviewDecision: nil,
            mergeableState: nil,
            viewerCanMerge: false,
            createdAt: RelativeTimeFormatter.parseISO8601(d["created_at"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String),
            reactions: parseReactions(d["reactions"])
        )
    }

    nonisolated static func parseFullRESTPullRequest(
        _ d: [String: Any],
        ownerFallback: String,
        repoFallback: String,
        checksState: ChecksStatusRowPill.State?
    ) -> GitHubPullRequestSummary {
        let user = d["user"] as? [String: Any]
        let base = d["base"] as? [String: Any]
        let head = d["head"] as? [String: Any]
        let baseRepo = base?["repo"] as? [String: Any]
        let owner = ((baseRepo?["owner"] as? [String: Any])?["login"] as? String) ?? ownerFallback
        let repo = (baseRepo?["name"] as? String) ?? repoFallback
        let isMerged = (d["merged"] as? Bool) ?? false
        let rawState = ((d["state"] as? String) ?? "open").uppercased()
        let mergeableState = (d["mergeable_state"] as? String)?.uppercased()

        return GitHubPullRequestSummary(
            nodeID: d["node_id"] as? String,
            repoOwner: owner,
            repoName: repo,
            repoOwnerAvatarURL: URL(string: "https://github.com/\(owner).png?size=96"),
            number: (d["number"] as? Int) ?? 0,
            title: (d["title"] as? String) ?? "",
            state: isMerged ? "MERGED" : rawState,
            isDraft: (d["draft"] as? Bool) ?? false,
            authorLogin: (user?["login"] as? String) ?? "ghost",
            authorAvatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (d["author_association"] as? String) ?? "NONE",
            bodyMarkdown: (d["body"] as? String) ?? "",
            baseRefName: (base?["label"] as? String) ?? (base?["ref"] as? String) ?? "main",
            headRefName: (head?["label"] as? String) ?? (head?["ref"] as? String) ?? "branch",
            headOwnerLogin: ((head?["user"] as? [String: Any])?["login"] as? String),
            labels: parseLabels(d["labels"]),
            commentCount: ((d["comments"] as? Int) ?? 0) + ((d["review_comments"] as? Int) ?? 0),
            changedFiles: (d["changed_files"] as? Int) ?? 0,
            additions: (d["additions"] as? Int) ?? 0,
            deletions: (d["deletions"] as? Int) ?? 0,
            commitsCount: (d["commits"] as? Int) ?? 1,
            checksState: checksState,
            reviewDecision: nil,
            mergeableState: mergeableState,
            viewerCanMerge: (d["mergeable"] as? Bool) == true && mergeableState == "CLEAN",
            createdAt: RelativeTimeFormatter.parseISO8601(d["created_at"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String),
            reactions: parseReactions(d["reactions"])
        )
    }

    nonisolated static func parseCheckRun(_ d: [String: Any]) -> GitHubCheckRun? {
        guard let name = d["name"] as? String else { return nil }
        let start = RelativeTimeFormatter.parseISO8601(d["started_at"] as? String)
        let end = RelativeTimeFormatter.parseISO8601(d["completed_at"] as? String)
        let dur = (start != nil && end != nil) ? max(0, Int(end!.timeIntervalSince(start!))) : nil
        return GitHubCheckRun(
            id: "\(d["id"] ?? UUID().uuidString)",
            name: name,
            workflowName: ((d["app"] as? [String: Any])?["name"] as? String),
            status: (d["status"] as? String) ?? "completed",
            conclusion: d["conclusion"] as? String,
            detailsURL: (d["html_url"] as? String).flatMap(URL.init(string:)),
            durationSeconds: dur
        )
    }

    nonisolated static func parseTimelineEvents(from data: Data?) -> [TimelineItem] {
        guard let data,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var items: [TimelineItem] = []

        for (index, ev) in arr.enumerated() {
            let eventType = (ev["event"] as? String) ?? ""
            let actorLogin = ((ev["actor"] as? [String: Any])?["login"] as? String)
                ?? ((ev["user"] as? [String: Any])?["login"] as? String)
                ?? "github-actions"
            let createdAt = RelativeTimeFormatter.parseISO8601(ev["created_at"] as? String ?? ev["submitted_at"] as? String)
            let uid = "\(ev["id"] ?? ev["node_id"] ?? "ev-\(index)")"

            switch eventType {
            case "commented":
                let user = ev["user"] as? [String: Any]
                items.append(
                    TimelineItem(
                        id: uid,
                        payload: .comment(
                            id: uid,
                            author: (user?["login"] as? String) ?? actorLogin,
                            avatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
                            association: (ev["author_association"] as? String) ?? "NONE",
                            body: (ev["body"] as? String) ?? "",
                            createdAt: createdAt,
                            reactions: parseReactions(ev["reactions"])
                        )
                    )
                )
            case "renamed":
                if let rename = ev["rename"] as? [String: Any],
                   let from = rename["from"] as? String,
                   let to = rename["to"] as? String {
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .renamedTitle(actor: actorLogin, previousTitle: from, currentTitle: to, createdAt: createdAt)
                        )
                    )
                }
            case "head_ref_force_pushed":
                let before = String(((ev["commit_id"] as? String) ?? "head").prefix(7))
                items.append(
                    TimelineItem(
                        id: uid,
                        payload: .forcePushed(actor: actorLogin, branchName: "head", beforeSHA: "previous", afterSHA: before, createdAt: createdAt)
                    )
                )
            case "committed":
                let sha = String(((ev["sha"] as? String) ?? "").prefix(7))
                let msg = ((ev["message"] as? String) ?? "").components(separatedBy: "\n").first ?? "Commit"
                items.append(
                    TimelineItem(
                        id: uid,
                        payload: .commit(sha: sha, message: msg, authorAvatarURL: nil, passedChecks: true, createdAt: createdAt)
                    )
                )
            case "labeled":
                if let lbl = ev["label"] as? [String: Any], let name = lbl["name"] as? String {
                    let color = (lbl["color"] as? String) ?? "2f81f7"
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .labeled(actor: actorLogin, label: GitHubLabel(nodeID: nil, name: name, colorHex: color), createdAt: createdAt)
                        )
                    )
                }
            case "cross-referenced":
                if let srcIssue = ((ev["source"] as? [String: Any])?["issue"] as? [String: Any]),
                   let num = srcIssue["number"] as? Int,
                   let title = srcIssue["title"] as? String {
                    let (o, r) = parseOwnerAndRepo(from: srcIssue["repository_url"] as? String)
                    let isPR = srcIssue["pull_request"] != nil
                    let isOpen = ((srcIssue["state"] as? String) ?? "open").lowercased() == "open"
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .crossReferenced(
                                actor: actorLogin,
                                sourceRepo: o.isEmpty ? "" : "\(o)/\(r)",
                                sourceNumber: num,
                                sourceTitle: title,
                                isPR: isPR,
                                isOpen: isOpen,
                                createdAt: createdAt
                            )
                        )
                    )
                }
            case "reviewed":
                let user = ev["user"] as? [String: Any]
                let state = ((ev["state"] as? String) ?? "COMMENTED").uppercased()
                let body = (ev["body"] as? String) ?? ""
                items.append(
                    TimelineItem(
                        id: uid,
                        payload: .review(
                            author: (user?["login"] as? String) ?? actorLogin,
                            avatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
                            state: state,
                            body: body,
                            createdAt: createdAt
                        )
                    )
                )
            case "closed", "reopened", "merged":
                items.append(
                    TimelineItem(id: uid, payload: .stateChange(actor: actorLogin, action: eventType, createdAt: createdAt))
                )
            default:
                break
            }
        }
        return items
    }

    nonisolated static func parseDiffFiles(from data: Data?) -> [DiffFileItem] {
        guard let data,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { f in
            guard let filename = f["filename"] as? String else { return nil }
            let patch = (f["patch"] as? String) ?? ""
            return DiffFileItem(
                filename: filename,
                status: (f["status"] as? String) ?? "modified",
                additions: (f["additions"] as? Int) ?? 0,
                deletions: (f["deletions"] as? Int) ?? 0,
                patchLines: parseUnifiedPatch(patch, fileKey: filename)
            )
        }
    }

    nonisolated static func parseUnifiedPatch(_ patch: String, fileKey: String) -> [DiffLineItem] {
        guard !patch.isEmpty else { return [] }
        var lines: [DiffLineItem] = []
        var oldNum = 0
        var newNum = 0

        for (idx, rawLine) in patch.components(separatedBy: "\n").enumerated() {
            let lineID = "\(fileKey)-\(idx)"
            if rawLine.hasPrefix("@@") {
                if let regex = try? NSRegularExpression(pattern: #"@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@"#),
                   let match = regex.firstMatch(in: rawLine, range: NSRange(rawLine.startIndex..., in: rawLine)),
                   match.numberOfRanges >= 3,
                   let r1 = Range(match.range(at: 1), in: rawLine),
                   let r2 = Range(match.range(at: 2), in: rawLine) {
                    oldNum = Int(rawLine[r1]) ?? 1
                    newNum = Int(rawLine[r2]) ?? 1
                }
                lines.append(DiffLineItem(id: lineID, kind: .hunkHeader, oldLineNumber: nil, newLineNumber: nil, content: rawLine))
            } else if rawLine.hasPrefix("+") {
                lines.append(DiffLineItem(id: lineID, kind: .addition, oldLineNumber: nil, newLineNumber: newNum, content: String(rawLine.dropFirst())))
                newNum += 1
            } else if rawLine.hasPrefix("-") {
                lines.append(DiffLineItem(id: lineID, kind: .deletion, oldLineNumber: oldNum, newLineNumber: nil, content: String(rawLine.dropFirst())))
                oldNum += 1
            } else {
                let text = rawLine.hasPrefix(" ") ? String(rawLine.dropFirst()) : rawLine
                lines.append(DiffLineItem(id: lineID, kind: .context, oldLineNumber: oldNum, newLineNumber: newNum, content: text))
                oldNum += 1
                newNum += 1
            }
        }
        return lines
    }

    nonisolated static func parseGraphQLDiscussion(_ n: [String: Any]) -> GitHubDiscussion? {
        guard let id = n["id"] as? String,
              let number = n["number"] as? Int,
              let title = n["title"] as? String,
              let repo = n["repository"] as? [String: Any],
              let repoName = repo["name"] as? String,
              let ownerLogin = (repo["owner"] as? [String: Any])?["login"] as? String else { return nil }
        let cat = n["category"] as? [String: Any]
        let author = n["author"] as? [String: Any]
        return GitHubDiscussion(
            id: id,
            repoOwner: ownerLogin,
            repoName: repoName,
            number: number,
            title: title,
            bodyMarkdown: (n["body"] as? String) ?? "",
            categoryName: (cat?["name"] as? String) ?? "General",
            categoryEmoji: Self.cleanEmoji(cat?["emoji"] as? String),
            authorLogin: (author?["login"] as? String) ?? "ghost",
            authorAvatarURL: (author?["avatarUrl"] as? String).flatMap(URL.init(string:)),
            upvoteCount: (n["upvoteCount"] as? Int) ?? 0,
            viewerHasUpvoted: (n["viewerHasUpvoted"] as? Bool) ?? false,
            commentsCount: ((n["comments"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            isAnswered: n["answer"] is [String: Any],
            createdAt: RelativeTimeFormatter.parseISO8601(n["createdAt"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(n["updatedAt"] as? String)
        )
    }

    nonisolated static func parseRESTDiscussion(_ d: [String: Any], owner: String, repo: String) -> GitHubDiscussion? {
        guard let number = d["number"] as? Int,
              let title = d["title"] as? String else { return nil }
        let cat = d["category"] as? [String: Any]
        let user = d["user"] as? [String: Any]
        return GitHubDiscussion(
            id: (d["node_id"] as? String) ?? "\(owner)/\(repo)#d\(number)",
            repoOwner: owner,
            repoName: repo,
            number: number,
            title: title,
            bodyMarkdown: (d["body"] as? String) ?? "",
            categoryName: (cat?["name"] as? String) ?? "General",
            categoryEmoji: Self.cleanEmoji(cat?["emoji"] as? String),
            authorLogin: (user?["login"] as? String) ?? "ghost",
            authorAvatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
            upvoteCount: ((d["reactions"] as? [String: Any])?["+1"] as? Int) ?? 1,
            viewerHasUpvoted: false,
            commentsCount: (d["comments"] as? Int) ?? 0,
            isAnswered: d["answer_html_url"] != nil,
            createdAt: RelativeTimeFormatter.parseISO8601(d["created_at"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String)
        )
    }

    nonisolated private static func cleanEmoji(_ raw: String?) -> String {
        switch raw {
        case ":speech_balloon:": "💬"
        case ":bulb:": "💡"
        case ":pray:": "🙏"
        case ":mega:": "📣"
        case ":sparkles:": "✨"
        case .some(let v) where !v.hasPrefix(":"): v
        default: "💬"
        }
    }
}
