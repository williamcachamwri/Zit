import SwiftUI

/// Exact match to Screenshot #14 (`New Repository`) + full live `POST /user/repos` execution.
struct NewRepositorySheetView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var repoName: String = ""
    @State private var repoDescription: String = ""
    @State private var isPrivate: Bool = false
    @State private var initializeReadme: Bool = true
    @State private var step: Int = 1
    @State private var isCreating: Bool = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        repoName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if step == 1 {
                        generalStepView
                    } else {
                        configurationStepView
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(18)
            }
            .background(PrimerPalette.canvasPrimary)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Cancel")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("New Repository")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text(step == 1 ? "General" : "Visibility & Setup")
                            .font(.caption)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if step == 1 {
                            HapticFeedback.tap()
                            withAnimation(FluidMotion.standard) { step = 2 }
                        } else {
                            Task { await createNow() }
                        }
                    } label: {
                        if isCreating {
                            ProgressView()
                        } else {
                            Text(step == 1 ? "Next" : "Create")
                                .font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .disabled(trimmedName.isEmpty || isCreating)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var generalStepView: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 0) {
                HStack {
                    Text("Owner")
                        .font(.system(size: 16))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    HStack(spacing: 8) {
                        AsyncImage(url: sessionStore.currentUserProfile?.avatarURL ?? URL(string: "https://github.com/\(sessionStore.activeLogin).png?size=96")) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(PrimerPalette.canvasCard)
                            }
                        }
                        .frame(width: 24, height: 24)
                        .clipShape(.circle)

                        Text(sessionStore.activeLogin)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)

                Divider().padding(.horizontal, 16)

                TextField("Repository name", text: $repoName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 16.5))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .onChange(of: repoName) { _, newValue in
                        if newValue.count > 100 {
                            repoName = String(newValue.prefix(100))
                        }
                    }
            }
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("Great repository names are short and memorable")
                    .font(.footnote)
                    .foregroundStyle(PrimerPalette.fgMuted)
                Text("\(repoName.count) / 100 characters")
                    .font(.footnote)
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 6)

            TextField("Description (optional)", text: $repoDescription, axis: .vertical)
                .lineLimit(3...6)
                .font(.system(size: 16.5))
                .padding(16)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onChange(of: repoDescription) { _, newValue in
                    if newValue.count > 350 {
                        repoDescription = String(newValue.prefix(350))
                    }
                }

            Text("\(repoDescription.count) / 350 characters")
                .font(.footnote)
                .foregroundStyle(PrimerPalette.fgMuted)
                .padding(.horizontal, 6)
                .contentTransition(.numericText())
        }
    }

    private var configurationStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 0) {
                Toggle("Private Repository", isOn: $isPrivate)
                    .padding(16)
                Divider().padding(.horizontal, 16)
                Toggle("Add a README file", isOn: $initializeReadme)
                    .padding(16)
            }
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            Button("← Back to General") {
                withAnimation(FluidMotion.standard) { step = 1 }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(PrimerPalette.fgAccent)
        }
    }

    private func createNow() async {
        isCreating = true
        errorMessage = nil
        do {
            _ = try await GitHubAPIClient.shared.createRepository(
                name: trimmedName,
                description: repoDescription,
                isPrivate: isPrivate,
                autoInit: initializeReadme
            )
            HapticFeedback.success()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isCreating = false
    }
}
