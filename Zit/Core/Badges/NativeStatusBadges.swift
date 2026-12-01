import SwiftUI

enum ProfileHighlightKind: String, Codable, Hashable, Sendable {
    case developerProgramMember
    case pro
    case githubStar
    case staff
    case bountyHunter
    case campusExpert
    case sponsor
    case arcticCodeVault
    case mars2020

    var title: String {
        switch self {
        case .developerProgramMember: "Developer Program Member"
        case .pro: "PRO"
        case .githubStar: "GitHub Star"
        case .staff: "STAFF"
        case .bountyHunter: "Security Bug Bounty Hunter"
        case .campusExpert: "GitHub Campus Expert"
        case .sponsor: "GitHub Sponsor"
        case .arcticCodeVault: "Arctic Code Vault Contributor"
        case .mars2020: "Mars 2020 Helicopter Contributor"
        }
    }

    var octicon: String {
        switch self {
        case .developerProgramMember: "cpu"
        case .pro: "star"
        case .githubStar: "star-fill"
        case .staff: "mark-github"
        case .bountyHunter: "shield-check"
        case .campusExpert: "mortar-board"
        case .sponsor: "heart-fill"
        case .arcticCodeVault: "archive"
        case .mars2020: "rocket"
        }
    }

    var tint: Color {
        switch self {
        case .developerProgramMember: PrimerPalette.fgMuted
        case .pro: PrimerPalette.fgDone
        case .githubStar: PrimerPalette.fgAttention
        case .staff: PrimerPalette.fgAccent
        case .bountyHunter: PrimerPalette.fgSuccess
        case .campusExpert: PrimerPalette.fgClosed
        case .sponsor: PrimerPalette.fgSponsors
        case .arcticCodeVault: PrimerPalette.fgAccent
        case .mars2020: PrimerPalette.fgDanger
        }
    }
}

struct IssuePRStatePill: View {
    enum Kind {
        case issueOpen
        case issueClosed
        case issueNotPlanned
        case prOpen
        case prMerged
        case prClosed
        case prDraft
    }

    let kind: Kind

    private var spec: (title: String, octicon: String, bg: Color) {
        switch kind {
        case .issueOpen: ("Open", "issue-opened", Color(red: 0.137, green: 0.525, blue: 0.212))
        case .issueClosed: ("Closed", "issue-closed", Color(red: 0.537, green: 0.341, blue: 0.898))
        case .issueNotPlanned: ("Not planned", "skip", Color(red: 0.431, green: 0.463, blue: 0.506))
        case .prOpen: ("Open", "git-pull-request", Color(red: 0.137, green: 0.525, blue: 0.212))
        case .prMerged: ("Merged", "git-merge", Color(red: 0.537, green: 0.341, blue: 0.898))
        case .prClosed: ("Closed", "git-pull-request-closed", Color(red: 0.855, green: 0.212, blue: 0.200))
        case .prDraft: ("Draft", "git-pull-request-draft", Color(red: 0.431, green: 0.463, blue: 0.506))
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            OcticonView(name: spec.octicon, size: 15)
            Text(spec.title)
                .font(.system(size: 14, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(spec.bg, in: .capsule)
    }
}

struct BranchRefPill: View {
    let refText: String

    /// Deduplicates accidental `owner:owner:branch` into `owner:branch` (`Ảnh 2` vs `Ảnh 3`).
    static func normalizedRefText(_ raw: String) -> String {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if parts.count >= 3, parts[0].caseInsensitiveCompare(parts[1]) == .orderedSame {
            return ([parts[0]] + parts.dropFirst(2)).joined(separator: ":")
        }
        return raw
    }

    var body: some View {
        Text(Self.normalizedRefText(refText))
            .font(ZitTypography.mono(13, weight: .medium))
            .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(red: 0.122, green: 0.435, blue: 0.922).opacity(0.16))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color(red: 0.122, green: 0.435, blue: 0.922).opacity(0.28), lineWidth: 0.8)
            )
    }
}

struct ChecksStatusRowPill: View {
    enum State: String, Codable, Sendable {
        case passing
        case failing
        case pending
    }

    let label: String
    let state: State

    var body: some View {
        HStack(spacing: 5) {
            switch state {
            case .passing:
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PrimerPalette.fgOpen)
            case .failing:
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PrimerPalette.fgDanger)
            case .pending:
                Circle()
                    .fill(PrimerPalette.fgAttention)
                    .frame(width: 7, height: 7)
            }
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PrimerPalette.fgMuted)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(PrimerPalette.canvasCard, in: .capsule)
        .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }
}

struct CommentCountRowPill: View {
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            OcticonView(name: "comment", size: 12)
            Text("\(count)")
                .font(.system(size: 12, weight: .medium))
                .contentTransition(.numericText())
        }
        .foregroundStyle(PrimerPalette.fgMuted)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(PrimerPalette.canvasCard, in: .capsule)
        .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }
}

struct DiscussionUpvotePill: View {
    let count: Int
    let isUpvoted: Bool
    var onToggle: (() -> Void)? = nil

    var body: some View {
        Button {
            HapticFeedback.selection()
            onToggle?()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                Text("\(count)")
                    .font(.system(size: 12, weight: .semibold))
                    .contentTransition(.numericText())
            }
            .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Color(red: 0.122, green: 0.435, blue: 0.922).opacity(isUpvoted ? 0.30 : 0.16),
                in: .capsule
            )
            .overlay(
                Capsule().strokeBorder(
                    Color(red: 0.345, green: 0.651, blue: 1.0).opacity(isUpvoted ? 0.65 : 0.25),
                    lineWidth: 0.8
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(onToggle == nil)
    }
}

struct IssueLabelPill: View {
    let name: String
    let colorHex: String

    var body: some View {
        let bg = Color(hex: colorHex) ?? PrimerPalette.bgAccentEmphasis
        let fg = Color.highContrastLabelForeground(forHex: colorHex)

        Text(name)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 3.5)
            .background(bg, in: .capsule)
    }
}

struct AuthorAssociationPill: View {
    let association: String
    var isAuthor: Bool = false

    private var formatted: String? {
        switch association.uppercased() {
        case "OWNER": "Owner"
        case "MEMBER": "Member"
        case "COLLABORATOR": "Collaborator"
        case "CONTRIBUTOR": "Contributor"
        case "FIRST_TIME_CONTRIBUTOR": "First-time contributor"
        default: nil
        }
    }

    private func badgeCapsule(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PrimerPalette.fgMuted)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(PrimerPalette.canvasCard.opacity(0.55), in: .capsule)
            .overlay(
                Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.9)
            )
    }

    var body: some View {
        if isAuthor || formatted != nil {
            HStack(spacing: 6) {
                if isAuthor {
                    badgeCapsule("Author")
                }
                if let formatted {
                    badgeCapsule(formatted)
                }
            }
        }
    }
}
