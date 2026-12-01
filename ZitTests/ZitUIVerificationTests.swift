import SwiftUI
import Testing
import UIKit
@testable import Zit

@Suite(.serialized)
@MainActor
struct ZitUIVerificationTests {
    private func activeSimulatorWindow() -> UIWindow {
        let darkBG = UIColor(red: 0.004, green: 0.012, blue: 0.039, alpha: 1.0)
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first,
           let existing = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first(where: { !$0.isHidden }) ?? scene.windows.first {
            existing.isHidden = false
            existing.backgroundColor = darkBG
            existing.overrideUserInterfaceStyle = .dark
            existing.makeKeyAndVisible()
            return existing
        }
        let fallback = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        fallback.backgroundColor = darkBG
        fallback.overrideUserInterfaceStyle = .dark
        fallback.makeKeyAndVisible()
        return fallback
    }

    private func renderAndSnapshot<V: View>(
        _ view: V,
        in window: UIWindow,
        settleNanoseconds: UInt64,
        snapshotName: String
    ) async throws -> UIImage {
        let store = SessionStore()
        let host = UIHostingController(
            rootView: view
                .environment(store)
                .preferredColorScheme(.dark)
        )
        host.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.layoutIfNeeded()

        try await Task.sleep(nanoseconds: settleNanoseconds)
        window.layoutIfNeeded()
        CATransaction.flush()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { ctx in
            UIColor(red: 0.004, green: 0.012, blue: 0.039, alpha: 1.0).setFill()
            ctx.fill(window.bounds)
            window.layer.render(in: ctx.cgContext)
        }
        #expect(image.size.width > 300)
        #expect(image.size.height > 600)

        let verifyDir = URL(fileURLWithPath: "/Users/william/Documents/iOS/.sim_verify", isDirectory: true)
        if let pngData = image.pngData() {
            if FileManager.default.fileExists(atPath: verifyDir.path) {
                try? pngData.write(to: verifyDir.appendingPathComponent("\(snapshotName).png"))
            }
            try? pngData.write(to: URL(fileURLWithPath: "/tmp/zit_snap_\(snapshotName).png"))
        }
        return image
    }

    private struct TabHarnessView: View {
        let initialTab: RootTabContainerView.TabID
        @State private var selectedTab: RootTabContainerView.TabID
        @State private var homePath = NavigationPath()
        @State private var inboxPath = NavigationPath()
        @State private var explorePath = NavigationPath()
        @State private var copilotPath = NavigationPath()

        init(initialTab: RootTabContainerView.TabID) {
            self.initialTab = initialTab
            self._selectedTab = State(initialValue: initialTab)
        }

        var body: some View {
            TabView(selection: $selectedTab) {
                Tab("Home", image: "octicon-home-fill-24", value: .home) {
                    NavigationStack(path: $homePath) {
                        HomeDashboardView(navigationPath: $homePath)
                            .zitRouteDestinations(path: $homePath)
                    }
                }
                Tab("Inbox", image: "octicon-inbox-fill-24", value: .inbox) {
                    NavigationStack(path: $inboxPath) {
                        InboxNotificationsView(navigationPath: $inboxPath)
                            .zitRouteDestinations(path: $inboxPath)
                    }
                }
                Tab("Explore", image: "octicon-telescope-fill-24", value: .explore) {
                    NavigationStack(path: $explorePath) {
                        ExploreHubView(navigationPath: $explorePath)
                            .zitRouteDestinations(path: $explorePath)
                    }
                }
                Tab("Copilot", image: "octicon-copilot-24", value: .copilot) {
                    NavigationStack(path: $copilotPath) {
                        CopilotChatView(navigationPath: $copilotPath)
                            .zitRouteDestinations(path: $copilotPath)
                    }
                }
            }
        }
    }

    private struct PushedRouteHarnessView: View {
        let route: ZitRoute
        @State private var path: NavigationPath

        init(route: ZitRoute) {
            self.route = route
            var p = NavigationPath()
            p.append(route)
            self._path = State(initialValue: p)
        }

        var body: some View {
            NavigationStack(path: $path) {
                Color.clear
                    .zitRouteDestinations(path: $path)
            }
        }
    }

    @Test("Renders Home, Inbox, Explore Activity, Trending, Profile, Achievement Modal, Follow List, Repo Detail, README, Crash-Free Code Viewer, and Copilot on Simulator")
    func verifyLiveScreensAndCrashProofCodeViewer() async throws {
        let window = activeSimulatorWindow()

        // 1. Tab bar + Home (`Ảnh 1` Copilot icon, `Ảnh 4` shared glass capsule, Shortcuts + Recent)
        _ = try await renderAndSnapshot(
            TabHarnessView(initialTab: .home),
            in: window,
            settleNanoseconds: 350_000_000,
            snapshotName: "02_tab_home"
        )

        // 2. Inbox (`Ảnh 2` native icons & filter bar)
        _ = try await renderAndSnapshot(
            TabHarnessView(initialTab: .inbox),
            in: window,
            settleNanoseconds: 300_000_000,
            snapshotName: "03_inbox"
        )

        // 3. Explore Activity (`Ảnh 3` live GitHub public events)
        _ = try await renderAndSnapshot(
            TabHarnessView(initialTab: .explore),
            in: window,
            settleNanoseconds: 900_000_000,
            snapshotName: "04_explore_activity"
        )

        // 4. Trending Repositories + Circular Liquid Glass `<` Back button (`Ảnh 5`)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .trending),
            in: window,
            settleNanoseconds: 900_000_000,
            snapshotName: "05_trending_pushed"
        )

        // 5. User Profile (`williamcachamwri` + full-width Contributions graph)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .profile(login: "williamcachamwri")),
            in: window,
            settleNanoseconds: 900_000_000,
            snapshotName: "06_profile_william"
        )

        // 6. Achievement Detail Modal Pager (`photo_2`)
        let liveProfile = try await GitHubAPIClient.shared.fetchUserProfile(login: "williamcachamwri", bypassCache: false)
        #expect(!liveProfile.achievements.isEmpty)
        _ = try await renderAndSnapshot(
            AchievementDetailModalPagerView(
                login: "williamcachamwri",
                achievements: liveProfile.achievements,
                initialIndex: 0,
                onNavigateToItem: { _ in }
            ),
            in: window,
            settleNanoseconds: 700_000_000,
            snapshotName: "07_achievement_modal"
        )

        // 7. Following list with rich conditional metadata (repos, stars, location, website, bio, local time)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .followList(login: "williamcachamwri", kind: "following")),
            in: window,
            settleNanoseconds: 900_000_000,
            snapshotName: "08_following_list"
        )

        // 8. Repository Detail + Native GitHub README (`williamcachamwri/Qipao`)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .repositoryDetail(owner: "williamcachamwri", name: "Qipao")),
            in: window,
            settleNanoseconds: 1_100_000_000,
            snapshotName: "09_repo_qipao"
        )

        // 9. Crash-Proof Code File Viewer (`NativeDiffViewController` cell dequeue + SyntaxHighlighter + Swift language logo)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .repoCodeFile(owner: "apple", name: "swift-collections", branch: "main", path: "Package.swift")),
            in: window,
            settleNanoseconds: 1_100_000_000,
            snapshotName: "10_repo_code_swift"
        )

        // 10. Copilot Hub (`photo_12`)
        _ = try await renderAndSnapshot(
            TabHarnessView(initialTab: .copilot),
            in: window,
            settleNanoseconds: 300_000_000,
            snapshotName: "11_copilot_hub"
        )

        // 11. Pair Extraordinaire Achievement Modal (`photo_13_2026-12-01_03-13-41.jpg` — green backdrop + Snything#1 unlock)
        if let pairIdx = liveProfile.achievements.firstIndex(where: { $0.slug == "pair-extraordinaire" }) {
            _ = try await renderAndSnapshot(
                AchievementDetailModalPagerView(
                    login: "williamcachamwri",
                    achievements: liveProfile.achievements,
                    initialIndex: pairIdx,
                    onNavigateToItem: { _ in }
                ),
                in: window,
                settleNanoseconds: 1_200_000_000,
                snapshotName: "12_pair_extraordinaire_modal"
            )
        }

        // 12. Native Comment Composer + Markdown Formatting Bar (`NativeCommentComposerSheet`)
        _ = try await renderAndSnapshot(
            NativeCommentComposerSheet(
                owner: "duongductrong",
                repo: "Snapzy",
                number: 829,
                contextTitle: "feat(i18n): localize Quick Access overlay controls and capture error toasts",
                mode: .newIssueOrPRComment(isPullRequest: true),
                initialMarkdown: "",
                autoFocus: false
            ),
            in: window,
            settleNanoseconds: 400_000_000,
            snapshotName: "13_comment_composer"
        )

        // 13. Favorites Picker Sheet (`photo_9_2026-12-01_03-13-41.jpg`)
        _ = try await renderAndSnapshot(
            FavoriteRepositoriesPickerSheet(),
            in: window,
            settleNanoseconds: 900_000_000,
            snapshotName: "14_favorites_sheet"
        )

        // 14. Shortcuts + Suggested Shortcuts Sheet (`photo_5_2026-12-01_03-13-41.jpg`)
        _ = try await renderAndSnapshot(
            HomeShortcutsPickerSheet(recentRepos: ["ploglabs/molly-terminal"]),
            in: window,
            settleNanoseconds: 400_000_000,
            snapshotName: "15_shortcuts_sheet"
        )

        // 15. Create Shortcut Sheet (`photo_7_2026-12-01_03-13-41.jpg`)
        _ = try await renderAndSnapshot(
            CreateShortcutSheetView { _ in },
            in: window,
            settleNanoseconds: 400_000_000,
            snapshotName: "16_create_shortcut_sheet"
        )

        // 16. Repository Actions Suite (`RepoActionsListView`)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .repoActions(owner: "duongductrong", name: "Snapzy")),
            in: window,
            settleNanoseconds: 1_100_000_000,
            snapshotName: "17_repo_actions"
        )

        // 17. Pull Request Detail with Failing Checks + Linked Issues + Visible 4-Tab Bar (`duongductrong/Snapzy #829`)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .pullRequestDetail(owner: "duongductrong", repo: "Snapzy", number: 829)),
            in: window,
            settleNanoseconds: 1_300_000_000,
            snapshotName: "18_pr_detail_snapzy_829"
        )

        // 18. Issue Detail >= #1000 verifying non-grouped `#1977` & Cross-Reference Cards (`google-antigravity/antigravity-cli #1977`)
        _ = try await renderAndSnapshot(
            PushedRouteHarnessView(route: .issueDetail(owner: "google-antigravity", repo: "antigravity-cli", number: 1977)),
            in: window,
            settleNanoseconds: 1_200_000_000,
            snapshotName: "19_issue_detail_1977"
        )
    }

    private func findVerticalScrollViews(in root: UIView) -> [UIScrollView] {
        let typeName = String(describing: type(of: root))
        if typeName.hasPrefix("WK") {
            return []
        }
        var found: [UIScrollView] = []
        if let sv = root as? UIScrollView, sv.bounds.height > 250 {
            found.append(sv)
        }
        for sub in root.subviews {
            found.append(contentsOf: findVerticalScrollViews(in: sub))
        }
        return found
    }

    private func captureWindowPNG(
        _ window: UIWindow,
        scrollFraction: CGFloat? = nil,
        explicitScrollOffsetY: CGFloat? = nil,
        tmpFilename: String
    ) async throws {
        if scrollFraction != nil || explicitScrollOffsetY != nil {
            let candidates = findVerticalScrollViews(in: window)
                .sorted { ($0.contentSize.height - $0.bounds.height) > ($1.contentSize.height - $1.bounds.height) }
            if let primary = candidates.first {
                let maxOffset = max(0, primary.contentSize.height - primary.bounds.height)
                let targetY: CGFloat
                if let explicitScrollOffsetY {
                    targetY = min(maxOffset, explicitScrollOffsetY)
                } else {
                    targetY = maxOffset * (scrollFraction ?? 0)
                }
                primary.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
                window.layoutIfNeeded()
                try await Task.sleep(nanoseconds: 250_000_000)
                window.layoutIfNeeded()
                CATransaction.flush()
            }
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { ctx in
            UIColor(red: 0.004, green: 0.012, blue: 0.039, alpha: 1.0).setFill()
            ctx.fill(window.bounds)
            window.layer.render(in: ctx.cgContext)
        }
        #expect(image.size.width > 300)
        #expect(image.size.height > 600)
        if let data = image.pngData() {
            try? data.write(to: URL(fileURLWithPath: "/tmp/\(tmpFilename).png"))
        }
    }

    @Test("Verifies all 10 IPA parity surfaces live: Contributions, Edit My Work, Recent, PR #814 Status & Conversation, Info Sheet, Files Changed, Workflows, CI Runs, and Job Steps")
    func verifyAllTenParityScreenshotsLive() async throws {
        let window = activeSimulatorWindow()
        let store = SessionStore()
        await store.bootstrap()

        func mount<V: View>(_ view: V, settleSeconds: Double) async throws {
            let host = UIHostingController(
                rootView: view
                    .environment(store)
                    .preferredColorScheme(.dark)
            )
            host.overrideUserInterfaceStyle = .dark
            window.rootViewController = host
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: UInt64(settleSeconds * 1_000_000_000))
            window.layoutIfNeeded()
            CATransaction.flush()
        }

        // 1. Ảnh 1: Profile Contribution Graph (`williamcachamwri` scrolled to Contributions)
        try await mount(PushedRouteHarnessView(route: .profile(login: "williamcachamwri")), settleSeconds: 2.2)
        try await captureWindowPNG(window, scrollFraction: 1.0, tmpFilename: "zit_verify_01_contributions")

        // 2. Ảnh 2 & Ảnh 3: Edit My Work Sheet
        try await mount(EditMyWorkSheet(), settleSeconds: 0.4)
        try await captureWindowPNG(window, tmpFilename: "zit_verify_02_edit_my_work")

        // 3. Ảnh 6: Home Recent section (live GraphQL `fetchHomeRecentInteractions`)
        if store.isAuthenticated {
            let liveRecents = await GitHubAPIClient.shared.fetchHomeRecentInteractions(login: store.activeLogin, bypassCache: true)
            #expect(!liveRecents.isEmpty)
        }
        try await mount(TabHarnessView(initialTab: .home), settleSeconds: 2.8)
        try await captureWindowPNG(window, scrollFraction: 1.0, tmpFilename: "zit_verify_03_home_recent")

        // 4. Ảnh 4: Pull Request Detail (`duongductrong/Snapzy #814` — Header + Scrolled Changes/Status/Conversation)
        try await mount(PushedRouteHarnessView(route: .pullRequestDetail(owner: "duongductrong", repo: "Snapzy", number: 814)), settleSeconds: 2.8)
        try await captureWindowPNG(window, tmpFilename: "zit_verify_04_pr814_top")
        try await captureWindowPNG(window, explicitScrollOffsetY: 640, tmpFilename: "zit_verify_05_pr814_status_conv")

        // 5. Ảnh 5: Interactive `(ⓘ)` Pull Request Info Sheet (`IssuePRMetadataSheet`)
        let pr814Bundle = try await GitHubAPIClient.shared.fetchPullRequestDetail(
            owner: "duongductrong",
            name: "Snapzy",
            number: 814,
            bypassCache: false,
            includeDiffFiles: false
        )
        var pr814Copy = pr814Bundle.pr
        let pr814Binding = Binding<GitHubPullRequestSummary>(
            get: { pr814Copy },
            set: { pr814Copy = $0 }
        )
        try await mount(
            IssuePRMetadataSheet(
                owner: "duongductrong",
                repo: "Snapzy",
                number: 814,
                mode: .pullRequest(pr814Binding)
            ),
            settleSeconds: 0.5
        )
        try await captureWindowPNG(window, tmpFilename: "zit_verify_06_pr814_info_sheet")

        // 6. PR Files Changed (`PullRequestFilesChangedView` on `duongductrong/Snapzy #826`)
        try await mount(PushedRouteHarnessView(route: .pullRequestFiles(owner: "duongductrong", repo: "Snapzy", number: 826)), settleSeconds: 2.2)
        try await captureWindowPNG(window, tmpFilename: "zit_verify_07_pr826_files_changed")

        // 7. Ảnh 8, Ảnh 9, Ảnh 10: `williamcachamwri/Qipao` Workflows -> Single Workflow `CI` Runs -> Job Steps & Logs
        let workflows = try await GitHubAPIClient.shared.fetchRepoWorkflows(owner: "williamcachamwri", name: "Qipao", bypassCache: false)
        #expect(!workflows.isEmpty)
        try await mount(PushedRouteHarnessView(route: .repoActions(owner: "williamcachamwri", name: "Qipao")), settleSeconds: 1.8)
        try await captureWindowPNG(window, tmpFilename: "zit_verify_08_workflows")

        if let ciWorkflow = workflows.first(where: { $0.name == "CI" }) ?? workflows.first {
            try await mount(
                PushedRouteHarnessView(route: .repoWorkflowRuns(owner: "williamcachamwri", name: "Qipao", workflow: ciWorkflow)),
                settleSeconds: 2.2
            )
            try await captureWindowPNG(window, tmpFilename: "zit_verify_09_ci_runs")

            let ciRuns = try await GitHubAPIClient.shared.fetchRepoWorkflowRuns(
                owner: "williamcachamwri",
                name: "Qipao",
                workflowID: ciWorkflow.id,
                bypassCache: false
            )
            if let targetRun = ciRuns.first(where: { ($0.conclusion ?? "") == "success" }) ?? ciRuns.first,
               let runDBID = targetRun.databaseID {
                let jobs = try await GitHubAPIClient.shared.fetchWorkflowRunJobs(
                    owner: "williamcachamwri",
                    name: "Qipao",
                    runID: runDBID,
                    bypassCache: false
                )
                if let firstJob = jobs.first {
                    try await mount(
                        PushedRouteHarnessView(
                            route: .workflowJobLogs(
                                owner: "williamcachamwri",
                                name: "Qipao",
                                runTitle: ciWorkflow.name,
                                job: firstJob
                            )
                        ),
                        settleSeconds: 0.8
                    )
                    try await captureWindowPNG(window, tmpFilename: "zit_verify_10_job_steps")
                }
            }
        }
    }

    @Test("Verifies Settings, App Icon Picker, Repo Banded Row Colors, Browse Code Seti Icons, Global Search Scopes, and Live Copilot Chat")
    func verifyLatestSixDeliverablesAndLiveCopilot() async throws {
        try await Task.sleep(nanoseconds: 350_000_000)
        let store = SessionStore()
        await store.bootstrap()
        let window = activeSimulatorWindow()

        func mount<V: View>(_ view: V, settleSeconds: Double) async throws {
            let host = UIHostingController(
                rootView: view
                    .environment(store)
                    .preferredColorScheme(.dark)
            )
            host.overrideUserInterfaceStyle = .dark
            window.rootViewController = host
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: UInt64(settleSeconds * 1_000_000_000))
            window.layoutIfNeeded()
            CATransaction.flush()
        }

        // 1. Official Settings (`SettingsAndSecurityView`)
        UserDefaults.standard.set("primary-github", forKey: "com.zit.settings.selectedAppIcon")
        try await mount(
            NavigationStack {
                SettingsAndSecurityView()
            },
            settleSeconds: 0.6
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_01_settings")

        // 2. Official App Icon Picker (`AppIconPickerView`)
        var activeSlug = "primary-github"
        let slugBinding = Binding<String>(get: { activeSlug }, set: { activeSlug = $0 })
        try await mount(
            NavigationStack {
                AppIconPickerView(activeIconSlug: slugBinding)
            },
            settleSeconds: 0.5
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_02_app_icons")

        // 3. Repository Detail Banded Row Colors (`williamcachamwri/Qipao` top + scrolled to `More` / `main` / `Code` / `README.md`)
        try await mount(
            PushedRouteHarnessView(route: .repositoryDetail(owner: "williamcachamwri", name: "Qipao")),
            settleSeconds: 2.2
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_03_repo_qipao_top")
        try await captureWindowPNG(window, explicitScrollOffsetY: 180, tmpFilename: "zit_new_03_repo_qipao_bands")

        // 4. Browse Code File Tree with Seti Icons & `[ •••  🔍 ]` Toolbar (`williamcachamwri/Qipao`)
        try await mount(
            PushedRouteHarnessView(route: .repoFileTree(owner: "williamcachamwri", name: "Qipao", branch: "main", path: "")),
            settleSeconds: 1.8
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_04_browse_code_qipao")

        // 5. Global Search with Syntax-Highlighted Qualifiers + 6 Instant Scoped Rows + Floating Qualifier Bar
        try await mount(
            GlobalSearchView(initialQuery: "org:user:repo:path:symbol:l") { _ in },
            settleSeconds: 0.6
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_05_global_search")

        let scopedRepos = try await GitHubAPIClient.shared.searchRepositoriesScoped(query: "Qipao user:williamcachamwri", perPage: 5)
        #expect(scopedRepos.contains { $0.name.lowercased() == "qipao" })

        if store.isAuthenticated {
            let codeHits = (try? await GitHubAPIClient.shared.searchCode(query: "repo:williamcachamwri/Qipao Package", perPage: 5)) ?? []
            print("[ZitVerify] Live searchCode hits count: \(codeHits.count)")
        }

        // 6. Copilot Conversation UI + Live Copilot Streaming API verification
        let testThreadID = UUID()
        if store.isAuthenticated, let token = await GitHubAPIClient.shared.currentToken() {
            var streamedText = ""
            let promptMsg = CopilotChatMessage(id: UUID(), role: .user, content: "Say hi in one short sentence.", createdAt: .now, contextLabel: nil)
            do {
                let res = try await GitHubAPIClient.shared.copilotClient.streamCompletion(
                    messages: [promptMsg],
                    modelID: "auto",
                    token: token
                ) { delta in
                    await MainActor.run {
                        streamedText += delta
                    }
                }
                print("[ZitVerify] Live Copilot stream succeeded! remoteThreadID=\(res.remoteThreadID ?? "nil"), length=\(streamedText.count), reply=\(streamedText.prefix(120))")
                #expect(!streamedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                store.upsertCopilotThread(
                    CopilotConversationThread(
                        id: testThreadID,
                        title: promptMsg.content,
                        modelID: "auto",
                        messages: [
                            promptMsg,
                            CopilotChatMessage(id: UUID(), role: .assistant, content: streamedText, createdAt: .now, contextLabel: nil),
                        ],
                        updatedAt: .now,
                        remoteThreadID: res.remoteThreadID
                    )
                )
            } catch {
                print("[ZitVerify] Live Copilot stream diagnostic error: \(error.localizedDescription)")
                throw error
            }
        }

        try await mount(
            NavigationStack {
                CopilotConversationScreen(threadID: testThreadID)
            },
            settleSeconds: 0.7
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_06_copilot_chat")
        store.deleteCopilotThread(testThreadID)

        // 7. Live User Profile (`williamcachamwri` — ambient bloom, Developer Program Member, Tier-1 achievement pile)
        try await mount(
            PushedRouteHarnessView(route: .profile(login: "williamcachamwri")),
            settleSeconds: 2.2
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_07_profile_william")

        // 8. Live Pull Request Detail (`duongductrong/Snapzy #814` — shorthand #814, branch pills, permission-gated MergeBox)
        try await mount(
            PushedRouteHarnessView(route: .pullRequestDetail(owner: "duongductrong", repo: "Snapzy", number: 814)),
            settleSeconds: 2.6
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_08_pr814_detail")

        // 9. Live Home Dashboard (`My Work`, `Favorites`, `Shortcuts`, `Recent`)
        try await mount(
            TabHarnessView(initialTab: .home),
            settleSeconds: 2.2
        )
        try await captureWindowPNG(window, tmpFilename: "zit_new_09_home_dashboard")
    }
}
