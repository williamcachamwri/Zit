import Foundation
import SwiftUI

nonisolated struct AchievementUnlockEvent: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(referenceLabel)-\(subtitle)" }
    let referenceLabel: String // e.g. "ploglabs/molly-terminal#46"
    let referenceHref: String? // e.g. "/ploglabs/molly-terminal/pull/46"
    let subtitle: String       // e.g. "2nd pull request merged"
}

nonisolated struct AchievementDetailSnapshot: Codable, Hashable, Sendable {
    let descriptionText: String?
    let unlockedDateLabel: String? // e.g. "Unlocked May 26"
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
            [Color(red: 0.24, green: 0.78, blue: 0.44), Color(red: 0.56, green: 0.88, blue: 0.36)]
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

    /// Deep atmospheric modal canvas matching the official GitHub iOS Achievement Pager (`photo_2_2026-12-01_01-37-59.jpg`: `#012652` -> `#03326C`).
    var modalBackdropGradient: [Color] {
        switch slug.lowercased() {
        case "pull-shark":
            [Color(red: 0.008, green: 0.153, blue: 0.329), Color(red: 0.016, green: 0.200, blue: 0.431)]
        case "yolo":
            [Color(red: 0.196, green: 0.102, blue: 0.345), Color(red: 0.125, green: 0.204, blue: 0.420)]
        case "pair-extraordinaire":
            [Color(red: 0.039, green: 0.224, blue: 0.173), Color(red: 0.063, green: 0.286, blue: 0.212)]
        case "starstruck":
            [Color(red: 0.227, green: 0.145, blue: 0.039), Color(red: 0.165, green: 0.106, blue: 0.235)]
        case "quickdraw":
            [Color(red: 0.239, green: 0.141, blue: 0.059), Color(red: 0.157, green: 0.094, blue: 0.059)]
        case "galaxy-brain":
            [Color(red: 0.157, green: 0.075, blue: 0.322), Color(red: 0.255, green: 0.094, blue: 0.353)]
        case "public-sponsor":
            [Color(red: 0.275, green: 0.067, blue: 0.224), Color(red: 0.176, green: 0.067, blue: 0.286)]
        case "arctic-code-vault-contributor":
            [Color(red: 0.035, green: 0.176, blue: 0.310), Color(red: 0.055, green: 0.243, blue: 0.396)]
        case "mars-2020-contributor":
            [Color(red: 0.267, green: 0.090, blue: 0.075), Color(red: 0.165, green: 0.067, blue: 0.090)]
        default:
            [Color(red: 0.035, green: 0.153, blue: 0.322), Color(red: 0.067, green: 0.196, blue: 0.380)]
        }
    }

    var fallbackSymbol: String {
        switch slug.lowercased() {
        case "pull-shark": "arrow.triangle.merge"
        case "yolo": "bolt.fill"
        case "pair-extraordinaire": "person.2.fill"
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

            HStack(spacing: -8) {
                ForEach(Array(achievements.prefix(6).enumerated()), id: \.element.id) { idx, item in
                    Button {
                        HapticFeedback.tap()
                        if let onSelectAchievement {
                            onSelectAchievement(idx)
                        } else {
                            onTap()
                        }
                    } label: {
                        AchievementCircleAvatar(achievement: item, size: 32)
                    }
                    .buttonStyle(TactilePressStyle())
                    .zIndex(Double(10 - idx))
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
    var size: CGFloat = 32
    var showTierPill: Bool = true

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let url = achievement.badgeImageURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            vectorFallback
                        }
                    }
                } else {
                    vectorFallback
                }
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
            .overlay(
                Circle()
                    .strokeBorder(.white, lineWidth: size >= 160 ? 9 : (size > 48 ? 3.5 : 2))
            )
            .shadow(color: .black.opacity(0.35), radius: size >= 160 ? 12 : 3, x: 0, y: size >= 160 ? 6 : 1)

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
