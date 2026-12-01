import SwiftUI
import UIKit

enum FluidMotion {
    /// Critically damped default UI spring (damping = 1.0, response = 0.32) — zero distracting overshoot.
    static let standard = Animation.smooth(duration: 0.32)

    /// Snappy micro-interaction spring for pills, filters, and toggles.
    static let snappy = Animation.snappy(duration: 0.26, extraBounce: 0.06)

    /// Under-damped momentum spring reserved for physical throws, stars, and FAB morphing.
    static let momentum = Animation.spring(duration: 0.40, bounce: 0.22)

    /// Apple exponential scroll/flick projection: (v / 1000) * d / (1 - d)
    nonisolated static func projectedOffset(velocity: CGFloat, decelerationRate: CGFloat = 0.994) -> CGFloat {
        (velocity / 1000.0) * decelerationRate / (1.0 - decelerationRate)
    }

    /// Apple progressive boundary rubber-banding: (overshoot * dim * c) / (dim + c * |overshoot|)
    nonisolated static func rubberBand(overshoot: CGFloat, dimension: CGFloat, constant: CGFloat = 0.55) -> CGFloat {
        guard dimension > 0 else { return 0 }
        return (overshoot * dimension * constant) / (dimension + constant * abs(overshoot))
    }
}

enum HapticFeedback {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.75)
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func commit() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.9)
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

/// Instant pointer-down response button style (`scale(0.97)` on press, continuous spring release).
struct TactilePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressedScale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.2, bounce: 0.0), value: configuration.isPressed)
    }
}
