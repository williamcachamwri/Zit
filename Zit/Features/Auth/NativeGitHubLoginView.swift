import AuthenticationServices
import SwiftUI
import UIKit

/// Full-screen native GitHub iOS Login experience reverse-engineered from `github.ipa`
/// (`Modules/GitHub/Sources/Login/LoginViewController.swift`, `LoginButton.swift`,
/// `LoginTextEntryView.swift`, and `OAuthLoginSession.swift`).
struct NativeGitHubLoginView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var isModalPresentation: Bool = false
    var onAuthenticated: (() -> Void)? = nil

    enum LoginOverlayState: Equatable {
        case idle
        case enterprise
        case alternateMethods
    }

    enum AlternateAuthTab: String, CaseIterable {
        case deviceCode = "Device Code"
        case personalToken = "Access Token"
    }

    @State private var overlayState: LoginOverlayState = .idle
    @State private var alternateTab: AlternateAuthTab = .deviceCode
    @State private var enterpriseHostInput: String = ""
    @State private var enterpriseTokenInput: String = ""
    @State private var enterpriseOAuthClientID: String = ""
    @State private var useEnterpriseToken: Bool = false

    @State private var patInput: String = ""
    @State private var deviceChallenge: DeviceCodeChallenge?
    @State private var pollingTask: Task<Void, Never>?

    @State private var isAuthenticatingDotcom: Bool = false
    @State private var isAuthenticatingEnterprise: Bool = false
    @State private var isSubmittingAlternate: Bool = false
    @State private var errorMessage: String?
    @State private var showEnterpriseHelpAlert: Bool = false
    @State private var logoAppeared: Bool = false

    @FocusState private var isEnterpriseFieldFocused: Bool
    @FocusState private var isPATFieldFocused: Bool

    var body: some View {
        ZStack {
            PrimerPalette.canvasPrimary
                .ignoresSafeArea()

            switch overlayState {
            case .idle:
                idleLoginLayout
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .enterprise:
                enterpriseOverlayLayout
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            case .alternateMethods:
                alternateMethodsOverlayLayout
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .none : FluidMotion.snappy, value: overlayState)
        .onAppear {
            if !logoAppeared {
                withAnimation(reduceMotion ? .none : FluidMotion.standard) {
                    logoAppeared = true
                }
            }
        }
        .onDisappear {
            pollingTask?.cancel()
        }
        .alert("GitHub Enterprise Server", isPresented: $showEnterpriseHelpAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enter your organization's GitHub Enterprise Server hostname (for example, github.yourcompany.com). Requires GitHub Enterprise Server v3.12.0 or higher.")
        }
    }

    // MARK: - 1. Idle Overlay (`idleOverlayView` + `logoCenteringView` + `signInDotcomStack` + `signInEnterpriseStack`)

    private var idleLoginLayout: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 48)

            // Centered Octocat emblem (`logoImageView` inside `logoCenteringView`)
            VStack(spacing: 18) {
                NativeBrandIcon(name: "mark-github", size: 92, tinted: true)
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .scaleEffect(logoAppeared ? 1.0 : 0.88)
                    .opacity(logoAppeared ? 1.0 : 0.0)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)

            Spacer(minLength: 48)

            if let errorMessage {
                errorBanner(errorMessage)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
            }

            // Primary & Secondary Sign-In Stacks (`signInDotcomStack`, `signInEnterpriseStack`, `legalCopyTextView`)
            VStack(spacing: 12) {
                // `label.sign.in.dotcom` = "Sign in with GitHub"
                Button {
                    HapticFeedback.commit()
                    Task { await signInWithGitHubDotcomOAuth() }
                } label: {
                    HStack(spacing: 10) {
                        if isAuthenticatingDotcom {
                            ProgressView()
                                .tint(Color(red: 0.051, green: 0.067, blue: 0.090))
                        } else {
                            Text("Sign in with GitHub")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color(red: 0.051, green: 0.067, blue: 0.090))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color(red: 0.941, green: 0.965, blue: 0.988), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(TactilePressStyle(pressedScale: 0.98))
                .disabled(isAuthenticatingDotcom)
                .accessibilityLabel("Sign into GitHub")
                .accessibilityHint("Sign in with your GitHub.com account to begin using the app.")

                // `label.sign.in.enterprise` = "Sign in with GitHub Enterprise"
                Button {
                    HapticFeedback.tap()
                    errorMessage = nil
                    overlayState = .enterprise
                    isEnterpriseFieldFocused = true
                } label: {
                    Text("Sign in with GitHub Enterprise")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(PrimerPalette.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(TactilePressStyle(pressedScale: 0.98))
                .disabled(isAuthenticatingDotcom)
                .accessibilityLabel("Sign in with GitHub Enterprise")
                .accessibilityHint("Sign in with your GitHub Enterprise account to begin using the app.")

                // Native Device Code / Personal Access Token option
                Button {
                    HapticFeedback.selection()
                    errorMessage = nil
                    overlayState = .alternateMethods
                } label: {
                    HStack(spacing: 6) {
                        OcticonView(name: "key", size: 14)
                        Text("Use Device Code or Personal Access Token")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)

                legalCopyFooter
                    .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    // MARK: - 2. Enterprise Overlay (`enterpriseOverlayView` + `LoginTextEntryView`)

    private var enterpriseOverlayLayout: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Button("Cancel") {
                    HapticFeedback.tap()
                    isEnterpriseFieldFocused = false
                    errorMessage = nil
                    overlayState = .idle
                }
                .font(.system(size: 17))
                .foregroundStyle(PrimerPalette.fgAccent)

                Spacer()

                LiquidGlassIconButton(systemImage: "questionmark.circle", accessibilityTitle: "Enterprise Help", size: 36) {
                    showEnterpriseHelpAlert = true
                }
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 6) {
                // `label.sign.in.enterprise.server.title`
                Text("Enter a GitHub Enterprise URL")
                    .font(ZitTypography.display(24))
                    .foregroundStyle(PrimerPalette.fgDefault)

                // `label.sign.in.enterprise.server.disclaimer`
                Text("Requires server version 3.12.0 or higher")
                    .font(.system(size: 15))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
                // Placeholder `github.yourcompany.com` from `LoginViewController.swift`
                TextField("github.yourcompany.com", text: $enterpriseHostInput)
                    .focused($isEnterpriseFieldFocused)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit {
                        Task { await signInWithEnterprise() }
                    }
                    .font(.system(size: 16.5))
                    .padding(15)
                    .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PrimerPalette.hairline, lineWidth: 1)
                    )

                Toggle("Authenticate with Personal Access Token", isOn: $useEnterpriseToken)
                    .font(.subheadline)
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .tint(PrimerPalette.fgAccent)

                if useEnterpriseToken {
                    SecureField("ghp_... or github_pat_...", text: $enterpriseTokenInput)
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(ZitTypography.mono(14))
                        .padding(14)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(PrimerPalette.hairline, lineWidth: 1)
                        )
                } else {
                    TextField("Enterprise OAuth App Client ID (optional)", text: $enterpriseOAuthClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(ZitTypography.mono(13.5))
                        .padding(14)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(PrimerPalette.hairline, lineWidth: 1)
                        )
                }
            }

            if let errorMessage {
                errorBanner(errorMessage)
            }

            Button {
                HapticFeedback.commit()
                Task { await signInWithEnterprise() }
            } label: {
                HStack {
                    if isAuthenticatingEnterprise {
                        ProgressView()
                            .tint(Color(red: 0.051, green: 0.067, blue: 0.090))
                    } else {
                        Text("Sign in with GitHub Enterprise Server")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.051, green: 0.067, blue: 0.090))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    enterpriseHostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? Color(red: 0.941, green: 0.965, blue: 0.988).opacity(0.45)
                        : Color(red: 0.941, green: 0.965, blue: 0.988),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(TactilePressStyle(pressedScale: 0.98))
            .disabled(enterpriseHostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAuthenticatingEnterprise)

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }

    // MARK: - 3. Device Code & Personal Access Token Flow

    private var alternateMethodsOverlayLayout: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Button("Back") {
                    HapticFeedback.tap()
                    pollingTask?.cancel()
                    isPATFieldFocused = false
                    errorMessage = nil
                    overlayState = .idle
                }
                .font(.system(size: 17))
                .foregroundStyle(PrimerPalette.fgAccent)

                Spacer()
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 6) {
                Text("Sign in to GitHub.com")
                    .font(ZitTypography.display(24))
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text("Authenticate via one-time GitHub Device Verification Code or a Keychain-protected Personal Access Token.")
                    .font(.system(size: 14.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }

            Picker("Method", selection: $alternateTab) {
                ForEach(AlternateAuthTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            switch alternateTab {
            case .deviceCode:
                deviceCodeSection
            case .personalToken:
                personalTokenSection
            }

            if let errorMessage {
                errorBanner(errorMessage)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }

    private var deviceCodeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let challenge = deviceChallenge {
                VStack(spacing: 14) {
                    Text("Enter this one-time code on GitHub:")
                        .font(.subheadline)
                        .foregroundStyle(PrimerPalette.fgMuted)

                    Text(challenge.userCode)
                        .font(ZitTypography.mono(28, weight: .bold))
                        .tracking(3.5)
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    HStack(spacing: 12) {
                        Button {
                            UIPasteboard.general.string = challenge.userCode
                            HapticFeedback.selection()
                        } label: {
                            Label("Copy Code", systemImage: "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glass)

                        if let verifyURL = URL(string: challenge.verificationURI) {
                            Link(destination: verifyURL) {
                                Label("Open github.com/login/device", systemImage: "safari")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.glassProminent)
                        }
                    }

                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Waiting for authorization on GitHub.com...")
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .padding(.top, 4)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(PrimerPalette.hairline, lineWidth: 1)
                )
            } else {
                Button {
                    HapticFeedback.commit()
                    Task { await startOneTapDeviceFlow() }
                } label: {
                    HStack(spacing: 10) {
                        if isSubmittingAlternate {
                            ProgressView()
                                .tint(Color(red: 0.051, green: 0.067, blue: 0.090))
                        } else {
                            OcticonView(name: "device-mobile", size: 17)
                                .foregroundStyle(Color(red: 0.051, green: 0.067, blue: 0.090))
                            Text("Generate One-Time Device Code")
                                .font(.system(size: 16.5, weight: .semibold))
                                .foregroundStyle(Color(red: 0.051, green: 0.067, blue: 0.090))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color(red: 0.941, green: 0.965, blue: 0.988), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(TactilePressStyle(pressedScale: 0.98))
                .disabled(isSubmittingAlternate)
            }
        }
    }

    private var personalTokenSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SecureField("ghp_... or github_pat_...", text: $patInput)
                .focused($isPATFieldFocused)
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit {
                    Task { await submitPAT() }
                }
                .font(ZitTypography.mono(14))
                .padding(15)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(PrimerPalette.hairline, lineWidth: 1)
                )

            Button {
                HapticFeedback.commit()
                Task { await submitPAT() }
            } label: {
                HStack(spacing: 8) {
                    if isSubmittingAlternate {
                        ProgressView()
                            .tint(Color(red: 0.051, green: 0.067, blue: 0.090))
                    } else {
                        OcticonView(name: "shield-lock", size: 16)
                            .foregroundStyle(Color(red: 0.051, green: 0.067, blue: 0.090))
                        Text("Sign in with Personal Access Token")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.051, green: 0.067, blue: 0.090))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    patInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? Color(red: 0.941, green: 0.965, blue: 0.988).opacity(0.45)
                        : Color(red: 0.941, green: 0.965, blue: 0.988),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(TactilePressStyle(pressedScale: 0.98))
            .disabled(patInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmittingAlternate)
        }
    }

    // MARK: - Legal Footer & Error Banner

    private var legalCopyFooter: some View {
        Text("By signing in you accept our [Terms of use](https://docs.github.com/site-policy/github-terms/github-terms-of-service) and [Privacy policy](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).")
            .font(.system(size: 13))
            .foregroundStyle(PrimerPalette.fgMuted)
            .tint(PrimerPalette.fgAccent)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PrimerPalette.fgDanger)
            Text(message)
                .font(.footnote)
                .foregroundStyle(PrimerPalette.fgDefault)
                .multilineTextAlignment(.leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PrimerPalette.bgDangerMuted.opacity(0.32), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PrimerPalette.fgDanger.opacity(0.45), lineWidth: 0.8)
        )
    }

    // MARK: - Live Authentication Actions (`ASWebAuthenticationSession` + Token Exchange)

    private func signInWithGitHubDotcomOAuth() async {
        isAuthenticatingDotcom = true
        errorMessage = nil
        defer { isAuthenticatingDotcom = false }

        do {
            let descriptor = try GitHubAPIClient.shared.deviceAuthService.makeDotcomOAuthDescriptor()
            let callbackURL = try await webAuthenticationSession.authenticate(
                using: descriptor.authorizeURL,
                callback: .customScheme(descriptor.callbackScheme),
                preferredBrowserSession: .shared,
                additionalHeaderFields: [:]
            )
            let oauthToken = try await GitHubAPIClient.shared.deviceAuthService.exchangeAuthorizationCode(
                callbackURL: callbackURL,
                expectedState: descriptor.expectedState
            )
            try await sessionStore.signInWithAccessToken(oauthToken)
            onAuthenticated?()
        } catch let authError as ASWebAuthenticationSessionError where authError.code == .canceledLogin {
            // User dismissed the browser sheet — silent no-op per Apple HIG
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
    }

    private func signInWithEnterprise() async {
        isAuthenticatingEnterprise = true
        errorMessage = nil
        defer { isAuthenticatingEnterprise = false }

        do {
            let normalized = try GitHubDeviceAuthService.normalizeEnterpriseHost(enterpriseHostInput)
            if useEnterpriseToken {
                try await sessionStore.signInWithAccessToken(
                    enterpriseTokenInput,
                    enterpriseURL: normalized.apiBaseURL
                )
                onAuthenticated?()
            } else {
                let descriptor = try GitHubAPIClient.shared.deviceAuthService.makeEnterpriseOAuthDescriptor(
                    rawHost: enterpriseHostInput,
                    clientID: enterpriseOAuthClientID
                )
                let callbackURL = try await webAuthenticationSession.authenticate(
                    using: descriptor.authorizeURL,
                    callback: .customScheme(descriptor.callbackScheme),
                    preferredBrowserSession: .shared,
                    additionalHeaderFields: [:]
                )
                let oauthToken = try await GitHubAPIClient.shared.deviceAuthService.exchangeAuthorizationCode(
                    callbackURL: callbackURL,
                    expectedState: descriptor.expectedState,
                    enterpriseHost: enterpriseHostInput,
                    clientIDOverride: enterpriseOAuthClientID
                )
                try await sessionStore.signInWithAccessToken(
                    oauthToken,
                    enterpriseURL: normalized.apiBaseURL
                )
                onAuthenticated?()
            }
        } catch let authError as ASWebAuthenticationSessionError where authError.code == .canceledLogin {
            // Canceled by user
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
    }

    private func startOneTapDeviceFlow() async {
        isSubmittingAlternate = true
        errorMessage = nil
        do {
            let challenge = try await GitHubAPIClient.shared.deviceAuthService.requestDeviceCode()
            deviceChallenge = challenge
            isSubmittingAlternate = false

            pollingTask?.cancel()
            pollingTask = Task {
                var waitSeconds = max(challenge.interval, 5)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(waitSeconds))
                    guard !Task.isCancelled else { return }
                    do {
                        let token = try await GitHubAPIClient.shared.deviceAuthService.pollForAccessToken(
                            deviceCode: challenge.deviceCode
                        )
                        try await sessionStore.signInWithAccessToken(token)
                        onAuthenticated?()
                        return
                    } catch DeviceAuthError.authorizationPending {
                        continue
                    } catch DeviceAuthError.slowDown {
                        waitSeconds += 5
                    } catch {
                        errorMessage = error.localizedDescription
                        return
                    }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            isSubmittingAlternate = false
            HapticFeedback.error()
        }
    }

    private func submitPAT() async {
        isSubmittingAlternate = true
        errorMessage = nil
        defer { isSubmittingAlternate = false }

        do {
            try await sessionStore.signInWithPersonalAccessToken(patInput)
            onAuthenticated?()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
    }
}
