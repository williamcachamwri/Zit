import SwiftUI

struct SettingsAndSecurityView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var cryptoAudit: CryptoAuditSnapshot?
    @State private var deviceKeyInfo: SecureEnclaveKeyManager.DeviceKeyDescriptor?
    @State private var rateLimit: RateLimitSnapshot?
    @State private var selectedIconSlug: String = "primary-github"
    @State private var nfcScanOutput: String?
    @State private var showAuthSheet: Bool = false
    @State private var showArcade: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                accountCard

                biometricAndSmartCardSection

                cryptoKitSelfTestSection

                alternateAppIconsSection

                cacheAndDiagnosticsSection
            }
            .padding(16)
            .padding(.bottom, 100)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationTitle("Security & Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 40) {
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showAuthSheet) {
            AuthenticationSheetView()
        }
        .fullScreenCover(isPresented: $showArcade) {
            FlappyOctocatArcadeView()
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

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("@\(sessionStore.activeLogin)")
                        .font(ZitTypography.title(20))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text(sessionStore.isAuthenticated
                         ? "Keychain InternetPassword · WhenUnlockedThisDeviceOnly"
                         : "Live Public GitHub API Mode (No Token Stored)")
                        .font(.caption)
                        .foregroundStyle(sessionStore.isAuthenticated ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                }
                Spacer()
                Button(sessionStore.isAuthenticated ? "Manage" : "Sign In") {
                    showAuthSheet = true
                }
                .buttonStyle(.glassProminent)
            }

            if let rateLimit {
                Text("API Rate Limit: \(rateLimit.remaining) / \(rateLimit.limit) remaining")
                    .font(ZitTypography.mono(12))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
        }
        .padding(16)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var biometricAndSmartCardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keychain Biometrics & CryptoTokenKit")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            VStack(spacing: 0) {
                Toggle(
                    isOn: Binding(
                        get: { sessionStore.appLockEnabled },
                        set: { newValue in
                            Task { await sessionStore.setBiometricAppLock(enabled: newValue) }
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SecAccessControl Biometric Vault Lock")
                            .font(.subheadline.weight(.semibold))
                        Text("Keychain-bound `.biometryCurrentSet` (zero LAContext boolean gate)")
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .padding(16)

                Divider().padding(.horizontal, 16)

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hardware PIV / Smart Card Watcher")
                            .font(.subheadline.weight(.semibold))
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
                .padding(16)

                if let nfcScanOutput {
                    Text(nfcScanOutput)
                        .font(.caption)
                        .foregroundStyle(PrimerPalette.fgAccent)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
            }
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var cryptoKitSelfTestSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("CryptoKit & Post-Quantum Verification")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            VStack(alignment: .leading, spacing: 10) {
                if let audit = cryptoAudit {
                    cryptoRow("AES-256-GCM (Random Nonce + AAD)", ok: audit.aesGCMVerified)
                    cryptoRow("ChaCha20-Poly1305 Stream AEAD", ok: audit.chaChaPolyVerified)
                    cryptoRow("HMAC-SHA256 Constant-Time MAC", ok: audit.hmacConstantTimeVerified)
                    cryptoRow("P-256 ECDH + HKDF-SHA256 Derivation", ok: audit.ecdhHKDFVerified)
                    cryptoRow("HPKE (RFC 9180 Curve25519)", ok: audit.hpkeVerified)
                    cryptoRow("Post-Quantum ML-KEM-768 (FIPS 203)", ok: audit.postQuantumKemVerified)
                    cryptoRow("Post-Quantum ML-DSA-65 (FIPS 204)", ok: audit.postQuantumSignatureVerified)

                    Divider()

                    Text("SHA3-256 Canary: \(audit.sha3DigestHex.prefix(28))…")
                        .font(ZitTypography.mono(11.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                } else {
                    ProgressView("Running cryptographic self-tests...")
                }

                if let keyInfo = deviceKeyInfo {
                    Text("Device Auth P-256 (\(keyInfo.isHardwareSecureEnclave ? "Secure Enclave" : "Simulator Software Key")): \(keyInfo.keyFingerprintSHA256)")
                        .font(ZitTypography.mono(11.5))
                        .foregroundStyle(PrimerPalette.fgAccent)
                }
            }
            .padding(16)
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func cryptoRow(_ label: String, ok: Bool) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(PrimerPalette.fgDefault)
            Spacer()
            ChecksStatusRowPill(label: ok ? "Verified" : "Failed", state: ok ? .passing : .failing)
        }
    }

    private var alternateAppIconsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("35 Native GitHub IPA App Icons")
                .font(ZitTypography.sectionHeader(19))
                .foregroundStyle(PrimerPalette.fgDefault)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AlternateIconOption.allIcons) { icon in
                        Button {
                            HapticFeedback.selection()
                            selectedIconSlug = icon.slug
                        } label: {
                            VStack(spacing: 6) {
                                NativeBrandIcon(name: icon.assetName, size: 58, tinted: false)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(selectedIconSlug == icon.slug ? PrimerPalette.fgAccent : PrimerPalette.hairline, lineWidth: selectedIconSlug == icon.slug ? 2 : 0.8)
                                    )
                                Text(icon.displayName)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)
                                    .frame(width: 72)
                            }
                        }
                        .buttonStyle(TactilePressStyle())
                    }
                }
            }
        }
    }

    private var cacheAndDiagnosticsSection: some View {
        VStack(spacing: 10) {
            Button {
                Task {
                    await EncryptedDiskCache.shared.purgeAll()
                    HapticFeedback.success()
                }
            } label: {
                HStack {
                    OcticonView(name: "trash", size: 15)
                    Text("Purge AES-256-GCM Encrypted HTTP Cache")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glass)

            Button {
                showArcade = true
            } label: {
                HStack {
                    Image("flappy-Player_1")
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 24, height: 24)
                    Text("Launch Flappy Octocat SpriteKit Arcade")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
        }
    }
}
