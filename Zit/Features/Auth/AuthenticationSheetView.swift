import SwiftUI

/// Native Account Switcher & Add Account modal (`label.title.accounts`,
/// `button.add.account`, `label.sign.out.alert.message` from `github.ipa`).
struct AuthenticationSheetView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var showAddAccountLogin = false
    @State private var showSignOutConfirmation = false
    @State private var showSignOutAllConfirmation = false
    @State private var statusError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    accountsListSection

                    actionsSection

                    if let statusError {
                        Text(statusError)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(PrimerPalette.bgDangerMuted.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
                    }

                    securityAssuranceCard
                }
                .padding(20)
            }
            .background(PrimerPalette.canvasPrimary)
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Close")
                }
            }
            .sheet(isPresented: $showAddAccountLogin) {
                NavigationStack {
                    NativeGitHubLoginView(isModalPresentation: true) {
                        showAddAccountLogin = false
                        dismiss()
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") {
                                showAddAccountLogin = false
                            }
                            .foregroundStyle(PrimerPalette.fgAccent)
                        }
                    }
                }
            }
            .confirmationDialog(
                "Sign out",
                isPresented: $showSignOutConfirmation,
                titleVisibility: .visible
            ) {
                Button("Sign out", role: .destructive) {
                    Task {
                        await sessionStore.signOut()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You will be signed out of your account. Do you want to sign out?")
            }
            .confirmationDialog(
                "Sign Out All Accounts",
                isPresented: $showSignOutAllConfirmation,
                titleVisibility: .visible
            ) {
                Button("Sign Out All Accounts", role: .destructive) {
                    Task {
                        await sessionStore.signOutAllAccounts()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You will be signed out of all accounts. Do you want to sign out?")
            }
        }
    }

    private var accountsListSection: some View {
        let accounts = sessionStore.signedInAccounts.isEmpty && !sessionStore.activeLogin.isEmpty
            ? [sessionStore.activeLogin]
            : sessionStore.signedInAccounts

        return VStack(alignment: .leading, spacing: 10) {
            Text("Signed in Accounts")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PrimerPalette.fgMuted)

            VStack(spacing: 0) {
                ForEach(Array(accounts.enumerated()), id: \.element) { idx, login in
                    let isActive = login == sessionStore.activeLogin
                    Button {
                        guard !isActive else { return }
                        Task {
                            do {
                                try await sessionStore.switchAccount(to: login)
                                dismiss()
                            } catch {
                                statusError = error.localizedDescription
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: URL(string: "https://github.com/\(login).png?size=96")) { phase in
                                if case .success(let image) = phase {
                                    image.resizable().scaledToFill()
                                } else {
                                    Circle().fill(PrimerPalette.canvasCard)
                                        .overlay(OcticonView(name: "person", size: 16).foregroundStyle(PrimerPalette.fgMuted))
                                }
                            }
                            .frame(width: 40, height: 40)
                            .clipShape(.circle)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(login)
                                    .font(.system(size: 16.5, weight: .semibold))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Text(isActive ? "Signed in as @\(login)" : "Tap to switch account")
                                    .font(.caption)
                                    .foregroundStyle(isActive ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                            }

                            Spacer()

                            if isActive {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(PrimerPalette.fgAccent)
                                    .font(.title3)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    if idx + 1 < accounts.count {
                        Divider().padding(.leading, 68)
                    }
                }
            }
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
            )
        }
    }

    private var actionsSection: some View {
        VStack(spacing: 12) {
            Button {
                showAddAccountLogin = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                    Text("Add Account")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)

            if sessionStore.isAuthenticated {
                Button(role: .destructive) {
                    showSignOutConfirmation = true
                } label: {
                    Text("Sign out")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)

                if sessionStore.signedInAccounts.count > 1 {
                    Button(role: .destructive) {
                        showSignOutAllConfirmation = true
                    } label: {
                        Text("Sign Out All Accounts")
                            .fontWeight(.medium)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
    }

    private var securityAssuranceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Hardware-Backed Credential Hygiene", systemImage: "lock.shield.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(PrimerPalette.fgOpen)
            Text("OAuth and Personal Access Tokens are stored exclusively in the iOS Data Protection Keychain (`WhenUnlockedThisDeviceOnly`) via an isolated Swift `actor`. HTTP ETag caches are sealed with random-nonce `AES-256-GCM` and TLS chains are verified on a dedicated serial dispatch queue.")
                .font(.caption)
                .foregroundStyle(PrimerPalette.fgMuted)
        }
        .padding(14)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
        )
    }
}
