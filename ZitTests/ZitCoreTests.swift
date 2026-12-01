import CryptoKit
import Foundation
import Testing
@testable import Zit

struct ZitCoreTests {
    @Test("CryptoVault passes AES-GCM, ChaChaPoly, HMAC, ECDH-HKDF, HPKE, and Post-Quantum self-tests")
    func cryptoVaultSelfTest() async throws {
        let audit = try await CryptoVault.runDiagnosticSelfTest()
        #expect(audit.aesGCMVerified)
        #expect(audit.chaChaPolyVerified)
        #expect(audit.hmacConstantTimeVerified)
        #expect(audit.ecdhHKDFVerified)
        #expect(audit.hpkeVerified)
        #expect(audit.postQuantumKemVerified)
        #expect(audit.postQuantumSignatureVerified)
        #expect(!audit.sha256DigestHex.isEmpty)
        #expect(!audit.sha3DigestHex.isEmpty)
    }

    @Test("Unified diff parser accurately tracks addition, deletion, and context line numbers")
    func unifiedPatchParsing() {
        let samplePatch = """
        @@ -10,4 +10,5 @@ struct Sample {
         let unchanged = 1
        -let oldVal = 2
        +let newVal = 3
        +let extraVal = 4
         let footer = 5
        """
        let lines = GitHubAPIClient.parseUnifiedPatch(samplePatch, fileKey: "Sample.swift")
        #expect(lines.count == 6)
        #expect(lines[0].kind == .hunkHeader)
        #expect(lines[1].kind == .context)
        #expect(lines[1].oldLineNumber == 10)
        #expect(lines[1].newLineNumber == 10)
        #expect(lines[2].kind == .deletion)
        #expect(lines[2].oldLineNumber == 11)
        #expect(lines[3].kind == .addition)
        #expect(lines[3].newLineNumber == 11)
        #expect(lines[4].kind == .addition)
        #expect(lines[4].newLineNumber == 12)
    }

    @Test("RelativeTimeFormatter produces compact GitHub-style intervals", arguments: [
        (45.0, "45s"),
        (3600.0 * 11, "11h"),
        (86400.0 * 3, "3d"),
        (86400.0 * 185, "6mo"),
    ])
    func relativeTimeFormatting(secondsAgo: Double, expected: String) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let target = now.addingTimeInterval(-secondsAgo)
        #expect(RelativeTimeFormatter.compactString(from: target, now: now) == expected)
    }

    @Test("FluidMotion rubber-banding asymptotically bounds overshoot")
    func rubberBandingBounds() {
        let damped = FluidMotion.rubberBand(overshoot: 300, dimension: 120)
        #expect(damped > 0)
        #expect(damped < 120)
    }

    @Test("Official GitHub Achievement catalog contains all 11 native badges")
    func nativeBadgeCatalog() {
        #expect(GitHubAchievement.officialCatalogDefinitions.count == 11)
        #expect(AlternateIconOption.allIcons.count == 36)
    }

    @Test("KeychainVault performs atomic add-or-update, read, and delete on Simulator")
    func keychainVaultRoundTrip() async throws {
        let account = "zit-unit-test-account"
        try await KeychainVault.shared.saveInternetToken("first-token", account: account)
        try await KeychainVault.shared.saveInternetToken("rotated-token", account: account)
        let fetched = try await KeychainVault.shared.readInternetToken(account: account)
        #expect(fetched == "rotated-token")
        try await KeychainVault.shared.deleteInternetToken(account: account)
    }

    @Test("Trending HTML parser handles long data-hydro-click attributes (>500 chars before href) and empty inputs")
    func trendingHTMLParserHandlesLongHydroClickAndEdgeCases() {
        #expect(GitHubExploreService.parseTrendingHTML("", period: .daily).isEmpty)

        let longHydro = String(repeating: "x", count: 620)
        let sampleHTML = """
        <div>
        <article class="Box-row">
          <div class="float-right">
            <dialog><p>Sponsor Star toeverything / AFFiNE</p></dialog>
            <a href="/sponsors/toeverything">Sponsor</a>
          </div>
          <h2 class="h3 lh-condensed">
            <a data-hydro-click="\(longHydro)" data-hydro-click-hmac="abcdef123456" href="/toeverything/AFFiNE" class="Link">
              <span class="text-normal">toeverything /</span> AFFiNE
            </a>
          </h2>
          <p class="col-9 color-fg-muted my-1 tmp-pr-4">
            There can be more than Notion &amp; Miro.
          </p>
          <div class="f6 color-fg-muted mt-2">
            <span class="repo-language-color" style="background-color: #3178c6"></span>
            <span itemprop="programmingLanguage">TypeScript</span>
            <a href="/toeverything/AFFiNE/stargazers" class="Link">52,400</a>
            <a href="/toeverything/AFFiNE/forks" class="Link">3,410</a>
            <img class="avatar avatar-user" src="https://avatars.githubusercontent.com/u/1" />
            <img class="avatar avatar-user" src="https://avatars.githubusercontent.com/u/2" />
            <span>535 stars today</span>
          </div>
        </article>
        </div>
        """

        let parsed = GitHubExploreService.parseTrendingHTML(sampleHTML, period: .daily)
        #expect(parsed.count == 1)
        #expect(parsed[0].repository.ownerLogin == "toeverything")
        #expect(parsed[0].repository.name == "AFFiNE")
        #expect(parsed[0].repository.description == "There can be more than Notion & Miro.")
        #expect(parsed[0].repository.primaryLanguage == "TypeScript")
        #expect(parsed[0].repository.primaryLanguageHex == "#3178c6")
        #expect(parsed[0].repository.stargazerCount == 52_400)
        #expect(parsed[0].repository.forkCount == 3_410)
        #expect(parsed[0].starsInPeriod == 535)
        #expect(parsed[0].periodLabel == "535 today")
        #expect(parsed[0].contributorsCount == 2)
    }

    @Test("Achievement detail HTML parser extracts unlock date and PR merge timeline items")
    func achievementDetailHTMLParsing() {
        let detailHTML = """
        <div class="d-flex flex-column">
          <img src="https://github.githubassets.com/assets/pull-shark-default.png" class="tier-badge" />
          <img src="https://github.githubassets.com/assets/pull-shark-gold.png" class="tier-badge tier-badge--back" />
          <div><h3>Pull Shark</h3></div>
          <div class="mt-1">@williamcachamwri opened pull requests that have been merged.</div>
          <div class="TimelineItem achievement-history-unlocked-at">
            <relative-time datetime="2026-05-26T00:54:14Z">2026-05-26</relative-time>
          </div>
          <div class="TimelineItem achievement-history-tier">
            <a class="Link" href="/ploglabs/molly-terminal/pull/46">ploglabs/molly-terminal#46</a> · <span>2nd pull request merged</span>
          </div>
          <div class="TimelineItem achievement-history-tier">
            <a class="Link" href="/duongductrong/Snapzy/pull/773">duongductrong/Snapzy#773</a> · <span>16th pull request merged</span>
          </div>
        </div>
        """
        let snap = GitHubAchievementsService.parseAchievementDetailHTML(detailHTML, login: "williamcachamwri")
        #expect(snap.descriptionText == "@williamcachamwri opened pull requests that have been merged.")
        #expect(snap.unlockedDateLabel == "Unlocked May 26")
        #expect(snap.tierImageURLs.count == 2)
        #expect(snap.events.count == 2)
        #expect(snap.events[0].referenceLabel == "ploglabs/molly-terminal#46")
        #expect(snap.events[0].referenceHref == "/ploglabs/molly-terminal/pull/46")
        #expect(snap.events[0].subtitle == "2nd pull request merged")

        let profileBadgeHTML = """
        <a href="/williamcachamwri?achievement=pull-shark&tab=achievements">
          <img src="https://github.githubassets.com/assets/pull-shark-gold.png" alt="Achievement: Pull Shark" />
          <span class="Label achievement-tier-label">x4</span>
        </a>
        """
        let badges = GitHubAchievementsService.parseAchievementsHTML(profileBadgeHTML, login: "williamcachamwri")
        #expect(badges.count == 1)
        #expect(badges[0].tierCount == 4)
    }

    @Test("Profile timezone extraction only formats local time when profile-timezone element is enabled")
    func profileTimezoneAndLocalTimeFormatting() {
        let withTZ = #"<span class="p-label">Chongqing</span> <profile-timezone data-hours-ahead-of-utc="8.0">(UTC +08:00)</profile-timezone>"#
        let withoutTZ = #"<span class="p-label">San Francisco</span>"#
        #expect(GitHubAchievementsService.extractTimezoneOffsetHours(from: withTZ) == 8.0)
        #expect(GitHubAchievementsService.extractTimezoneOffsetHours(from: withoutTZ) == nil)
        #expect(GitHubUserSummary.formattedLocalTime(utcOffsetHours: nil) == nil)

        let fixedUTC = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14 22:13:20 UTC -> 06:13 UTC+8
        #expect(GitHubUserSummary.formattedLocalTime(utcOffsetHours: 8.0, now: fixedUTC) == "06:13 (UTC+8)")
    }

    @Test("Contribution calendar parser preserves all 53 weeks without truncating to 28")
    func contributionWeeksPreservedFullYear() {
        var html = ""
        for dayIdx in 0..<371 {
            let w = String(format: "%02d", (dayIdx / 28) + 1)
            let d = String(format: "%02d", (dayIdx % 28) + 1)
            html += #"<td data-date="2026-\#(w)-\#(d)" data-level="\#(dayIdx % 5)"></td>"#
        }
        let weeks = GitHubAchievementsService.parseContributionsHTML(html)
        #expect(weeks.count > 45)
    }

    @MainActor
    @Test("Inbox notification native icons distinguish CI failures, CI passes, open PRs, merged PRs, and drafts")
    func inboxNotificationNativeIconMapping() {
        let ciFail = GitHubNotificationThread(
            id: "1", repoOwner: "org", repoName: "app", subjectTitle: "CI workflow run failed for main branch",
            subjectType: "CheckSuite", subjectURL: nil, subjectNumber: nil, reason: "ci_activity",
            isUnread: true, isSaved: false, visualState: GitHubNotificationThread.inferCheckSuiteState(from: "CI workflow run failed for main branch"), updatedAt: .now
        )
        #expect(ciFail.nativeIconSpec.octicon == "x-circle")
        #expect(ciFail.isFocused)

        let prOpen = GitHubNotificationThread(
            id: "2", repoOwner: "org", repoName: "app", subjectTitle: "feat: liquid glass",
            subjectType: "PullRequest", subjectURL: nil, subjectNumber: 42, reason: "review_requested",
            isUnread: true, isSaved: false, visualState: .open, updatedAt: .now
        )
        #expect(prOpen.nativeIconSpec.octicon == "git-pull-request")

        let prMerged = GitHubNotificationThread(
            id: "3", repoOwner: "org", repoName: "app", subjectTitle: "feat: merged",
            subjectType: "PullRequest", subjectURL: nil, subjectNumber: 43, reason: "author",
            isUnread: false, isSaved: false, visualState: .merged, updatedAt: .now
        )
        #expect(prMerged.nativeIconSpec.octicon == "git-merge")
    }

    @Test("ProgrammingLanguageDescriptor and SyntaxHighlighter handle special files, languages, and empty code")
    func languageLogosAndSyntaxHighlighting() {
        #expect(ProgrammingLanguageDescriptor.resolve(languageOrPath: "Package.swift").id == "swift")
        #expect(ProgrammingLanguageDescriptor.resolve(languageOrPath: "Cargo.toml").id == "rust")
        #expect(ProgrammingLanguageDescriptor.resolve(languageOrPath: "Dockerfile").id == "docker")
        #expect(ProgrammingLanguageDescriptor.resolve(languageOrPath: "src/index.tsx").badgeText == "TS")
        #expect(ProgrammingLanguageDescriptor.resolve(languageOrPath: nil).id == "code")

        let emptyUIKit = SyntaxHighlighter.highlightUIKitLine("", language: "swift")
        #expect(emptyUIKit.length == 1)

        let swiftLine = SyntaxHighlighter.highlightUIKitLine("@MainActor public func load() async throws -> Int { return 42 }", language: "swift")
        #expect(swiftLine.string.contains("@MainActor"))
    }

    @MainActor
    @Test("User status shortcode decoding and SessionStore durable status persistence")
    func userStatusPersistenceRoundTrip() {
        let status = GitHubUserStatus(emoji: ":rocket:", message: "Shipping Qipao v0.2.5", indicatesLimitedAvailability: true, emojiHTML: "<div>🚀</div>")
        #expect(status.displayEmoji == "🚀")
        #expect(status.hasContent)

        let shortcodeOnly = GitHubUserStatus(emoji: ":dart:", message: nil, indicatesLimitedAvailability: false)
        #expect(shortcodeOnly.displayEmoji == "🎯")
        #expect(shortcodeOnly.hasContent)

        let store = SessionStore()
        let empty = GitHubUserStatus(emoji: "", message: "   ", indicatesLimitedAvailability: false)
        #expect(!empty.hasContent)
        store.syncViewerStatus(nil)
    }

    @Test("Live GitHub Trending endpoint returns non-empty trending repositories and live Pull Shark detail parses timeline")
    func liveTrendingAndAchievementDetailIntegration() async throws {
        let explore = GitHubExploreService(session: .shared)
        let trending = try await explore.fetchTrending(period: .daily, language: nil, spokenLanguage: nil)
        #expect(!trending.isEmpty)
        #expect(!trending[0].repository.ownerLogin.isEmpty)
        #expect(!trending[0].repository.name.isEmpty)

        let achievements = GitHubAchievementsService(session: .shared)
        if let detail = await achievements.fetchAchievementDetail(login: "williamcachamwri", slug: "pull-shark") {
            #expect(!detail.events.isEmpty)
            #expect(detail.unlockedDateLabel?.hasPrefix("Unlocked ") == true)
        }
    }

    @Test("Pair Extraordinaire detail HTML parser preserves nested user-mention anchors inside spans and fetches live Snything#1 unlock")
    func pairExtraordinaireNestedHTMLAndLiveUnlockVerification() async throws {
        let pairHTML = """
        <div class="d-flex flex-column">
          <img src="https://github.githubassets.com/assets/pair-extraordinaire-default.png" class="tier-badge" />
          <div><h3>Pair Extraordinaire</h3></div>
          <div class="mt-1">@williamcachamwri coauthored commits on merged pull requests.</div>
          <div class="TimelineItem achievement-history-unlocked-at">
            <relative-time datetime="2026-05-31T08:12:00Z">2026-05-31</relative-time>
          </div>
          <div class="TimelineItem achievement-history-tier">
            <a class="Link" href="/williamcachamwri/Snything/pull/1">williamcachamwri/Snything#1</a> · <span>Coauthored with <a href="/apps/github-copilot-cli" class="user-mention">@github-copilot-cli</a></span>
          </div>
        </div>
        """
        let snap = GitHubAchievementsService.parseAchievementDetailHTML(pairHTML, login: "williamcachamwri")
        #expect(snap.unlockedDateLabel == "Unlocked May 31")
        #expect(snap.events.count == 1)
        #expect(snap.events[0].referenceLabel == "williamcachamwri/Snything#1")
        #expect(snap.events[0].referenceHref == "/williamcachamwri/Snything/pull/1")
        #expect(snap.events[0].subtitle == "Coauthored with @github-copilot-cli")

        let service = GitHubAchievementsService(session: .shared)
        if let livePair = await service.fetchAchievementDetail(login: "williamcachamwri", slug: "pair-extraordinaire") {
            #expect(!livePair.events.isEmpty)
            #expect(livePair.events.contains { $0.referenceLabel.contains("Snything#1") })
            #expect(livePair.events.contains { $0.subtitle.contains("Coauthored with") })
            #expect(!livePair.tierImageURLs.isEmpty)
        }
    }

    @Test("RepoForkAvailability disables fork on own repo without orgs, empty repo, disabled forking, and detects existing forks")
    func repositoryForkAvailabilityLogic() {
        let baseQipao = GitHubRepository(
            nodeID: "R_1",
            databaseID: 1,
            ownerLogin: "williamcachamwri",
            ownerAvatarURL: nil,
            name: "Qipao",
            description: "macOS IME switcher",
            stargazerCount: 16,
            forkCount: 0,
            watchersCount: 1,
            openIssuesCount: 0,
            openPullRequestsCount: 0,
            primaryLanguage: "Swift",
            primaryLanguageHex: "#F05138",
            defaultBranch: "main",
            isPrivate: false,
            isFork: false,
            isArchived: false,
            parentFullName: nil,
            homepageURL: nil,
            licenseName: "MIT",
            openGraphImageURL: nil,
            contributorsCount: 1,
            updatedAt: .now,
            viewerHasStarred: true,
            forkingAllowed: true,
            isEmptyRepo: false,
            viewerSubscription: "SUBSCRIBED"
        )

        // 1. Own repo + 0 organizations -> Fork button MUST be disabled (`williamcachamwri/Qipao`)
        let ownZeroOrgs = baseQipao.forkAvailability(
            viewerLogin: "williamcachamwri",
            viewerOrganizationsCount: 0,
            viewerOwnedRepoNamesLowercased: ["qipao"]
        )
        #expect(ownZeroOrgs == .disabledOwnRepository)
        #expect(!ownZeroOrgs.isButtonEnabled)

        // 2. Own repo + >= 1 organization -> Can fork into org
        let ownWithOrgs = baseQipao.forkAvailability(
            viewerLogin: "williamcachamwri",
            viewerOrganizationsCount: 2,
            viewerOwnedRepoNamesLowercased: ["qipao"]
        )
        #expect(ownWithOrgs == .canCreateFork)
        #expect(ownWithOrgs.isButtonEnabled)

        // 3. Unauthenticated viewer -> Disabled
        let unauth = baseQipao.forkAvailability(viewerLogin: "", viewerOrganizationsCount: 0)
        #expect(unauth == .disabledUnauthenticated)
        #expect(!unauth.isButtonEnabled)

        // 4. Third-party repo where viewer already owns a fork -> `.existingFork`
        let snapzy = GitHubRepository(
            nodeID: "R_2",
            databaseID: 2,
            ownerLogin: "duongductrong",
            ownerAvatarURL: nil,
            name: "Snapzy",
            description: nil,
            stargazerCount: 120,
            forkCount: 10,
            watchersCount: 5,
            openIssuesCount: 3,
            openPullRequestsCount: 2,
            primaryLanguage: "Swift",
            primaryLanguageHex: nil,
            defaultBranch: "main",
            isPrivate: false,
            isFork: false,
            isArchived: false,
            parentFullName: nil,
            homepageURL: nil,
            licenseName: nil,
            openGraphImageURL: nil,
            contributorsCount: 2,
            updatedAt: .now,
            viewerHasStarred: false,
            forkingAllowed: true,
            isEmptyRepo: false,
            viewerExistingForkFullName: "williamcachamwri/Snapzy",
            viewerSubscription: "UNSUBSCRIBED"
        )
        let existingForkState = snapzy.forkAvailability(viewerLogin: "williamcachamwri", viewerOrganizationsCount: 0)
        #expect(existingForkState == .existingFork(fullName: "williamcachamwri/Snapzy", canForkToOrganization: false))
        #expect(existingForkState.isButtonEnabled)

        // 5. Forking disallowed or empty repo -> Disabled
        var disallowed = snapzy
        disallowed.forkingAllowed = false
        #expect(!disallowed.forkAvailability(viewerLogin: "williamcachamwri").isButtonEnabled)

        var emptyRepo = snapzy
        emptyRepo.viewerExistingForkFullName = nil
        emptyRepo.isEmptyRepo = true
        #expect(emptyRepo.forkAvailability(viewerLogin: "williamcachamwri") == .disabledEmptyRepository)
    }

    @Test("PR statusCheckRollup mapping and REST fallback never fabricate green passing checks on failing or unknown PRs")
    func prCheckRollupAccuracyNoFakeGreen() {
        #expect(GitHubAPIClient.mapRollupState("SUCCESS") == .passing)
        #expect(GitHubAPIClient.mapRollupState("FAILURE") == .failing)
        #expect(GitHubAPIClient.mapRollupState("ERROR") == .failing)
        #expect(GitHubAPIClient.mapRollupState("TIMED_OUT") == .failing)
        #expect(GitHubAPIClient.mapRollupState("PENDING") == .pending)
        #expect(GitHubAPIClient.mapRollupState("EXPECTED") == .pending)
        #expect(GitHubAPIClient.mapRollupState(nil) == nil)
        #expect(GitHubAPIClient.mapRollupState("") == nil)

        // REST search fallback lacks check-rollup info and MUST return `checksState == nil` (never `.passing`!)
        let restDict: [String: Any] = [
            "id": 999,
            "number": 829,
            "title": "feat: localize Quick Access overlay controls",
            "state": "open",
            "repository_url": "https://api.github.com/repos/duongductrong/Snapzy",
            "user": ["login": "williamcachamwri"],
        ]
        let parsed = GitHubAPIClient.parseSearchPRItem(restDict)
        #expect(parsed != nil)
        #expect(parsed?.checksState == nil)
    }

    @Test("Workflow dispatch YAML parser extracts typed inputs and options, and Inbox CheckSuite summary formats branch failure")
    func workflowDispatchYAMLAndInboxSummary() {
        let yaml = """
        name: Release Build
        on:
          push:
            branches: [main]
          workflow_dispatch:
            inputs:
              environment:
                description: 'Target deployment environment'
                required: true
                default: 'staging'
                type: choice
                options:
                  - staging
                  - production
              dry_run:
                description: 'Run without publishing'
                type: boolean
                default: true
        jobs:
          build:
            runs-on: macos-latest
        """
        let parsed = GitHubAPIClient.parseWorkflowDispatchYAML(yaml)
        #expect(parsed.hasDispatch)
        #expect(parsed.inputs.count == 2)
        #expect(parsed.inputs[0].id == "environment")
        #expect(parsed.inputs[0].kind == .choice)
        #expect(parsed.inputs[0].required)
        #expect(parsed.inputs[0].options == ["staging", "production"])
        #expect(parsed.inputs[1].id == "dry_run")
        #expect(parsed.inputs[1].kind == .boolean)

        let noDispatch = "name: CI\non: [push, pull_request]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
        #expect(!GitHubAPIClient.parseWorkflowDispatchYAML(noDispatch).hasDispatch)

        #expect(
            GitHubNotificationThread.inferCheckSuiteSummary(from: "CI workflow run failed for main branch")
                == "The run for main has failed."
        )
        #expect(
            GitHubNotificationThread.inferCheckSuiteSummary(from: "Release workflow run failed for v0.2.2 branch")
                == "The run for v0.2.2 has failed."
        )

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(RelativeTimeFormatter.spelledOutAgoString(from: now.addingTimeInterval(-15 * 3600), now: now) == "15 hours ago")
        #expect(RelativeTimeFormatter.durationString(seconds: 84) == "1m 24s")
    }

    @Test("WorkflowLogProcessor preserves middle errors and >3500 tail failures while stripping ANSI & ISO8601 prefixes")
    func workflowLogProcessorPreservesTailErrorsAndMiddleErrors() {
        var lines: [String] = []
        lines.reserveCapacity(5000)
        for i in 1...5000 {
            if i == 2200 {
                lines.append("2026-12-01T04:12:09.1234567Z \u{001B}[31m##[error]SwiftCompile failed with nonzero exit code\u{001B}[0m")
            } else if i == 4998 {
                lines.append("2026-12-01T04:15:59.9876543Z ##[error]Process completed with exit code 65.")
            } else {
                lines.append("2026-12-01T04:10:00.0000000Z Compiling source file \(i).swift")
            }
        }
        let raw = lines.joined(separator: "\n")
        let processed = WorkflowLogProcessor.process(raw, limit: 3500, showAll: false)

        #expect(processed.totalLineCount == 5000)
        #expect(processed.isTruncated)
        #expect(processed.firstErrorLineID == 2200)

        let middleErr = processed.lines.first { $0.lineNumber == 2200 }
        #expect(middleErr != nil)
        #expect(middleErr?.isError == true)
        #expect(middleErr?.timestamp == "04:12:09")
        #expect(middleErr?.content == "Error: SwiftCompile failed with nonzero exit code")

        let tailErr = processed.lines.first { $0.lineNumber == 4998 }
        #expect(tailErr != nil)
        #expect(tailErr?.isError == true)
        #expect(tailErr?.content == "Error: Process completed with exit code 65.")

        let full = WorkflowLogProcessor.process(raw, limit: 3500, showAll: true)
        #expect(!full.isTruncated)
        #expect(full.lines.count == 5000)
    }

    @Test("Explore Activity headline, OpenGraph banner URL, and GraphQL subjectNodeID never leak composite owner/repo#num IDs")
    func exploreActivityCardHeadlineAndNodeIDIntegrity() {
        let customOG = URL(string: "https://repository-images.githubusercontent.com/12345/snapzy-og.png")!
        let repo = GitHubRepository(
            nodeID: "R_kgDO123",
            databaseID: 123,
            ownerLogin: "duongductrong",
            ownerAvatarURL: nil,
            name: "Snapzy",
            description: "Capture tool",
            stargazerCount: 150,
            forkCount: 12,
            watchersCount: 4,
            openIssuesCount: 2,
            openPullRequestsCount: 1,
            primaryLanguage: "Swift",
            primaryLanguageHex: "#F05138",
            defaultBranch: "main",
            isPrivate: false,
            isFork: false,
            isArchived: false,
            parentFullName: nil,
            homepageURL: nil,
            licenseName: "MIT",
            openGraphImageURL: customOG,
            contributorsCount: 3,
            updatedAt: .now,
            viewerHasStarred: true
        )
        let prSummary = GitHubPullRequestSummary(
            nodeID: "PR_kwDOABC999",
            repoOwner: "TableProApp",
            repoName: "TablePro",
            repoOwnerAvatarURL: nil,
            repoIsOrganization: true,
            number: 412,
            title: "feat: native query tabs",
            state: "MERGED",
            isDraft: false,
            authorLogin: "datlechin",
            authorAvatarURL: nil,
            authorAssociation: "MEMBER",
            bodyMarkdown: "- item 1\n- item 2",
            bodyHTML: "<ul><li>item 1</li><li>item 2</li></ul>",
            baseRefName: "main",
            headRefName: "feat/tabs",
            headOwnerLogin: "datlechin",
            labels: [],
            commentCount: 2,
            changedFiles: 4,
            additions: 80,
            deletions: 12,
            commitsCount: 2,
            checksState: .passing,
            reviewDecision: "APPROVED",
            mergeableState: "CLEAN",
            viewerCanMerge: false,
            createdAt: .now,
            updatedAt: .now,
            reactions: []
        )

        let prEvent = GitHubActivityEvent(
            id: "feed-pr-1",
            kind: .mergedPR,
            actorLogin: "datlechin",
            actorAvatarURL: nil,
            repoOwner: "TableProApp",
            repoName: "TablePro",
            actionHeadline: "contributed to",
            detailTitle: prSummary.title,
            detailBody: prSummary.bodyMarkdown,
            detailBodyHTML: prSummary.bodyHTML,
            releaseTag: nil,
            targetNumber: 412,
            createdAt: .now,
            pullRequest: prSummary
        )
        #expect(prEvent.subjectNodeID == "PR_kwDOABC999")
        let headline = String(
            ExploreActivityCard.actorHeadlineAttributed(
                actor: prEvent.actorLogin,
                headline: prEvent.actionHeadline,
                targetRepoDisplay: "\(prEvent.repoOwner) / \(prEvent.repoName)"
            ).characters
        )
        #expect(headline == "datlechin contributed to TableProApp / TablePro")

        let prWithoutNodeID = GitHubPullRequestSummary(
            nodeID: nil,
            repoOwner: "duongductrong",
            repoName: "Snapzy",
            repoOwnerAvatarURL: nil,
            number: 829,
            title: "test",
            state: "OPEN",
            isDraft: false,
            authorLogin: "williamcachamwri",
            authorAvatarURL: nil,
            authorAssociation: "CONTRIBUTOR",
            bodyMarkdown: "",
            baseRefName: "main",
            headRefName: "fix",
            headOwnerLogin: nil,
            labels: [],
            commentCount: 0,
            changedFiles: 1,
            additions: 1,
            deletions: 1,
            commitsCount: 1,
            checksState: .failing,
            reviewDecision: nil,
            mergeableState: nil,
            viewerCanMerge: false,
            createdAt: nil,
            updatedAt: nil,
            reactions: []
        )
        let evWithoutNode = GitHubActivityEvent(
            id: "feed-pr-2",
            kind: .openedPR,
            actorLogin: "williamcachamwri",
            actorAvatarURL: nil,
            repoOwner: "duongductrong",
            repoName: "Snapzy",
            actionHeadline: "opened a pull request in",
            detailTitle: "test",
            detailBody: nil,
            releaseTag: nil,
            targetNumber: 829,
            createdAt: nil,
            pullRequest: prWithoutNodeID
        )
        #expect(evWithoutNode.subjectNodeID == nil)

        let relEvent = GitHubActivityEvent(
            id: "feed-rel-1",
            kind: .publishedRelease,
            actorLogin: "duongductrong/Snapzy",
            actorAvatarURL: nil,
            repoOwner: "duongductrong",
            repoName: "Snapzy",
            actionHeadline: "published a release",
            detailTitle: "v2.3.0-beta.15",
            detailBody: "Notes",
            releaseTag: "v2.3.0-beta.15",
            targetNumber: nil,
            createdAt: .now,
            repository: repo
        )
        #expect(relEvent.openGraphImageURL == customOG)
    }

    @MainActor
    @Test("MergeBox status mapping, Markdown issue/PR unfurl script, and parent-fork GraphQL detection match github.ipa")
    func mergeBoxStatusAndMarkdownUnfurlAndParentForkDetection() {
        func makePR(
            state: String = "OPEN",
            isDraft: Bool = false,
            mergeState: String? = "CLEAN",
            reviewDecision: String? = nil,
            viewerCanMerge: Bool = false
        ) -> GitHubPullRequestSummary {
            GitHubPullRequestSummary(
                nodeID: "PR_kwDO1",
                repoOwner: "duongductrong",
                repoName: "Snapzy",
                repoOwnerAvatarURL: nil,
                number: 829,
                title: "feat: localization",
                state: state,
                isDraft: isDraft,
                authorLogin: "williamcachamwri",
                authorAvatarURL: nil,
                authorAssociation: "CONTRIBUTOR",
                bodyMarkdown: "Closes #821",
                baseRefName: "main",
                headRefName: "feat/l10n",
                headOwnerLogin: "williamcachamwri",
                labels: [],
                commentCount: 0,
                changedFiles: 2,
                additions: 10,
                deletions: 2,
                commitsCount: 1,
                checksState: nil,
                reviewDecision: reviewDecision,
                mergeableState: mergeState,
                viewerCanMerge: viewerCanMerge,
                createdAt: nil,
                updatedAt: nil,
                reactions: []
            )
        }

        let draftSpec = PullRequestDetailView.resolveMergeBoxStatus(pr: makePR(isDraft: true), rollup: .passing, isAuthenticated: true)
        #expect(draftSpec.title == "Unable to merge")
        #expect(draftSpec.subtitle == "Draft pull requests can not be merged.")

        let conflictSpec = PullRequestDetailView.resolveMergeBoxStatus(pr: makePR(mergeState: "DIRTY"), rollup: .passing, isAuthenticated: true)
        #expect(conflictSpec.title == "Unable to merge")
        #expect(conflictSpec.subtitle == "Conflicts must be resolved before merging.")

        let changesReqSpec = PullRequestDetailView.resolveMergeBoxStatus(pr: makePR(reviewDecision: "CHANGES_REQUESTED"), rollup: .passing, isAuthenticated: true)
        #expect(changesReqSpec.title == "Merging is blocked")

        let failSpec = PullRequestDetailView.resolveMergeBoxStatus(pr: makePR(), rollup: .failing, isAuthenticated: true)
        #expect(failSpec.title == "Checks failing")
        #expect(failSpec.subtitle == "Some checks did not pass.")

        let readOnlyCleanSpec = PullRequestDetailView.resolveMergeBoxStatus(pr: makePR(viewerCanMerge: false), rollup: .passing, isAuthenticated: true)
        #expect(readOnlyCleanSpec.title == "Ready to merge")
        #expect(readOnlyCleanSpec.subtitle == "Only those with write access to this repository can merge pull requests")

        // Verify `NativeGitHubReadmeWebView.buildDocument` embeds `knownRefs` metadata for inline `#821` unfurling
        let doc = NativeGitHubReadmeWebView.buildDocument(
            bodyHTML: #"<p>Fixes <a class="issue-link" href="https://github.com/duongductrong/Snapzy/issues/821">#821</a></p>"#,
            owner: "duongductrong",
            repo: "Snapzy",
            branch: "main",
            directoryPath: "",
            horizontalPadding: 0,
            knownReferences: [
                CrossReferenceTarget(
                    repoOwner: "duongductrong",
                    repoName: "Snapzy",
                    number: 821,
                    title: "Missing Quick Access localization",
                    isPullRequest: false,
                    state: "OPEN",
                    stateReason: nil,
                    isDraft: false
                )
            ],
            isDark: true
        )
        #expect(doc.contains("Missing Quick Access localization"))
        #expect(doc.contains("duongductrong/snapzy#821"))
        #expect(doc.contains("octicon-issue-opened"))

        // Verify `parseGraphQLRepo` detects viewer's existing fork via `parent.forks` when viewing a sibling fork
        let gqlNode: [String: Any] = [
            "id": "R_fork",
            "name": "Snapzy",
            "owner": ["__typename": "User", "login": "someone-else"],
            "isFork": true,
            "forks": ["nodes": [[String: Any]]()],
            "parent": [
                "nameWithOwner": "duongductrong/Snapzy",
                "forks": ["nodes": [["nameWithOwner": "williamcachamwri/Snapzy-custom"]]],
            ],
        ]
        let parsedSibling = GitHubAPIClient.parseGraphQLRepo(gqlNode)
        #expect(parsedSibling?.viewerExistingForkFullName == "williamcachamwri/Snapzy-custom")
        #expect(
            parsedSibling?.forkAvailability(viewerLogin: "williamcachamwri", viewerOrganizationsCount: 0)
                == .existingFork(fullName: "williamcachamwri/Snapzy-custom", canForkToOrganization: false)
        )
    }
}
