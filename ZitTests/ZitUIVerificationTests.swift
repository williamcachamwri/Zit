import SwiftUI
import Testing
import UIKit
@testable import Zit

@MainActor
struct ZitUIVerificationTests {
    private func activeSimulatorWindow() -> UIWindow {
        if let existing = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first {
            existing.overrideUserInterfaceStyle = .dark
            existing.makeKeyAndVisible()
            return existing
        }
        let fallback = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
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

        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { ctx in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) {
                window.layer.render(in: ctx.cgContext)
            }
        }
        #expect(image.size.width > 300)
        #expect(image.size.height > 600)

        let verifyDir = URL(fileURLWithPath: "/Users/william/Documents/iOS/.sim_verify", isDirectory: true)
        if FileManager.default.fileExists(atPath: verifyDir.path),
           let pngData = image.pngData() {
            try? pngData.write(to: verifyDir.appendingPathComponent("\(snapshotName).png"))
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
}
