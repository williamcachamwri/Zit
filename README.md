<div align="center">
  <img src="docs/screenshots/app-icon.png" width="104" height="104" alt="Zit App Icon" />
  <h1>Zit</h1>
  <p><strong>A fast, native GitHub client for iOS 26 built with Swift 6.3, Liquid Glass, Primer's dark elevation system, and 100% live GitHub APIs.</strong></p>
  <p>
    <img src="https://img.shields.io/badge/Platform-iOS%2026.0%2B-0F141B?style=flat-square&logo=apple&logoColor=white" alt="iOS 26.0+" />
    <img src="https://img.shields.io/badge/Swift-6.3-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.3" />
    <img src="https://img.shields.io/badge/Dependencies-Zero%20Third--Party-238636?style=flat-square" alt="Zero Dependencies" />
    <img src="https://img.shields.io/badge/APIs-REST%20v3%20%C2%B7%20GraphQL%20v4%20%C2%B7%20Copilot%20CAPI-58A6FF?style=flat-square&logo=github&logoColor=white" alt="GitHub APIs" />
  </p>
</div>

---

## Overview

**Zit** (`com.zit.github`) is a native iOS GitHub client engineered from the ground up in Swift 6.3 with zero external Swift Package dependencies. Every screen is wired directly to live GitHub REST v3, GraphQL v4, GitHub Actions, and GitHub Copilot endpoints—no mock fixtures, no placeholder feeds, and no Electron or React Native wrappers.

The interface follows GitHub Mobile's Primer dark surface hierarchy (`#01030A` recessed canvas paired with `#0F141B` elevated bands and hairline separators) alongside iOS 26's native Liquid Glass tab bar, navigation capsules, and interactive spring physics. Where SwiftUI hits layout bottlenecks—such as 10,000-line unified diffs, syntax-highlighted source files, IME-safe inline token coloring, or GitHub-Flavored Markdown tables and issue unfurls—Zit drops down to purpose-built UIKit and WebKit views.

---

## Screenshots

### Home, Inbox, Explore & Scoped Search

| Home & My Work | Inbox Triage | Explore Hub | Scoped Global Search |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/01-home.png" width="210" alt="Home Dashboard" /> | <img src="docs/screenshots/02-inbox.png" width="210" alt="Inbox Notifications" /> | <img src="docs/screenshots/03-explore.png" width="210" alt="Explore Hub" /> | <img src="docs/screenshots/04-global-search.png" width="210" alt="Global Search" /> |

### Profiles, Achievements, Repositories & Code Engine

| User Profile | Achievement Unlock Timeline | Repository Bands | Browse Code (Seti Icons) | Source Viewer |
| :---: | :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/05-profile.png" width="165" alt="User Profile" /> | <img src="docs/screenshots/06-achievement-detail.png" width="165" alt="Achievement Detail" /> | <img src="docs/screenshots/07-repository.png" width="165" alt="Repository Detail" /> | <img src="docs/screenshots/08-browse-code.png" width="165" alt="Browse Code" /> | <img src="docs/screenshots/09-code-viewer.png" width="165" alt="Code Viewer" /> |

### Pull Requests, Issues & GitHub Actions CI

| Pull Request Detail | PR Metadata Sheet | Issue Timeline Fold | Workflow Dispatch & Runs | Job Steps & Logs |
| :---: | :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/10-pull-request.png" width="165" alt="Pull Request Detail" /> | <img src="docs/screenshots/11-pr-metadata.png" width="165" alt="PR Metadata Sheet" /> | <img src="docs/screenshots/12-issue-detail.png" width="165" alt="Issue Detail" /> | <img src="docs/screenshots/13-actions-runs.png" width="165" alt="Workflow Runs" /> | <img src="docs/screenshots/14-job-steps.png" width="165" alt="Workflow Job Steps" /> |

### GitHub Copilot Chat, Settings & Alternate App Icons

| Live Copilot Chat | Settings | 36 Official App Icons |
| :---: | :---: | :---: |
| <img src="docs/screenshots/15-copilot-chat.png" width="230" alt="Copilot Chat" /> | <img src="docs/screenshots/16-settings.png" width="230" alt="Settings" /> | <img src="docs/screenshots/17-app-icons.png" width="230" alt="App Icons Picker" /> |

---

## What's Inside

### 1. Live Authentication & Multi-Account Session Management
- **Native GitHub Sign-In**: OAuth web flow (`NativeGitHubLoginView`), GitHub Enterprise Server (GHES) custom host support, RFC 8628 OAuth 2.0 Device Flow (`GitHubDeviceAuthService`), and fine-grained or classic Personal Access Tokens (`ghp_...` / `github_pat_...`).
- **Session Persistence**: Credentials are isolated inside `actor KeychainVault` using `kSecClassInternetPassword` and `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, with automatic stale-item cleanup on fresh install (`FirstLaunchKeychainCleaner`).

### 2. Home Dashboard, Shortcuts & Recent Activity
- **Customizable My Work**: Reorder and toggle `Issues`, `Pull Requests`, `Discussions`, `Projects`, `Top Repositories`, `Organizations`, and `Starred` via the `Edit My Work` sheet.
- **Favorites & Custom Query Shortcuts**: Pin frequently visited repositories and build custom filtered shortcuts with Primer accent icons and scopes.
- **Live Recent Stream**: GraphQL-backed `Recent` interaction history tracking open, closed, and merged issues and pull requests with relative timestamps.

### 3. Inbox Notifications & CI Routing
- **Fast Triage**: Filter by `Inbox`, `Focused`, `Unread`, or specific `Repository` scopes, with multi-select batch actions and swipe gestures.
- **Accurate State Icons**: Distinguishes open PRs, merged PRs, draft PRs, closed issues, passing check suites, and failing branch workflow runs (`CI workflow run failed for main branch`), routing directly to the target PR, issue, or Actions run.

### 4. Syntax-Highlighted Global Search
- **Inline Qualifier Coloring**: `SyntaxHighlightedSearchTextField` highlights `org:`, `is:`, and `type:` prefixes in purple (`#A371F7`) and `user:`, `repo:`, `path:`, `symbol:`, and `language:` qualifiers in accent blue (`#58A6FF`) while preserving `UITextField.markedTextRange` so Vietnamese Telex/VNI and CJK input methods never break mid-composition.
- **Six Instant Scoped Targets**: Jump straight into `Code with`, `Repositories with`, `Issues with`, `Pull Requests with`, `People with`, or `Organizations with`, backed by `GET /search/code` (`Accept: application/vnd.github.text-match+json` with fragment highlights) and scoped REST/GraphQL search endpoints.
- **Floating Qualifier Bar**: Quick-insert capsule (`org | user | repo | path | symbol | language | is`) docked above the keyboard.

### 5. Repositories, Seti File Icons & Virtualized Source Viewer
- **Banded Repository Layout**: Full-width `#0F141B` elevated bands for repository metadata, action pills (`Star`, `Add to list`, `Fork`, `Watch`), and navigation rows (`Issues`, `Pull Requests`, `Discussions`, `Actions`, `Releases`, `More`), separated by recessed `#01030A` bands for branch switching (`Change branch`) and `README.md`.
- **Smart Fork Gating**: Evaluates viewer ownership, organization memberships, repository emptiness, and existing forks before enabling fork creation.
- **VS Code Seti & Devicon Vector Glyphs**: Transparent-background `Canvas` vector icons in `Browse Code` and the code viewer—`.gitignore` gray Git diamond, `CONTRIBUTING.md` red twin keys, `LICENSE` yellow twin keys, `Makefile` slanted orange `M`, Swift bird, React atom, Python dual-snake, Rust gear, Kotlin ribbon, Ruby gem, Docker whale, and shell prompt glyphs.
- **UIKit Virtualized Code & Diff Engine**: `NativeDiffCollectionView` renders large source files and unified diffs with line numbers, horizontal/vertical scrolling, word-wrap toggling, and `SyntaxHighlighter` token coloring without SwiftUI view-tree stalls.

### 6. Permission-Aware Pull Requests & Issues
- **Strict Repository Permission Checks**: Inspects GraphQL `viewerPermission`, `viewerCanMerge`, `viewerCanUpdate`, and `viewerCanRequestReview` before exposing write actions. Read-only viewers see accurate blocked/read-only merge status rather than broken merge or admin-override buttons; `Merge as administrator` is strictly gated to `viewerPermission == "ADMIN"`.
- **Branch Pills & Shorthand References**: Deduplicated `owner:branch` monospace pills, non-grouped `#1977` issue numbers, and GitHub-Flavored Markdown rendering (`GitHubMarkdownView`) that unfurls same-repo and cross-repo issue/PR URLs into inline status links while keeping bare `#123` mentions concise.
- **Progressive Timeline Folding**: Preserves chronological timeline order with GitHub's zig-zag `Load N more items` pagination fold, cross-reference cards, emoji reaction pills, interactive `(ⓘ)` metadata sheet, and a full GFM comment/review composer (`NativeCommentComposerSheet`).

### 7. GitHub Actions, Workflow Dispatch & Collapsible CI Logs
- **Workflows & Typed Dispatch**: Browse repository workflows, inspect typed `workflow_dispatch` inputs parsed directly from `.github/workflows/*.yml`, and trigger runs on any branch.
- **Job Steps & Virtualized `##[group]` Logs**: Inspect per-step durations, re-run failed or complete jobs, and expand or collapse `##[group]` / `##[endgroup]` sections inside a dark monospace step log viewer (`WorkflowLogProcessor` strips raw ANSI escapes and ISO-8601 prefixes while preserving middle errors and >3,500-line tail failures).

### 8. Profiles & Interactive Achievement Badges
- **Profile Header & Ambient Bloom**: Displays avatar, status pill (including custom GitHub shortcodes like `:dependabot:` and `:octocat:`), location, website, conditional local timezone, `Developer Program Member` / `PRO` / `STAFF` / `GitHub Star` badges, follower counts, and pinned repositories over a soft multi-color `EllipticalGradient` ambient glow derived from the user's top achievements.
- **All 11 Official GitHub Achievements**: Left-over-right overlapping Tier-1 `AchievementPileView` and swipeable `AchievementDetailModalPagerView` with badge-matched backdrops (`#0F396F` Pull Shark, `#1D6F0B` Pair Extraordinaire, etc.) and live HTML-parsed unlock timelines from `github.com`.

### 9. Live GitHub Copilot Chat
- **Official Mobile Threads Streaming**: `CopilotAPIClient` creates and streams persistent Copilot threads via `https://api.githubcopilot.com/github/chat/threads` (`Copilot-Integration-Id: copilot-mobile-ios`), with automatic fallback to `copilot_internal/v2/token` chat completions and GitHub Models inference (`models.github.ai`).
- **Native Chat Experience**: Left-aligned thread title and model selector (`Auto`, `GPT-4.1`, `GPT-4o`, `Claude Sonnet 4`, `o4-mini`, `Gemini 2.5 Pro`), starter prompt cards, subtle `#222831` user bubbles, GFM-rendered assistant responses with one-tap copy, and a dark `#191E26` capsule composer.

### 10. Settings, 36 App Icons, Cryptography & Flappy Octocat
- **Full Settings Parity**: Manage `Appearance` (`Automatic`, `Dark`, `Light`), `App Icon` (`Default` GitHub icon plus all 35 alternate icon sets wired to `UIApplication.shared.setAlternateIconName`), `Push Notifications`, `Code Options` (with a live Ruby `fibonacci_recursive.rb` preview cell), `Copilot`, `External Links`, biometric `App Lock`, `Clear Cache`, and `Sign out`.
- **Defense-in-Depth Cryptography**:
  - Hardware-backed biometric gate (`BiometricVaultGate`) bound via `SecAccessControlCreateWithFlags(..., .biometryCurrentSet)`.
  - Authenticated `AES-256-GCM` encrypted HTTP ETag disk cache (`EncryptedDiskCache`), `ChaChaPoly`, `SHA-256` / `SHA3-256`, `HMAC-SHA256`, `P-256` ECDH + `HKDF`, `HPKE` (RFC 9180), and iOS 26 post-quantum `ML-KEM-768` & `ML-DSA-65` (`CryptoVault`).
  - `CryptoTokenKit` smart-card watcher (`SmartCardTokenService`) and async TLS trust evaluation (`CertificateTrustEvaluator`).
- **Arcade Easter Egg**: Tap `Play` at the bottom of Settings to launch `FlappyOctocatArcadeView`, a 60/120fps `SpriteKit` mini-game using pixel-crisp bundled sprites and `PixeloidSans`.

---

## Project Structure

```text
Zit/
├── .gitignore
├── README.md
├── Zit-Info.plist
├── Zit.xcodeproj/
│   ├── project.pbxproj
│   ├── project.xcworkspace/
│   └── xcshareddata/
│       └── xcschemes/
│           └── Zit.xcscheme
├── docs/
│   └── screenshots/
│       ├── app-icon.png
│       ├── 01-home.png
│       ├── 02-inbox.png
│       ├── 03-explore.png
│       ├── 04-global-search.png
│       ├── 05-profile.png
│       ├── 06-achievement-detail.png
│       ├── 07-repository.png
│       ├── 08-browse-code.png
│       ├── 09-code-viewer.png
│       ├── 10-pull-request.png
│       ├── 11-pr-metadata.png
│       ├── 12-issue-detail.png
│       ├── 13-actions-runs.png
│       ├── 14-job-steps.png
│       ├── 15-copilot-chat.png
│       ├── 16-settings.png
│       └── 17-app-icons.png
├── Zit/
│   ├── PrivacyInfo.xcprivacy
│   ├── App/
│   │   ├── AppNavigation.swift              # Type-safe ZitRoute navigation graph & destination wiring
│   │   ├── RootTabContainerView.swift       # iOS 26 Liquid Glass 4-tab shell (Home, Inbox, Explore, Copilot)
│   │   └── ZitApp.swift                     # App entry point & SessionStore bootstrap
│   ├── Core/
│   │   ├── Badges/
│   │   │   ├── NativeAchievementBadge.swift # 11 GitHub Achievement badges, pile layout & modal pager
│   │   │   └── NativeStatusBadges.swift     # PR/Issue pills, branch refs, Checks/Reviews pills, WCAG labels
│   │   ├── CodeEngine/
│   │   │   ├── NativeDiffCollectionView.swift     # UIKit virtualized source & unified diff renderer
│   │   │   ├── ProgrammingLanguageIconView.swift  # VS Code Seti & Devicon Canvas vector file/language icons
│   │   │   └── SyntaxHighlighter.swift            # Multi-language lexical syntax highlighter
│   │   ├── DesignSystem/
│   │   │   ├── FluidMotion.swift            # Critically damped springs, rubber-banding & tactile press styles
│   │   │   ├── LiquidGlassComponents.swift  # Native iOS 26 glass toolbar buttons, capsules & containers
│   │   │   ├── OcticonView.swift            # Vector Primer Octicon & custom GitHub emoji views
│   │   │   ├── PrimerPalette.swift          # Dynamic Primer dark/light semantic color tokens (#01030A / #0F141B)
│   │   │   └── ZitTypography.swift          # MonaSans, HubotSans & monospace typography helpers
│   │   ├── GraphQL/
│   │   │   └── GitHubGraphQLCatalog.swift   # GraphQL v4 queries & mutations (PRs, Issues, Profile, Recent)
│   │   ├── Markdown/
│   │   │   └── GitHubMarkdownView.swift     # WKWebView GFM renderer with issue/PR shorthand unfurling
│   │   ├── Models/
│   │   │   ├── GitHubDiscussionInboxModels.swift  # Discussions, Notifications, Shortcuts & 36 AlternateIcon models
│   │   │   ├── GitHubIssuePRModels.swift          # Issues, PRs, MergeBox, ReviewThreads & Timeline models
│   │   │   ├── GitHubRepoModels.swift             # Repositories, Releases, FileTree, Actions & CodeSearch models
│   │   │   ├── GitHubUserModels.swift             # Profiles, Statuses, Achievements & Explore feed models
│   │   │   └── RelativeTimeFormatter.swift        # Compact GitHub-style interval formatter (2m, 11h, 3d)
│   │   ├── Networking/
│   │   │   ├── AppLogger.swift                    # Structured OSLog subsystems
│   │   │   ├── CopilotAPIClient.swift             # Multi-tier live Copilot Threads SSE & completions client
│   │   │   ├── EncryptedDiskCache.swift           # AES-256-GCM + HTTP ETag authenticated response cache
│   │   │   ├── GitHubAPIClient.swift              # Actor-isolated REST v3 + GraphQL v4 + Actions log processor
│   │   │   ├── GitHubAchievementsService.swift    # Live github.com achievement catalog & timeline HTML parser
│   │   │   ├── GitHubDeviceAuthService.swift      # RFC 8628 OAuth 2.0 Device Flow polling service
│   │   │   ├── GitHubExploreService.swift         # Live Trending HTML & public activity feed service
│   │   │   └── SessionStore.swift                 # Observable session state, My Work, Favorites & Copilot threads
│   │   └── Security/
│   │       ├── BiometricVaultGate.swift           # Keychain SecAccessControl .biometryCurrentSet App Lock
│   │       ├── CertificateTrustEvaluator.swift    # Async SecTrustEvaluateAsyncWithError TLS chain validator
│   │       ├── CryptoVault.swift                  # AES-GCM, ChaChaPoly, HMAC, ECDH, HPKE, ML-KEM-768, ML-DSA-65
│   │       ├── FirstLaunchKeychainCleaner.swift   # Fresh-install Keychain hygiene
│   │       ├── KeychainError.swift                # Typed Security.framework OSStatus error mapping
│   │       ├── KeychainVault.swift                # Actor-isolated atomic Keychain CRUD
│   │       ├── SecureEnclaveKeyManager.swift      # Hardware Secure Enclave P-256 signing/agreement keys
│   │       └── SmartCardTokenService.swift        # CryptoTokenKit TKTokenWatcher & NFC PIV smart card support
│   ├── Features/
│   │   ├── Achievements/
│   │   │   └── AchievementsVaultView.swift        # Full achievement collection grid & detail inspection
│   │   ├── Arcade/
│   │   │   └── FlappyOctocatArcadeView.swift      # 60/120fps SpriteKit Flappy Octocat mini-game
│   │   ├── Auth/
│   │   │   ├── AuthenticationSheetView.swift      # Multi-method sign-in sheet (GitHub, GHES, Device Flow, PAT)
│   │   │   └── NativeGitHubLoginView.swift        # Native GitHub OAuth sign-in flow
│   │   ├── Comments/
│   │   │   └── NativeCommentComposerSheet.swift   # GFM Markdown toolbar, live preview & review submission sheet
│   │   ├── Copilot/
│   │   │   └── CopilotChatView.swift              # Copilot Hub, conversation screen, model sheet & composer
│   │   ├── Discussions/
│   │   │   └── DiscussionsListView.swift          # Repository & global GitHub Discussions viewer
│   │   ├── Explore/
│   │   │   └── ExploreViews.swift                 # Explore Hub, Trending Repositories & live Activity feed
│   │   ├── Home/
│   │   │   ├── CreateIssueFlowView.swift          # Repository picker & new issue creation sheet
│   │   │   ├── HomeDashboardView.swift            # Home dashboard, Edit My Work, Favorites, Shortcuts & Recent
│   │   │   └── NewRepositorySheetView.swift       # Create new public/private repository sheet
│   │   ├── Inbox/
│   │   │   └── InboxNotificationsView.swift       # Notification inbox, filter bar & batch triage controls
│   │   ├── Issues/
│   │   │   ├── IssueDetailView.swift              # Issue detail, timeline fold, cross-references & metadata
│   │   │   └── IssuesListView.swift               # Filterable repository & global issues list
│   │   ├── Profile/
│   │   │   └── UserProfileView.swift              # User/Org profile, ambient bloom, status editor & followers
│   │   ├── PullRequests/
│   │   │   ├── PullRequestDetailView.swift        # PR detail, Reviews, Checks donut, MergeBox & Files Changed
│   │   │   └── PullRequestsListView.swift         # Open/Closed/Merged pull requests list
│   │   ├── Repositories/
│   │   │   ├── RepositoriesListView.swift         # User & organization repositories list
│   │   │   ├── RepositoryDetailView.swift         # Banded repository screen, branch picker & Seti file browser
│   │   │   └── RepositorySubscreensView.swift     # Commits, Releases, Actions, Workflow Runs & CI Step Logs
│   │   ├── Search/
│   │   │   └── GlobalSearchView.swift             # Syntax-highlighted search bar, 6 scopes & live results
│   │   ├── Settings/
│   │   │   └── SettingsAndSecurityView.swift      # Official Settings, App Icon picker, Code Options & Security
│   │   └── Starred/
│   │       └── StarredRepositoriesView.swift      # Starred repositories browser
│   └── Resources/
│       ├── Assets.xcassets/
│       │   ├── AccentColor.colorset/              # App accent color
│       │   ├── AppIcon.appiconset/                # Primary Any, Dark & Tinted 1024x1024 GitHub icons
│       │   ├── AlternateAppIcons/                 # 35 alternate .appiconset bundles (CFBundleAlternateIcons)
│       │   ├── AlternateIcons/                    # 36 @3x picker preview imagesets
│       │   ├── CustomEmojis/                      # 20 custom GitHub status & reaction emojis
│       │   ├── FlappySprites/                     # 20 SpriteKit Flappy Octocat textures
│       │   ├── GitHubUI/                          # 43 brand, AI model provider & UI icons
│       │   ├── MarkdownAssets/                    # GFM CSS & WebView runtime scripts
│       │   └── Octicons/                          # 214 vector Primer Octicon imagesets
│       └── Fonts/
│           ├── HubotSans-{Regular,Medium,SemiBold,Bold}.ttf
│           ├── MonaSans-{Regular,Medium,SemiBold,Bold}.ttf
│           └── PixeloidSans-mLxMm.ttf
└── ZitTests/
    ├── ZitAuthAndTLSTests.swift                   # Keychain, OAuth Device Flow & TLS trust evaluation tests
    ├── ZitCoreTests.swift                         # Parsers, Seti icons, search highlighting, crypto & permissions
    └── ZitUIVerificationTests.swift               # Live Simulator rendering & Copilot streaming integration suite
```

---

## Architecture Notes

- **Approachable Swift 6.3 Concurrency**: The target builds with `-swift-version 6` and `-default-isolation=MainActor` (`InferIsolatedConformances` + `NonisolatedNonsendingByDefault`). Pure domain models and parsers are marked `nonisolated` and `Sendable`, while network I/O (`GitHubAPIClient`) and credential storage (`KeychainVault`, `EncryptedDiskCache`) run inside dedicated Swift `actor`s.
- **Right Framework for Each Surface**:
  - **SwiftUI + Observation (`@Observable`)** drives declarative screen composition, sheets, and iOS 26 Liquid Glass containers.
  - **UIKit (`UICollectionView` + `UITextField`)** powers line-virtualized diffs/source files (`NativeDiffCollectionView`) and IME-safe live syntax highlighting (`SyntaxHighlightedSearchTextField`).
  - **WebKit (`WKWebView`)** renders complex GitHub-Flavored Markdown tables, task lists, math blocks, and inline `#issue`/`#pr` unfurls with zero layout jitter.
  - **SpriteKit (`SKScene`)** drives the 60/120fps Flappy Octocat arcade scene.

---

## Requirements

- **macOS** with **Xcode 26.0+** (Swift 6.3 toolchain)
- **iOS 26.0+** Simulator or physical iPhone / iPad

---

## Getting Started

1. **Clone the repository**
   ```bash
   git clone https://github.com/williamcachamwri/Zit.git
   cd Zit
   ```

2. **Open in Xcode**
   ```bash
   open Zit.xcodeproj
   ```
   Select the **Zit** scheme, choose an **iPhone 17 Pro** simulator (or your physical device with your Apple Developer team selected), and press **Cmd + R**.

3. **Build & run the test suite from the command line**
   ```bash
   # Build for iOS Simulator (unsigned local build)
   xcodebuild build \
     -project Zit.xcodeproj \
     -scheme Zit \
     -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
     CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO

   # Run all 30 unit, cryptography, TLS, and UI verification tests
   xcodebuild test \
     -project Zit.xcodeproj \
     -scheme Zit \
     -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
     CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO
   ```

---

## License

Built for educational, personal, and engineering research use. GitHub, Octocat, Primer, Octicons, and GitHub Copilot are trademarks of GitHub, Inc.
