# Zit — Native iOS 26 Liquid Glass GitHub Client

**Zit** (`com.zit.github`) is a native Swift 6.3 + iOS 26 GitHub client built with Apple's **Liquid Glass** design language, hardware-minded **Keychain + CryptoKit + CryptoTokenKit** security, **UIKit** diffable collection view performance for source/diff rendering, **SpriteKit** 60/120fps arcade physics, and **100% live GitHub APIs** (zero mock data).

## Highlights

- **100% Live GitHub Backend (Zero Mock Data)**:
  - Connects directly to `https://api.github.com` (REST v3 & GraphQL v4), `https://github.com` (live Achievements, Contribution Calendar, and Trending feeds), and `https://models.github.ai` (Server-Sent Events streaming Copilot AI inference).
  - Supports native **Sign in with GitHub** (`ASWebAuthenticationSession` OAuth 2.0), **Sign in with GitHub Enterprise Server (GHES)**, **OAuth 2.0 Device Flow** (`POST /login/device/code`), and **Keychain Personal Access Tokens** (`ghp_...` / `github_pat_...`).
- **Native GitHub Badges, Primer Palette & Vector Octicons**:
  - **902 Primer Semantic Color Tokens** (Light & Dark dynamic variants) + **769 Primer Vector Octicons** (`Assets.xcassets/Octicons`).
  - **All 11 Native GitHub Achievement Badges** (`Pull Shark`, `YOLO`, `Pair Extraordinaire`, `Quickdraw`, `Starstruck`, `Galaxy Brain`, `Public Sponsor`, `Arctic Code Vault Contributor`, `Mars 2020 Helicopter Contributor`, `Heart On Your Sleeve`, `Open Sourcerer`) with overlapping `AchievementPileView`, tier indicators (`x2` Bronze, `x3` Silver, `x4` Gold), and interactive 3D tilt holographic inspection.
  - **Account & Inline Status Badges**: `Developer Program Member`, `PRO`, `GitHub Star`, `STAFF`, `Security Bug Bounty Hunter`, `GitHub Sponsor`, PR/Issue state pills, monospace branch pills, Checks/Reviews status pills, and WCAG auto-contrast issue labels.
  - **35 Native Alternate App Icons**, **20 Custom GitHub Reaction Emojis**, **43 GitHubUI Brand & AI Provider Icons**, and bundled `MonaSans`, `HubotSans`, and `PixeloidSans` typography.
- **iOS 26 Liquid Glass & Fluid Motion**:
  - Native `GlassEffectContainer`, `.glassEffect(.regular.interactive())`, `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)`, and `.tabBarMinimizeBehavior(.onScrollDown)`.
  - Critically damped springs, momentum projection, progressive rubber-banding, instant touch-down press feedback, and full Reduce Motion accessibility compliance.
- **Defense-in-Depth Security**:
  - Dedicated `actor KeychainVault` (`kSecClassInternetPassword` & `kSecClassGenericPassword`, explicit `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, atomic add-or-update, first-launch stale item hygiene).
  - Keychain-bound biometric lock via `SecAccessControl` `.biometryCurrentSet` (no patchable `LAContext` boolean gate).
  - `CryptoVault` random-nonce `AES-256-GCM` + AAD HTTP ETag disk cache, `ChaChaPoly`, `SHA-256` / `SHA3-256`, constant-time `HMAC-SHA256`, `P-256` ECDH + `HKDF`, `HPKE` (RFC 9180), and iOS 26 Post-Quantum `ML-KEM-768` & `ML-DSA-65`.
  - `CryptoTokenKit` (`TKTokenWatcher` + iOS 26 `createNFCSlot` contactless PIV smart card session) and asynchronous TLS public-key chain verification (`SecTrustEvaluateAsyncWithError`).

## Build & Run on Simulator

```bash
xcodebuild -project Zit.xcodeproj \
  -scheme Zit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  build

xcodebuild -project Zit.xcodeproj \
  -scheme Zit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test
```
