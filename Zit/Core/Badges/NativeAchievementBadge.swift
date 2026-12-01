import Foundation
import SwiftUI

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
        ("pull-shark", "Pull Shark", "Opened pull requests that have been merged."),
        ("yolo", "YOLO", "Merged a pull request without code review."),
        ("pair-extraordinaire", "Pair Extraordinaire", "Coauthored commits on merged pull requests."),
        ("quickdraw", "Quickdraw", "Closed an issue or pull request within 5 minutes of opening."),
        ("starstruck", "Starstruck", "Created a repository that earned 16, 128, 512, or 4,096 stars."),
        ("galaxy-brain", "Galaxy Brain", "Provided accepted answers in GitHub Discussions."),
        ("public-sponsor", "Public Sponsor", "Sponsored open source work via GitHub Sponsors."),
        ("arctic-code-vault-contributor", "Arctic Code Vault Contributor", "Contributed code to repositories in the 2020 GitHub Archive Program."),
        ("mars-2020-contributor", "Mars 2020 Helicopter Contributor", "Contributed to open source repositories used in the Ingenuity Mars Helicopter."),
        ("heart-on-your-sleeve", "Heart On Your Sleeve", "Reacted to work on GitHub with ❤️."),
        ("open-sourcerer", "Open Sourcerer", "Had pull requests merged in multiple public repositories."),
    ]
}

struct AchievementPileView: View {
    let achievements: [GitHubAchievement]
    let onTap: () -> Void

    var body: some View {
        Button {
            HapticFeedback.tap()
            onTap()
        } label: {
            HStack(spacing: 10) {
                OcticonView(name: "trophy", size: 16)
                    .foregroundStyle(PrimerPalette.fgMuted)

                HStack(spacing: -8) {
                    ForEach(Array(achievements.prefix(6).enumerated()), id: \.element.id) { idx, item in
                        AchievementCircleAvatar(achievement: item, size: 32)
                            .zIndex(Double(10 - idx))
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(TactilePressStyle())
        .accessibilityLabel("Achievements: \(achievements.map(\.name).joined(separator: ", "))")
        .accessibilityHint("Opens the Achievement Vault")
    }
}

struct AchievementCircleAvatar: View {
    let achievement: GitHubAchievement
    var size: CGFloat = 32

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
                    .strokeBorder(.white, lineWidth: size > 48 ? 3 : 2)
            )
            .shadow(color: .black.opacity(0.35), radius: 3, x: 0, y: 1)

            if let tierText = achievement.tierDisplayBadge, size >= 36 {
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
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
