import SwiftUI
import UIKit

enum PrimerPalette {
    private static func dynamic(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    static let bgDefault = dynamic(light: (1.0000, 1.0000, 1.0000, 1.0000), dark: (0.0039, 0.0157, 0.0353, 1.0000))
    static let bgInset = dynamic(light: (0.9373, 0.9490, 0.9608, 1.0000), dark: (0.0824, 0.1059, 0.1373, 1.0000))
    static let bgMuted = dynamic(light: (0.9020, 0.9176, 0.9373, 1.0000), dark: (0.0824, 0.1059, 0.1373, 1.0000))
    static let bgEmphasis = dynamic(light: (0.1451, 0.1608, 0.1804, 1.0000), dark: (0.2392, 0.2667, 0.3020, 1.0000))
    static let bgBlack = dynamic(light: (0.1216, 0.1373, 0.1569, 1.0000), dark: (0.0039, 0.0157, 0.0353, 1.0000))
    static let bgAccentEmphasis = dynamic(light: (0.0353, 0.4118, 0.8549, 1.0000), dark: (0.0980, 0.3098, 0.6941, 1.0000))
    static let bgAccentMuted = dynamic(light: (0.8667, 0.9569, 1.0000, 1.0000), dark: (0.2196, 0.5451, 0.9922, 0.1000))
    static let bgOpenEmphasis = dynamic(light: (0.0196, 0.3647, 0.1255, 1.0000), dark: (0.0000, 0.3843, 0.1333, 1.0000))
    static let bgOpenMuted = dynamic(light: (0.8549, 0.9843, 0.8824, 1.0000), dark: (0.1804, 0.6275, 0.2627, 0.1500))
    static let bgClosedEmphasis = dynamic(light: (0.8118, 0.1333, 0.1804, 1.0000), dark: (0.6784, 0.0039, 0.0863, 1.0000))
    static let bgClosedMuted = dynamic(light: (1.0000, 0.9216, 0.9137, 1.0000), dark: (0.9725, 0.3176, 0.2863, 0.1000))
    static let bgDoneEmphasis = dynamic(light: (0.5098, 0.3137, 0.8745, 1.0000), dark: (0.4118, 0.1294, 0.8431, 1.0000))
    static let bgDoneMuted = dynamic(light: (0.9843, 0.9373, 1.0000, 1.0000), dark: (0.6706, 0.4902, 0.9725, 0.1500))
    static let bgDangerEmphasis = dynamic(light: (0.8118, 0.1333, 0.1804, 1.0000), dark: (0.6784, 0.0039, 0.0863, 1.0000))
    static let bgDangerMuted = dynamic(light: (1.0000, 0.9216, 0.9137, 1.0000), dark: (0.9725, 0.3176, 0.2863, 0.1000))
    static let bgAttentionEmphasis = dynamic(light: (0.6039, 0.4039, 0.0000, 1.0000), dark: (0.4824, 0.2863, 0.0000, 1.0000))
    static let bgAttentionMuted = dynamic(light: (1.0000, 0.9725, 0.7725, 1.0000), dark: (0.7333, 0.5020, 0.0353, 0.1500))
    static let bgSponsorsEmphasis = dynamic(light: (0.7490, 0.2235, 0.5373, 1.0000), dark: (0.6118, 0.1137, 0.4157, 1.0000))
    static let bgSponsorsMuted = dynamic(light: (1.0000, 0.9373, 0.9686, 1.0000), dark: (0.8588, 0.3804, 0.6353, 0.1000))
    static let bgSuccessEmphasis = dynamic(light: (0.0196, 0.3647, 0.1255, 1.0000), dark: (0.0000, 0.3843, 0.1333, 1.0000))
    static let bgSuccessMuted = dynamic(light: (0.8549, 0.9843, 0.8824, 1.0000), dark: (0.1804, 0.6275, 0.2627, 0.1500))
    static let bgNeutralEmphasis = dynamic(light: (0.2706, 0.2980, 0.3294, 1.0000), dark: (0.2392, 0.2667, 0.3020, 1.0000))
    static let bgNeutralMuted = dynamic(light: (0.8784, 0.9020, 0.9216, 1.0000), dark: (0.1294, 0.1569, 0.1882, 1.0000))
    static let fgDefault = dynamic(light: (0.1216, 0.1373, 0.1569, 1.0000), dark: (1.0000, 1.0000, 1.0000, 1.0000))
    static let fgMuted = dynamic(light: (0.2706, 0.2980, 0.3294, 1.0000), dark: (0.7176, 0.7412, 0.7843, 1.0000))
    static let fgOnEmphasis = dynamic(light: (1.0000, 1.0000, 1.0000, 1.0000), dark: (1.0000, 1.0000, 1.0000, 1.0000))
    static let fgAccent = dynamic(light: (0.0078, 0.2314, 0.5843, 1.0000), dark: (0.4549, 0.7255, 1.0000, 1.0000))
    static let fgOpen = dynamic(light: (0.0157, 0.3490, 0.1216, 1.0000), dark: (0.1686, 0.8471, 0.3255, 1.0000))
    static let fgClosed = dynamic(light: (0.5882, 0.0510, 0.1176, 1.0000), dark: (1.0000, 0.5804, 0.5725, 1.0000))
    static let fgDone = dynamic(light: (0.3686, 0.1686, 0.7059, 1.0000), dark: (0.8275, 0.6706, 1.0000, 1.0000))
    static let fgDanger = dynamic(light: (0.5882, 0.0510, 0.1176, 1.0000), dark: (1.0000, 0.5804, 0.5725, 1.0000))
    static let fgAttention = dynamic(light: (0.3765, 0.2157, 0.0000, 1.0000), dark: (0.8235, 0.6000, 0.1333, 1.0000))
    static let fgSponsors = dynamic(light: (0.4902, 0.0471, 0.3412, 1.0000), dark: (1.0000, 0.5647, 0.7843, 1.0000))
    static let fgSuccess = dynamic(light: (0.0157, 0.3490, 0.1216, 1.0000), dark: (0.1686, 0.8471, 0.3255, 1.0000))
    static let borderDefault = dynamic(light: (0.2706, 0.2980, 0.3294, 1.0000), dark: (0.7176, 0.7412, 0.7843, 1.0000))
    static let borderMuted = dynamic(light: (0.2706, 0.2980, 0.3294, 1.0000), dark: (0.7176, 0.7412, 0.7843, 1.0000))
    static let borderAccentEmphasis = dynamic(light: (0.0353, 0.4118, 0.8549, 1.0000), dark: (0.1216, 0.4353, 0.9216, 1.0000))
    static let borderOpenEmphasis = dynamic(light: (0.1020, 0.4980, 0.2157, 1.0000), dark: (0.1373, 0.5255, 0.2118, 1.0000))
    static let borderDangerEmphasis = dynamic(light: (0.8118, 0.1333, 0.1804, 1.0000), dark: (0.8549, 0.2118, 0.2000, 1.0000))
    static let borderDoneEmphasis = dynamic(light: (0.5098, 0.3137, 0.8745, 1.0000), dark: (0.5373, 0.3412, 0.8980, 1.0000))

    // True OLED / Deep Canvas matching official GitHub.app iOS 26 dark screenshots (`#01030A` canvas, `#0F141B` elevated, `#282E39` card/pill)
    static let fgSubtle = dynamic(light: (0.4314, 0.4667, 0.5059, 1.0), dark: (0.4314, 0.4627, 0.5059, 1.0))
    static let canvasPrimary = dynamic(light: (0.9647, 0.9725, 0.9804, 1.0), dark: (0.0039, 0.0118, 0.0392, 1.0))
    static let canvasElevated = dynamic(light: (1.0, 1.0, 1.0, 1.0), dark: (0.0588, 0.0784, 0.1059, 1.0))
    static let canvasCard = dynamic(light: (1.0, 1.0, 1.0, 1.0), dark: (0.1569, 0.1804, 0.2235, 1.0))
    static let hairline = dynamic(light: (0.8157, 0.8431, 0.8706, 0.7), dark: (0.1451, 0.1725, 0.2157, 0.85))

    static func languageColor(for name: String?, hex: String? = nil) -> Color {
        if let hex, let parsed = Color(hex: hex) { return parsed }
        switch (name ?? "").lowercased() {
        case "swift": return Color(red: 0.941, green: 0.318, blue: 0.220)
        case "rust": return Color(red: 0.871, green: 0.647, blue: 0.518)
        case "typescript": return Color(red: 0.192, green: 0.471, blue: 0.776)
        case "javascript": return Color(red: 0.945, green: 0.878, blue: 0.353)
        case "python": return Color(red: 0.208, green: 0.447, blue: 0.647)
        case "go": return Color(red: 0.000, green: 0.678, blue: 0.847)
        case "shell", "bash", "zsh": return Color(red: 0.537, green: 0.878, blue: 0.318)
        case "c++", "cpp": return Color(red: 0.953, green: 0.294, blue: 0.490)
        case "c": return Color(red: 0.333, green: 0.333, blue: 0.333)
        case "java": return Color(red: 0.690, green: 0.447, blue: 0.098)
        case "kotlin": return Color(red: 0.663, green: 0.482, blue: 1.000)
        case "ruby": return Color(red: 0.439, green: 0.082, blue: 0.086)
        case "html": return Color(red: 0.890, green: 0.298, blue: 0.149)
        case "css": return Color(red: 0.337, green: 0.239, blue: 0.486)
        case "zig": return Color(red: 0.925, green: 0.569, blue: 0.361)
        default: return fgAccent
        }
    }
}

extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    static func highContrastLabelForeground(forHex hex: String) -> Color {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return .white }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.54 ? Color(red: 0.04, green: 0.06, blue: 0.09) : .white
    }
}
