import SwiftUI

struct CopilotChatView: View {
    @Environment(SessionStore.self) private var sessionStore

    @State private var selectedModel: CopilotModelOption = CopilotModelOption.catalog[0]
    @State private var messages: [CopilotChatMessage] = []
    @State private var inputText: String = ""
    @State private var isStreaming: Bool = false
    @State private var errorBanner: String?
    @State private var showAuthSheet: Bool = false
    @State private var streamingTask: Task<Void, Never>?

    private let starterPrompts = [
        "Explain Swift 6.2 Approachable Concurrency & @concurrent",
        "Audit a Keychain SecItemAdd implementation for OWASP M9",
        "Design an interruptible spring transition in SwiftUI",
    ]

    var body: some View {
        VStack(spacing: 0) {
            topModelBar

            Divider().background(PrimerPalette.hairline)

            ScrollViewReader { proxy in
                ScrollView {
                    if messages.isEmpty {
                        emptyCopilotHero
                            .padding(.top, 36)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(messages) { msg in
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(16)
                    }

                    if let errorBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill")
                                .foregroundStyle(PrimerPalette.fgAttention)
                            Text(errorBanner)
                                .font(.footnote)
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            if !sessionStore.isAuthenticated {
                                Button("Sign In") { showAuthSheet = true }
                                    .buttonStyle(.glassProminent)
                                    .controlSize(.small)
                            }
                        }
                        .padding(12)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 16)
                    }
                }
                .onChange(of: messages.last?.content) {
                    if let lastID = messages.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }

            composerBar
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 92)
        }
        .background(PrimerPalette.canvasPrimary)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAuthSheet) {
            AuthenticationSheetView()
        }
        .onDisappear {
            streamingTask?.cancel()
        }
    }

    private var topModelBar: some View {
        HStack {
            HStack(spacing: 8) {
                NativeBrandIcon(name: "github-copilot-logo-white", size: 20, tinted: true)
                    .foregroundStyle(PrimerPalette.fgDefault)
                Text("Copilot")
                    .font(ZitTypography.sectionHeader(20))
                    .foregroundStyle(PrimerPalette.fgDefault)
            }

            Spacer()

            Menu {
                ForEach(CopilotModelOption.catalog) { opt in
                    Button {
                        selectedModel = opt
                    } label: {
                        Text("\(opt.displayName) — \(opt.contextSummary)")
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    NativeBrandIcon(name: selectedModel.providerBrandIcon, size: 15, tinted: true)
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text(selectedModel.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular.interactive(), in: .capsule)
            }

            if !messages.isEmpty {
                LiquidGlassIconButton(systemImage: "trash", accessibilityTitle: "Clear Thread", size: 36) {
                    streamingTask?.cancel()
                    messages.removeAll()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var emptyCopilotHero: some View {
        VStack(spacing: 18) {
            NativeBrandIcon(name: "copilot-mascot", size: 88, tinted: false)

            Text("Ask GitHub Copilot")
                .font(ZitTypography.title(23))
                .foregroundStyle(PrimerPalette.fgDefault)

            Text("Live streaming inference via `models.github.ai` using your Keychain-authenticated GitHub credentials.")
                .font(.subheadline)
                .foregroundStyle(PrimerPalette.fgMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            VStack(spacing: 10) {
                ForEach(starterPrompts, id: \.self) { prompt in
                    Button {
                        inputText = prompt
                        sendPrompt()
                    } label: {
                        HStack {
                            OcticonView(name: "sparkles", size: 15)
                                .foregroundStyle(PrimerPalette.fgAccent)
                            Text(prompt)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(14)
                        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                    }
                    .buttonStyle(TactilePressStyle())
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func messageBubble(_ msg: CopilotChatMessage) -> some View {
        VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 6) {
            if msg.role == .user {
                Text(msg.content)
                    .font(.system(size: 15.5))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.14, green: 0.44, blue: 0.90), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        NativeBrandIcon(name: selectedModel.providerBrandIcon, size: 14, tinted: true)
                            .foregroundStyle(PrimerPalette.fgAccent)
                        Text(selectedModel.displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    GitHubMarkdownView(markdown: msg.content.isEmpty ? "Thinking..." : msg.content)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var composerBar: some View {
        HStack(spacing: 10) {
            TextField("Ask Copilot about code, PRs, or architecture...", text: $inputText, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)

            Button {
                sendPrompt()
            } label: {
                Image(systemName: isStreaming ? "stop.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(PrimerPalette.fgAccent)
            }
            .padding(.trailing, 8)
            .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isStreaming)
        }
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func sendPrompt() {
        if isStreaming {
            streamingTask?.cancel()
            isStreaming = false
            return
        }

        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        inputText = ""
        errorBanner = nil

        let userMsg = CopilotChatMessage(id: UUID(), role: .user, content: trimmed, createdAt: .now, contextLabel: nil)
        let assistantID = UUID()
        let assistantPlaceholder = CopilotChatMessage(id: assistantID, role: .assistant, content: "", createdAt: .now, contextLabel: nil)
        messages.append(userMsg)
        messages.append(assistantPlaceholder)

        let historySnapshot = Array(messages.dropLast())
        let modelID = selectedModel.id
        isStreaming = true

        streamingTask = Task {
            let token = await GitHubAPIClient.shared.currentToken()
            do {
                try await GitHubAPIClient.shared.copilotClient.streamCompletion(
                    messages: historySnapshot,
                    modelID: modelID,
                    token: token
                ) { delta in
                    await MainActor.run {
                        if let idx = messages.firstIndex(where: { $0.id == assistantID }) {
                            messages[idx].content += delta
                        }
                    }
                }
            } catch {
                errorBanner = error.localizedDescription
                if let idx = messages.firstIndex(where: { $0.id == assistantID }), messages[idx].content.isEmpty {
                    messages.remove(at: idx)
                }
            }
            isStreaming = false
        }
    }
}
