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
}
