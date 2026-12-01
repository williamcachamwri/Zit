import SwiftUI
import UIKit

struct OcticonView: View {
    let name: String
    var size: CGFloat = 16
    var prefer24: Bool = false

    private var resolvedAssetName: String? {
        let suffix = (prefer24 || size >= 22) ? "24" : "16"
        let candidates = [
            "octicon-\(name)",
            "octicon-\(name)-\(suffix)",
            "octicon-\(name)-16",
            "octicon-\(name)-24",
            "octicon-\(name)-12",
            "ghui-\(name)",
        ]
        for candidate in candidates where UIImage(named: candidate) != nil {
            return candidate
        }
        return nil
    }

    var body: some View {
        if let asset = resolvedAssetName {
            Image(asset)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: Self.fallbackSFSymbol(for: name))
                .font(.system(size: size * 0.9, weight: .medium))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }

    private static func fallbackSFSymbol(for octicon: String) -> String {
        switch octicon {
        case "issue-opened": "smallcircle.filled.circle"
        case "issue-closed": "checkmark.circle.fill"
        case "git-pull-request": "arrow.triangle.pull"
        case "git-merge": "arrow.triangle.merge"
        case "comment-discussion": "bubble.left.and.bubble.right.fill"
        case "repo": "book.closed"
        case "star", "star-16": "star"
        case "star-fill": "star.fill"
        case "organization": "building.2"
        case "table", "project": "rectangle.split.3x3"
        case "trophy": "trophy"
        case "cpu": "cpu"
        case "pin": "pin"
        case "location": "mappin.and.ellipse"
        case "link": "link"
        case "people": "person.2"
        case "copilot": "sparkles"
        case "telescope": "binoculars.fill"
        case "inbox": "tray.fill"
        case "home": "house.fill"
        case "zap": "bolt"
        case "check": "checkmark"
        case "x": "xmark"
        case "generic", "website", "url", "globe": "link"
        default: "link"
        }
    }
}

struct NativeBrandIcon: View {
    let name: String
    var size: CGFloat = 20
    var tinted: Bool = true

    var body: some View {
        let lower = name.lowercased()
        if lower == "generic" || lower == "website" || lower == "url" {
            OcticonView(name: "link", size: size)
        } else {
            let mappedName: String = switch lower {
            case "x": "ghui-twitter"
            default:
                (name.hasPrefix("ghui-") || name.hasPrefix("ghemoji-") || name.hasPrefix("appicon-"))
                    ? name
                    : "ghui-\(lower)"
            }
            if UIImage(named: mappedName) != nil {
                Image(mappedName)
                    .renderingMode(tinted ? .template : .original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
            } else {
                OcticonView(name: lower, size: size)
            }
        }
    }
}
