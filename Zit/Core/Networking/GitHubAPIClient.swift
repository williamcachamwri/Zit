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

    // MARK: - Repositories, Favorites Candidates & Fork Logic

    func fetchUserRepositories(login: String, typeFilter: String = "owner", perPage: Int = 60, bypassCache: Bool = false) async throws -> [GitHubRepository] {
        let path = (authToken != nil && (typeFilter == "affiliated" || typeFilter == "all")) ? "/user/repos" : "/users/\(login)/repos"
        var q: [URLQueryItem] = [
            URLQueryItem(name: "sort", value: "pushed"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
        ]
        if path == "/user/repos" {
            q.append(URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member"))
        } else {
            q.append(URLQueryItem(name: "type", value: typeFilter == "all" ? "all" : typeFilter))
        }
        let data = try await performREST(path: path, queryItems: q, bypassCache: bypassCache)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap(Self.parseRESTRepo)
    }

    /// Aggregates ALL repositories the viewer owns, contributes to, or starred (`photo_9`, `photo_10`, `photo_11` of `03-13-41`).
    private func fetchViewerTopRepositoriesGQL() async -> [GitHubRepository] {
        guard authToken != nil,
              let data = try? await performGraphQL(query: GitHubGraphQLCatalog.viewerTopRepositoriesForFavoritesQuery, variables: ["first": 80]),
              let nodes = (((data["viewer"] as? [String: Any])?["topRepositories"] as? [String: Any])?["nodes"] as? [[String: Any]]) else {
            return []
        }
        return nodes.compactMap(Self.parseGraphQLRepo)
    }

    func fetchFavoriteCandidateRepositories(login: String, bypassCache: Bool = false) async -> [GitHubRepository] {
        async let topGQLTask = fetchViewerTopRepositoriesGQL()
        async let affiliatedTask = (try? fetchUserRepositories(login: login, typeFilter: "affiliated", perPage: 80, bypassCache: bypassCache)) ?? []
        async let starredTask = (try? fetchStarredRepositories(login: login, perPage: 60, bypassCache: bypassCache)) ?? []
        async let recentTask = fetchHomeRecentInteractions(login: login, bypassCache: bypassCache)

        let topGQL = await topGQLTask
        let affiliated = await affiliatedTask
        let starred = await starredTask
        let recents = await recentTask

        var seen = Set<String>()
        var combined: [GitHubRepository] = []
        for repo in (topGQL + affiliated + starred) {
            let key = repo.fullName.lowercased()
            if seen.insert(key).inserted {
                combined.append(repo)
            }
        }

        // Also include any repositories where the viewer recently opened issues or PRs (e.g. `ruanyf/weekly`, `google-antigravity/antigravity-cli`, `duongductrong/Snapzy`)
        for rec in recents {
            let key = "\(rec.owner)/\(rec.repo)".lowercased()
            if seen.insert(key).inserted {
                combined.append(
                    GitHubRepository(
                        nodeID: nil,
                        databaseID: nil,
                        ownerLogin: rec.owner,
                        ownerAvatarURL: URL(string: "https://github.com/\(rec.owner).png?size=96"),
                        name: rec.repo,
                        description: nil,
                        stargazerCount: 0,
                        forkCount: 0,
                        watchersCount: 0,
                        openIssuesCount: 0,
                        openPullRequestsCount: 0,
                        primaryLanguage: nil,
                        primaryLanguageHex: nil,
                        defaultBranch: "main",
                        isPrivate: false,
                        isFork: false,
                        isArchived: false,
                        parentFullName: nil,
                        homepageURL: nil,
                        licenseName: nil,
                        openGraphImageURL: nil,
                        contributorsCount: nil,
                        updatedAt: rec.updatedAt,
                        viewerHasStarred: false
                    )
                )
            }
        }

        return combined
    }

    func fetchStarredRepositories(login: String, perPage: Int = 50, bypassCache: Bool = false) async throws -> [GitHubRepository] {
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

    func renderMarkdownPreviewHTML(markdown: String, contextRepo: String? = nil) async -> String? {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var body: [String: Any] = [
            "text": markdown,
            "mode": contextRepo != nil ? "gfm" : "markdown",
        ]
        if let contextRepo, !contextRepo.isEmpty {
            body["context"] = contextRepo
        }
        guard let data = try? await performREST(
            path: "/markdown",
            method: "POST",
            body: body,
            accept: "application/vnd.github+json",
            bypassCache: true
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
            queryItems: [
                URLQueryItem(name: "filter", value: "latest"),
                URLQueryItem(name: "per_page", value: "100"),
            ]
        ),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let runs = root["check_runs"] as? [[String: Any]], !runs.isEmpty {
            if runs.contains(where: { ["failure", "cancelled", "timed_out", "action_required", "startup_failure"].contains((($0["conclusion"] as? String) ?? "").lowercased()) }) {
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

    // MARK: - GitHub Actions Full Suite (`Actions.framework` parity)

    func fetchRepoWorkflows(owner: String, name: String, bypassCache: Bool = false) async -> [RepositoryWorkflowDefinition] {
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/actions/workflows",
            queryItems: [URLQueryItem(name: "per_page", value: "50")],
            bypassCache: bypassCache
        ),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let arr = root["workflows"] as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { w in
            guard let id = w["id"] as? Int,
                  let wfName = w["name"] as? String,
                  let path = w["path"] as? String else { return nil }
            return RepositoryWorkflowDefinition(
                id: id,
                nodeID: w["node_id"] as? String,
                name: wfName,
                path: path,
                state: (w["state"] as? String) ?? "active",
                htmlURL: (w["html_url"] as? String).flatMap(URL.init(string:))
            )
        }
    }

    func fetchRepoWorkflowRuns(
        owner: String,
        name: String,
        workflowID: Int? = nil,
        branch: String? = nil,
        event: String? = nil,
        status: String? = nil,
        bypassCache: Bool = false
    ) async throws -> [RepositoryWorkflowRun] {
        let endpoint = workflowID != nil
            ? "/repos/\(owner)/\(name)/actions/workflows/\(workflowID!)/runs"
            : "/repos/\(owner)/\(name)/actions/runs"
        var q: [URLQueryItem] = [URLQueryItem(name: "per_page", value: "40")]
        if let branch, !branch.isEmpty { q.append(URLQueryItem(name: "branch", value: branch)) }
        if let event, !event.isEmpty { q.append(URLQueryItem(name: "event", value: event)) }
        if let status, !status.isEmpty { q.append(URLQueryItem(name: "status", value: status)) }

        let data = try await performREST(path: endpoint, queryItems: q, bypassCache: bypassCache)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["workflow_runs"] as? [[String: Any]] else { return [] }

        return arr.compactMap { r in
            guard let idVal = r["id"] else { return nil }
            let dbID = r["id"] as? Int
            let actor = (r["triggering_actor"] as? [String: Any]) ?? (r["actor"] as? [String: Any])
            let fullSHA = (r["head_sha"] as? String) ?? ""
            let created = RelativeTimeFormatter.parseISO8601(r["created_at"] as? String)
            let updated = RelativeTimeFormatter.parseISO8601(r["updated_at"] as? String)
            let started = RelativeTimeFormatter.parseISO8601(r["run_started_at"] as? String) ?? created
            let dur: Int? = if let started, let updated, ((r["status"] as? String) ?? "") == "completed" {
                max(0, Int(updated.timeIntervalSince(started)))
            } else {
                nil
            }
            let prs = r["pull_requests"] as? [[String: Any]]
            let firstPRNum = prs?.first?["number"] as? Int

            return RepositoryWorkflowRun(
                id: "\(idVal)",
                databaseID: dbID,
                workflowID: r["workflow_id"] as? Int,
                name: (r["name"] as? String) ?? "Workflow",
                displayTitle: (r["display_title"] as? String) ?? (r["name"] as? String) ?? "Run",
                headBranch: (r["head_branch"] as? String) ?? "main",
                headSHA: String(fullSHA.prefix(7)),
                fullHeadSHA: fullSHA.isEmpty ? nil : fullSHA,
                event: (r["event"] as? String) ?? "push",
                status: (r["status"] as? String) ?? "completed",
                conclusion: r["conclusion"] as? String,
                actorLogin: (actor?["login"] as? String) ?? "github-actions",
                actorAvatarURL: (actor?["avatar_url"] as? String).flatMap(URL.init(string:)),
                runNumber: (r["run_number"] as? Int) ?? 1,
                runAttempt: (r["run_attempt"] as? Int) ?? 1,
                createdAt: created,
                updatedAt: updated,
                durationSeconds: dur,
                workflowPath: r["path"] as? String,
                pullRequestNumber: firstPRNum,
                htmlURL: (r["html_url"] as? String).flatMap(URL.init(string:))
            )
        }
    }

    func fetchWorkflowRunJobs(owner: String, name: String, runID: Int, bypassCache: Bool = false) async throws -> [WorkflowJobItem] {
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/actions/runs/\(runID)/jobs",
            queryItems: [URLQueryItem(name: "per_page", value: "50")],
            bypassCache: bypassCache
        )
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["jobs"] as? [[String: Any]] else { return [] }
        return arr.compactMap { Self.parseRESTWorkflowJob($0, fallbackRunID: runID) }
    }

    func fetchSingleWorkflowJob(owner: String, name: String, jobID: Int) async -> WorkflowJobItem? {
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/actions/jobs/\(jobID)",
            bypassCache: true
        ),
        let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return Self.parseRESTWorkflowJob(dict, fallbackRunID: (dict["run_id"] as? Int) ?? 0)
    }

    func fetchWorkflowRunArtifactsCount(owner: String, name: String, runID: Int) async -> Int {
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/actions/runs/\(runID)/artifacts",
            queryItems: [URLQueryItem(name: "per_page", value: "1")]
        ),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return 0
        }
        return (root["total_count"] as? Int) ?? ((root["artifacts"] as? [[String: Any]])?.count ?? 0)
    }

    nonisolated private static func parseRESTWorkflowJob(_ j: [String: Any], fallbackRunID: Int) -> WorkflowJobItem? {
        guard let jid = j["id"] as? Int,
              let jName = j["name"] as? String else { return nil }
        let start = RelativeTimeFormatter.parseISO8601(j["started_at"] as? String)
        let end = RelativeTimeFormatter.parseISO8601(j["completed_at"] as? String)
        let dur = (start != nil && end != nil) ? max(0, Int(end!.timeIntervalSince(start!))) : nil
        let stepsRaw = (j["steps"] as? [[String: Any]]) ?? []
        let steps: [WorkflowStepItem] = stepsRaw.compactMap { s in
            guard let num = s["number"] as? Int,
                  let sName = s["name"] as? String else { return nil }
            let sStart = RelativeTimeFormatter.parseISO8601(s["started_at"] as? String)
            let sEnd = RelativeTimeFormatter.parseISO8601(s["completed_at"] as? String)
            let sDur = (sStart != nil && sEnd != nil) ? max(0, Int(sEnd!.timeIntervalSince(sStart!))) : nil
            return WorkflowStepItem(
                number: num,
                name: sName,
                status: (s["status"] as? String) ?? "completed",
                conclusion: s["conclusion"] as? String,
                durationSeconds: sDur
            )
        }
        return WorkflowJobItem(
            id: jid,
            runID: (j["run_id"] as? Int) ?? fallbackRunID,
            name: jName,
            status: (j["status"] as? String) ?? "completed",
            conclusion: j["conclusion"] as? String,
            startedAt: start,
            completedAt: end,
            durationSeconds: dur,
            runnerName: Self.nonEmpty(j["runner_name"] as? String),
            steps: steps,
            htmlURL: (j["html_url"] as? String).flatMap(URL.init(string:))
        )
    }

    func fetchWorkflowJobLogs(owner: String, name: String, jobID: Int) async throws -> String {
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/actions/jobs/\(jobID)/logs",
            accept: "application/vnd.github+json",
            bypassCache: true
        )
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Inspects `.github/workflows/*.yml` on the target branch to detect `workflow_dispatch` and extract typed inputs!
    func inspectWorkflowDispatchConfig(
        owner: String,
        name: String,
        branch: String,
        workflowPath: String
    ) async -> (hasDispatch: Bool, inputs: [WorkflowDispatchInputSpec]) {
        guard !workflowPath.isEmpty,
              let yaml = try? await fetchRawFile(owner: owner, name: name, path: workflowPath, ref: branch, bypassCache: false) else {
            return (false, [])
        }
        return Self.parseWorkflowDispatchYAML(yaml)
    }

    nonisolated static func parseWorkflowDispatchYAML(_ yaml: String) -> (hasDispatch: Bool, inputs: [WorkflowDispatchInputSpec]) {
        guard yaml.contains("workflow_dispatch") else { return (false, []) }
        var inputs: [WorkflowDispatchInputSpec] = []
        let lines = yaml.components(separatedBy: "\n")
        var inDispatch = false
        var inInputs = false
        var inputsIndent = 0
        var keyIndent: Int? = nil

        var currentKey: String?
        var currentDesc = ""
        var currentReq = false
        var currentDefault = ""
        var currentType: WorkflowDispatchInputSpec.InputKind = .string
        var currentChoices: [String] = []
        var inOptions = false

        func flushCurrent() {
            guard let k = currentKey, !k.isEmpty else { return }
            inputs.append(
                WorkflowDispatchInputSpec(
                    key: k,
                    description: currentDesc,
                    required: currentReq,
                    defaultValue: currentDefault,
                    type: currentType,
                    choices: currentChoices
                )
            )
            currentKey = nil
            currentDesc = ""
            currentReq = false
            currentDefault = ""
            currentType = .string
            currentChoices = []
            inOptions = false
        }

        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = raw.prefix(while: { $0 == " " }).count

            if !inDispatch {
                if trimmed.hasPrefix("workflow_dispatch") {
                    inDispatch = true
                }
                continue
            }

            if !inInputs {
                if indent <= 2 && !trimmed.hasPrefix("inputs:") {
                    break
                }
                if trimmed.hasPrefix("inputs:") {
                    inInputs = true
                    inputsIndent = indent
                }
                continue
            }

            if indent <= inputsIndent {
                flushCurrent()
                break
            }

            if keyIndent == nil && trimmed.hasSuffix(":") {
                keyIndent = indent
            }

            if let kInd = keyIndent, indent == kInd, trimmed.hasSuffix(":") {
                flushCurrent()
                currentKey = String(trimmed.dropLast()).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                continue
            }

            if currentKey != nil {
                if inOptions && trimmed.hasPrefix("- ") {
                    let opt = String(trimmed.dropFirst(2)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                    currentChoices.append(opt)
                    continue
                } else if !trimmed.hasPrefix("- ") {
                    inOptions = false
                }

                if trimmed.hasPrefix("description:") {
                    currentDesc = String(trimmed.dropFirst("description:".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                } else if trimmed.hasPrefix("required:") {
                    let v = String(trimmed.dropFirst("required:".count)).trimmingCharacters(in: .whitespaces).lowercased()
                    currentReq = (v == "true")
                } else if trimmed.hasPrefix("default:") {
                    currentDefault = String(trimmed.dropFirst("default:".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                } else if trimmed.hasPrefix("type:") {
                    let t = String(trimmed.dropFirst("type:".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
                    currentType = switch t {
                    case "boolean": .boolean
                    case "choice": .choice
                    case "number": .number
                    default: .string
                    }
                } else if trimmed.hasPrefix("options:") {
                    inOptions = true
                }
            }
        }
        flushCurrent()
        return (true, inputs)
    }

    func dispatchWorkflow(owner: String, name: String, workflowID: Int, ref: String, inputs: [String: String]) async throws {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("dispatch a workflow run")
        }
        var body: [String: Any] = ["ref": ref]
        if !inputs.isEmpty {
            body["inputs"] = inputs
        }
        _ = try await performREST(
            path: "/repos/\(owner)/\(name)/actions/workflows/\(workflowID)/dispatches",
            method: "POST",
            body: body,
            bypassCache: true
        )
    }

    func rerunWorkflowRun(owner: String, name: String, runID: Int, failedJobsOnly: Bool = false) async throws {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("re-run workflow jobs")
        }
        let suffix = failedJobsOnly ? "rerun-failed-jobs" : "rerun"
        _ = try await performREST(
            path: "/repos/\(owner)/\(name)/actions/runs/\(runID)/\(suffix)",
            method: "POST",
            bypassCache: true
        )
    }

    func cancelWorkflowRun(owner: String, name: String, runID: Int) async throws {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("cancel a workflow run")
        }
        _ = try await performREST(
            path: "/repos/\(owner)/\(name)/actions/runs/\(runID)/cancel",
            method: "POST",
            bypassCache: true
        )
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

    func forkRepository(
        owner: String,
        name: String,
        organization: String? = nil,
        customName: String? = nil,
        defaultBranchOnly: Bool = true
    ) async throws -> GitHubRepository {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("fork repositories")
        }
        var body: [String: Any] = [
            "default_branch_only": defaultBranchOnly,
        ]
        if let organization, !organization.isEmpty {
            body["organization"] = organization
        }
        if let customName, !customName.isEmpty {
            body["name"] = customName
        }
        let data = try await performREST(path: "/repos/\(owner)/\(name)/forks", method: "POST", body: body, bypassCache: true)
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
        var repos: [GitHubRepository] = []
        if authToken != nil,
           let gql = try? await performGraphQL(
               query: GitHubGraphQLCatalog.searchRepositoriesFeedQuery,
               variables: ["query": "topic:awesome stars:>5000 sort:stars-desc", "first": 25]
           ),
           let nodes = ((gql["search"] as? [String: Any])?["nodes"] as? [[String: Any]]) {
            repos = nodes.compactMap(Self.parseGraphQLRepo)
        }
        if repos.isEmpty {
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
            if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = root["items"] as? [[String: Any]] {
                repos = items.compactMap(Self.parseRESTRepo)
            }
        }
        await withTaskGroup(of: (String, Int?).self) { group in
            for r in repos.prefix(8) {
                group.addTask {
                    let c = await self.fetchRepoContributorsCount(owner: r.ownerLogin, name: r.name, bypassCache: bypassCache)
                    return (r.fullName, c)
                }
            }
            for await (full, count) in group {
                if let count, let idx = repos.firstIndex(where: { $0.fullName == full }) {
                    repos[idx].contributorsCount = count
                }
            }
        }
        return repos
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

    // MARK: - Explore Personalized `Activity` Feed (`FeedItemFragment` parity — ZERO global stranger spam!)

    /// Reconstructs the official GitHub Mobile `For You` / `Activity` feed (`photo_2`, `photo_3`, `photo_4`, `photo_8` of `03-13-41`):
    /// 1. Published Releases from starred & affiliated repositories (with OpenGraph banner + `bodyHTML` + reactions)
    /// 2. Merged Pull Requests (`actor contributed to owner / repo`) by followed users (with purple `Merged` pill, `base ← head` copyable branch pills, markdown summary, reactions)
    /// 3. Personalized `received_events` from followed users/orgs (stars, forks, created repos, releases, PRs)
    /// 4. Personalized `Recommended for you` repositories matching the viewer's top languages (with OpenGraph banner, contributors count, and `Star` button)
    func fetchExploreActivityFeed(login: String, bypassCache: Bool = false) async -> [GitHubActivityEvent] {
        guard !login.isEmpty else { return [] }

        async let receivedTask = fetchUserReceivedEventsFeed(login: login, bypassCache: bypassCache)
        async let followedPRsTask = fetchFollowedUsersMergedPRFeed(login: login, bypassCache: bypassCache)
        async let starredReleasesTask = fetchStarredAndAffiliatedReleasesFeed(login: login, bypassCache: bypassCache)
        async let recommendedTask = fetchRecommendedRepositoriesForViewer(login: login, bypassCache: bypassCache)

        let received = await receivedTask
        let followedPRs = await followedPRsTask
        let releases = await starredReleasesTask
        let recommended = await recommendedTask

        // Deduplicate chronological activity items (`release:owner/repo:tag`, `pr:owner/repo#num`, etc.)
        var seenKeys = Set<String>()
        var chronological: [GitHubActivityEvent] = []

        for item in (releases + followedPRs + received) {
            let dedupKey: String = switch item.kind {
            case .publishedRelease:
                "rel:\(item.repoFullName.lowercased()):\(item.releaseTag ?? item.detailTitle ?? "")"
            case .mergedPR, .openedPR:
                "pr:\(item.repoFullName.lowercased())#\(item.targetNumber ?? 0)"
            case .starred:
                "star:\(item.actorLogin.lowercased()):\(item.repoFullName.lowercased())"
            default:
                item.id
            }
            if seenKeys.insert(dedupKey).inserted {
                chronological.append(item)
            }
        }

        chronological.sort { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }

        // Interleave `Recommended for you` cards every ~2-3 activity items just like `photo_2`, `photo_4`, `photo_8`!
        var finalFeed: [GitHubActivityEvent] = []
        var recIndex = 0
        let existingRepoNames = Set(chronological.map { $0.repoFullName.lowercased() })
        let filteredRecs = recommended.filter { !existingRepoNames.contains($0.repoFullName.lowercased()) }

        if chronological.isEmpty {
            return filteredRecs
        }

        for (idx, ev) in chronological.prefix(24).enumerated() {
            finalFeed.append(ev)
            if (idx == 1 || (idx > 1 && (idx - 1).isMultiple(of: 3))), recIndex < filteredRecs.count {
                finalFeed.append(filteredRecs[recIndex])
                recIndex += 1
            }
        }
        while recIndex < min(filteredRecs.count, 5) {
            finalFeed.append(filteredRecs[recIndex])
            recIndex += 1
        }

        return finalFeed
    }

    private func fetchUserReceivedEventsFeed(login: String, bypassCache: Bool) async -> [GitHubActivityEvent] {
        // Fetch who the viewer actually follows so `WatchEvent` / `ForkEvent` ONLY come from followed users (never strangers on watched repos!)
        var followedSet = Set<String>()
        if let fData = try? await performREST(
            path: "/users/\(login)/following",
            queryItems: [URLQueryItem(name: "per_page", value: "50")],
            bypassCache: bypassCache
        ),
        let fArr = try? JSONSerialization.jsonObject(with: fData) as? [[String: Any]] {
            for item in fArr {
                if let l = (item["login"] as? String)?.lowercased() {
                    followedSet.insert(l)
                }
            }
        }

        guard let data = try? await performREST(
            path: "/users/\(login)/received_events",
            queryItems: [URLQueryItem(name: "per_page", value: "35")],
            bypassCache: bypassCache
        ),
        let rawEvents = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !rawEvents.isEmpty else {
            return []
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
            let isFollowedActor = followedSet.contains(actorLogin.lowercased())

            switch typeStr {
            case "WatchEvent":
                guard isFollowedActor else { continue }
                events.append(
                    GitHubActivityEvent(
                        id: "recv-\(id)",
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
                guard isFollowedActor else { continue }
                events.append(
                    GitHubActivityEvent(
                        id: "recv-\(id)",
                        kind: .forked,
                        actorLogin: actorLogin,
                        actorAvatarURL: avatar,
                        repoOwner: rOwner,
                        repoName: rName,
                        actionHeadline: "forked a repository",
                        detailTitle: nil,
                        detailBody: nil,
                        releaseTag: nil,
                        targetNumber: nil,
                        createdAt: createdAt
                    )
                )
            case "CreateEvent":
                guard isFollowedActor, ((payload["ref_type"] as? String) ?? "") == "repository" else { continue }
                events.append(
                    GitHubActivityEvent(
                        id: "recv-\(id)",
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
                if let relDict = payload["release"] as? [String: Any],
                   let parsedRel = Self.parseRESTRelease(relDict, defaultIsLatest: true) {
                    let isBotPublisher = parsedRel.authorLogin.lowercased().contains("[bot]")
                        || parsedRel.authorLogin.lowercased() == "github-actions"
                    let cleanAuthor = isBotPublisher
                        ? "\(rOwner)/\(rName)"
                        : parsedRel.authorLogin
                    events.append(
                        GitHubActivityEvent(
                            id: "recv-\(id)",
                            kind: .publishedRelease,
                            actorLogin: cleanAuthor.isEmpty ? "\(rOwner)/\(rName)" : cleanAuthor,
                            actorAvatarURL: parsedRel.authorAvatarURL ?? avatar ?? URL(string: "https://github.com/\(rOwner).png?size=96"),
                            repoOwner: rOwner,
                            repoName: rName,
                            actionHeadline: "published a release",
                            detailTitle: parsedRel.name,
                            detailBody: parsedRel.bodyMarkdown,
                            detailBodyHTML: parsedRel.bodyHTML,
                            releaseTag: parsedRel.tagName,
                            targetNumber: nil,
                            createdAt: parsedRel.publishedAt ?? createdAt,
                            release: parsedRel,
                            reactions: parsedRel.reactions
                        )
                    )
                }
            case "PullRequestEvent":
                guard isFollowedActor else { continue }
                let action = ((payload["action"] as? String) ?? "").lowercased()
                let prDict = payload["pull_request"] as? [String: Any]
                let isMerged = ((prDict?["merged"] as? Bool) ?? false) || action == "merged"
                guard isMerged || action == "opened" else { continue }
                if let prDict {
                    let parsedPR = Self.parseFullRESTPullRequest(prDict, ownerFallback: rOwner, repoFallback: rName, checksState: nil)
                    events.append(
                        GitHubActivityEvent(
                            id: "recv-\(id)",
                            kind: isMerged ? .mergedPR : .openedPR,
                            actorLogin: actorLogin,
                            actorAvatarURL: avatar,
                            repoOwner: rOwner,
                            repoName: rName,
                            actionHeadline: isMerged ? "contributed to" : "opened a pull request in",
                            detailTitle: parsedPR.title,
                            detailBody: parsedPR.bodyMarkdown,
                            releaseTag: nil,
                            targetNumber: parsedPR.number,
                            createdAt: createdAt,
                            pullRequest: parsedPR,
                            reactions: parsedPR.reactions
                        )
                    )
                }
            default:
                continue
            }
        }

        // Hydrate repository objects on repo-centric events
        let repoTargets = Array(Set(events.filter { [.starred, .createdRepo, .forked, .publishedRelease].contains($0.kind) }.prefix(10).map(\.repoFullName)))
        var repoMap: [String: GitHubRepository] = [:]
        await withTaskGroup(of: (String, GitHubRepository?).self) { group in
            for full in repoTargets {
                let p = full.split(separator: "/")
                guard p.count == 2 else { continue }
                let o = String(p[0])
                let n = String(p[1])
                group.addTask {
                    return (full, try? await self.fetchRepositorySimple(owner: o, name: n))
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

    private func fetchFollowedUsersMergedPRFeed(login: String, bypassCache: Bool) async -> [GitHubActivityEvent] {
        guard let fData = try? await performREST(
            path: "/users/\(login)/following",
            queryItems: [URLQueryItem(name: "per_page", value: "15")],
            bypassCache: bypassCache
        ),
        let arr = try? JSONSerialization.jsonObject(with: fData) as? [[String: Any]] else {
            return []
        }
        let followedLogins = arr.compactMap { $0["login"] as? String }.prefix(10)
        guard !followedLogins.isEmpty else { return [] }

        let authorClause = followedLogins.map { "author:\($0)" }.joined(separator: " ")
        let query = "is:pr is:merged \(authorClause)"
        guard let prs = try? await searchPullRequests(query: query, perPage: 12, bypassCache: bypassCache) else {
            return []
        }

        return prs.map { pr in
            GitHubActivityEvent(
                id: "feed-pr-\(pr.id)",
                kind: .mergedPR,
                actorLogin: pr.authorLogin,
                actorAvatarURL: pr.authorAvatarURL ?? URL(string: "https://github.com/\(pr.authorLogin).png?size=96"),
                repoOwner: pr.repoOwner,
                repoName: pr.repoName,
                actionHeadline: "contributed to",
                detailTitle: pr.title,
                detailBody: pr.bodyMarkdown,
                detailBodyHTML: pr.bodyHTML,
                releaseTag: nil,
                targetNumber: pr.number,
                createdAt: pr.mergedAt ?? pr.updatedAt ?? pr.createdAt,
                pullRequest: pr,
                reactions: pr.reactions
            )
        }
    }

    private func fetchStarredAndAffiliatedReleasesFeed(login: String, bypassCache: Bool) async -> [GitHubActivityEvent] {
        // Fast, complete GraphQL path: checks up to 50 starred + 25 top repos in ONE request with `openGraphImageUrl`, `descriptionHTML`, & `reactionGroups`!
        if authToken != nil,
           let gql = try? await performGraphQL(query: GitHubGraphQLCatalog.viewerFeedReleasesQuery),
           let viewer = gql["viewer"] as? [String: Any] {
            let starredNodes = ((viewer["starredRepositories"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
            let topNodes = ((viewer["topRepositories"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
            var seenRepos = Set<String>()
            var gqlReleaseEvents: [GitHubActivityEvent] = []

            for node in (starredNodes + topNodes) {
                guard let repo = Self.parseGraphQLRepo(node),
                      seenRepos.insert(repo.fullName.lowercased()).inserted,
                      let latest = repo.latestRelease,
                      !latest.isDraft,
                      let pubDate = latest.publishedAt,
                      Date.now.timeIntervalSince(pubDate) < 86400 * 60 else {
                    continue
                }
                let isBotPublisher = latest.authorLogin.lowercased().contains("[bot]")
                    || latest.authorLogin.lowercased() == "github-actions"
                let displayActor = isBotPublisher
                    ? repo.fullName
                    : (latest.authorLogin.isEmpty ? repo.fullName : latest.authorLogin)

                gqlReleaseEvents.append(
                    GitHubActivityEvent(
                        id: "feed-rel-\(repo.fullName)-\(latest.tagName)",
                        kind: .publishedRelease,
                        actorLogin: displayActor,
                        actorAvatarURL: latest.authorAvatarURL ?? repo.ownerAvatarURL,
                        repoOwner: repo.ownerLogin,
                        repoName: repo.name,
                        actionHeadline: "published a release",
                        detailTitle: latest.name,
                        detailBody: latest.bodyMarkdown,
                        detailBodyHTML: latest.bodyHTML,
                        releaseTag: latest.tagName,
                        targetNumber: nil,
                        createdAt: pubDate,
                        repository: repo,
                        release: latest,
                        reactions: latest.reactions
                    )
                )
            }
            if !gqlReleaseEvents.isEmpty {
                return gqlReleaseEvents
            }
        }

        let starred = (try? await fetchStarredRepositories(login: login, perPage: 30, bypassCache: bypassCache)) ?? []
        let affiliated = (try? await fetchUserRepositories(login: login, typeFilter: "affiliated", perPage: 15, bypassCache: bypassCache)) ?? []
        var seen = Set<String>()
        var watchRepos: [GitHubRepository] = []
        for r in (starred + affiliated) {
            if seen.insert(r.fullName.lowercased()).inserted {
                watchRepos.append(r)
            }
        }

        var releaseEvents: [GitHubActivityEvent] = []
        await withTaskGroup(of: GitHubActivityEvent?.self) { group in
            for repo in watchRepos.prefix(20) {
                group.addTask {
                    guard let rels = try? await self.fetchRepoReleases(owner: repo.ownerLogin, name: repo.name, perPage: 1, bypassCache: bypassCache),
                          let latest = rels.first,
                          !latest.isDraft,
                          let pubDate = latest.publishedAt,
                          Date.now.timeIntervalSince(pubDate) < 86400 * 60 else {
                        return nil
                    }
                    let isBotPublisher = latest.authorLogin.lowercased().contains("[bot]")
                        || latest.authorLogin.lowercased() == "github-actions"
                    let cleanRelAuthor = isBotPublisher ? repo.fullName : latest.authorLogin
                    return GitHubActivityEvent(
                        id: "feed-rel-\(repo.fullName)-\(latest.tagName)",
                        kind: .publishedRelease,
                        actorLogin: cleanRelAuthor.isEmpty ? repo.fullName : cleanRelAuthor,
                        actorAvatarURL: latest.authorAvatarURL ?? repo.ownerAvatarURL,
                        repoOwner: repo.ownerLogin,
                        repoName: repo.name,
                        actionHeadline: "published a release",
                        detailTitle: latest.name,
                        detailBody: latest.bodyMarkdown,
                        detailBodyHTML: latest.bodyHTML,
                        releaseTag: latest.tagName,
                        targetNumber: nil,
                        createdAt: pubDate,
                        repository: repo,
                        release: latest,
                        reactions: latest.reactions
                    )
                }
            }
            for await ev in group {
                if let ev { releaseEvents.append(ev) }
            }
        }
        return releaseEvents
    }

    private func fetchRecommendedRepositoriesForViewer(login: String, bypassCache: Bool) async -> [GitHubActivityEvent] {
        let starred = (try? await fetchStarredRepositories(login: login, perPage: 30, bypassCache: bypassCache)) ?? []
        let starredNames = Set(starred.map { $0.fullName.lowercased() })
        var langCounts: [String: Int] = [:]
        for r in starred {
            if let l = r.primaryLanguage, !l.isEmpty {
                langCounts[l, default: 0] += 1
            }
        }
        let topLang = langCounts.sorted { $0.value > $1.value }.first?.key ?? "Swift"

        let cutoff = Calendar.current.date(byAdding: .day, value: -45, to: .now) ?? .now
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let q = "language:\"\(topLang)\" stars:>2500 pushed:>\(df.string(from: cutoff))"

        var candidates: [GitHubRepository] = []
        if authToken != nil,
           let gql = try? await performGraphQL(
               query: GitHubGraphQLCatalog.searchRepositoriesFeedQuery,
               variables: ["query": "\(q) sort:stars-desc", "first": 16]
           ),
           let nodes = ((gql["search"] as? [String: Any])?["nodes"] as? [[String: Any]]) {
            candidates = nodes
                .compactMap(Self.parseGraphQLRepo)
                .filter { !$0.viewerHasStarred && $0.ownerLogin.caseInsensitiveCompare(login) != .orderedSame && !starredNames.contains($0.fullName.lowercased()) }
        }

        if candidates.isEmpty {
            guard let data = try? await performREST(
                path: "/search/repositories",
                queryItems: [
                    URLQueryItem(name: "q", value: q),
                    URLQueryItem(name: "sort", value: "stars"),
                    URLQueryItem(name: "order", value: "desc"),
                    URLQueryItem(name: "per_page", value: "12"),
                ],
                bypassCache: bypassCache
            ),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let items = root["items"] as? [[String: Any]] else {
                return []
            }
            candidates = items
                .compactMap(Self.parseRESTRepo)
                .filter { $0.ownerLogin.caseInsensitiveCompare(login) != .orderedSame && !starredNames.contains($0.fullName.lowercased()) }
        }
        candidates = Array(candidates.prefix(5))

        await withTaskGroup(of: (String, Int?).self) { group in
            for r in candidates {
                group.addTask {
                    let count = await self.fetchRepoContributorsCount(owner: r.ownerLogin, name: r.name, bypassCache: bypassCache)
                    return (r.fullName, count)
                }
            }
            for await (full, count) in group {
                if let count, let idx = candidates.firstIndex(where: { $0.fullName == full }) {
                    candidates[idx].contributorsCount = count
                }
            }
        }

        return candidates.map { repo in
            GitHubActivityEvent(
                id: "feed-rec-\(repo.fullName)",
                kind: .recommendedRepo,
                actorLogin: "Recommended for you",
                actorAvatarURL: nil,
                repoOwner: repo.ownerLogin,
                repoName: repo.name,
                actionHeadline: "Recommended for you",
                detailTitle: nil,
                detailBody: repo.description,
                releaseTag: nil,
                targetNumber: nil,
                createdAt: repo.updatedAt,
                repository: repo
            )
        }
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
                      URLQueryItem(name: "per_page", value: "15"),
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

            let authorLogin = ((d["user"] as? [String: Any])?["login"] as? String) ?? ""
            let assignees = ((d["assignees"] as? [[String: Any]]) ?? []).compactMap { $0["login"] as? String }
            let reason: String = if authorLogin.caseInsensitiveCompare(login) == .orderedSame {
                "You created"
            } else if assignees.contains(where: { $0.caseInsensitiveCompare(login) == .orderedSame }) {
                "Assigned to you"
            } else {
                "You commented"
            }

            return RecentActivityItem(
                id: "\(owner)/\(repo)#\(num)",
                kind: kind,
                owner: owner,
                repo: repo,
                number: num,
                title: title,
                subtitle: reason,
                commentCount: (d["comments"] as? Int) ?? 0,
                updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String) ?? .now
            )
        }
    }

    // MARK: - Pull Requests & Issues (Real GraphQL Check Status, Review Decision & Cross-References!)

    func searchPullRequests(query: String, perPage: Int = 30, bypassCache: Bool = false) async throws -> [GitHubPullRequestSummary] {
        // 1. Authenticated GraphQL path: returns REAL `statusCheckRollup.state` and `reviewDecision`!
        if authToken != nil,
           let gqlData = try? await performGraphQL(
               query: GitHubGraphQLCatalog.searchPullRequestsRichQuery,
               variables: ["query": query, "first": min(perPage, 40)]
           ),
           let nodes = ((gqlData["search"] as? [String: Any])?["nodes"] as? [[String: Any]]) {
            return nodes.compactMap(Self.parseGraphQLPullRequestNode)
        }

        // 2. Unauthenticated REST fallback: NEVER hardcodes `.passing`! Hydrates head SHA check state for top items.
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
        async let filesDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/pulls/\(number)/files",
            queryItems: [URLQueryItem(name: "per_page", value: "60")],
            bypassCache: bypassCache
        )

        if authToken != nil,
           let gqlData = try? await performGraphQL(
               query: GitHubGraphQLCatalog.issueOrPullRequestDetailQuery,
               variables: ["owner": owner, "name": name, "number": number]
           ),
           let repoDict = gqlData["repository"] as? [String: Any],
           let prDict = repoDict["issueOrPullRequest"] as? [String: Any],
           (prDict["__typename"] as? String) == "PullRequest" {
            let commitNodes = ((prDict["commits"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
            let headSHA = ((commitNodes.last?["commit"] as? [String: Any])?["oid"] as? String) ?? ""

            var checkRuns: [GitHubCheckRun] = []
            if !headSHA.isEmpty,
               let checksData = try? await performREST(
                   path: "/repos/\(owner)/\(name)/commits/\(headSHA)/check-runs",
                   queryItems: [
                       URLQueryItem(name: "filter", value: "latest"),
                       URLQueryItem(name: "per_page", value: "100"),
                   ],
                   bypassCache: bypassCache
               ),
               let checksRoot = try? JSONSerialization.jsonObject(with: checksData) as? [String: Any],
               let runs = checksRoot["check_runs"] as? [[String: Any]] {
                checkRuns = runs.compactMap(Self.parseCheckRun)
            }

            if var parsedPR = Self.parseGraphQLPullRequestDetail(prDict, repoDict: repoDict, ownerFallback: owner, repoFallback: name) {
                if parsedPR.checksState == nil, !checkRuns.isEmpty {
                    parsedPR.checksState = Self.deriveChecksState(from: checkRuns)
                }
                let timelineNodes = ((prDict["timelineItems"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
                let timeline = Self.parseGraphQLTimelineNodes(timelineNodes, fallbackRepoFullName: "\(owner)/\(name)")
                let diffFiles = Self.parseDiffFiles(from: await filesDataTask)
                return (parsedPR, checkRuns, timeline, diffFiles)
            }
        }

        // REST Fallback (`application/vnd.github.full+json` so `body_html` is populated!)
        async let prDataTask = performREST(
            path: "/repos/\(owner)/\(name)/pulls/\(number)",
            accept: "application/vnd.github.full+json",
            bypassCache: bypassCache
        )
        async let timelineDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/timeline",
            queryItems: [URLQueryItem(name: "per_page", value: "80")],
            accept: "application/vnd.github.mockingbird-preview+json, application/vnd.github.full+json",
            bypassCache: bypassCache
        )

        let prData = try await prDataTask
        guard let dict = try JSONSerialization.jsonObject(with: prData) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid PR detail")
        }

        let headSHA = ((dict["head"] as? [String: Any])?["sha"] as? String) ?? ""
        var checkRuns: [GitHubCheckRun] = []
        if !headSHA.isEmpty,
           let checksData = try? await performREST(
               path: "/repos/\(owner)/\(name)/commits/\(headSHA)/check-runs",
               queryItems: [
                   URLQueryItem(name: "filter", value: "latest"),
                   URLQueryItem(name: "per_page", value: "100"),
               ],
               bypassCache: bypassCache
           ),
           let checksRoot = try? JSONSerialization.jsonObject(with: checksData) as? [String: Any],
           let runs = checksRoot["check_runs"] as? [[String: Any]] {
            checkRuns = runs.compactMap(Self.parseCheckRun)
        }

        let checksPillState = Self.deriveChecksState(from: checkRuns)
        let prSummary = Self.parseFullRESTPullRequest(dict, ownerFallback: owner, repoFallback: name, checksState: checksPillState)
        let timeline = Self.parseTimelineEvents(from: await timelineDataTask, headCommitSHA: headSHA, headChecksState: checksPillState)
        let diffFiles = Self.parseDiffFiles(from: await filesDataTask)

        return (prSummary, checkRuns, timeline, diffFiles)
    }

    func fetchIssueDetail(owner: String, name: String, number: Int, bypassCache: Bool = false) async throws -> (
        issue: GitHubIssueSummary,
        timeline: [TimelineItem]
    ) {
        if authToken != nil,
           let gqlData = try? await performGraphQL(
               query: GitHubGraphQLCatalog.issueOrPullRequestDetailQuery,
               variables: ["owner": owner, "name": name, "number": number]
           ),
           let repoDict = gqlData["repository"] as? [String: Any],
           let issDict = repoDict["issueOrPullRequest"] as? [String: Any],
           (issDict["__typename"] as? String) == "Issue",
           let parsedIssue = Self.parseGraphQLIssueDetail(issDict, repoDict: repoDict, ownerFallback: owner, repoFallback: name) {
            let timelineNodes = ((issDict["timelineItems"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
            let timeline = Self.parseGraphQLTimelineNodes(timelineNodes, fallbackRepoFullName: "\(owner)/\(name)")
            return (parsedIssue, timeline)
        }

        async let issueDataTask = performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)",
            accept: "application/vnd.github.full+json",
            bypassCache: bypassCache
        )
        async let timelineDataTask = try? performREST(
            path: "/repos/\(owner)/\(name)/issues/\(number)/timeline",
            queryItems: [URLQueryItem(name: "per_page", value: "80")],
            accept: "application/vnd.github.mockingbird-preview+json, application/vnd.github.full+json",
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

    // MARK: - Comments, Autocomplete & Reactions

    func createIssue(owner: String, name: String, title: String, body: String) async throws -> GitHubIssueSummary {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("create an issue")
        }
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/issues",
            method: "POST",
            body: ["title": title, "body": body],
            accept: "application/vnd.github.full+json",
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
            accept: "application/vnd.github.full+json",
            bypassCache: true
        )
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubNetworkError.decodingFailed("Invalid comment response")
        }
        let user = dict["user"] as? [String: Any]
        let dbID = dict["id"] as? Int
        let nodeID = dict["node_id"] as? String
        let id = nodeID ?? "\(dbID ?? 0)"
        return TimelineItem(
            id: id,
            payload: .comment(
                id: id,
                databaseID: dbID,
                nodeID: nodeID,
                author: (user?["login"] as? String) ?? "you",
                avatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
                association: (dict["author_association"] as? String) ?? "NONE",
                body: (dict["body"] as? String) ?? body,
                bodyHTML: Self.nonEmpty(dict["body_html"] as? String),
                createdAt: RelativeTimeFormatter.parseISO8601(dict["created_at"] as? String) ?? .now,
                reactions: [],
                viewerCanUpdate: true,
                viewerCanDelete: true
            )
        )
    }

    func updateIssueComment(owner: String, name: String, commentDatabaseID: Int, body: String) async throws -> (body: String, bodyHTML: String?) {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("edit a comment")
        }
        let data = try await performREST(
            path: "/repos/\(owner)/\(name)/issues/comments/\(commentDatabaseID)",
            method: "PATCH",
            body: ["body": body],
            accept: "application/vnd.github.full+json",
            bypassCache: true
        )
        let dict = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return ((dict["body"] as? String) ?? body, Self.nonEmpty(dict["body_html"] as? String))
    }

    func deleteIssueComment(owner: String, name: String, commentDatabaseID: Int) async throws {
        guard authToken != nil else {
            throw GitHubNetworkError.authenticationRequired("delete a comment")
        }
        _ = try await performREST(
            path: "/repos/\(owner)/\(name)/issues/comments/\(commentDatabaseID)",
            method: "DELETE",
            bypassCache: true
        )
    }

    func postDiscussionComment(discussionNodeID: String, body: String) async throws -> GitHubDiscussionComment {
        let data = try await performGraphQL(
            query: GitHubGraphQLCatalog.addDiscussionCommentMutation,
            variables: ["discussionId": discussionNodeID, "body": body]
        )
        guard let c = ((data["addDiscussionComment"] as? [String: Any])?["comment"] as? [String: Any]),
              let id = c["id"] as? String else {
            throw GitHubNetworkError.decodingFailed("Could not decode discussion comment")
        }
        let author = c["author"] as? [String: Any]
        return GitHubDiscussionComment(
            id: id,
            authorLogin: (author?["login"] as? String) ?? "you",
            authorAvatarURL: (author?["avatarUrl"] as? String).flatMap(URL.init(string:)),
            bodyMarkdown: (c["body"] as? String) ?? body,
            bodyHTML: Self.nonEmpty(c["bodyHTML"] as? String),
            createdAt: RelativeTimeFormatter.parseISO8601(c["createdAt"] as? String) ?? .now,
            isAnswer: (c["isAnswer"] as? Bool) ?? false,
            upvoteCount: (c["upvoteCount"] as? Int) ?? 0
        )
    }

    func toggleGraphQLReaction(subjectNodeID: String, reactionCode: String, currentlyReacted: Bool) async throws -> [ReactionSummary] {
        let mutation = currentlyReacted ? GitHubGraphQLCatalog.removeReactionMutation : GitHubGraphQLCatalog.addReactionMutation
        let data = try await performGraphQL(
            query: mutation,
            variables: ["subjectId": subjectNodeID, "content": reactionCode]
        )
        let rootKey = currentlyReacted ? "removeReaction" : "addReaction"
        let groups = (((data[rootKey] as? [String: Any])?["subject"] as? [String: Any])?["reactionGroups"] as? [[String: Any]]) ?? []
        return Self.parseGraphQLReactionGroups(groups)
    }

    func fetchMentionSuggestions(owner: String, name: String) async -> [(login: String, avatarURL: URL?)] {
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/contributors",
            queryItems: [URLQueryItem(name: "per_page", value: "25")]
        ),
        let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            guard let login = item["login"] as? String else { return nil }
            let avatar = (item["avatar_url"] as? String).flatMap(URL.init(string:))
            return (login, avatar)
        }
    }

    func fetchReferenceSuggestions(owner: String, name: String) async -> [(number: Int, title: String, isPR: Bool, isOpen: Bool)] {
        guard let data = try? await performREST(
            path: "/repos/\(owner)/\(name)/issues",
            queryItems: [
                URLQueryItem(name: "state", value: "all"),
                URLQueryItem(name: "sort", value: "updated"),
                URLQueryItem(name: "per_page", value: "25"),
            ]
        ),
        let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            guard let num = item["number"] as? Int,
                  let title = item["title"] as? String else { return nil }
            let isPR = item["pull_request"] != nil
            let isOpen = ((item["state"] as? String) ?? "open").lowercased() == "open"
            return (num, title, isPR, isOpen)
        }
    }

    /// Extracts `#123`, `owner/repo#123`, and `github.com/owner/repo/(issues|pull)/123` references from Markdown/HTML
    /// and hydrates their title, state, and PR/Issue kind so inline Markdown unfurls match `GitHubMarkdown.framework` 100%!
    func hydrateReferencedTargets(
        in texts: [String],
        defaultOwner: String,
        defaultRepo: String,
        existing: [CrossReferenceTarget] = []
    ) async -> [CrossReferenceTarget] {
        var knownMap: [String: CrossReferenceTarget] = [:]
        for t in existing {
            let o = t.repoOwner.isEmpty ? defaultOwner : t.repoOwner
            let r = t.repoName.isEmpty ? defaultRepo : t.repoName
            knownMap["\(o.lowercased())/\(r.lowercased())#\(t.number)"] = t
        }

        var toFetch: [(owner: String, repo: String, number: Int)] = []
        var seenKeys = Set(knownMap.keys)
        let combined = texts.joined(separator: "\n")
        let ns = combined as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        if let urlRx = try? NSRegularExpression(pattern: #"https?://(?:www\.)?github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/(?:issues|pull)/(\d+)"#) {
            for m in urlRx.matches(in: combined, range: fullRange) where m.numberOfRanges >= 4 {
                let o = ns.substring(with: m.range(at: 1))
                let r = ns.substring(with: m.range(at: 2))
                if let n = Int(ns.substring(with: m.range(at: 3))) {
                    let k = "\(o.lowercased())/\(r.lowercased())#\(n)"
                    if seenKeys.insert(k).inserted {
                        toFetch.append((o, r, n))
                    }
                }
            }
        }

        if let crossRx = try? NSRegularExpression(pattern: #"(?<![/\w])([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)#(\d+)\b"#) {
            for m in crossRx.matches(in: combined, range: fullRange) where m.numberOfRanges >= 4 {
                let o = ns.substring(with: m.range(at: 1))
                let r = ns.substring(with: m.range(at: 2))
                if let n = Int(ns.substring(with: m.range(at: 3))) {
                    let k = "\(o.lowercased())/\(r.lowercased())#\(n)"
                    if seenKeys.insert(k).inserted {
                        toFetch.append((o, r, n))
                    }
                }
            }
        }

        if !defaultOwner.isEmpty, !defaultRepo.isEmpty,
           let shortRx = try? NSRegularExpression(pattern: #"(?<![/\w&])#(\d+)\b"#) {
            for m in shortRx.matches(in: combined, range: fullRange) where m.numberOfRanges >= 2 {
                if let n = Int(ns.substring(with: m.range(at: 1))) {
                    let k = "\(defaultOwner.lowercased())/\(defaultRepo.lowercased())#\(n)"
                    if seenKeys.insert(k).inserted {
                        toFetch.append((defaultOwner, defaultRepo, n))
                    }
                }
            }
        }

        let batch = Array(toFetch.prefix(8))
        await withTaskGroup(of: CrossReferenceTarget?.self) { group in
            for req in batch {
                group.addTask {
                    guard let data = try? await self.performREST(path: "/repos/\(req.owner)/\(req.repo)/issues/\(req.number)"),
                          let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let title = d["title"] as? String else {
                        return nil
                    }
                    let isPR = d["pull_request"] != nil
                    let prMeta = d["pull_request"] as? [String: Any]
                    let isMerged = prMeta?["merged_at"] is String
                    let rawState = ((d["state"] as? String) ?? "open").uppercased()
                    return CrossReferenceTarget(
                        repoOwner: req.owner,
                        repoName: req.repo,
                        number: req.number,
                        title: title,
                        isPullRequest: isPR,
                        state: isMerged ? "MERGED" : rawState,
                        stateReason: d["state_reason"] as? String,
                        isDraft: (d["draft"] as? Bool) ?? false
                    )
                }
            }
            for await target in group {
                if let target {
                    knownMap["\(target.repoOwner.lowercased())/\(target.repoName.lowercased())#\(target.number)"] = target
                }
            }
        }
        return Array(knownMap.values)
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
                    bodyHTML: Self.nonEmpty(n["bodyHTML"] as? String),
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

    // MARK: - Inbox Notifications (Native Subject State + Latest Comment Snippet Hydration)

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
            let latestCommentURL = subj["latest_comment_url"] as? String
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
                latestCommentURL: latestCommentURL,
                subjectNumber: num,
                reason: (item["reason"] as? String) ?? "subscribed",
                isUnread: (item["unread"] as? Bool) ?? false,
                isSaved: false,
                isDone: false,
                visualState: initialVisual,
                summaryActorAvatarURL: ownerAvatar,
                summarySubtitle: subjType == "CheckSuite" ? GitHubNotificationThread.inferCheckSuiteSummary(from: title) : nil,
                updatedAt: RelativeTimeFormatter.parseISO8601(item["updated_at"] as? String)
            )
        }

        let hydratable = Array(threads.prefix(20).filter { ($0.subjectType == "PullRequest" || $0.subjectType == "Issue") && ($0.subjectURL != nil || $0.latestCommentURL != nil) })
        await withTaskGroup(of: (String, GitHubNotificationThread.SubjectVisualState?, URL?, String?).self) { group in
            for t in hydratable {
                group.addTask {
                    async let stTask: GitHubNotificationThread.SubjectVisualState? = {
                        guard let sURL = t.subjectURL else { return nil }
                        return await self.resolveNotificationSubjectState(subjectURL: sURL, type: t.subjectType)
                    }()
                    async let commentMetaTask: (URL?, String?) = {
                        guard let cURL = t.latestCommentURL else { return (nil, nil) }
                        return await self.fetchLatestCommentSnippet(url: cURL)
                    }()
                    let st = await stTask
                    let (actorAvatar, snippet) = await commentMetaTask
                    return (t.id, st, actorAvatar, snippet)
                }
            }
            for await (tid, resolvedState, actorAvatar, snippet) in group {
                if let idx = threads.firstIndex(where: { $0.id == tid }) {
                    if let resolvedState { threads[idx].visualState = resolvedState }
                    if let actorAvatar { threads[idx].summaryActorAvatarURL = actorAvatar }
                    if let snippet, !snippet.isEmpty { threads[idx].summarySubtitle = snippet }
                }
            }
        }

        return threads
    }

    private func fetchLatestCommentSnippet(url: String) async -> (URL?, String?) {
        guard let data = try? await performREST(path: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, nil)
        }
        let user = (dict["user"] as? [String: Any]) ?? (dict["author"] as? [String: Any])
        let avatar = (user?["avatar_url"] as? String).flatMap(URL.init(string:))
        let rawBody = (dict["body"] as? String) ?? (dict["title"] as? String) ?? ""
        let oneLine = rawBody
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (avatar, oneLine.isEmpty ? nil : String(oneLine.prefix(110)))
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

    // MARK: - User Status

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

    // MARK: - Global Search, Organizations & Followers/Following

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
        let path = (authToken != nil) ? "/user/orgs" : "/users/\(login)/orgs"
        let data = try await performREST(path: path, bypassCache: bypassCache)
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

    // MARK: - Parsers (GraphQL & REST)

    nonisolated private static func nonEmpty(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    nonisolated static func mapRollupState(_ rawState: String?) -> ChecksStatusRowPill.State? {
        guard let up = rawState?.uppercased(), !up.isEmpty else { return nil }
        return switch up {
        case "SUCCESS": .passing
        case "FAILURE", "ERROR", "TIMED_OUT", "ACTION_REQUIRED", "CANCELLED", "STARTUP_FAILURE": .failing
        case "PENDING", "EXPECTED", "IN_PROGRESS", "QUEUED", "WAITING", "REQUESTED": .pending
        default: nil
        }
    }

    nonisolated static func deriveChecksState(from checkRuns: [GitHubCheckRun]) -> ChecksStatusRowPill.State? {
        guard !checkRuns.isEmpty else { return nil }
        if checkRuns.contains(where: { ["failure", "cancelled", "timed_out", "action_required", "startup_failure"].contains(($0.conclusion ?? "").lowercased()) }) {
            return .failing
        }
        if checkRuns.contains(where: { $0.status.lowercased() != "completed" }) {
            return .pending
        }
        return .passing
    }

    nonisolated static func parseGraphQLRepo(_ n: [String: Any]) -> GitHubRepository? {
        guard let name = n["name"] as? String,
              let owner = (n["owner"] as? [String: Any]),
              let ownerLogin = owner["login"] as? String else { return nil }
        let ownerType = (owner["__typename"] as? String) ?? "User"
        let lang = n["primaryLanguage"] as? [String: Any]
        let defaultRef = n["defaultBranchRef"] as? [String: Any]
        let commitsCount = (((defaultRef?["target"] as? [String: Any])?["history"] as? [String: Any])?["totalCount"] as? Int)
        let releasesConn = n["releases"] as? [String: Any]
        let releasesCount = releasesConn?["totalCount"] as? Int
        let firstReleaseNode = ((releasesConn?["nodes"] as? [[String: Any]]) ?? []).first
        let latestRel: RepositoryRelease? = firstReleaseNode.flatMap { relNode in
            guard let tag = relNode["tagName"] as? String else { return nil }
            let relAuthor = relNode["author"] as? [String: Any]
            let relReactionGroups = (relNode["reactionGroups"] as? [[String: Any]]) ?? []
            return RepositoryRelease(
                id: (relNode["id"] as? String) ?? tag,
                nodeID: relNode["id"] as? String,
                tagName: tag,
                name: nonEmpty(relNode["name"] as? String) ?? tag,
                bodyMarkdown: (relNode["description"] as? String) ?? "",
                bodyHTML: nonEmpty(relNode["descriptionHTML"] as? String),
                authorLogin: (relAuthor?["login"] as? String) ?? ownerLogin,
                authorAvatarURL: (relAuthor?["avatarUrl"] as? String).flatMap(URL.init(string:)),
                publishedAt: RelativeTimeFormatter.parseISO8601(relNode["publishedAt"] as? String),
                isPrerelease: (relNode["isPrerelease"] as? Bool) ?? false,
                isDraft: (relNode["isDraft"] as? Bool) ?? false,
                isLatest: (relNode["isLatest"] as? Bool) ?? true,
                assets: [],
                htmlURL: (relNode["url"] as? String).flatMap(URL.init(string:)),
                reactions: parseGraphQLReactionGroups(relReactionGroups)
            )
        }
        let licInfo = n["licenseInfo"] as? [String: Any]
        let spdx = licInfo?["spdxId"] as? String
        let licName = (spdx != nil && spdx != "NOASSERTION") ? spdx : (licInfo?["name"] as? String)
        let viewerPerm = ((n["viewerPermission"] as? String) ?? "").uppercased()
        let canPush = ["ADMIN", "MAINTAIN", "WRITE"].contains(viewerPerm)
        let existingForkNodes = ((n["forks"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let parentDict = n["parent"] as? [String: Any]
        let parentForkNodes = ((parentDict?["forks"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let existingForkFull = (existingForkNodes.first?["nameWithOwner"] as? String)
            ?? (parentForkNodes.first?["nameWithOwner"] as? String)

        return GitHubRepository(
            nodeID: n["id"] as? String,
            databaseID: n["databaseId"] as? Int,
            ownerLogin: ownerLogin,
            ownerAvatarURL: (owner["avatarUrl"] as? String).flatMap(URL.init(string:)),
            ownerType: ownerType,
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
            hasIssuesEnabled: (n["hasIssuesEnabled"] as? Bool) ?? true,
            hasProjectsEnabled: (n["hasProjectsEnabled"] as? Bool) ?? false,
            forkingAllowed: (n["forkingAllowed"] as? Bool) ?? true,
            isEmptyRepo: (n["isEmpty"] as? Bool) ?? false,
            viewerCanPush: canPush,
            viewerCanAdminister: (n["viewerCanAdminister"] as? Bool) ?? (viewerPerm == "ADMIN"),
            viewerExistingForkFullName: existingForkFull,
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
        let ownerType = (owner["type"] as? String) ?? "User"
        let license = (d["license"] as? [String: Any])?["spdx_id"] as? String
        let parent = (d["parent"] as? [String: Any])?["full_name"] as? String
        let perms = d["permissions"] as? [String: Any]
        let canPush = ((perms?["push"] as? Bool) ?? false) || ((perms?["admin"] as? Bool) ?? false)
        let canAdmin = (perms?["admin"] as? Bool) ?? false
        let repoSize = (d["size"] as? Int) ?? 1

        return GitHubRepository(
            nodeID: d["node_id"] as? String,
            databaseID: d["id"] as? Int,
            ownerLogin: ownerLogin,
            ownerAvatarURL: (owner["avatar_url"] as? String).flatMap(URL.init(string:)),
            ownerType: ownerType,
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
            hasDiscussionsEnabled: (d["has_discussions"] as? Bool) ?? false,
            hasIssuesEnabled: (d["has_issues"] as? Bool) ?? true,
            hasProjectsEnabled: (d["has_projects"] as? Bool) ?? false,
            forkingAllowed: (d["allow_forking"] as? Bool) ?? true,
            isEmptyRepo: repoSize == 0,
            viewerCanPush: canPush,
            viewerCanAdminister: canAdmin
        )
    }

    nonisolated static func parseGraphQLPullRequestNode(_ n: [String: Any]) -> GitHubPullRequestSummary? {
        guard let number = n["number"] as? Int,
              let title = n["title"] as? String,
              let repoDict = n["repository"] as? [String: Any],
              let repoName = repoDict["name"] as? String,
              let ownerDict = repoDict["owner"] as? [String: Any],
              let ownerLogin = ownerDict["login"] as? String else { return nil }

        let author = n["author"] as? [String: Any]
        let labelNodes = ((n["labels"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let labels = labelNodes.compactMap { l -> GitHubLabel? in
            guard let lname = l["name"] as? String else { return nil }
            return GitHubLabel(nodeID: l["id"] as? String, name: lname, colorHex: (l["color"] as? String) ?? "2f81f7")
        }
        let commitsDict = n["commits"] as? [String: Any]
        let commitsCount = (commitsDict?["totalCount"] as? Int) ?? 1
        let lastCommitNode = ((commitsDict?["nodes"] as? [[String: Any]]) ?? []).last
        let rollupStateRaw = (((lastCommitNode?["commit"] as? [String: Any])?["statusCheckRollup"] as? [String: Any])?["state"] as? String)
        let reactionGroups = (n["reactionGroups"] as? [[String: Any]]) ?? []

        return GitHubPullRequestSummary(
            nodeID: n["id"] as? String,
            repoOwner: ownerLogin,
            repoName: repoName,
            repoOwnerAvatarURL: (ownerDict["avatarUrl"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://github.com/\(ownerLogin).png?size=96"),
            repoIsOrganization: ((ownerDict["__typename"] as? String) ?? "") == "Organization",
            number: number,
            title: title,
            state: ((n["state"] as? String) ?? "OPEN").uppercased(),
            isDraft: (n["isDraft"] as? Bool) ?? false,
            authorLogin: (author?["login"] as? String) ?? "ghost",
            authorAvatarURL: (author?["avatarUrl"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (n["authorAssociation"] as? String) ?? "NONE",
            bodyMarkdown: (n["body"] as? String) ?? "",
            bodyHTML: nonEmpty(n["bodyHTML"] as? String),
            baseRefName: (n["baseRefName"] as? String) ?? "main",
            headRefName: (n["headRefName"] as? String) ?? "head",
            headOwnerLogin: ((n["headRepositoryOwner"] as? [String: Any])?["login"] as? String),
            labels: labels,
            commentCount: (n["totalCommentsCount"] as? Int) ?? 0,
            changedFiles: (n["changedFiles"] as? Int) ?? 0,
            additions: (n["additions"] as? Int) ?? 0,
            deletions: (n["deletions"] as? Int) ?? 0,
            commitsCount: commitsCount,
            checksState: mapRollupState(rollupStateRaw),
            reviewDecision: n["reviewDecision"] as? String,
            mergeableState: n["mergeStateStatus"] as? String,
            viewerCanMerge: false,
            createdAt: RelativeTimeFormatter.parseISO8601(n["createdAt"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(n["updatedAt"] as? String),
            mergedAt: RelativeTimeFormatter.parseISO8601(n["mergedAt"] as? String),
            reactions: parseGraphQLReactionGroups(reactionGroups)
        )
    }

    nonisolated static func parseGraphQLPullRequestDetail(
        _ n: [String: Any],
        repoDict: [String: Any],
        ownerFallback: String,
        repoFallback: String
    ) -> GitHubPullRequestSummary? {
        guard let number = n["number"] as? Int,
              let title = n["title"] as? String else { return nil }
        let ownerDict = repoDict["owner"] as? [String: Any]
        let ownerLogin = (ownerDict?["login"] as? String) ?? ownerFallback
        let author = n["author"] as? [String: Any]
        let labelNodes = ((n["labels"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let labels = labelNodes.compactMap { l -> GitHubLabel? in
            guard let lname = l["name"] as? String else { return nil }
            return GitHubLabel(nodeID: l["id"] as? String, name: lname, colorHex: (l["color"] as? String) ?? "2f81f7")
        }
        let commitsDict = n["commits"] as? [String: Any]
        let commitsCount = (commitsDict?["totalCount"] as? Int) ?? 1
        let lastCommitNode = ((commitsDict?["nodes"] as? [[String: Any]]) ?? []).last
        let rollupStateRaw = (((lastCommitNode?["commit"] as? [String: Any])?["statusCheckRollup"] as? [String: Any])?["state"] as? String)

        let closingNodes = ((n["closingIssuesReferences"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let closingIssues = closingNodes.compactMap { Self.parseGraphQLCrossRefTarget($0, isPRFallback: false) }

        let reactionGroups = (n["reactionGroups"] as? [[String: Any]]) ?? []
        let isMerged = (n["merged"] as? Bool) ?? false
        let rawState = ((n["state"] as? String) ?? "OPEN").uppercased()
        let mergeStatus = ((n["mergeStateStatus"] as? String) ?? "").uppercased()
        let canUpdate = (n["viewerCanUpdate"] as? Bool) ?? false
        let canMerge = (canUpdate || ((n["viewerCanMergeAsAdmin"] as? Bool) ?? false))
            && ((n["mergeable"] as? String) == "MERGEABLE")
            && (mergeStatus == "CLEAN" || mergeStatus == "HAS_HOOKS" || mergeStatus == "UNSTABLE")

        let headOwner = (n["headRepositoryOwner"] as? [String: Any])?["login"] as? String
        let headRef = (n["headRefName"] as? String) ?? "head"
        let displayHead = (headOwner != nil && headOwner?.caseInsensitiveCompare(ownerLogin) != .orderedSame)
            ? "\(headOwner!):\(headRef)"
            : headRef
        let displayBase = (headOwner != nil && headOwner?.caseInsensitiveCompare(ownerLogin) != .orderedSame)
            ? "\(ownerLogin):\((n["baseRefName"] as? String) ?? "main")"
            : ((n["baseRefName"] as? String) ?? "main")

        return GitHubPullRequestSummary(
            nodeID: n["id"] as? String,
            repoOwner: ownerLogin,
            repoName: repoFallback,
            repoOwnerAvatarURL: (ownerDict?["avatarUrl"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://github.com/\(ownerLogin).png?size=96"),
            repoIsOrganization: ((ownerDict?["__typename"] as? String) ?? "") == "Organization",
            number: number,
            title: title,
            state: isMerged ? "MERGED" : rawState,
            isDraft: (n["isDraft"] as? Bool) ?? false,
            authorLogin: (author?["login"] as? String) ?? "ghost",
            authorAvatarURL: (author?["avatarUrl"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (n["authorAssociation"] as? String) ?? "NONE",
            bodyMarkdown: (n["body"] as? String) ?? "",
            bodyHTML: nonEmpty(n["bodyHTML"] as? String),
            baseRefName: displayBase,
            headRefName: displayHead,
            headOwnerLogin: headOwner,
            labels: labels,
            commentCount: (n["totalCommentsCount"] as? Int) ?? 0,
            changedFiles: (n["changedFiles"] as? Int) ?? 0,
            additions: (n["additions"] as? Int) ?? 0,
            deletions: (n["deletions"] as? Int) ?? 0,
            commitsCount: commitsCount,
            checksState: mapRollupState(rollupStateRaw),
            reviewDecision: n["reviewDecision"] as? String,
            mergeableState: mergeStatus,
            viewerCanMerge: canMerge,
            createdAt: RelativeTimeFormatter.parseISO8601(n["createdAt"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(n["updatedAt"] as? String),
            reactions: parseGraphQLReactionGroups(reactionGroups),
            closingIssues: closingIssues,
            viewerCanUpdate: canUpdate
        )
    }

    nonisolated static func parseGraphQLIssueDetail(
        _ n: [String: Any],
        repoDict: [String: Any],
        ownerFallback: String,
        repoFallback: String
    ) -> GitHubIssueSummary? {
        guard let number = n["number"] as? Int,
              let title = n["title"] as? String else { return nil }
        let ownerDict = repoDict["owner"] as? [String: Any]
        let ownerLogin = (ownerDict?["login"] as? String) ?? ownerFallback
        let author = n["author"] as? [String: Any]
        let labelNodes = ((n["labels"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let labels = labelNodes.compactMap { l -> GitHubLabel? in
            guard let lname = l["name"] as? String else { return nil }
            return GitHubLabel(nodeID: l["id"] as? String, name: lname, colorHex: (l["color"] as? String) ?? "2f81f7")
        }
        let linkedPRNodes = ((n["closedByPullRequestsReferences"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
        let linkedPRs = linkedPRNodes.compactMap { Self.parseGraphQLCrossRefTarget($0, isPRFallback: true) }
        let reactionGroups = (n["reactionGroups"] as? [[String: Any]]) ?? []

        return GitHubIssueSummary(
            nodeID: n["id"] as? String,
            repoOwner: ownerLogin,
            repoName: repoFallback,
            repoOwnerAvatarURL: (ownerDict?["avatarUrl"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://github.com/\(ownerLogin).png?size=96"),
            number: number,
            title: title,
            state: ((n["state"] as? String) ?? "OPEN").uppercased(),
            stateReason: n["stateReason"] as? String,
            authorLogin: (author?["login"] as? String) ?? "ghost",
            authorAvatarURL: (author?["avatarUrl"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (n["authorAssociation"] as? String) ?? "NONE",
            bodyMarkdown: (n["body"] as? String) ?? "",
            bodyHTML: nonEmpty(n["bodyHTML"] as? String),
            labels: labels,
            commentCount: ((n["comments"] as? [String: Any])?["totalCount"] as? Int) ?? 0,
            createdAt: RelativeTimeFormatter.parseISO8601(n["createdAt"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(n["updatedAt"] as? String),
            reactions: parseGraphQLReactionGroups(reactionGroups),
            linkedPullRequests: linkedPRs,
            viewerCanUpdate: (n["viewerCanUpdate"] as? Bool) ?? false
        )
    }

    nonisolated static func parseGraphQLCrossRefTarget(_ d: [String: Any], isPRFallback: Bool) -> CrossReferenceTarget? {
        guard let num = d["number"] as? Int,
              let title = d["title"] as? String else { return nil }
        let repo = d["repository"] as? [String: Any]
        let rName = (repo?["name"] as? String) ?? ""
        let rOwner = ((repo?["owner"] as? [String: Any])?["login"] as? String) ?? ""
        let typename = (d["__typename"] as? String) ?? (isPRFallback ? "PullRequest" : "Issue")
        let isPR = typename == "PullRequest"
        let isMerged = (d["merged"] as? Bool) ?? false
        let rawState = ((d["state"] as? String) ?? "OPEN").uppercased()
        return CrossReferenceTarget(
            repoOwner: rOwner,
            repoName: rName,
            number: num,
            title: title,
            isPullRequest: isPR,
            state: isMerged ? "MERGED" : rawState,
            stateReason: d["stateReason"] as? String,
            isDraft: (d["isDraft"] as? Bool) ?? false
        )
    }

    nonisolated static func parseGraphQLReactionGroups(_ groups: [[String: Any]]) -> [ReactionSummary] {
        groups.compactMap { g in
            guard let content = g["content"] as? String else { return nil }
            let count = ((g["reactors"] as? [String: Any])?["totalCount"] as? Int) ?? 0
            guard count > 0 else { return nil }
            return ReactionSummary(
                content: content,
                count: count,
                viewerHasReacted: (g["viewerHasReacted"] as? Bool) ?? false
            )
        }
    }

    nonisolated static func parseGraphQLTimelineNodes(
        _ nodes: [[String: Any]],
        fallbackRepoFullName: String
    ) -> [TimelineItem] {
        var items: [TimelineItem] = []
        for (idx, n) in nodes.enumerated() {
            let typename = (n["__typename"] as? String) ?? ""
            let id = (n["id"] as? String) ?? "gql-tl-\(idx)"
            let actor = ((n["actor"] as? [String: Any])?["login"] as? String)
                ?? ((n["author"] as? [String: Any])?["login"] as? String)
                ?? "github-actions"
            let createdAt = RelativeTimeFormatter.parseISO8601(n["createdAt"] as? String)

            switch typename {
            case "IssueComment":
                let authorDict = n["author"] as? [String: Any]
                let groups = (n["reactionGroups"] as? [[String: Any]]) ?? []
                items.append(
                    TimelineItem(
                        id: id,
                        payload: .comment(
                            id: id,
                            databaseID: n["databaseId"] as? Int,
                            nodeID: n["id"] as? String,
                            author: (authorDict?["login"] as? String) ?? actor,
                            avatarURL: (authorDict?["avatarUrl"] as? String).flatMap(URL.init(string:)),
                            association: (n["authorAssociation"] as? String) ?? "NONE",
                            body: (n["body"] as? String) ?? "",
                            bodyHTML: nonEmpty(n["bodyHTML"] as? String),
                            createdAt: createdAt,
                            reactions: parseGraphQLReactionGroups(groups),
                            viewerCanUpdate: (n["viewerCanUpdate"] as? Bool) ?? false,
                            viewerCanDelete: (n["viewerCanDelete"] as? Bool) ?? false
                        )
                    )
                )
            case "PullRequestCommit":
                if let commit = n["commit"] as? [String: Any] {
                    let fullOID = (commit["oid"] as? String) ?? ""
                    let shortOID = (commit["abbreviatedOid"] as? String) ?? String(fullOID.prefix(7))
                    let msg = (commit["messageHeadline"] as? String) ?? "Commit"
                    let avatar = ((commit["author"] as? [String: Any])?["avatarUrl"] as? String).flatMap(URL.init(string:))
                    let rollupRaw = ((commit["statusCheckRollup"] as? [String: Any])?["state"] as? String)
                    items.append(
                        TimelineItem(
                            id: id,
                            payload: .commit(
                                sha: shortOID,
                                fullSHA: fullOID.isEmpty ? nil : fullOID,
                                message: msg,
                                authorAvatarURL: avatar,
                                checkState: mapRollupState(rollupRaw),
                                createdAt: RelativeTimeFormatter.parseISO8601(commit["committedDate"] as? String)
                            )
                        )
                    )
                }
            case "PullRequestReview":
                let authorDict = n["author"] as? [String: Any]
                let state = ((n["state"] as? String) ?? "COMMENTED").uppercased()
                let body = (n["body"] as? String) ?? ""
                if state != "PENDING" && (!body.isEmpty || state == "APPROVED" || state == "CHANGES_REQUESTED") {
                    items.append(
                        TimelineItem(
                            id: id,
                            payload: .review(
                                author: (authorDict?["login"] as? String) ?? actor,
                                avatarURL: (authorDict?["avatarUrl"] as? String).flatMap(URL.init(string:)),
                                state: state,
                                body: body,
                                bodyHTML: nonEmpty(n["bodyHTML"] as? String),
                                createdAt: createdAt
                            )
                        )
                    )
                }
            case "RenamedTitleEvent":
                if let prev = n["previousTitle"] as? String, let curr = n["currentTitle"] as? String {
                    items.append(TimelineItem(id: id, payload: .renamedTitle(actor: actor, previousTitle: prev, currentTitle: curr, createdAt: createdAt)))
                }
            case "HeadRefForcePushedEvent":
                let branch = ((n["ref"] as? [String: Any])?["name"] as? String) ?? "head"
                let beforeSHA = ((n["beforeCommit"] as? [String: Any])?["abbreviatedOid"] as? String) ?? "before"
                let afterSHA = ((n["afterCommit"] as? [String: Any])?["abbreviatedOid"] as? String) ?? "after"
                items.append(TimelineItem(id: id, payload: .forcePushed(actor: actor, branchName: branch, beforeSHA: beforeSHA, afterSHA: afterSHA, createdAt: createdAt)))
            case "LabeledEvent", "UnlabeledEvent":
                if let lbl = n["label"] as? [String: Any], let lname = lbl["name"] as? String {
                    let labelModel = GitHubLabel(nodeID: lbl["id"] as? String, name: lname, colorHex: (lbl["color"] as? String) ?? "2f81f7")
                    items.append(TimelineItem(id: id, payload: .labeled(actor: actor, label: labelModel, isRemoved: typename == "UnlabeledEvent", createdAt: createdAt)))
                }
            case "AssignedEvent", "UnassignedEvent":
                if let assignee = (n["assignee"] as? [String: Any])?["login"] as? String {
                    items.append(TimelineItem(id: id, payload: .assigned(actor: actor, assignee: assignee, isUnassigned: typename == "UnassignedEvent", createdAt: createdAt)))
                }
            case "CrossReferencedEvent":
                if let src = n["source"] as? [String: Any],
                   let parsedTarget = parseGraphQLCrossRefTarget(src, isPRFallback: false) {
                    items.append(
                        TimelineItem(
                            id: id,
                            payload: .crossReferenced(
                                actor: actor,
                                sourceRepo: parsedTarget.repoFullName.isEmpty ? fallbackRepoFullName : parsedTarget.repoFullName,
                                sourceNumber: parsedTarget.number,
                                sourceTitle: parsedTarget.title,
                                isPR: parsedTarget.isPullRequest,
                                state: parsedTarget.state,
                                isDraft: parsedTarget.isDraft,
                                willCloseTarget: (n["willCloseTarget"] as? Bool) ?? false,
                                createdAt: createdAt
                            )
                        )
                    )
                }
            case "ConnectedEvent", "DisconnectedEvent":
                if let subj = n["subject"] as? [String: Any],
                   let parsedTarget = parseGraphQLCrossRefTarget(subj, isPRFallback: false) {
                    items.append(
                        TimelineItem(
                            id: id,
                            payload: .connectedReference(
                                actor: actor,
                                target: parsedTarget,
                                isUnlinked: typename == "DisconnectedEvent",
                                createdAt: createdAt
                            )
                        )
                    )
                }
            case "ReferencedEvent":
                if let commit = n["commit"] as? [String: Any],
                   let sha = commit["abbreviatedOid"] as? String {
                    let crepo = n["commitRepository"] as? [String: Any]
                    let rName = (crepo?["name"] as? String) ?? ""
                    let rOwner = ((crepo?["owner"] as? [String: Any])?["login"] as? String) ?? ""
                    let full = (!rOwner.isEmpty && !rName.isEmpty) ? "\(rOwner)/\(rName)" : fallbackRepoFullName
                    items.append(TimelineItem(id: id, payload: .referencedByCommit(actor: actor, commitSHA: sha, repoFullName: full, createdAt: createdAt)))
                }
            case "ClosedEvent":
                items.append(TimelineItem(id: id, payload: .stateChange(actor: actor, action: "closed", createdAt: createdAt)))
            case "ReopenedEvent":
                items.append(TimelineItem(id: id, payload: .stateChange(actor: actor, action: "reopened", createdAt: createdAt)))
            case "MergedEvent":
                items.append(TimelineItem(id: id, payload: .stateChange(actor: actor, action: "merged", createdAt: createdAt)))
            default:
                break
            }
        }
        return items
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
            nodeID: r["node_id"] as? String,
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
            htmlURL: (r["html_url"] as? String).flatMap(URL.init(string:)),
            reactions: parseReactions(r["reactions"])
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
            bodyHTML: nonEmpty(d["body_html"] as? String),
            labels: parseLabels(d["labels"]),
            commentCount: (d["comments"] as? Int) ?? 0,
            createdAt: RelativeTimeFormatter.parseISO8601(d["created_at"] as? String),
            updatedAt: RelativeTimeFormatter.parseISO8601(d["updated_at"] as? String),
            reactions: parseReactions(d["reactions"])
        )
    }

    /// Never hardcodes `checksState: .passing` when REST `/search/issues` lacks status rollup!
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
            checksState: nil,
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
        let baseOwnerDict = baseRepo?["owner"] as? [String: Any]
        let owner = (baseOwnerDict?["login"] as? String) ?? ownerFallback
        let repo = (baseRepo?["name"] as? String) ?? repoFallback
        let isOrg = ((baseOwnerDict?["type"] as? String) ?? "") == "Organization"
        let isMerged = (d["merged"] as? Bool) ?? false
        let rawState = ((d["state"] as? String) ?? "open").uppercased()
        let mergeableState = (d["mergeable_state"] as? String)?.uppercased()

        let baseRefOnly = (base?["ref"] as? String) ?? "main"
        let headRefOnly = (head?["ref"] as? String) ?? "branch"
        let headUserLogin = (head?["user"] as? [String: Any])?["login"] as? String
        let isCrossFork = headUserLogin != nil && headUserLogin?.caseInsensitiveCompare(owner) != .orderedSame

        return GitHubPullRequestSummary(
            nodeID: d["node_id"] as? String,
            repoOwner: owner,
            repoName: repo,
            repoOwnerAvatarURL: (baseOwnerDict?["avatar_url"] as? String).flatMap(URL.init(string:))
                ?? URL(string: "https://github.com/\(owner).png?size=96"),
            repoIsOrganization: isOrg,
            number: (d["number"] as? Int) ?? 0,
            title: (d["title"] as? String) ?? "",
            state: isMerged ? "MERGED" : rawState,
            isDraft: (d["draft"] as? Bool) ?? false,
            authorLogin: (user?["login"] as? String) ?? "ghost",
            authorAvatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
            authorAssociation: (d["author_association"] as? String) ?? "NONE",
            bodyMarkdown: (d["body"] as? String) ?? "",
            bodyHTML: nonEmpty(d["body_html"] as? String),
            baseRefName: isCrossFork ? ((base?["label"] as? String) ?? baseRefOnly) : baseRefOnly,
            headRefName: isCrossFork ? ((head?["label"] as? String) ?? headRefOnly) : headRefOnly,
            headOwnerLogin: headUserLogin,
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
            databaseID: d["id"] as? Int,
            name: name,
            workflowName: ((d["app"] as? [String: Any])?["name"] as? String),
            status: (d["status"] as? String) ?? "completed",
            conclusion: d["conclusion"] as? String,
            detailsURL: (d["html_url"] as? String).flatMap(URL.init(string:)),
            durationSeconds: dur
        )
    }

    nonisolated static func parseTimelineEvents(
        from data: Data?,
        headCommitSHA: String = "",
        headChecksState: ChecksStatusRowPill.State? = nil
    ) -> [TimelineItem] {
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
                            databaseID: ev["id"] as? Int,
                            nodeID: ev["node_id"] as? String,
                            author: (user?["login"] as? String) ?? actorLogin,
                            avatarURL: (user?["avatar_url"] as? String).flatMap(URL.init(string:)),
                            association: (ev["author_association"] as? String) ?? "NONE",
                            body: (ev["body"] as? String) ?? "",
                            bodyHTML: nonEmpty(ev["body_html"] as? String),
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
                let after = String(((ev["commit_id"] as? String) ?? "head").prefix(7))
                items.append(
                    TimelineItem(
                        id: uid,
                        payload: .forcePushed(actor: actorLogin, branchName: "head", beforeSHA: "previous", afterSHA: after, createdAt: createdAt)
                    )
                )
            case "committed":
                let fullSHA = (ev["sha"] as? String) ?? ""
                let sha = String(fullSHA.prefix(7))
                let msg = ((ev["message"] as? String) ?? "").components(separatedBy: "\n").first ?? "Commit"
                let checkForCommit: ChecksStatusRowPill.State? = (!headCommitSHA.isEmpty && fullSHA.hasPrefix(headCommitSHA.prefix(7)))
                    ? headChecksState
                    : nil
                items.append(
                    TimelineItem(
                        id: uid,
                        payload: .commit(
                            sha: sha,
                            fullSHA: fullSHA.isEmpty ? nil : fullSHA,
                            message: msg,
                            authorAvatarURL: nil,
                            checkState: checkForCommit,
                            createdAt: createdAt
                        )
                    )
                )
            case "labeled", "unlabeled":
                if let lbl = ev["label"] as? [String: Any], let name = lbl["name"] as? String {
                    let color = (lbl["color"] as? String) ?? "2f81f7"
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .labeled(
                                actor: actorLogin,
                                label: GitHubLabel(nodeID: nil, name: name, colorHex: color),
                                isRemoved: eventType == "unlabeled",
                                createdAt: createdAt
                            )
                        )
                    )
                }
            case "assigned", "unassigned":
                if let assignee = (ev["assignee"] as? [String: Any])?["login"] as? String {
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .assigned(actor: actorLogin, assignee: assignee, isUnassigned: eventType == "unassigned", createdAt: createdAt)
                        )
                    )
                }
            case "cross-referenced":
                if let srcIssue = ((ev["source"] as? [String: Any])?["issue"] as? [String: Any]),
                   let num = srcIssue["number"] as? Int,
                   let title = srcIssue["title"] as? String {
                    let (o, r) = parseOwnerAndRepo(from: srcIssue["repository_url"] as? String)
                    let isPR = srcIssue["pull_request"] != nil
                    let prMeta = srcIssue["pull_request"] as? [String: Any]
                    let isMerged = prMeta?["merged_at"] is String
                    let rawState = ((srcIssue["state"] as? String) ?? "open").uppercased()
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .crossReferenced(
                                actor: actorLogin,
                                sourceRepo: o.isEmpty ? "" : "\(o)/\(r)",
                                sourceNumber: num,
                                sourceTitle: title,
                                isPR: isPR,
                                state: isMerged ? "MERGED" : rawState,
                                isDraft: (srcIssue["draft"] as? Bool) ?? false,
                                createdAt: createdAt
                            )
                        )
                    )
                }
            case "referenced":
                if let commitID = ev["commit_id"] as? String, !commitID.isEmpty {
                    let (o, r) = parseOwnerAndRepo(from: ev["commit_url"] as? String)
                    items.append(
                        TimelineItem(
                            id: uid,
                            payload: .referencedByCommit(
                                actor: actorLogin,
                                commitSHA: String(commitID.prefix(7)),
                                repoFullName: o.isEmpty ? "" : "\(o)/\(r)",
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
                            bodyHTML: nonEmpty(ev["body_html"] as? String),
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
            bodyHTML: nonEmpty(n["bodyHTML"] as? String),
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
        case ":question:": "❓"
        default: "💬"
        }
    }
}
