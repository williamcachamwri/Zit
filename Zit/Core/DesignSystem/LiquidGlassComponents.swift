import SwiftUI

/// Standalone circular Liquid Glass button for surfaces OUTSIDE `UINavigationBar`
/// (e.g., `GlobalSearchView`, `AchievementDetailModalView`, floating action buttons).
/// Uses `.buttonStyle(.plain)` + `.glassEffect(.regular.interactive(), in: .circle)` so there is
/// NEVER an inner rectangular bezel (`Ảnh 5`) or +13pt double-padding inflation (`Ảnh 4`).
struct LiquidGlassIconButton: View {
    let systemImage: String?
    let octicon: String?
    let accessibilityTitle: String
    var size: CGFloat = 40
    let action: () -> Void

    init(systemImage: String, accessibilityTitle: String, size: CGFloat = 40, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.octicon = nil
        self.accessibilityTitle = accessibilityTitle
        self.size = size
        self.action = action
    }

    init(octicon: String, accessibilityTitle: String, size: CGFloat = 40, action: @escaping () -> Void) {
        self.systemImage = nil
        self.octicon = octicon
        self.accessibilityTitle = accessibilityTitle
        self.size = size
        self.action = action
    }

    var body: some View {
        Button {
            HapticFeedback.tap()
            action()
        } label: {
            Group {
                if let octicon {
                    OcticonView(name: octicon, size: 18)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                }
            }
            .foregroundStyle(PrimerPalette.fgDefault)
            .frame(width: size, height: size)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(accessibilityTitle)
    }
}

/// Native iOS 26 `UINavigationBar` circular Liquid Glass Back button (`<`).
/// Because `UINavigationBar` on iOS 26 automatically provides a circular Liquid Glass container
/// around single-icon `ToolbarItem`s, we must NOT apply `.buttonStyle(.glass)` or `.glassEffect` inside
/// `ToolbarItem` (which caused the inner gray square artifact in `Ảnh 5`).
struct NativeToolbarBackButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            HapticFeedback.tap()
            action()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PrimerPalette.fgDefault)
        }
        .accessibilityLabel("Back")
    }
}

struct NativeToolbarIconButton: View {
    let systemImage: String
    let accessibilityTitle: String
    let action: () -> Void

    var body: some View {
        Button {
            HapticFeedback.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PrimerPalette.fgDefault)
        }
        .accessibilityLabel(accessibilityTitle)
    }
}

struct LiquidGlassFilterPill: View {
    let title: String
    var isActive: Bool = false
    var hasDropdown: Bool = true
    var leadingOcticon: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            HapticFeedback.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if let leadingOcticon {
                    OcticonView(name: leadingOcticon, size: 14)
                }
                Text(title)
                    .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                if hasDropdown {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isActive ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
                }
            }
            .foregroundStyle(isActive ? PrimerPalette.fgAccent : PrimerPalette.fgDefault)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(
                isActive ? .regular.tint(PrimerPalette.bgAccentMuted).interactive() : .regular.interactive(),
                in: .capsule
            )
        }
        .buttonStyle(TactilePressStyle())
    }
}

struct MyWorkIconBadge: View {
    let octicon: String
    let background: Color
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(background)
                .frame(width: size, height: size)
            OcticonView(name: octicon, size: size * 0.53)
                .foregroundStyle(.white)
        }
    }
}

/// Bottom-right floating `[ 💬 Comment ]  ( ⓘ )` Liquid Glass cluster (`Ảnh 4` & `Ảnh 5` parity).
/// Uses `.buttonStyle(.plain)` with `.contentShape(...)` inside the label and `.glassEffect(.regular.interactive(), ...)`
/// applied on the outer `Button` (matching `LiquidGlassIconButton`) so taps on `(ⓘ)` NEVER get swallowed!
struct FloatingDetailActionsCluster: View {
    let onComment: () -> Void
    let onInfo: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    HapticFeedback.tap()
                    onComment()
                } label: {
                    HStack(spacing: 7) {
                        OcticonView(name: "comment", size: 16)
                        Text("Comment")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 17)
                    .padding(.vertical, 11)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("Comment")

                Button {
                    HapticFeedback.tap()
                    onInfo()
                } label: {
                    OcticonView(name: "info", size: 19, prefer24: true)
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Info")
            }
        }
    }
}
