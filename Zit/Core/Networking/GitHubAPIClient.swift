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
        let (data, _) = try await performRESTWithHeaders(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            accept: accept,
            bypassCache: bypassCache
        )
        return data
    }

    func performRESTWithHeaders(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        accept: String = "application/vnd.github+json",
        bypassCache: Bool = false
    ) async throws -> (Data, HTTPURLResponse?) {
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
        if bypassCache {
            request.cachePolicy = .reloadIgnoringLocalCacheData
        }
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
            return (data, nil)
        }

        updateRateLimit(from: http)

        if http.statusCode == 304, let cachedData = cachedEntry?.data {
            return (cachedData, http)
        }

        if http.statusCode == 403 || http.statusCode == 429 {
            if latestRateLimit.remaining == 0 {
                if let cachedData = cachedEntry?.data {
                    return (cachedData, http)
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

        return (data, http)
    }

    func performGraphQL(query: String, variables: [String: Any] = [:]) async throws -> [String: Any] {
        guard let token = authToken, !token.isEmpty else {
            throw GitHubNetworkError.authenticationRequired("execute GraphQL queries")
        }

        let endpoint = URL(string: "\(baseAPIURLString)/graphql")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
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
           let firstMsg = errors.first?["message"] as? String {
            let dataDict = root["data"] as? [String: Any]
            if dataDict == nil || dataDict?.values.allSatisfy({ $0 is NSNull }) == true {
                throw GitHubNetworkError.graphQLError(firstMsg)
            }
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

    private static func parseLastPageCount(from linkHeader: String?) -> Int? {
        guard let linkHeader,
              let regex = try? NSRegularExpression(pattern: #"[?&]page=(\d+)>;\s*rel="last""#),
              let m = regex.firstMatch(in: linkHeader, range: NSRange(location: 0, length: (linkHeader as NSString).length)),
              m.numberOfRanges > 1 else {
            return nil
        }
        return Int((linkHeader as NSString).substring(with: m.range(at: 1)))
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

    func fetchUserProfile(login: String, bypassCache: Bool = false) async throws -> GitHubUserProfile {
        async let liveAchievements = achievementsService.fetchAchievements(for: login)
        async let readmeRawTask = fetchProfileReadme(login: login, bypassCache: bypassCache)
        async let readmeHTMLTask = fetchRepoReadmeRendered(owner: login, name: login, bypassCache: bypassCache)
        async let tzOffsetTask = achievementsService.fetchUserTimezoneOffset(for: login, bypassCache: bypassCache)

        if authToken != nil {
            if let gqlProfile = try? await fetchUserProfileViaGraphQL(login: login) {
                var enriched = gqlProfile
                enriched.achievements = await liveAchievements
                enriched.profileReadmeMarkdown = await readmeRawTask
                enriched.profileReadmeHTML = await readmeHTMLTask
                enriched.utcOffsetHours = await tzOffsetTask
                return enriched
            }
        }

        async let userRESTData = performREST(path: "/users/\(login)", bypassCache: bypassCache)
        async let starredResp = try? performRESTWithHeaders(path: "/users/\(login)/starred", queryItems: [URLQueryItem(name: "per_page", value: "1")], bypassCache: bypassCache)
        async let orgsData = try? performREST(path: "/users/\(login)/orgs", bypassCache: bypassCache)
        async let supplemental = achievementsService.fetchPublicProfileSupplemental(for: login)
        async let socialData = try? performREST(path: "/users/\(login)/social_accounts", bypassCache: bypassCache)

        let uData = try await userRESTData
        guard let dict = try JSONSerialization.jsonObject(with: uData) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid /users/\(login) payload")
        }

        let supp = await supplemental
        let orgsCount = ((try? JSONSerialization.jsonObject(with: await orgsData ?? Data())) as? [[String: Any]])?.count ?? 0
        let starredCount: Int
        if let (sData, sHTTP) = await starredResp {
            if let last = Self.parseLastPageCount(from: sHTTP?.value(forHTTPHeaderField: "Link")) {
                starredCount = last
            } else {
                starredCount = ((try? JSONSerialization.jsonObject(with: sData)) as? [[String: Any]])?.count ?? 0
            }
        } else {
            starredCount = 0
        }

        let socialsRaw = ((try? JSONSerialization.jsonObject(with: await socialData ?? Data())) as? [[String: Any]]) ?? []
        let socials: [GitHubSocialAccount] = socialsRaw.compactMap { item in
            guard let provider = item["provider"] as? String, let url = item["url"] as? String else { return nil }
            let display = URL(string: url)?.lastPathComponent ?? url
            return GitHubSocialAccount(provider: provider, displayName: display, url: url)
        }

        var pinnedRepos: [GitHubRepository] = []
        for fullName in supp.pinnedFullNames.prefix(6) {
            let parts = fullName.split(separator: "/")
            if parts.count == 2, let repo = try? await fetchRepository(owner: String(parts[0]), name: String(parts[1]), bypassCache: bypassCache) {
                pinnedRepos.append(repo)
            }
        }
        if pinnedRepos.isEmpty {
            let top = (try? await fetchUserRepositories(login: login, perPage: 6, bypassCache: bypassCache)) ?? []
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
            name: Self.nonEmpty(dict["name"] as? String),
            pronouns: supp.pronouns,
            avatarURL: (dict["avatar_url"] as? String).flatMap(URL.init(string:)),
            bio: Self.nonEmpty(dict["bio"] as? String),
            company: Self.nonEmpty(dict["company"] as? String),
            location: Self.nonEmpty(dict["location"] as? String),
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
            totalContributionsCount: supp.totalContributions,
            socialAccounts: socials,
            profileReadmeMarkdown: await readmeRawTask,
            profileReadmeHTML: await readmeHTMLTask,
            utcOffsetHours: supp.utcOffsetHours,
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
            let candidate = GitHubUserStatus(
                emoji: Self.nonEmpty(st["emoji"] as? String),
                message: Self.nonEmpty(st["message"] as? String),
                indicatesLimitedAvailability: (st["indicatesLimitedAvailability"] as? Bool) ?? false,
                emojiHTML: Self.nonEmpty(st["emojiHTML"] as? String)
            )
            if candidate.hasContent {
                statusModel = candidate
            }
        }

        let pinnedNodes = (((u["pinnedItems"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? [])
        let pinnedRepos = pinnedNodes.compactMap(Self.parseGraphQLRepo)

        let socialNodes = (((u["socialAccounts"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? [])
        let socials = socialNodes.compactMap { s -> GitHubSocialAccount? in
            guard let provider = s["provider"] as? String, let url = s["url"] as? String else { return nil }
            let disp = (s["displayName"] as? String) ?? url
            return GitHubSocialAccount(provider: provider, displayName: disp, url: url)
        }

        let cal = ((u["contributionsCollection"] as? [String: Any])?["contributionCalendar"] as? [String: Any])
        let totalContribs = (cal?["totalContributions"] as? Int) ?? 0
        let rawWeeks = (cal?["weeks"] as? [[String: Any]]) ?? []
        // Full 52–53 weeks (NO truncation!)
        let weeks: [ContributionWeek] = rawWeeks.enumerated().map { index, w in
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
            totalContributionsCount: totalContribs,
            socialAccounts: socials,
            profileReadmeMarkdown: nil,
            profileReadmeHTML: nil,
            utcOffsetHours: nil,
            viewerIsFollowing: (u["viewerIsFollowing"] as? Bool) ?? false,
            isViewer: (u["isViewer"] as? Bool) ?? false
        )
    }

    func fetchProfileReadme(login: String, bypassCache: Bool = false) async -> String? {
        guard let data = try? await performREST(
            path: "/repos/\(login)/\(login)/readme",
            accept: "application/vnd.github.raw+json",
            bypassCache: bypassCache
        ) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Repositories, Overview, File Tree, Code, Commits, Releases & Actions

    func fetchUserRepositories(login: String, typeFilter: String = "owner", perPage: Int = 40, bypassCache: Bool = false) async throws -> [GitHubRepository] {
        let path = (authToken != nil && typeFilter == "affiliated") ? "/user/repos" : "/users/\(login)/repos"
        var q: [URLQueryItem] = [
            URLQueryItem(name: "sort", value: "pushed"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
        ]
        if path.hasPrefix("/users/") {
            q.append(URLQueryItem(name: "type", value: typeFilter == "all" ? "all" : typeFilter))
        }
        let data = try await performREST(path: path, queryItems: q, bypassCache: bypassCache)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap(Self.parseRESTRepo)
    }

    func fetchStarredRepositories(login: String, perPage: Int = 40, bypassCache: Bool = false) async throws -> [GitHubRepository] {
        let data = try await performREST(
            path: "/users/\(login)/starred",
            queryItems: [
                URLQueryItem(name: "sort", value: "created"),
                URLQueryItem(name: "direction", value: "desc"),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ],
            bypassCache: bypassCache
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

    func fetchRepository(owner: String, name: String, bypassCache: Bool = false) async throws -> GitHubRepository {
        async let contribCountTask = fetchRepoContributorsCount(owner: owner, name: name, bypassCache: bypassCache)

        if authToken != nil,
           let gqlData = try? await performGraphQL(query: GitHubGraphQLCatalog.repositoryOverviewQuery, variables: ["owner": owner, "name": name]),
           let r = gqlData["repository"] as? [String: Any],
           var parsed = Self.parseGraphQLRepo(r) {
            parsed.contributorsCount = await contribCountTask
            return parsed
        }

        let data = try await performREST(path: "/repos/\(owner)/\(name)", bypassCache: bypassCache)
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var repo = Self.parseRESTRepo(dict) else {
            throw GitHubNetworkError.decodingFailed("Invalid repository payload")
        }

        let defaultBranch = repo.defaultBranch
        async let releasesTask = try? fetchRepoReleases(owner: owner, name: name, perPage: 15, bypassCache: bypassCache)
        async let commitsRespTask = try? performRESTWithHeaders(
            path: "/repos/\(owner)/\(name)/commits",
            queryItems: [URLQueryItem(name: "sha", value: defaultBranch), URLQueryItem(name: "per_page", value: "1")],
            bypassCache: bypassCache
        )

        if authToken != nil {
            let starred = (try? await performREST(path: "/user/starred/\(owner)/\(name)", bypassCache: true)) != nil
            repo.viewerHasStarred = starred
        }
        if let rels = await releasesTask {
            repo.releasesCount = rels.count
            repo.latestRelease = rels.first
        }
        if let (cData, cHTTP) = await commitsRespTask {
            if let last = Self.parseLastPageCount(from: cHTTP?.value(forHTTPHeaderField: "Link")) {
                repo.commitsCount = last
            } else if let arr = (try? JSONSerialization.jsonObject(with: cData)) as? [[String: Any]] {
                repo.commitsCount = arr.count
            }
        }
        repo.contributorsCount = await contribCountTask
        return repo
    }

    private func fetchRepoContributorsCount(owner: String, name: String, bypassCache: Bool) async -> Int? {
        guard let (data, http) = try? await performRESTWithHeaders(
            path: "/repos/\(owner)/\(name)/contributors",
            queryItems: [URLQueryItem(name: "per_page", value: "1"), URLQueryItem(name: "anon", value: "true")],
            bypassCache: bypassCache
        ) else { return nil }
        if let last = Self.parseLastPageCount(from: http?.value(forHTTPHeaderField: "Link")) {
            return last
        }
        if let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
            return arr.count
        }
        return nil
    }

    func fetchRepoReadme(owner: String, name: String, branch: String? = nil, bypassCache: Bool = false) async -> String? {
        var q: [URLQueryItem] = []
        if let branch, !branch.isEmpty { q.append(URLQueryItem(name: "ref", value: branch)) }
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/readme",
            queryItems: q,
            accept: "application/vnd.github.raw+json",
            bypassCache: bypassCache
        ) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func fetchRepoReadmeRendered(owner: String, name: String, path: String? = nil, branch: String? = nil, bypassCache: Bool = false) async -> String? {
        var q: [URLQueryItem] = []
        if let branch, !branch.isEmpty { q.append(URLQueryItem(name: "ref", value: branch)) }
        let endpoint: String
        if let path, !path.isEmpty {
            let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            endpoint = "/repos/\(owner)/\(name)/contents/\(clean)"
        } else {
            endpoint = "/repos/\(owner)/\(name)/readme"
        }
        guard let data = try? await performREST(
            path: endpoint,
            queryItems: q,
            accept: "application/vnd.github.html+json",
            bypassCache: bypassCache
        ) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func fetchRepoBranches(owner: String, name: String, bypassCache: Bool = false) async -> [String] {
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/branches",
            queryItems: [URLQueryItem(name: "per_page", value: "60")],
            bypassCache: bypassCache
        ),
        let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { $0["name"] as? String }
    }

    func fetchRepoCommits(owner: String, name: String, branch: String, perPage: Int = 35, bypassCache: Bool = false) async throws -> [RepositoryCommitSummary] {
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/commits",
            queryItems: [
                URLQueryItem(name: "sha", value: branch),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ],
            bypassCache: bypassCache
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var summaries: [RepositoryCommitSummary] = arr.compactMap(Self.parseRESTCommitSummary)

        // Hydrate CI check status on top 12 commits in parallel for the green ✓ / red ✕ indicators (`photo_8`)
        let headSlice = Array(summaries.prefix(12))
        await withTaskGroup(of: (String, String?).self) { group in
            for item in headSlice {
                group.addTask {
                    let state = await self.fetchCommitCheckRollupState(owner: owner, name: name, sha: item.sha)
                    return (item.sha, state)
                }
            }
            for await (sha, state) in group {
                if let idx = summaries.firstIndex(where: { $0.sha == sha }) {
                    summaries[idx].checkState = state
                }
            }
        }
        return summaries
    }

    private func fetchCommitCheckRollupState(owner: String, name: String, sha: String) async -> String? {
        if let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/commits/\(sha)/check-runs",
            queryItems: [URLQueryItem(name: "per_page", value: "20")]
        ),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let runs = root["check_runs"] as? [[String: Any]], !runs.isEmpty {
            if runs.contains(where: { ["failure", "cancelled", "timed_out", "action_required"].contains((($0["conclusion"] as? String) ?? "").lowercased()) }) {
                return "FAILURE"
            }
            if runs.contains(where: { (($0["status"] as? String) ?? "").lowercased() != "completed" }) {
                return "PENDING"
            }
            return "SUCCESS"
        }
        return nil
    }

    func fetchCommitDetail(owner: String, name: String, sha: String, bypassCache: Bool = false) async throws -> RepositoryCommitDetail {
        let data = try await performREST(path: "/repos/\(owner)/\(name)/commits/\(sha)", bypassCache: bypassCache)
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let summary = Self.parseRESTCommitSummary(dict) else {
            throw GitHubNetworkError.decodingFailed("Could not decode commit \(sha)")
        }
        let parents = ((dict["parents"] as? [[String: Any]]) ?? []).compactMap { $0["sha"] as? String }
        let stats = dict["stats"] as? [String: Any]
        let additions = (stats?["additions"] as? Int) ?? 0
        let deletions = (stats?["deletions"] as? Int) ?? 0
        let filesRaw = dict["files"] as? [[String: Any]] ?? []
        let filesData = try? JSONSerialization.data(withJSONObject: filesRaw)
        let files = Self.parseDiffFiles(from: filesData)
        return RepositoryCommitDetail(
            summary: summary,
            parentSHAs: parents,
            changedFilesCount: files.count,
            additions: additions,
            deletions: deletions,
            files: files
        )
    }

    func fetchRepoReleases(owner: String, name: String, perPage: Int = 30, bypassCache: Bool = false) async throws -> [RepositoryRelease] {
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/releases",
            queryItems: [URLQueryItem(name: "per_page", value: "\(perPage)")],
            accept: "application/vnd.github.full+json",
            bypassCache: bypassCache
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.enumerated().compactMap { idx, r in
            Self.parseRESTRelease(r, defaultIsLatest: idx == 0)
        }
    }

    func fetchRepoWorkflowRuns(owner: String, name: String, bypassCache: Bool = false) async throws -> [RepositoryWorkflowRun] {
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/actions/runs",
            queryItems: [URLQueryItem(name: "per_page", value: "30")],
            bypassCache: bypassCache
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["workflow_runs"] as? [[String: Any]] else { return [] }
        return arr.compactMap { r in
            guard let idVal = r["id"] else { return nil }
            let actor = r["actor"] as? [String: Any]
            return RepositoryWorkflowRun(
                id: "\(idVal)",
                name: (r["name"] as? String) ?? "Workflow",
                displayTitle: (r["display_title"] as? String) ?? (r["name"] as? String) ?? "Run",
                headBranch: (r["head_branch"] as? String) ?? "main",
                headSHA: String(((r["head_sha"] as? String) ?? "").prefix(7)),
                event: (r["event"] as? String) ?? "push",
                status: (r["status"] as? String) ?? "completed",
                conclusion: r["conclusion"] as? String,
                actorLogin: (actor?["login"] as? String) ?? "github-actions",
                actorAvatarURL: (actor?["avatar_url"] as? String).flatMap(URL.init(string:)),
                runNumber: (r["run_number"] as? Int) ?? 1,
                createdAt: RelativeTimeFormatter.parseISO8601(r["created_at"] as? String),
                htmlURL: (r["html_url"] as? String).flatMap(URL.init(string:))
            )
        }
    }

    func fetchRepoUserList(owner: String, name: String, kind: RepoUserListKind, bypassCache: Bool = false) async throws -> [GitHubUserSummary] {
        let endpoint: String = switch kind {
        case .stargazers: "/repos/\(owner)/\(name)/stargazers"
        case .watchers: "/repos/\(owner)/\(name)/subscribers"
        case .contributors: "/repos/\(owner)/\(name)/contributors"
        case .forks: "/repos/\(owner)/\(name)/forks"
        }
        let data = try await performREST(
            path: endpoint,
            queryItems: [URLQueryItem(name: "per_page", value: "40")],
            bypassCache: bypassCache
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var basic: [GitHubUserSummary] = arr.compactMap { item in
            let userDict = (kind == .forks) ? (item["owner"] as? [String: Any]) : item
            guard let login = userDict?["login"] as? String else { return nil }
            return GitHubUserSummary(
                login: login,
                name: nil,
                bio: nil,
                avatarURL: (userDict?["avatar_url"] as? String).flatMap(URL.init(string:)),
                contributionsCount: item["contributions"] as? Int
            )
        }

        // Hydrate full display name & bio for visible entries (`photo_7` Stargazers: name + login + bio!)
        let slice = Array(basic.prefix(20))
        await withTaskGroup(of: GitHubUserSummary?.self) { group in
            for u in slice {
                group.addTask {
                    await self.hydrateSingleUserSummary(u)
                }
            }
            for await hydrated in group {
                if let hydrated, let idx = basic.firstIndex(where: { $0.login == hydrated.login }) {
                    var merged = hydrated
                    merged.contributionsCount = basic[idx].contributionsCount
                    basic[idx] = merged
                }
            }
        }
        return basic
    }

    func fetchRepoForks(owner: String, name: String, bypassCache: Bool = false) async throws -> [GitHubRepository] {
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/forks",
            queryItems: [URLQueryItem(name: "sort", value: "newest"), URLQueryItem(name: "per_page", value: "40")],
            bypassCache: bypassCache
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap(Self.parseRESTRepo)
    }

    func forkRepository(owner: String, name: String) async throws -> GitHubRepository {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("fork repositories")
        }
        let data = try await performREST(path: "/repos/\(owner)/\(name)/forks", method: "POST", bypassCache: true)
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let forked = Self.parseRESTRepo(dict) else {
            throw GitHubNetworkError.decodingFailed("Could not parse forked repository")
        }
        return forked
    }

    func updateRepoSubscription(owner: String, name: String, mode: String) async throws -> String {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("manage repository notifications")
        }
        switch mode {
        case "SUBSCRIBED":
            _ = try await performREST(
                path: "/repos/\(owner)/\(name)/subscription",
                method: "PUT",
                body: ["subscribed": true, "ignored": false],
                bypassCache: true
            )
            return "SUBSCRIBED"
        case "IGNORED":
            _ = try await performREST(
                path: "/repos/\(owner)/\(name)/subscription",
                method: "PUT",
                body: ["subscribed": false, "ignored": true],
                bypassCache: true
            )
            return "IGNORED"
        default:
            _ = try await performREST(
                path: "/repos/\(owner)/\(name)/subscription",
                method: "DELETE",
                bypassCache: true
            )
            return "UNSUBSCRIBED"
        }
    }

    func fetchRepoContents(owner: String, name: String, path: String = "", ref: String? = nil, bypassCache: Bool = false) async throws -> [FileTreeItem] {
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpoint = cleanPath.isEmpty ? "/repos/\(owner)/\(name)/contents" : "/repos/\(owner)/\(name)/contents/\(cleanPath)"
        var q: [URLQueryItem] = []
        if let ref, !ref.isEmpty { q.append(URLQueryItem(name: "ref", value: ref)) }
        let data = try await performREST(path: endpoint, queryItems: q, bypassCache: bypassCache)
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

    func fetchRawFile(owner: String, name: String, path: String, ref: String? = nil, bypassCache: Bool = false) async throws -> String {
        var q: [URLQueryItem] = []
        if let ref, !ref.isEmpty { q.append(URLQueryItem(name: "ref", value: ref)) }
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        do {
            let data = try await performREST(
                path: "/repos/\(owner)/\(name)/contents/\(cleanPath)",
                queryItems: q,
                accept: "application/vnd.github.raw+json",
                bypassCache: bypassCache
            )
            return String(data: data, encoding: .utf8) ?? "<Binary or non-UTF8 file (\(data.count.formatted()) bytes)>"
        } catch {
            // Fallback to raw.githubusercontent.com for public repos (handles API rate limits & >1MB files)
            let branchRef = (ref?.isEmpty == false) ? ref! : "HEAD"
            let encodedPath = cleanPath
                .split(separator: "/")
                .compactMap { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
                .joined(separator: "/")
            if let rawURL = URL(string: "https://raw.githubusercontent.com/\(owner)/\(name)/\(branchRef)/\(encodedPath)") {
                var req = URLRequest(url: rawURL)
                if bypassCache { req.cachePolicy = .reloadIgnoringLocalCacheData }
                if let token = authToken {
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
                if let (rawData, resp) = try? await urlSession.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode) {
                    return String(data: rawData, encoding: .utf8) ?? "<Binary or non-UTF8 file (\(rawData.count.formatted()) bytes)>"
                }
            }
            throw error
        }
    }

    func fetchAwesomeLists(bypassCache: Bool = false) async throws -> [GitHubRepository] {
        let data = try await performREST(
            path: "/search/repositories",
            queryItems: [
                URLQueryItem(name: "q", value: "topic:awesome stars:>5000"),
                URLQueryItem(name: "sort", value: "stars"),
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "per_page", value: "25"),
            ],
            bypassCache: bypassCache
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

    // MARK: - Explore Activity Feed & Home Recent Activity

    func fetchExploreActivityFeed(login: String, bypassCache: Bool = false) async -> [GitHubActivityEvent] {
        var rawEvents: [[String: Any]] = []
        if !login.isEmpty,
           let data = try? await performREST(
               path: "/users/\(login)/received_events",
               queryItems: [URLQueryItem(name: "per_page", value: "35")],
               bypassCache: bypassCache
           ),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty {
            rawEvents = arr
        } else if let data = try? await performREST(
            path: "/events",
            queryItems: [URLQueryItem(name: "per_page", value: "30")],
            bypassCache: bypassCache
        ),
        let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            rawEvents = arr
        }

        var events: [GitHubActivityEvent] = []
        for ev in rawEvents {
            guard let id = ev["id"] as? String,
                  let typeStr = ev["type"] as? String,
                  let actor = ev["actor"] as? [String: Any],
                  let actorLogin = actor["login"] as? String,
                  let repoDict = ev["repo"] as? [String: Any],
                  let fullName = repoDict["name"] as? String else { continue }

            let parts = fullName.split(separator: "/")
            guard parts.count == 2 else { continue }
            let rOwner = String(parts[0])
            let rName = String(parts[1])
            let payload = ev["payload"] as? [String: Any] ?? [:]
            let createdAt = RelativeTimeFormatter.parseISO8601(ev["created_at"] as? String)
            let avatar = (actor["avatar_url"] as? String).flatMap(URL.init(string:))

            switch typeStr {
            case "WatchEvent":
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .starred,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "starred a repository",
                        detailTitle: nil,
                        detailBody: nil,
                        releaseTag: nil,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            case "ForkEvent":
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .forked,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "forked \(fullName)",
                        detailTitle: nil,
                        detailBody: nil,
                        releaseTag: nil,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            case "CreateEvent":
                let refType = (payload["ref_type"] as? String) ?? "repository"
                guard refType == "repository" else { continue }
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .createdRepo,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "created a repository",
                        detailTitle: nil,
                        detailBody: Self.nonEmpty(payload["description"] as? String),
                        releaseTag: nil,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            case "ReleaseEvent":
                let rel = payload["release"] as? [String: Any]
                let tag = (rel?["tag_name"] as? String) ?? "release"
                let relName = Self.nonEmpty(rel?["name"] as? String) ?? tag
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .publishedRelease,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "published a release in \(fullName)",
                        detailTitle: relName,
                        detailBody: Self.nonEmpty(rel?["body"] as? String),
                        releaseTag: tag,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            case "PublicEvent":
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .madePublic,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "made a repository public",
                        detailTitle: nil,
                        detailBody: nil,
                        releaseTag: nil,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            case "PullRequestEvent":
                let action = (payload["action"] as? String) ?? "opened"
                guard action == "opened" || action == "merged" || action == "closed" else { continue }
                let pr = payload["pull_request"] as? [String: Any]
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .openedPR,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "\(action) a pull request in \(fullName)",
                        detailTitle: pr?["title"] as? String,
                        detailBody: Self.nonEmpty(pr?["body"] as? String),
                        releaseTag: nil,
                        targetNumber: (pr?["number"] as? Int) ?? (payload["number"] as? Int),
                        createdAt: createdAt
                    )
                )
            case "IssuesEvent":
                let action = (payload["action"] as? String) ?? "opened"
                guard action == "opened" else { continue }
                let iss = payload["issue"] as? [String: Any]
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .openedIssue,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "opened an issue in \(fullName)",
                        detailTitle: iss?["title"] as? String,
                        detailBody: nil,
                        releaseTag: nil,
                        targetNumber: iss?["number"] as? Int,
                        createdAt: createdAt
                    )
                )
            case "PushEvent":
                let refRaw = (payload["ref"] as? String) ?? "refs/heads/main"
                let branch = refRaw.replacingOccurrences(of: "refs/heads/", with: "")
                let commits = payload["commits"] as? [[String: Any]]
                let firstMsg = (commits?.first?["message"] as? String)?
                    .components(separatedBy: "\n")
                    .first
                events.append(
                    GitHubActivityEvent(
                        id: id,
                        kind: .pushed,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "pushed to \(branch) in \(fullName)",
                        detailTitle: Self.nonEmpty(firstMsg),
                        detailBody: nil,
                        releaseTag: branch,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            default:
                continue
            }
        }

        // Hydrate repository cards for WatchEvent / CreateEvent / ForkEvent / PublicEvent
        let hydrationCap = authToken != nil ? 10 : 4
        let repoTargets = Array(
            Set(
                events
                    .filter { [.starred, .createdRepo, .forked, .madePublic].contains($0.kind) }
                    .prefix(hydrationCap)
                    .map(\.repoFullName)
            )
        )
        var repoMap: [String: GitHubRepository] = [:]
        await withTaskGroup(of: (String, GitHubRepository?).self) { group in
            for full in repoTargets {
                let p = full.split(separator: "/")
                guard p.count == 2 else { continue }
                let o = String(p[0])
                let n = String(p[1])
                group.addTask {
                    let r = try? await self.fetchRepositorySimple(owner: o, name: n)
                    return (full, r)
                }
            }
            for await (full, repo) in group {
                if let repo { repoMap[full] = repo }
            }
        }

        for idx in events.indices {
            if let r = repoMap[events[idx].repoFullName] {
                events[idx].repository = r
            }
        }
        return events
    }

    private func fetchRepositorySimple(owner: String, name: String) async throws -> GitHubRepository? {
        let data = try await performREST(path: "/repos/\(owner)/\(name)")
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return Self.parseRESTRepo(dict)
    }

    func fetchHomeRecentInteractions(login: String, bypassCache: Bool = false) async -> [RecentActivityItem] {
        guard !login.isEmpty,
              let data = try? await performREST(
                  path: "/search/issues",
                  queryItems: [
                      URLQueryItem(name: "q", value: "involves:\(login)"),
                      URLQueryItem(name: "sort", value: "updated"),
                      URLQueryItem(name: "order", value: "desc"),
                      URLQueryItem(name: "per_page", value: "12"),
                  ],
                  bypassCache: bypassCache
              ),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }

        return items.compactMap { d in
            guard let num = d["number"] as? Int,
                  let title = d["title"] as? String else { return nil }
            let (owner, repo) = Self.parseOwnerAndRepo(from: d["repository_url"] as? String)
            guard !owner.isEmpty && !repo.isEmpty else { return nil }
            let isPR = d["pull_request"] != nil
            let prMeta = d["pull_request"] as? [String: Any]
            let isMerged = prMeta?["merged_at"] is String
            let isDraft = (d["draft"] as? Bool) ?? false
            let isClosed = ((d["state"] as? String) ?? "open").lowercased() == "closed"
            let kind: RecentActivityItem.Kind = if isPR {
                isDraft ? .prDraft : (isMerged ? .prMerged : (isClosed ? .prClosed : .prOpen))
            } else {
                isClosed ? .issueClosed : .issueOpen
            }
            return RecentActivityItem(
                id: "\(owner)/\(repo)#\(num)",
                kind: kind,
                owner: owner,
                repo: repo,
                number: num,
                title: title,
                subtitle: nil,
                commentCount: (d["comments"] as? Int) ?? 0,
                updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String) ?? .now
            )
        }
    }

    // MARK: - Pull Requests & Issues

    func searchPullRequests(query: String, perPage: Int = 30, bypassCache: Bool = false) async throws -> [GitHubPullRequestSummary] {
        let data = try await performREST(
            path: "/search/issues",
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "sort", value: "updated"),
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ],
            bypassCache: bypassCache
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        return items.compactMap(Self.parseSearchPRItem)
    }

    func searchIssues(query: String, perPage: Int = 30, bypassCache: Bool = false) async throws -> [GitHubIssueSummary] {
        let data = try await performREST(
            path: "/search/issues",
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "sort", value: "updated"),
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "per_page", value: "\(perPage)"),
            ],
            bypassCache: bypassCache
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { Self.parseRESTIssue($0) }
    }

    func fetchPullRequestDetail(owner: String, name: String, number: Int, bypassCache: Bool = false) async throws -> (
        pr: GitHubPullRequestSummary,
        checks: [GitHubCheckRun],
        timeline: [TimelineItem],
        files: [DiffFileItem]
    ) {
        async let prDataTask = performREST(path: "/repos/\(owner)/\(name)/pulls/\(number)", bypassCache: bypassCache)
        async let timelineDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/timeline",
            queryItems: [URLQueryItem(name: "per_page", value: "60")],
            accept: "application/vnd.github.mockingbird-preview+json, application/vnd.github+json",
            bypassCache: bypassCache
        )
        async let filesDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/pulls/\(number)/files",
            queryItems: [URLQueryItem(name: "per_page", value: "50")],
            bypassCache: bypassCache
        )

        let prData = try await prDataTask
        guard let dict = try JSONSerialization.jsonObject(with: prData) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid PR detail")
        }

        let headSHA = ((dict["head"] as? [String: Any])?["sha"] as? String) ?? ""
        var checkRuns: [GitHubCheckRun] = []
        if !headSHA.isEmpty,
           let checksData = try? await performREST(path: "/repos/\(owner)/\(name)/commits/\(headSHA)/check-runs", bypassCache: bypassCache),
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

    func fetchIssueDetail(owner: String, name: String, number: Int, bypassCache: Bool = false) async throws -> (
        issue: GitHubIssueSummary,
        timeline: [TimelineItem]
    ) {
        async let issueDataTask = performREST(path: "/repos/\(owner)/\(name)/issues/\(number)", bypassCache: bypassCache)
        async let timelineDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/timeline",
            queryItems: [URLQueryItem(name: "per_page", value: "60")],
            accept: "application/vnd.github.mockingbird-preview+json, application/vnd.github+json",
            bypassCache: bypassCache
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

    // MARK: - Discussions

    func fetchDiscussions(login: String, repoScope: String? = nil, unansweredOnly: Bool = false, bypassCache: Bool = false) async throws -> [GitHubDiscussion] {
        if let repoScope, !repoScope.isEmpty {
            let parts = repoScope.split(separator: "/")
            if parts.count == 2 {
                let owner = String(parts[0])
                let repo = String(parts[1])
                if let dData = try? await performREST(
                    path: "/repos/\(owner)/\(repo)/discussions",
                    queryItems: [URLQueryItem(name: "per_page", value: "30")],
                    bypassCache: bypassCache
                ),
                let arr = try? JSONSerialization.jsonObject(with: dData) as? [[String: Any]] {
                    var parsed = arr.compactMap { Self.parseRESTDiscussion($0, owner: owner, repo: repo) }
                    if unansweredOnly { parsed = parsed.filter { !$0.isAnswered } }
                    return parsed
                }
            }
        }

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

        let repos = (try? await fetchUserRepositories(login: login, perPage: 12, bypassCache: bypassCache)) ?? []
        var collected: [GitHubDiscussion] = []
        for repo in repos.prefix(8) {
            if let dData = try? await performREST(
                path: "/repos/\(repo.ownerLogin)/\(repo.name)/discussions",
                queryItems: [URLQueryItem(name: "per_page", value: "15")],
                bypassCache: bypassCache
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

    func fetchDiscussionComments(owner: String, name: String, number: Int, bypassCache: Bool = false) async -> [GitHubDiscussionComment] {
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

        guard let data = try? await performREST(path: "/repos/\(owner)/\(name)/discussions/\(number)/comments", bypassCache: bypassCache),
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

    // MARK: - Inbox Notifications (with Native Subject State Hydration)

    func fetchNotifications(all: Bool = true, participating: Bool = false) async throws -> [GitHubNotificationThread] {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("access your GitHub Inbox notifications")
        }
        let data = try await performREST(
            path: "/notifications",
            queryItems: [
                URLQueryItem(name: "all", value: all ? "true" : "false"),
                URLQueryItem(name: "participating", value: participating ? "true" : "false"),
                URLQueryItem(name: "per_page", value: "50"),
            ],
            bypassCache: true
        )
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var threads: [GitHubNotificationThread] = arr.compactMap { item in
            guard let id = item["id"] as? String,
                  let repo = item["repository"] as? [String: Any],
                  let subj = item["subject"] as? [String: Any] else { return nil }
            let ownerDict = repo["owner"] as? [String: Any]
            let owner = (ownerDict?["login"] as? String) ?? ""
            let ownerAvatar = (ownerDict?["avatar_url"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://github.com/\(owner).png?size=96")
            let rName = (repo["name"] as? String) ?? ""
            let subjURL = subj["url"] as? String
            let num = Int((subjURL ?? "").split(separator: "/").last ?? "")
            let title = (subj["title"] as? String) ?? "Notification"
            let subjType = (subj["type"] as? String) ?? "Issue"

            let initialVisual: GitHubNotificationThread.SubjectVisualState = switch subjType {
            case "CheckSuite":
                GitHubNotificationThread.inferCheckSuiteState(from: title)
            case "Discussion":
                .discussion
            case "Release":
                .release
            case "Commit":
                .commit
            case "RepositoryVulnerabilityAlert", "RepositoryDependabotAlertsThread":
                .securityAlert
            case "RepositoryInvitation":
                .invitation
            default:
                .open
            }

            return GitHubNotificationThread(
                id: id,
                repoOwner: owner,
                repoName: rName,
                repoOwnerAvatarURL: ownerAvatar,
                subjectTitle: title,
                subjectType: subjType,
                subjectURL: subjURL,
                subjectNumber: num,
                reason: (item["reason"] as? String) ?? "subscribed",
                isUnread: (item["unread"] as? Bool) ?? false,
                isSaved: false,
                isDone: false,
                visualState: initialVisual,
                updatedAt: RelativeTimeFormatter.parseISO8601(item["updated_at"] as? String)
            )
        }

        // Hydrate PR & Issue exact state (open vs merged vs closed vs draft) in parallel for top 20 items
        let hydratable = Array(threads.prefix(20).filter { ($0.subjectType == "PullRequest" || $0.subjectType == "Issue") && $0.subjectURL != nil })
        await withTaskGroup(of: (String, GitHubNotificationThread.SubjectVisualState?).self) { group in
            for t in hydratable {
                guard let sURL = t.subjectURL else { continue }
                group.addTask {
                    let st = await self.resolveNotificationSubjectState(subjectURL: sURL, type: t.subjectType)
                    return (t.id, st)
                }
            }
            for await (tid, resolvedState) in group {
                if let resolvedState, let idx = threads.firstIndex(where: { $0.id == tid }) {
                    threads[idx].visualState = resolvedState
                }
            }
        }

        return threads
    }

    private func resolveNotificationSubjectState(subjectURL: String, type: String) async -> GitHubNotificationThread.SubjectVisualState? {
        guard let data = try? await performREST(path: subjectURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let state = ((dict["state"] as? String) ?? "open").lowercased()
        let isDraft = (dict["draft"] as? Bool) ?? false
        if type == "PullRequest" {
            let isMerged = ((dict["merged"] as? Bool) ?? false) || (dict["merged_at"] is String)
            if isMerged { return .merged }
            if isDraft && state == "open" { return .draft }
            return state == "closed" ? .closed : .open
        } else {
            if state == "closed" {
                let reason = ((dict["state_reason"] as? String) ?? "").lowercased()
                return reason == "not_planned" ? .closedNotPlanned : .closed
            }
            return .open
        }
    }

    func markNotificationThreadRead(threadID: String) async throws {
        _ = try await performREST(path: "/notifications/threads/\(threadID)", method: "PATCH", bypassCache: true)
    }

    func markNotificationThreadDone(threadID: String) async throws {
        _ = try await performREST(path: "/notifications/threads/\(threadID)", method: "DELETE", bypassCache: true)
    }

    // MARK: - User Status (Safe JSONSerialization + Shortcode/HTML Hydration)

    func updateUserStatus(emoji: String?, message: String?, limitedAvailability: Bool) async throws -> GitHubUserStatus? {
        let cleanEmoji = Self.nonEmpty(emoji)
        let cleanMessage = Self.nonEmpty(message)

        if cleanEmoji == nil && cleanMessage == nil {
            _ = try await performGraphQL(query: GitHubGraphQLCatalog.clearUserStatusMutation)
            return nil
        }

        let variables: [String: Any] = [
            "emoji": cleanEmoji ?? NSNull(),
            "message": cleanMessage ?? NSNull(),
            "limitedAvailability": limitedAvailability,
        ]
        let data = try await performGraphQL(
            query: GitHubGraphQLCatalog.changeUserStatusMutation,
            variables: variables
        )
        guard let st = ((data["changeUserStatus"] as? [String: Any])?["status"] as? [String: Any]) else {
            return GitHubUserStatus(
                emoji: cleanEmoji,
                message: cleanMessage,
                indicatesLimitedAvailability: limitedAvailability
            )
        }
        let parsed = GitHubUserStatus(
            emoji: Self.nonEmpty(st["emoji"] as? String) ?? cleanEmoji,
            message: Self.nonEmpty(st["message"] as? String) ?? cleanMessage,
            indicatesLimitedAvailability: (st["indicatesLimitedAvailability"] as? Bool) ?? limitedAvailability,
            emojiHTML: Self.nonEmpty(st["emojiHTML"] as? String)
        )
        return parsed.hasContent ? parsed : nil
    }

    // MARK: - Global Search, Organizations & Rich Followers/Following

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

    func fetchUserOrganizations(login: String, bypassCache: Bool = false) async throws -> [GitHubOrganizationSummary] {
        let data = try await performREST(path: "/users/\(login)/orgs", bypassCache: bypassCache)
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

    func fetchFollowList(login: String, kind: String, bypassCache: Bool = false) async throws -> [GitHubUserSummary] {
        var users: [GitHubUserSummary] = []

        if authToken != nil {
            let isFollowing = (kind.lowercased() == "following")
            let gql = isFollowing ? GitHubGraphQLCatalog.followingRichQuery : GitHubGraphQLCatalog.followersRichQuery
            let field = isFollowing ? "following" : "followers"
            if let data = try? await performGraphQL(query: gql, variables: ["login": login, "first": 50]),
               let nodes = (((data["user"] as? [String: Any])?[field] as? [String: Any])?["nodes"] as? [[String: Any]]) {
                users = nodes.compactMap { n in
                    guard let uLogin = n["login"] as? String else { return nil }
                    return GitHubUserSummary(
                        login: uLogin,
                        name: Self.nonEmpty(n["name"] as? String),
                        pronouns: Self.nonEmpty(n["pronouns"] as? String),
                        bio: Self.nonEmpty(n["bio"] as? String),
                        avatarURL: (n["avatarUrl"] as? String).flatMap(URL.init(string:)),
                        location: Self.nonEmpty(n["location"] as? String),
                        websiteURL: Self.nonEmpty(n["websiteUrl"] as? String),
                        repositoriesCount: ((n["repositories"] as? [String: Any])?["totalCount"] as? Int),
                        starredCount: ((n["starredRepositories"] as? [String: Any])?["totalCount"] as? Int),
                        utcOffsetHours: nil,
                        viewerIsFollowing: (n["viewerIsFollowing"] as? Bool) ?? false,
                        isViewer: (n["isViewer"] as? Bool) ?? false
                    )
                }
            }
        }

        if users.isEmpty {
            let data = try await performREST(
                path: "/users/\(login)/\(kind)",
                queryItems: [URLQueryItem(name: "per_page", value: "40")],
                bypassCache: bypassCache
            )
            guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            let basic = arr.compactMap { item -> GitHubUserSummary? in
                guard let l = item["login"] as? String else { return nil }
                return GitHubUserSummary(
                    login: l,
                    name: nil,
                    bio: nil,
                    avatarURL: (item["avatar_url"] as? String).flatMap(URL.init(string:))
                )
            }
            var hydratedList = basic
            await withTaskGroup(of: GitHubUserSummary?.self) { group in
                for item in basic.prefix(25) {
                    group.addTask {
                        await self.hydrateSingleUserSummary(item, includeStarredCount: true)
                    }
                }
                for await h in group {
                    if let h, let idx = hydratedList.firstIndex(where: { $0.login == h.login }) {
                        hydratedList[idx] = h
                    }
                }
            }
            users = hydratedList
        }

        // Hydrate `<profile-timezone>` in parallel (only populates `utcOffsetHours` for users who enabled local time on GitHub!)
        let tzTargets = Array(users.prefix(25))
        await withTaskGroup(of: (String, Double?).self) { group in
            for u in tzTargets {
                group.addTask {
                    let offset = await self.achievementsService.fetchUserTimezoneOffset(for: u.login, bypassCache: bypassCache)
                    return (u.login, offset)
                }
            }
            for await (uLogin, offset) in group {
                if let idx = users.firstIndex(where: { $0.login == uLogin }) {
                    users[idx].utcOffsetHours = offset
                }
            }
        }

        return users
    }

    private func hydrateSingleUserSummary(_ base: GitHubUserSummary, includeStarredCount: Bool = false) async -> GitHubUserSummary? {
        guard let data = try? await performREST(path: "/users/\(base.login)"),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var starredCount: Int? = nil
        if includeStarredCount,
           let (sData, sHTTP) = try? await performRESTWithHeaders(
               path: "/users/\(base.login)/starred",
               queryItems: [URLQueryItem(name: "per_page", value: "1")]
           ) {
            if let last = Self.parseLastPageCount(from: sHTTP?.value(forHTTPHeaderField: "Link")) {
                starredCount = last
            } else if let sArr = (try? JSONSerialization.jsonObject(with: sData)) as? [[String: Any]] {
                starredCount = sArr.count
            }
        }

        return GitHubUserSummary(
            login: (dict["login"] as? String) ?? base.login,
            name: Self.nonEmpty(dict["name"] as? String),
            pronouns: nil,
            bio: Self.nonEmpty(dict["bio"] as? String),
            avatarURL: (dict["avatar_url"] as? String).flatMap(URL.init(string:)) ?? base.avatarURL,
            location: Self.nonEmpty(dict["location"] as? String),
            websiteURL: Self.nonEmpty(dict["blog"] as? String),
            repositoriesCount: dict["public_repos"] as? Int,
            starredCount: starredCount,
            utcOffsetHours: base.utcOffsetHours,
            viewerIsFollowing: base.viewerIsFollowing,
            isViewer: base.isViewer
        )
    }

    func toggleFollowUser(login: String, currentlyFollowing: Bool) async throws -> Bool {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("follow or unfollow users")
        }
        _ = try await performREST(
            path: "/user/following/\(login)",
            method: currentlyFollowing ? "DELETE" : "PUT",
            bypassCache: true
        )
        return !currentlyFollowing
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
        let defaultRef = n["defaultBranchRef"] as? [String: Any]
        let commitsCount = (((defaultRef?["target"] as? [String: Any])?["history"] as? [String: Any])?["totalCount"] as? Int)
        let releasesConn = n["releases"] as? [String: Any]
        let releasesCount = releasesConn?["totalCount"] as? Int
        let firstReleaseNode = ((releasesConn?["nodes"] as? [[String: Any]]) ?? []).first
        let latestRel: RepositoryRelease? = firstReleaseNode.flatMap { relNode in
            guard let tag = relNode["tagName"] as? String else { return nil }
            let relAuthor = relNode["author"] as? [String: Any]
            return RepositoryRelease(
                id: (relNode["id"] as? String) ?? tag,
                tagName: tag,
                name: nonEmpty(relNode["name"] as? String) ?? tag,
                bodyMarkdown: (relNode["description"] as? String) ?? "",
                bodyHTML: nil,
                authorLogin: (relAuthor?["login"] as? String) ?? ownerLogin,
                authorAvatarURL: (relAuthor?["avatarUrl"] as? String).flatMap(URL.init(string:)),
                publishedAt: RelativeTimeFormatter.parseISO8601(relNode["publishedAt"] as? String),
                isPrerelease: (relNode["isPrerelease"] as? Bool) ?? false,
                isDraft: (relNode["isDraft"] as? Bool) ?? false,
                isLatest: (relNode["isLatest"] as? Bool) ?? true,
                assets: [],
                htmlURL: (relNode["url"] as? String).flatMap(URL.init(string:))
            )
        }
        let licInfo = n["licenseInfo"] as? [String: Any]
        let spdx = licInfo?["spdxId"] as? String
        let licName = (spdx != nil && spdx != "NOASSERTION") ? spdx : (licInfo?["name"] as? String)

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
            defaultBranch: (defaultRef?["name"] as? String) ?? "main",
            isPrivate: (n["isPrivate"] as? Bool) ?? false,
            isFork: (n["isFork"] as? Bool) ?? false,
            isArchived: (n["isArchived"] as? Bool) ?? false,
            parentFullName: (n["parent"] as? [String: Any])?["nameWithOwner"] as? String,
            homepageURL: nonEmpty(n["homepageUrl"] as? String),
            licenseName: licName,
            openGraphImageURL: (n["openGraphImageUrl"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://opengraph.githubassets.com/1/\(ownerLogin)/\(name)"),
            contributorsCount: nil,
            updatedAt: RelativeTimeFormatter.parseISO8601(n["updatedAt"] as? String),
            viewerHasStarred: (n["viewerHasStarred"] as? Bool) ?? false,
            hasDiscussionsEnabled: (n["hasDiscussionsEnabled"] as? Bool) ?? false,
            commitsCount: commitsCount,
            releasesCount: releasesCount,
            latestRelease: latestRel,
            viewerSubscription: (n["viewerSubscription"] as? String) ?? "UNSUBSCRIBED"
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
            watchersCount: (d["subscribers_count"] as? Int) ?? 0,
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
            viewerHasStarred: false,
            hasDiscussionsEnabled: (d["has_discussions"] as? Bool) ?? false
        )
    }

    nonisolated static func parseRESTCommitSummary(_ d: [String: Any]) -> RepositoryCommitSummary? {
        guard let sha = d["sha"] as? String,
              let commitObj = d["commit"] as? [String: Any] else { return nil }
        let fullMsg = (commitObj["message"] as? String) ?? ""
        let lines = fullMsg.components(separatedBy: "\n")
        let headline = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Commit"
        let restBody = nonEmpty(lines.dropFirst().joined(separator: "\n"))
        let ghAuthor = d["author"] as? [String: Any]
        let gitAuthor = commitObj["author"] as? [String: Any]
        let login = (ghAuthor?["login"] as? String) ?? (gitAuthor?["name"] as? String) ?? "author"
        let avatar = (ghAuthor?["avatar_url"] as? String).flatMap(URL.init(string:))
        return RepositoryCommitSummary(
            sha: sha,
            headline: headline,
            body: restBody,
            authorLogin: login,
            authorName: (gitAuthor?["name"] as? String) ?? login,
            authorAvatarURL: avatar,
            authoredDate: RelativeTimeFormatter.parseISO8601(gitAuthor?["date"] as? String),
            checkState: nil
        )
    }

    nonisolated static func parseRESTRelease(_ r: [String: Any], defaultIsLatest: Bool) -> RepositoryRelease? {
        guard let tag = r["tag_name"] as? String else { return nil }
        let author = r["author"] as? [String: Any]
        let assetsRaw = (r["assets"] as? [[String: Any]]) ?? []
        let assets: [RepositoryReleaseAsset] = assetsRaw.compactMap { a in
            guard let aname = a["name"] as? String else { return nil }
            return RepositoryReleaseAsset(
                id: "\(a["id"] ?? aname)",
                name: aname,
                sizeBytes: (a["size"] as? Int) ?? 0,
                downloadCount: (a["download_count"] as? Int) ?? 0,
                browserDownloadURL: (a["browser_download_url"] as? String).flatMap(URL.init(string:))
            )
        }
        return RepositoryRelease(
            id: "\(r["id"] ?? tag)",
            tagName: tag,
            name: nonEmpty(r["name"] as? String) ?? tag,
            bodyMarkdown: (r["body"] as? String) ?? "",
            bodyHTML: nonEmpty(r["body_html"] as? String),
            authorLogin: (author?["login"] as? String) ?? "github-actions[bot]",
            authorAvatarURL: (author?["avatar_url"] as? String).flatMap(URL.init(string:)),
            publishedAt: RelativeTimeFormatter.parseISO8601(r["published_at"] as? String ?? r["created_at"] as? String),
            isPrerelease: (r["prerelease"] as? Bool) ?? false,
            isDraft: (r["draft"] as? Bool) ?? false,
            isLatest: defaultIsLatest && !((r["prerelease"] as? Bool) ?? false) && !((r["draft"] as? Bool) ?? false),
            assets: assets,
            htmlURL: (r["html_url"] as? String).flatMap(URL.init(string:))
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
