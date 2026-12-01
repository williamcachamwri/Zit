import SwiftUI

/// 100% IPA-identical Copilot Hub (`photo_12_2026-12-01_01-37-59.jpg` & `photo_13`) +
/// Pushed Conversation Screen (`photo_14_2026-12-01_01-37-59.jpg`).
struct CopilotChatView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    @State private var activeConversationID: UUID?
    @State private var showConversationPush: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Copilot")
                        .font(ZitTypography.display(32))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .padding(.top, 8)

                    if !sessionStore.dismissedCopilotDesktopPromo {
                        desktopPromoCard
                    }

                    agentSessionsSection

                    chatsSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 120)
            }
            .background(PrimerPalette.canvasPrimary)
            .refreshable {
                await sessionStore.refreshViewerProfile(bypassCache: true)
            }

            // Floating circular Liquid Glass compose button (`photo_12` & `photo_13`)
            Button {
                HapticFeedback.tap()
                startNewConversation()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .frame(width: 52, height: 52)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.trailing, 18)
            .padding(.bottom, 28)
            .accessibilityLabel("Chat with Copilot")
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showConversationPush) {
            CopilotConversationScreen(threadID: activeConversationID ?? UUID())
        }
    }

    private var desktopPromoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.42, green: 0.24, blue: 0.72).opacity(0.28))
                    .frame(width: 40, height: 40)
                OcticonView(name: "copilot", size: 20)
                    .foregroundStyle(Color(red: 0.74, green: 0.58, blue: 1.0))
            }

            Text("GitHub Copilot Desktop App")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(PrimerPalette.fgDefault)

            Text("Built natively for GitHub. Go from issue to merge—all in one desktop app.")
                .font(.system(size: 15))
                .foregroundStyle(PrimerPalette.fgMuted)
                .lineSpacing(2)

            HStack(spacing: 16) {
                Spacer()
                Button("Dismiss") {
                    HapticFeedback.selection()
                    withAnimation(FluidMotion.snappy) {
                        sessionStore.dismissedCopilotDesktopPromo = true
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(red: 0.68, green: 0.48, blue: 1.0))

                if let url = URL(string: "https://github.com/features/copilot") {
                    Link(destination: url) {
                        Text("Send me a download link")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color(red: 0.56, green: 0.34, blue: 0.90), in: .capsule)
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(18)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var agentSessionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Agent sessions")
                .font(ZitTypography.sectionHeader(21))
                .foregroundStyle(PrimerPalette.fgDefault)

            VStack(spacing: 16) {
                HStack(spacing: -10) {
                    ZStack {
                        Circle()
                            .fill(Color(white: 0.20))
                            .frame(width: 48, height: 48)
                        Image(systemName: "icloud")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.08, green: 0.22, blue: 0.44))
                            .frame(width: 48, height: 48)
                        OcticonView(name: "issue-opened", size: 19)
                            .foregroundStyle(Color(red: 0.35, green: 0.65, blue: 1.0))
                    }
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.08, green: 0.28, blue: 0.16))
                            .frame(width: 48, height: 48)
                        OcticonView(name: "git-pull-request", size: 19)
                            .foregroundStyle(PrimerPalette.fgOpen)
                    }
                }
                .padding(.top, 4)

                VStack(spacing: 8) {
                    Text("Delegate tasks to GitHub Copilot\ncloud agent")
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .multilineTextAlignment(.center)

                    Text("Let Copilot work independently in the background to complete tasks, and then monitor Copilot's progress.")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                }

                Button {
                    HapticFeedback.tap()
                    startNewConversation()
                } label: {
                    Text("Upgrade to Copilot Pro")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(red: 0.05, green: 0.19, blue: 0.42).opacity(0.65))
                        )
                }
                .buttonStyle(TactilePressStyle())
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var chatsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Chats")
                .font(ZitTypography.sectionHeader(21))
                .foregroundStyle(PrimerPalette.fgDefault)

            if sessionStore.copilotThreads.isEmpty {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(PrimerPalette.canvasCard)
                            .frame(width: 52, height: 52)
                        OcticonView(name: "copilot", size: 22)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    Text("No chats yet")
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    Text("Ask Copilot anything to start your first chat.")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)

                    Button("New Chat") {
                        HapticFeedback.tap()
                        startNewConversation()
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(red: 0.345, green: 0.651, blue: 1.0))
                    .padding(.top, 4)
                }
                .padding(.vertical, 32)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity)
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sessionStore.copilotThreads.enumerated()), id: \.element.id) { idx, thread in
                        Button {
                            HapticFeedback.tap()
                            activeConversationID = thread.id
                            showConversationPush = true
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(PrimerPalette.canvasCard)
                                        .frame(width: 36, height: 36)
                                    OcticonView(name: "copilot", size: 17)
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(thread.title)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                    Text(thread.messages.last?.content ?? "Conversation")
                                        .font(.caption)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text(RelativeTimeFormatter.compactString(from: thread.updatedAt))
                                    .font(.caption)
                                    .foregroundStyle(PrimerPalette.fgSubtle)

                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(PrimerPalette.fgSubtle)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if idx + 1 < sessionStore.copilotThreads.count {
                            Divider().padding(.leading, 64)
                        }
                    }
                }
                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func startNewConversation() {
        activeConversationID = UUID()
        showConversationPush = true
    }
}

/// 100% IPA-identical `New conversation` screen (`photo_14_2026-12-01_01-37-59.jpg`):
/// Circular `<` back button, `New conversation` + `Auto` subtitle, right `•••` menu,
/// `Copilot uses AI. Check for mistakes.`, horizontal suggestion cards above `Ask Copilot` capsule bar!
struct CopilotConversationScreen: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    let threadID: UUID

    @State private var selectedModel: CopilotModelOption = CopilotModelOption.catalog[0]
    @State private var messages: [CopilotChatMessage] = []
    @State private var inputText: String = ""
    @State private var isStreaming: Bool = false
    @State private var errorBanner: String?
    @State private var streamingTask: Task<Void, Never>?
    @FocusState private var composerFocused: Bool

    private let suggestionCards: [(category: String, prompt: String)] = [
        ("Web Development", "Explain responsive web design."),
        ("Languages & Frameworks", "Show me Python beginner projects."),
        ("Algorithms and Data Structures", "Explain binary search trees."),
        ("Cloud and DevOps", "Introduce me to Kubernetes."),
    ]

    private var headerTitle: String {
        if let firstUser = messages.first(where: { $0.role == .user }) {
            return firstUser.content
        }
        return "New conversation"
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        HStack(spacing: 4) {
                            if let docsURL = URL(string: "https://docs.github.com/copilot") {
                                Link("Copilot", destination: docsURL)
                                    .underline()
                                    .foregroundStyle(PrimerPalette.fgAccent)
                            }
                            Text("uses AI. Check for mistakes.")
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                        .font(.system(size: 13.5))
                        .padding(.top, 12)

                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(messages) { msg in
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(.horizontal, 16)

                        if let errorBanner {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(PrimerPalette.fgAttention)
                                Text(errorBanner)
                                    .font(.footnote)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Spacer()
                            }
                            .padding(12)
                            .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 16)
                }
                .onChange(of: messages.last?.content) {
                    if let lastID = messages.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }

            if messages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(suggestionCards, id: \.prompt) { card in
                            Button {
                                HapticFeedback.tap()
                                inputText = card.prompt
                                sendPrompt()
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(card.category)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text(card.prompt)
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .frame(width: 236, alignment: .leading)
                                .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                            }
                            .buttonStyle(TactilePressStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
            }

            composerBar
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
        .background(PrimerPalette.canvasPrimary)
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
            ToolbarItem(placement: .principal) {
                Menu {
                    ForEach(CopilotModelOption.catalog, id: \.displayName) { opt in
                        Button {
                            selectedModel = opt
                        } label: {
                            Text("\(opt.displayName) — \(opt.contextSummary)")
                        }
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(headerTitle)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .lineLimit(1)
                        Text(selectedModel.shortSubtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(CopilotModelOption.catalog, id: \.displayName) { opt in
                        Button("Model: \(opt.displayName)") {
                            selectedModel = opt
                        }
                    }
                    if !messages.isEmpty {
                        Divider()
                        Button("Delete conversation", role: .destructive) {
                            streamingTask?.cancel()
                            sessionStore.deleteCopilotThread(threadID)
                            dismiss()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("Conversation Options")
            }
        }
        .onAppear {
            if let existing = sessionStore.copilotThreads.first(where: { $0.id == threadID }) {
                messages = existing.messages
            } else {
                composerFocused = true
            }
        }
        .onDisappear {
            streamingTask?.cancel()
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
                        OcticonView(name: "copilot", size: 14)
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
            TextField("Ask Copilot", text: $inputText, axis: .vertical)
                .focused($composerFocused)
                .lineLimit(1...4)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isStreaming {
                Button {
                    sendPrompt()
                } label: {
                    Image(systemName: isStreaming ? "stop.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 27))
                        .foregroundStyle(PrimerPalette.fgAccent)
                }
                .padding(.trailing, 8)
            }
        }
        .glassEffect(.regular.interactive(), in: .capsule)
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
        persistThread()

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
                persistThread()
            } catch {
                errorBanner = error.localizedDescription
                if let idx = messages.firstIndex(where: { $0.id == assistantID }), messages[idx].content.isEmpty {
                    messages.remove(at: idx)
                }
                persistThread()
            }
            isStreaming = false
        }
    }

    private func persistThread() {
        guard !messages.isEmpty else { return }
        let title = messages.first(where: { $0.role == .user })?.content ?? "Conversation"
        let thread = CopilotConversationThread(
            id: threadID,
            title: String(title.prefix(64)),
            modelID: selectedModel.id,
            messages: messages,
            updatedAt: .now
        )
        sessionStore.upsertCopilotThread(thread)
    }
}
