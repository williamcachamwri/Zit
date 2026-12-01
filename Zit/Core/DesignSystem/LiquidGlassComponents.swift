import SwiftUI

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
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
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
                        .foregroundStyle(PrimerPalette.fgMuted)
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
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(TactilePressStyle())

                Button {
                    HapticFeedback.tap()
                    onInfo()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .frame(width: 42, height: 42)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(TactilePressStyle())
                .accessibilityLabel("Details and Metadata")
            }
        }
    }
}
