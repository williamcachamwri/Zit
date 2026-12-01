import SwiftUI
import UIKit

enum ZitTypography {
    static func display(_ size: CGFloat = 28) -> Font {
        if UIFont(name: "MonaSans-Bold", size: size) != nil {
            return .custom("MonaSans-Bold", size: size, relativeTo: .largeTitle)
        }
        return .system(size: size, weight: .bold, design: .default)
    }

    static func title(_ size: CGFloat = 21) -> Font {
        if UIFont(name: "MonaSans-Bold", size: size) != nil {
            return .custom("MonaSans-Bold", size: size, relativeTo: .title2)
        }
        return .system(size: size, weight: .bold)
    }

    static func sectionHeader(_ size: CGFloat = 20) -> Font {
        if UIFont(name: "MonaSans-SemiBold", size: size) != nil {
            return .custom("MonaSans-SemiBold", size: size, relativeTo: .title3)
        }
        return .system(size: size, weight: .semibold)
    }

    static var headline: Font {
        .system(.headline, weight: .semibold)
    }

    static var body: Font {
        .system(.body)
    }

    static var subheadline: Font {
        .system(.subheadline)
    }

    static var subheadlineSemibold: Font {
        .system(.subheadline, weight: .semibold)
    }

    static var footnote: Font {
        .system(.footnote)
    }

    static var caption: Font {
        .system(.caption, weight: .medium)
    }

    static func mono(_ size: CGFloat = 13, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func pixel(_ size: CGFloat = 24) -> Font {
        if UIFont(name: "PixeloidSans", size: size) != nil {
            return .custom("PixeloidSans", size: size)
        }
        return .system(size: size, weight: .heavy, design: .monospaced)
    }
}
