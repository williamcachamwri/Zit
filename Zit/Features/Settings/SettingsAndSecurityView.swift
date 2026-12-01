import SwiftUI
import UIKit

enum ZitAppearanceMode: String, CaseIterable, Identifiable {
    case automatic = "Automatic"
    case dark = "Dark"
    case light = "Light"

    var id: String { rawValue }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .automatic: .unspecified
        case .dark: .dark
        case .light: .light
        }
    }

    @MainActor
    func applyToAllWindows() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = interfaceStyle
            }
        }
    }
}

/// 100% Official `GitHub.app` `SettingsViewController` parity (`#01030A` recessed canvas + `#0F141B` full-width banded sections),
/// live `UIApplication.shared.setAlternateIconName(...)` switching across all 36 official icons, `CodeSettingsViewController`,
/// `ExternalLinksSettingsViewController`, `NotificationSettingsViewController`, `CopilotSettingsViewController`,
/// `Flappy` easter egg, and Keychain/CryptoKit security diagnostics.
struct SettingsAndSecurityView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @AppStorage("com.zit.settings.appearance") private var appearanceRaw: String = ZitAppearanceMode.dark.rawValue
    @AppStorage("com.zit.settings.selectedAppIcon") private var persistedIconSlug: String = "primary-github"

    @State private var activeIconSlug: String = "primary-github"
    @State private var showAuthSheet: Bool = false
    @State private var showArcade: Bool = false
    @State private var showSignOutConfirmation: Bool = false
    @State private var cacheClearedToast: Bool = false

    private var activeAppearance: ZitAppearanceMode {
        ZitAppearanceMode(rawValue: appearanceRaw) ?? .dark
    }

    private var activeIconOption: AlternateIconOption {
        AlternateIconOption.allIcons.first(where: { $0.slug == activeIconSlug }) ?? AlternateIconOption.allIcons[0]
    }

    private var versionFooterText: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.268.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "GitHub for iOS · v\(ver) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                sectionGap(height: 18)

                // Band 1: Account Row (`Accounts` / Switch / Sign In)
                Divider().background(PrimerPalette.hairline)
                accountBand
                    .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)

                sectionGap(height: 24)

                // Band 2: Appearance, App Icon, Push Notifications, Code Options, Copilot, External Links, App Lock
                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    NavigationLink {
                        AppearanceSettingsView(appearanceRaw: $appearanceRaw)
                    } label: {
                        settingsRowContent(title: "Appearance", trailingValue: activeAppearance.rawValue)
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    NavigationLink {
                        AppIconPickerView(activeIconSlug: $activeIconSlug)
                    } label: {
                        HStack(spacing: 12) {
                            Text("App Icon")
                                .font(.system(size: 17))
                                .foregroundStyle(PrimerPalette.fgDefault)

                            Spacer()

                            NativeBrandIcon(name: activeIconOption.assetName, size: 28, tinted: false)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .strokeBorder(PrimerPalette.hairline, lineWidth: 0.7)
                                )

                            Text(activeIconOption.displayName)
                                .font(.system(size: 16))
                                .foregroundStyle(PrimerPalette.fgMuted)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    NavigationLink {
                        PushNotificationsSettingsView()
                    } label: {
                        settingsRowContent(title: "Push Notifications")
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    NavigationLink {
                        CodeOptionsSettingsView()
                    } label: {
                        settingsRowContent(title: "Code Options")
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    NavigationLink {
                        CopilotSettingsSubView()
                    } label: {
                        settingsRowContent(title: "Copilot")
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    NavigationLink {
                        ExternalLinksSettingsView()
                    } label: {
                        settingsRowContent(title: "External Links")
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    Toggle(
                        isOn: Binding(
                            get: { sessionStore.appLockEnabled },
                            set: { enabled in
                                Task { await sessionStore.setBiometricAppLock(enabled: enabled) }
                            }
                        )
                    ) {
                        Text("App Lock")
                            .font(.system(size: 17))
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }
                    .tint(PrimerPalette.fgAccent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }
                .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)

                sectionGap(height: 24)

                // Band 3: Terms, Privacy, Security Diagnostics, Clear Cache
                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    if let termsURL = URL(string: "https://docs.github.com/site-policy/github-terms/github-terms-of-service") {
                        Link(destination: termsURL) {
                            settingsRowContent(title: "Terms of Service", externalArrow: true)
                        }
                        .buttonStyle(.plain)
                        indentedDivider
                    }

                    if let privacyURL = URL(string: "https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement") {
                        Link(destination: privacyURL) {
                            settingsRowContent(title: "Privacy Policy", externalArrow: true)
                        }
                        .buttonStyle(.plain)
                        indentedDivider
                    }

                    NavigationLink {
                        SecurityDiagnosticsSubView()
                    } label: {
                        settingsRowContent(title: "Security & Cryptography")
                    }
                    .buttonStyle(.plain)

                    indentedDivider

                    Button {
                        Task {
                            await EncryptedDiskCache.shared.purgeAll()
                            HapticFeedback.success()
                            cacheClearedToast = true
                        }
                    } label: {
                        settingsRowContent(
                            title: "Clear Cache",
                            trailingValue: cacheClearedToast ? "Cleared" : nil,
                            showChevron: false
                        )
                    }
                    .buttonStyle(.plain)
                }
                .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)

                if sessionStore.isAuthenticated {
                    sectionGap(height: 24)

                    // Band 4: Sign out (`label.sign.out`)
                    Divider().background(PrimerPalette.hairline)
                    Button {
                        HapticFeedback.tap()
                        showSignOutConfirmation = true
                    } label: {
                        HStack {
                            Text("Sign out")
                                .font(.system(size: 17, weight: .regular))
                                .foregroundStyle(PrimerPalette.fgDanger)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Divider().background(PrimerPalette.hairline)
                }

                // Footer: Version + Official `Play` Flappy Octocat Easter Egg (`SettingsViewController.presentFlappy`)
                VStack(spacing: 14) {
                    Text(versionFooterText)
                        .font(.system(size: 13))
                        .foregroundStyle(PrimerPalette.fgMuted)

                    Button {
                        HapticFeedback.tap()
                        showArcade = true
                    } label: {
                        HStack(spacing: 8) {
                            Image("flappy-Player_1")
                                .resizable()
                                .interpolation(.none)
                                .frame(width: 22, height: 22)
                            Text("Play")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgAccent)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(PrimerPalette.canvasElevated, in: .capsule)
                        .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                    }
                    .buttonStyle(TactilePressStyle())
                    .accessibilityLabel("Play Flappy Octocat")
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
                .padding(.bottom, 100)
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .sheet(isPresented: $showAuthSheet) {
            AuthenticationSheetView()
        }
        .fullScreenCover(isPresented: $showArcade) {
            FlappyOctocatArcadeView()
        }
        .alert("Sign out", isPresented: $showSignOutConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Sign out", role: .destructive) {
                Task {
                    await sessionStore.signOut()
                    dismiss()
                }
            }
        } message: {
            Text("You will be signed out of your account. Do you want to sign out?")
        }
        .onAppear {
            if UIApplication.shared.supportsAlternateIcons {
                activeIconSlug = UIApplication.shared.alternateIconName ?? "primary-github"
                persistedIconSlug = activeIconSlug
            } else {
                activeIconSlug = persistedIconSlug
            }
        }
    }

    private var accountBand: some View {
        Button {
            HapticFeedback.tap()
            showAuthSheet = true
        } label: {
            HStack(spacing: 14) {
                if let avatarURL = sessionStore.currentUserProfile?.avatarURL {
                    AsyncImage(url: avatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(.circle)
                } else {
                    ZStack {
                        Circle()
                            .fill(PrimerPalette.canvasCard)
                            .frame(width: 44, height: 44)
                        NativeBrandIcon(name: "mark-github", size: 24, tinted: true)
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    if sessionStore.isAuthenticated {
                        Text(sessionStore.currentUserProfile?.name ?? sessionStore.activeLogin)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("@\(sessionStore.activeLogin)")
                            .font(.system(size: 14))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    } else {
                        Text("Sign in to GitHub")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgAccent)
                        Text("Manage repositories, notifications, and Copilot")
                            .font(.system(size: 13.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }

                Spacer()

                if sessionStore.signedInAccounts.count > 1 {
                    Text("\(sessionStore.signedInAccounts.count)")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var indentedDivider: some View {
        Divider()
            .background(PrimerPalette.hairline)
            .padding(.leading, 16)
    }

    private func sectionGap(height: CGFloat) -> some View {
        Rectangle()
            .fill(PrimerPalette.bgDefault)
            .frame(height: height)
    }

    private func settingsRowContent(
        title: String,
        trailingValue: String? = nil,
        externalArrow: Bool = false,
        showChevron: Bool = true
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 17))
                .foregroundStyle(PrimerPalette.fgDefault)

            Spacer()

            if let trailingValue {
                Text(trailingValue)
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }

            if externalArrow {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            } else if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }
}

// MARK: - 100% IPA `AppIconViewController` (`AppIconCell` list + real `setAlternateIconName`)

struct AppIconPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var activeIconSlug: String
    @AppStorage("com.zit.settings.selectedAppIcon") private var persistedIconSlug: String = "primary-github"

    @State private var isUpdatingIcon: Bool = false
    @State private var iconErrorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(PrimerPalette.bgDefault)
                    .frame(height: 18)

                Divider().background(PrimerPalette.hairline)

                LazyVStack(spacing: 0) {
                    ForEach(Array(AlternateIconOption.allIcons.enumerated()), id: \.element.id) { idx, icon in
                        Button {
                            selectIcon(icon)
                        } label: {
                            HStack(spacing: 16) {
                                NativeBrandIcon(name: icon.assetName, size: 52, tinted: false)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
                                    )

                                Text(icon.displayName)
                                    .font(.system(size: 17, weight: .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)

                                Spacer()

                                if activeIconSlug == icon.slug {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .background(PrimerPalette.canvasElevated)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(isUpdatingIcon)

                        if idx + 1 < AlternateIconOption.allIcons.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                                .padding(.leading, 84)
                                .background(PrimerPalette.canvasElevated)
                        }
                    }
                }

                Divider().background(PrimerPalette.hairline)
            }
            .padding(.bottom, 80)
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .alert(
            "Unable to Update App Icon",
            isPresented: Binding(
                get: { iconErrorMessage != nil },
                set: { if !$0 { iconErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { iconErrorMessage = nil }
        } message: {
            Text(iconErrorMessage ?? "")
        }
    }

    private func selectIcon(_ option: AlternateIconOption) {
        guard option.slug != activeIconSlug else { return }
        HapticFeedback.selection()
        isUpdatingIcon = true
        Task { @MainActor in
            defer { isUpdatingIcon = false }
            guard UIApplication.shared.supportsAlternateIcons else {
                activeIconSlug = option.slug
                persistedIconSlug = option.slug
                return
            }
            do {
                try await UIApplication.shared.setAlternateIconName(option.alternateIconBundleName)
                activeIconSlug = option.slug
                persistedIconSlug = option.slug
            } catch {
                iconErrorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Appearance Settings (`AppearanceSettingsController` parity)

private struct AppearanceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var appearanceRaw: String

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Rectangle().fill(PrimerPalette.bgDefault).frame(height: 18)
                Divider().background(PrimerPalette.hairline)

                ForEach(Array(ZitAppearanceMode.allCases.enumerated()), id: \.element.id) { idx, mode in
                    Button {
                        HapticFeedback.selection()
                        appearanceRaw = mode.rawValue
                        mode.applyToAllWindows()
                    } label: {
                        HStack {
                            Text(mode.rawValue)
                                .font(.system(size: 17))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            if appearanceRaw == mode.rawValue {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgAccent)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    if idx + 1 < ZitAppearanceMode.allCases.count {
                        Divider().background(PrimerPalette.hairline).padding(.leading, 16).background(PrimerPalette.canvasElevated)
                    }
                }

                Divider().background(PrimerPalette.hairline)
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
    }
}

// MARK: - Code Options (`CodeSettingsViewController` + `CodePreviewCell` parity)

private struct CodeOptionsSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("com.zit.settings.lineWrapping") private var lineWrapping: Bool = true
    @AppStorage("com.zit.settings.showLineNumbers") private var showLineNumbers: Bool = true
    @AppStorage("com.zit.settings.scrollableFilePath") private var scrollableFilePath: Bool = true
    @AppStorage("com.zit.settings.overrideCodeFontSize") private var overrideFontSize: Bool = false

    private let sampleRubyLines: [String] = [
        "def fibonacci(n)",
        "  return n if (0..1).include?(n)",
        "  (fibonacci(n - 1) + fibonacci(n - 2)) # recursive calls",
        "end",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(PrimerPalette.bgDefault).frame(height: 18)

                // Live `CodePreviewCell` (`fibonacci_recursive.rb`)
                Divider().background(PrimerPalette.hairline)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProgrammingLanguageIconView(languageOrPath: "fibonacci_recursive.rb", size: 16)
                        Text(scrollableFilePath ? "Modules/Mathematics/Sequences/fibonacci_recursive.rb" : "fibonacci_recursive.rb")
                            .font(ZitTypography.mono(12))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .lineLimit(1)
                    }
                    .padding(.bottom, 4)

                    ForEach(Array(sampleRubyLines.enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .top, spacing: 12) {
                            if showLineNumbers {
                                Text("\(idx + 1)")
                                    .font(ZitTypography.mono(overrideFontSize ? 14 : 12.5))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                                    .frame(width: 20, alignment: .trailing)
                            }
                            Text(AttributedString(SyntaxHighlighter.highlightUIKitLine(line, language: "ruby")))
                                .font(ZitTypography.mono(overrideFontSize ? 14.5 : 13))
                                .lineLimit(lineWrapping ? nil : 1)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)

                Rectangle().fill(PrimerPalette.bgDefault).frame(height: 24)

                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    Toggle("Line Wrapping", isOn: $lineWrapping)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Show Line Numbers", isOn: $showLineNumbers)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Scrollable File Path", isOn: $scrollableFilePath)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Override System Font Size", isOn: $overrideFontSize)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .tint(PrimerPalette.fgAccent)
                .font(.system(size: 17))
                .foregroundStyle(PrimerPalette.fgDefault)
                .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("Code Options")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
    }
}

// MARK: - Push Notifications (`NotificationSettingsViewController` parity)

private struct PushNotificationsSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("com.zit.push.mentioned") private var directMentions: Bool = true
    @AppStorage("com.zit.push.assigned") private var assigned: Bool = true
    @AppStorage("com.zit.push.reviewRequested") private var reviewRequested: Bool = true
    @AppStorage("com.zit.push.reviewReceived") private var prReview: Bool = true
    @AppStorage("com.zit.push.deployment") private var deploymentReview: Bool = true
    @AppStorage("com.zit.push.releases") private var repoReleases: Bool = true
    @AppStorage("com.zit.push.actions") private var workflowRuns: Bool = true
    @AppStorage("com.zit.push.failedActionsOnly") private var failedWorkflowsOnly: Bool = true
    @AppStorage("com.zit.push.codingAgent") private var cloudAgentUpdates: Bool = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Push Notification Types")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 8)

                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    Toggle("Direct Mentions", isOn: $directMentions).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Assigned", isOn: $assigned).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Review Requested", isOn: $reviewRequested).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Pull Request Review", isOn: $prReview).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Deployment Review", isOn: $deploymentReview).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Repository Releases", isOn: $repoReleases).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Workflow Runs", isOn: $workflowRuns).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Failed Workflows Only", isOn: $failedWorkflowsOnly).padding(.horizontal, 16).padding(.vertical, 11)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Cloud Agent Updates", isOn: $cloudAgentUpdates).padding(.horizontal, 16).padding(.vertical, 11)
                }
                .tint(PrimerPalette.fgAccent)
                .font(.system(size: 17))
                .foregroundStyle(PrimerPalette.fgDefault)
                .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)

                Text("Team mentions and team review requests are excluded.")
                    .font(.system(size: 13))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
            }
            .padding(.bottom, 60)
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("Push Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
    }
}

// MARK: - Copilot Settings (`CopilotSettingsViewController` parity)

private struct CopilotSettingsSubView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("com.zit.copilot.defaultModel") private var defaultModelID: String = "auto"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Default Chat Model")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 8)

                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    ForEach(Array(CopilotModelOption.catalog.enumerated()), id: \.element.displayName) { idx, opt in
                        Button {
                            HapticFeedback.selection()
                            defaultModelID = opt.id
                        } label: {
                            HStack(spacing: 12) {
                                NativeBrandIcon(name: opt.providerBrandIcon, size: 20, tinted: true)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(opt.displayName)
                                        .font(.system(size: 16.5))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text(opt.contextSummary)
                                        .font(.system(size: 13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }
                                Spacer()
                                if defaultModelID == opt.id && (opt.displayName == "Auto" ? defaultModelID == "auto" : true) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(PrimerPalette.canvasElevated)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if idx + 1 < CopilotModelOption.catalog.count {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 52).background(PrimerPalette.canvasElevated)
                        }
                    }
                }
                Divider().background(PrimerPalette.hairline)

                if let plansURL = URL(string: "https://github.com/features/copilot/plans") {
                    Rectangle().fill(PrimerPalette.bgDefault).frame(height: 24)
                    Divider().background(PrimerPalette.hairline)
                    Link(destination: plansURL) {
                        HStack {
                            Text("Plans and Pricing")
                                .font(.system(size: 17))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated)
                    }
                    Divider().background(PrimerPalette.hairline)
                }
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("Copilot")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
    }
}

// MARK: - External Links (`ExternalLinksSettingsViewController` parity)

private struct ExternalLinksSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("com.github.settings.prefer-opening-universal-links") private var universalLinks: Bool = true
    @AppStorage("com.github.settings.clipboard-link-detection") private var clipboardDetection: Bool = true
    @AppStorage("com.github.settings.selected-browser") private var selectedBrowser: String = "In-App Safari"

    private let browsers = ["In-App Safari", "Safari"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(PrimerPalette.bgDefault).frame(height: 18)
                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    ForEach(Array(browsers.enumerated()), id: \.element) { idx, browser in
                        Button {
                            HapticFeedback.selection()
                            selectedBrowser = browser
                        } label: {
                            HStack {
                                Text(browser)
                                    .font(.system(size: 17))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                                if selectedBrowser == browser {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(PrimerPalette.canvasElevated)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        if idx + 1 < browsers.count {
                            Divider().background(PrimerPalette.hairline).padding(.leading, 16).background(PrimerPalette.canvasElevated)
                        }
                    }
                }
                Divider().background(PrimerPalette.hairline)

                Rectangle().fill(PrimerPalette.bgDefault).frame(height: 24)
                Divider().background(PrimerPalette.hairline)
                VStack(spacing: 0) {
                    Toggle("Universal Links Support", isOn: $universalLinks)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    Divider().background(PrimerPalette.hairline).padding(.leading, 16)
                    Toggle("Open Copied GitHub Links", isOn: $clipboardDetection)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .tint(PrimerPalette.fgAccent)
                .font(.system(size: 17))
                .foregroundStyle(PrimerPalette.fgDefault)
                .background(PrimerPalette.canvasElevated)
                Divider().background(PrimerPalette.hairline)
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("External Links")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
    }
}

// MARK: - Keychain, CryptoKit & Post-Quantum Diagnostics Subscreen

private struct SecurityDiagnosticsSubView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var cryptoAudit: CryptoAuditSnapshot?
    @State private var deviceKeyInfo: SecureEnclaveKeyManager.DeviceKeyDescriptor?
    @State private var rateLimit: RateLimitSnapshot?
    @State private var nfcScanOutput: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let rateLimit {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("GitHub API Rate Limit")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("\(rateLimit.remaining) / \(rateLimit.limit) requests remaining")
                            .font(ZitTypography.mono(13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("CryptoKit & Post-Quantum Self-Test")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    if let audit = cryptoAudit {
                        diagRow("AES-256-GCM AEAD", ok: audit.aesGCMVerified)
                        diagRow("ChaCha20-Poly1305", ok: audit.chaChaPolyVerified)
                        diagRow("HMAC-SHA256 Constant-Time", ok: audit.hmacConstantTimeVerified)
                        diagRow("P-256 ECDH + HKDF-SHA256", ok: audit.ecdhHKDFVerified)
                        diagRow("HPKE (RFC 9180 Curve25519)", ok: audit.hpkeVerified)
                        diagRow("ML-KEM-768 (FIPS 203)", ok: audit.postQuantumKemVerified)
                        diagRow("ML-DSA-65 (FIPS 204)", ok: audit.postQuantumSignatureVerified)
                    } else {
                        ProgressView()
                    }

                    if let keyInfo = deviceKeyInfo {
                        Divider().background(PrimerPalette.hairline)
                        Text("Device Key (\(keyInfo.isHardwareSecureEnclave ? "Secure Enclave" : "Software")): \(keyInfo.keyFingerprintSHA256)")
                            .font(ZitTypography.mono(11.5))
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                }
                .padding(16)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hardware PIV / Smart Card")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Text(sessionStore.smartCardService.lastStatusMessage)
                                .font(.caption)
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        Spacer()
                        Button("Scan NFC PIV") {
                            Task {
                                do {
                                    nfcScanOutput = try await sessionStore.smartCardService.scanContactlessPIVCard()
                                } catch {
                                    nfcScanOutput = error.localizedDescription
                                }
                            }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                    if let nfcScanOutput {
                        Text(nfcScanOutput)
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgAccent)
                    }
                }
                .padding(16)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(16)
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle("Security & Cryptography")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .task {
            async let auditTask = try? CryptoVault.runDiagnosticSelfTest()
            async let keyTask = try? SecureEnclaveKeyManager.shared.loadOrCreateDeviceSigningKey()
            async let rateTask = GitHubAPIClient.shared.latestRateLimit
            self.cryptoAudit = await auditTask
            self.deviceKeyInfo = await keyTask
            self.rateLimit = await rateTask
        }
    }

    private func diagRow(_ label: String, ok: Bool) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(PrimerPalette.fgDefault)
            Spacer()
            ChecksStatusRowPill(label: ok ? "Verified" : "Failed", state: ok ? .passing : .failing)
        }
    }
}
