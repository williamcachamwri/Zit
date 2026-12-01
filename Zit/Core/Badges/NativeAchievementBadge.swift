import Foundation
import SwiftUI

nonisolated struct AchievementUnlockEvent: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(referenceLabel)-\(subtitle)" }
    let referenceLabel: String // e.g. "williamcachamwri/Snything#1" or "ploglabs/molly-terminal#46"
    let referenceHref: String? // e.g. "/williamcachamwri/Snything/pull/1"
    let subtitle: String       // e.g. "Coauthored with @github-copilot-cli" or "2nd pull request merged"
}

nonisolated struct AchievementDetailSnapshot: Codable, Hashable, Sendable {
    let descriptionText: String?
    let unlockedDateLabel: String? // e.g. "Unlocked May 31"
    var tierCount: Int? = nil
    let tierImageURLs: [URL]
    let events: [AchievementUnlockEvent]
}

struct GitHubAchievement: Identifiable, Hashable, Codable, Sendable {
    var id: String { "\(slug)-\(tierCount)" }
    let slug: String
    let name: String
    let tierCount: Int
    let badgeImageURL: URL?
    let summary: String
    let unlockedContext: String?
    let unlockedURL: URL?

    var tierDisplayBadge: String? {
        guard tierCount > 1 else { return nil }
        return "x\(tierCount)"
    }

    var tierMetalColor: Color {
        switch tierCount {
        case 4...: Color(red: 0.96, green: 0.78, blue: 0.26) // Gold
        case 3: Color(red: 0.78, green: 0.82, blue: 0.88)    // Silver
        case 2: Color(red: 0.84, green: 0.54, blue: 0.34)    // Bronze
        default: PrimerPalette.fgAccent
        }
    }

    var paletteGradient: [Color] {
        switch slug.lowercased() {
        case "pull-shark":
            [Color(red: 0.12, green: 0.48, blue: 0.96), Color(red: 0.08, green: 0.76, blue: 0.92)]
        case "yolo":
            [Color(red: 0.96, green: 0.44, blue: 0.62), Color(red: 0.42, green: 0.68, blue: 0.98)]
        case "pair-extraordinaire":
            [Color(red: 0.22, green: 0.74, blue: 0.30), Color(red: 0.62, green: 0.92, blue: 0.42)]
        case "quickdraw":
            [Color(red: 0.95, green: 0.68, blue: 0.18), Color(red: 0.88, green: 0.38, blue: 0.16)]
        case "starstruck":
            [Color(red: 0.98, green: 0.76, blue: 0.18), Color(red: 0.94, green: 0.48, blue: 0.12)]
        case "galaxy-brain":
            [Color(red: 0.58, green: 0.32, blue: 0.95), Color(red: 0.92, green: 0.36, blue: 0.76)]
        case "public-sponsor":
            [Color(red: 0.92, green: 0.32, blue: 0.64), Color(red: 0.68, green: 0.24, blue: 0.84)]
        case "arctic-code-vault-contributor":
            [Color(red: 0.32, green: 0.74, blue: 0.96), Color(red: 0.14, green: 0.34, blue: 0.68)]
        case "mars-2020-contributor":
            [Color(red: 0.92, green: 0.36, blue: 0.22), Color(red: 0.58, green: 0.18, blue: 0.16)]
        case "heart-on-your-sleeve":
            [Color(red: 0.95, green: 0.28, blue: 0.42), Color(red: 0.98, green: 0.56, blue: 0.38)]
        case "open-sourcerer":
            [Color(red: 0.44, green: 0.28, blue: 0.92), Color(red: 0.20, green: 0.76, blue: 0.68)]
        default:
            [Color(red: 0.22, green: 0.52, blue: 0.96), Color(red: 0.48, green: 0.34, blue: 0.92)]
        }
    }

    /// Exact official GitHub iOS Achievement Pager modal backgrounds (`GraphQLDotcom` `tier(number: 1).backgroundColor`):
    /// - `Pair Extraordinaire` (`Ảnh 9`): `#1D6F0B` (`rgb(0.114, 0.435, 0.043)`)
    /// - `Pull Shark` (`photo_2`): `#0F396F` (`rgb(0.059, 0.224, 0.435)`)
    var modalSolidBackground: Color {
        switch slug.lowercased() {
        case "pair-extraordinaire":
            Color(red: 0.114, green: 0.435, blue: 0.043) // #1D6F0B
        case "pull-shark":
            Color(red: 0.059, green: 0.224, blue: 0.435) // #0F396F
        case "yolo":
            Color(red: 0.353, green: 0.102, blue: 0.361) // #5A1A5C
        case "starstruck":
            Color(red: 0.420, green: 0.212, blue: 0.039) // #6B360A
        case "quickdraw":
            Color(red: 0.431, green: 0.196, blue: 0.047) // #6E320C
        case "galaxy-brain":
            Color(red: 0.180, green: 0.094, blue: 0.365) // #2E185D
        case "public-sponsor":
            Color(red: 0.345, green: 0.090, blue: 0.255) // #581741
        case "arctic-code-vault-contributor":
            Color(red: 0.051, green: 0.204, blue: 0.361) // #0D345C
        case "mars-2020-contributor":
            Color(red: 0.349, green: 0.114, blue: 0.086) // #591D16
        case "heart-on-your-sleeve":
            Color(red: 0.388, green: 0.090, blue: 0.161) // #631729
        case "open-sourcerer":
            Color(red: 0.161, green: 0.106, blue: 0.361) // #291B5C
        default:
            Color(red: 0.059, green: 0.224, blue: 0.435)
        }
    }

    var modalBackdropGradient: [Color] {
        [modalSolidBackground, modalSolidBackground]
    }

    /// Official `GitHub.app` (`ProfileAchievementFragment`: `tier(number: 1) { badgeImageUrl }`) ALWAYS renders
    /// Tier-1 (`-default-`) full-color artwork rather than web's silver/bronze/gold monochrome tier variants (`Ảnh 7` & `Ảnh 9`)!
    nonisolated static func canonicalTier1BadgeURL(for slug: String, scrapedURL: URL?) -> URL? {
        if let s = scrapedURL?.absoluteString, s.contains("-default-") {
            return scrapedURL
        }
        let knownDefaults: [String: String] = [
            "pair-extraordinaire": "https://github.githubassets.com/assets/pair-extraordinaire-default-579438a20e01.png",
            "pull-shark": "https://github.githubassets.com/assets/pull-shark-default-498c279a747d.png",
            "starstruck": "https://github.githubassets.com/assets/starstruck-default-b6610abad518.png",
            "quickdraw": "https://github.githubassets.com/assets/quickdraw-default-39c6aec8ff89.png",
            "yolo": "https://github.githubassets.com/assets/yolo-default-be0bbff04951.png",
            "galaxy-brain": "https://github.githubassets.com/assets/galaxy-brain-default-847262c21056.png",
            "public-sponsor": "https://github.githubassets.com/assets/public-sponsor-default-9fa68986b057.png",
            "arctic-code-vault-contributor": "https://github.githubassets.com/assets/arctic-code-vault-contributor-default-df8d74122a06.png",
            "mars-2020-contributor": "https://github.githubassets.com/assets/mars-2020-contributor-default-c2ff6f01d031.png",
            "heart-on-your-sleeve": "https://github.githubassets.com/assets/heart-on-your-sleeve-default-b989a2aa5c18.png",
            "open-sourcerer": "https://github.githubassets.com/assets/open-sourcerer-default-03c5f9b87928.png",
        ]
        if let known = knownDefaults[slug.lowercased()], let url = URL(string: known) {
            return url
        }
        return scrapedURL
    }

    var fallbackSymbol: String {
        switch slug.lowercased() {
        case "pull-shark": "arrow.triangle.merge"
        case "yolo": "bolt.fill"
        case "pair-extraordinaire": "leaf.fill"
        case "quickdraw": "hare.fill"
        case "starstruck": "star.circle.fill"
        case "galaxy-brain": "brain.head.profile"
        case "public-sponsor": "heart.circle.fill"
        case "arctic-code-vault-contributor": "snowflake"
        case "mars-2020-contributor": "sparkles"
        default: "trophy.fill"
        }
    }

    nonisolated static let officialCatalogDefinitions: [(slug: String, name: String, criteria: String)] = [
        ("pull-shark", "Pull Shark", "opened pull requests that have been merged."),
        ("yolo", "YOLO", "merged a pull request without code review."),
        ("pair-extraordinaire", "Pair Extraordinaire", "coauthored commits on merged pull requests."),
        ("quickdraw", "Quickdraw", "closed an issue or pull request within 5 minutes of opening."),
        ("starstruck", "Starstruck", "created a repository that has many stars."),
        ("galaxy-brain", "Galaxy Brain", "provided accepted answers in GitHub Discussions."),
        ("public-sponsor", "Public Sponsor", "sponsored open source work via GitHub Sponsors."),
        ("arctic-code-vault-contributor", "Arctic Code Vault Contributor", "contributed code to repositories in the 2020 GitHub Archive Program."),
        ("mars-2020-contributor", "Mars 2020 Helicopter Contributor", "contributed to open source repositories used in the Ingenuity Mars Helicopter."),
        ("heart-on-your-sleeve", "Heart On Your Sleeve", "reacted to work on GitHub with ❤️."),
        ("open-sourcerer", "Open Sourcerer", "had pull requests merged in multiple public repositories."),
    ]
}

struct AchievementPileView: View {
    let achievements: [GitHubAchievement]
    var onSelectAchievement: ((Int) -> Void)? = nil
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            OcticonView(name: "trophy", size: 16)
                .foregroundStyle(PrimerPalette.fgMuted)

            HStack(spacing: -7) {
                ForEach(Array(achievements.prefix(6).enumerated()), id: \.element.id) { idx, item in
                    Button {
                        HapticFeedback.tap()
                        if let onSelectAchievement {
                            onSelectAchievement(idx)
                        } else {
                            onTap()
                        }
                    } label: {
                        AchievementCircleAvatar(achievement: item, size: 35, showTierPill: false)
                    }
                    .buttonStyle(TactilePressStyle())
                    // Official `AchievementPileView` stacks left-over-right (`idx 0` on top of `idx 1`!)
                    .zIndex(Double(20 - idx))
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Achievements: \(achievements.map(\.name).joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
    }
}

struct AchievementCircleAvatar: View {
    let achievement: GitHubAchievement
    var size: CGFloat = 35
    var overrideImageURL: URL? = nil
    var showTierPill: Bool = true

    var body: some View {
        let targetURL = GitHubAchievement.canonicalTier1BadgeURL(
            for: achievement.slug,
            scrapedURL: overrideImageURL ?? achievement.badgeImageURL
        )

        ZStack(alignment: .bottomTrailing) {
            // Official GitHub `*-default-*.png` (296x296) ALREADY bakes in the exact white ring + soft outer shadow!
            // Render the PNG directly at `size x size` without wrapping in a duplicate white `Circle()`!
            if let url = targetURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .scaledToFit()
                            .frame(width: size, height: size)
                    default:
                        fallbackRingedBadge
                    }
                }
            } else {
                fallbackRingedBadge
            }

            if showTierPill, let tierText = achievement.tierDisplayBadge, size >= 36 && size < 150 {
                Text(tierText)
                    .font(.system(size: max(9, size * 0.22), weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(achievement.tierMetalColor, in: .capsule)
                    .overlay(Capsule().strokeBorder(.black.opacity(0.35), lineWidth: 1))
                    .offset(x: 3, y: 2)
            }
        }
    }

    private var fallbackRingedBadge: some View {
        let ringWidth: CGFloat = size >= 160 ? 10.0 : 1.6
        let inner = size * 0.926
        return ZStack {
            Circle()
                .fill(.white)
                .frame(width: inner, height: inner)
            vectorFallback
                .frame(width: max(8, inner - ringWidth * 2), height: max(8, inner - ringWidth * 2))
                .clipShape(.circle)
        }
        .frame(width: size, height: size)
    }

    private var vectorFallback: some View {
        ZStack {
            LinearGradient(
                colors: achievement.paletteGradient,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: achievement.fallbackSymbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
