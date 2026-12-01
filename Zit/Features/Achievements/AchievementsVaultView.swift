import SwiftUI

struct AchievementsVaultView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let login: String
    let unlockedAchievements: [GitHubAchievement]
    let profileHighlights: [ProfileHighlightKind]

    @State private var selectedAchievement: GitHubAchievement?
    @State private var dragTilt: CGSize = .zero
    @State private var showOcticonCodex: Bool = false
    @State private var showArcade: Bool = false

    private let sampleOcticons = [
        "mark-github", "copilot", "git-pull-request", "git-merge", "git-branch",
        "issue-opened", "issue-closed", "comment-discussion", "repo", "star-fill",
        "trophy", "cpu", "shield-lock", "key", "verified", "rocket", "flame",
        "zap", "beaker", "bug", "code", "terminal", "workflow", "package",
    ]

    private let customEmojis = [
        "octocat", "shipit", "godmode", "feelsgood", "finnadie", "goberserk",
        "hurtrealbad", "neckbeard", "rage1", "rage2", "suspect", "trollface",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let hero = selectedAchievement ?? unlockedAchievements.first {
                    interactiveHoloShowcase(hero)
                }

                if !unlockedAchievements.isEmpty {
                    unlockedGridSection
                }

                if !profileHighlights.isEmpty {
                    highlightsSection
                }

                officialCatalogSection

                nativeEmojisSection

                nativeOcticonsSampleSection

                arcadeLauncherCard
            }
            .padding(16)
            .padding(.bottom, 90)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Native Badges & Codex")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
        }
        .fullScreenCover(isPresented: $showArcade) {
            FlappyOctocatArcadeView()
        }
    }

    private func interactiveHoloShowcase(_ item: GitHubAchievement) -> some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: item.paletteGradient.map { $0.opacity(0.28) } + [PrimerPalette.canvasElevated],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Dynamic specular foil sheen reacting 1:1 to finger drag
                LinearGradient(
                    colors: [
                        .clear,
                        .white.opacity(0.22),
                        .clear,
                    ],
                    startPoint: UnitPoint(x: 0.2 + dragTilt.width / 220.0, y: 0.1 + dragTilt.height / 220.0),
                    endPoint: UnitPoint(x: 0.8 + dragTilt.width / 220.0, y: 0.9 + dragTilt.height / 220.0)
                )
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

                VStack(spacing: 14) {
                    AchievementCircleAvatar(achievement: item, size: 112)

                    Text(item.name)
                        .font(ZitTypography.display(24))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    Text(item.summary)
                        .font(.subheadline)
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)

                    HStack(spacing: 10) {
                        if let tier = item.tierDisplayBadge {
                            Text("Tier \(tier)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(item.tierMetalColor, in: .capsule)
                        }
                        Text("Unlocked by @\(login)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                }
                .padding(.vertical, 26)
            }
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .rotation3DEffect(
                .degrees(reduceMotion ? 0 : Double(dragTilt.width / 10)),
                axis: (x: 0, y: 1, z: 0)
            )
            .rotation3DEffect(
                .degrees(reduceMotion ? 0 : Double(-dragTilt.height / 12)),
                axis: (x: 1, y: 0, z: 0)
            )
            .gesture(
                DragGesture()
                    .onChanged { value in
                        dragTilt = CGSize(
                            width: FluidMotion.rubberBand(overshoot: value.translation.width, dimension: 120),
                            height: FluidMotion.rubberBand(overshoot: value.translation.height, dimension: 120)
                        )
                    }
                    .onEnded { _ in
                        withAnimation(FluidMotion.momentum) {
                            dragTilt = .zero
                        }
                    }
            )
        }
    }

    private var unlockedGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Unlocked Achievements (\(unlockedAchievements.count))")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 12)], spacing: 12) {
                ForEach(unlockedAchievements) { ach in
                    Button {
                        HapticFeedback.selection()
                        withAnimation(FluidMotion.snappy) {
                            selectedAchievement = ach
                        }
                    } label: {
                        VStack(spacing: 8) {
                            AchievementCircleAvatar(achievement: ach, size: 62)
                            Text(ach.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .lineLimit(1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(selectedAchievement?.id == ach.id ? PrimerPalette.fgAccent : PrimerPalette.hairline, lineWidth: 1.2)
                        )
                    }
                    .buttonStyle(TactilePressStyle())
                }
            }
        }
    }

    private var highlightsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Account Program Badges")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            ForEach(profileHighlights, id: \.rawValue) { badge in
                HStack(spacing: 12) {
                    OcticonView(name: badge.octicon, size: 18)
                        .foregroundStyle(badge.tint)
                    Text(badge.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Text("Verified")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PrimerPalette.fgOpen)
                }
                .padding(14)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var officialCatalogSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GitHub Native Achievement Taxonomy")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            VStack(spacing: 8) {
                ForEach(GitHubAchievement.officialCatalogDefinitions, id: \.slug) { spec in
                    let isUnlocked = unlockedAchievements.contains { $0.slug == spec.slug }
                    let badgeModel = unlockedAchievements.first { $0.slug == spec.slug } ?? GitHubAchievement(
                        slug: spec.slug,
                        name: spec.name,
                        tierCount: 1,
                        badgeImageURL: nil,
                        summary: spec.criteria,
                        unlockedContext: nil,
                        unlockedURL: nil
                    )
                    HStack(spacing: 12) {
                        AchievementCircleAvatar(achievement: badgeModel, size: 42)
                            .opacity(isUnlocked ? 1.0 : 0.65)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(spec.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                if isUnlocked {
                                    ChecksStatusRowPill(label: "Unlocked", state: .passing)
                                }
                            }
                            Text(spec.criteria)
                                .font(.caption)
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var nativeEmojisSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Extracted Native GitHub Custom Emojis")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 10) {
                ForEach(customEmojis, id: \.self) { name in
                    VStack(spacing: 6) {
                        NativeBrandIcon(name: "ghemoji-\(name)", size: 32, tinted: false)
                        Text(":\(name):")
                            .font(ZitTypography.mono(10))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var nativeOcticonsSampleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("769 Primer Vector Octicons (IPA Extracted)")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 10)], spacing: 10) {
                ForEach(sampleOcticons, id: \.self) { icon in
                    VStack(spacing: 6) {
                        OcticonView(name: icon, size: 20, prefer24: true)
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text(icon)
                            .font(.system(size: 10))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var arcadeLauncherCard: some View {
        Button {
            HapticFeedback.commit()
            showArcade = true
        } label: {
            HStack(spacing: 14) {
                Image("flappy-Player_1")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Flappy Octocat SpriteKit Arcade")
                        .font(.headline)
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("Play the native SpriteKit Easter egg extracted from Flappy.framework")
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
                Spacer()
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(PrimerPalette.fgAccent)
            }
            .padding(16)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(TactilePressStyle())
    }
}
