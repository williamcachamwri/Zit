import SwiftUI

/// 100% IPA-identical Copilot Hub (`photo_12_2026-12-01_01-37-59.jpg`) +
/// Pushed Conversation Screen (`photo_14_2026-12-01_01-37-59.jpg` & `Copilot.framework` cells).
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
            .background(PrimerPalette.bgDefault)
            .refreshable {
                await sessionStore.refreshViewerProfile(bypassCache: true)
            }

            // Floating circular Liquid Glass compose button (`photo_12`)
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
                            .fill(Color(white: 0.16))
                            .frame(width: 48, height: 48)
                        Image(systemName: "icloud")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.08, green: 0.20, blue: 0.38))
                            .frame(width: 48, height: 48)
                        OcticonView(name: "issue-opened", size: 19)
                            .foregroundStyle(Color(red: 0.35, green: 0.65, blue: 1.0))
                    }
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.08, green: 0.25, blue: 0.15))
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
                                .fill(Color(red: 0.05, green: 0.16, blue: 0.34).opacity(0.65))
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
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(thread.title)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                    Text(thread.messages.last(where: { !$0.content.isEmpty })?.content ?? "Conversation")
                                        .font(.system(size: 13.5))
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
                            Divider().background(PrimerPalette.hairline).padding(.leading, 64)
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

// MARK: - 100% Official `Copilot.framework` `ChatViewController` (`photo_14_2026-12-01_01-37-59.jpg`)

struct CopilotConversationScreen: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("com.zit.copilot.defaultModel") private var defaultModelID: String = "auto"

    let threadID: UUID

    @State private var selectedModel: CopilotModelOption = CopilotModelOption.catalog[0]
    @State private var messages: [CopilotChatMessage] = []
    @State private var remoteThreadID: String?
    @State private var inputText: String = ""
    @State private var isStreaming: Bool = false
    @State private var errorBanner: String?
    @State private var showModelPickerSheet: Bool = false
    @State private var copiedMessageID: UUID?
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
            // Exact `ChatHeaderView` (`photo_14_2026-12-01_01-37-59.jpg`):
            // Left `<` circle + Left-aligned `New conversation` / `Auto` + Right `•••` circle!
            topConversationHeader
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 20) {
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
                        .padding(.top, 10)

                        LazyVStack(alignment: .leading, spacing: 22) {
                            ForEach(messages) { msg in
                                messageRow(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(.horizontal, 16)

                        if let errorBanner {
                            errorBannerCard(errorBanner)
                                .padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 18)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.last?.content) {
                    if let lastID = messages.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }

            if messages.isEmpty {
                suggestionCarousel
            }

            composerBar
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
        }
        .background(PrimerPalette.bgDefault)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showModelPickerSheet) {
            CopilotModelPickerSheet(selectedModel: $selectedModel)
        }
        .onAppear {
            if let existing = sessionStore.copilotThreads.first(where: { $0.id == threadID }) {
                messages = existing.messages
                remoteThreadID = existing.remoteThreadID
                if let savedOpt = CopilotModelOption.catalog.first(where: { $0.id == existing.modelID }) {
                    selectedModel = savedOpt
                }
            } else {
                if let preferred = CopilotModelOption.catalog.first(where: { $0.id == defaultModelID }) {
                    selectedModel = preferred
                }
                composerFocused = true
            }
        }
        .onDisappear {
            streamingTask?.cancel()
        }
    }

    private var topConversationHeader: some View {
        HStack(spacing: 12) {
            LiquidGlassIconButton(systemImage: "chevron.left", accessibilityTitle: "Back", size: 42) {
                dismiss()
            }

            Button {
                HapticFeedback.selection()
                showModelPickerSheet = true
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(headerTitle)
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(selectedModel.shortSubtitle)
                            .font(.system(size: 13.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgSubtle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    showModelPickerSheet = true
                } label: {
                    Label("Change Model (\(selectedModel.displayName))", systemImage: "cpu")
                }

                if !messages.isEmpty {
                    Button {
                        streamingTask?.cancel()
                        messages.removeAll()
                        remoteThreadID = nil
                        errorBanner = nil
                    } label: {
                        Label("Clear Conversation", systemImage: "eraser")
                    }

                    Divider()

                    Button(role: .destructive) {
                        streamingTask?.cancel()
                        sessionStore.deleteCopilotThread(threadID)
                        dismiss()
                    } label: {
                        Label("Delete Conversation", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .frame(width: 42, height: 42)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Conversation Options")
        }
    }

    /// Official `UserMessageCell` (subtle dark charcoal bubble) + `ThinkingCell` + `TextMessageSegmentCell` (clean GFM on canvas).
    @ViewBuilder
    private func messageRow(_ msg: CopilotChatMessage) -> some View {
        if msg.role == .user {
            HStack {
                Spacer(minLength: 48)
                Text(msg.content)
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(
                        Color(red: 0.133, green: 0.157, blue: 0.192),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(PrimerPalette.hairline, lineWidth: 0.6)
                    )
            }
        } else if msg.content.isEmpty {
            // `ThinkingCell` (`Copilot/ThinkingCell.swift`)
            CopilotThinkingRowView()
        } else {
            // `TextMessageSegmentCell` + `CopilotAvatarView` directly on `#01030A` canvas
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.110, green: 0.133, blue: 0.172))
                            .frame(width: 26, height: 26)
                            .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 0.6))
                        OcticonView(name: "copilot", size: 14)
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }

                    Text("Copilot")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)

                    if selectedModel.displayName != "Auto" {
                        Text("· \(selectedModel.shortSubtitle)")
                            .font(.system(size: 13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    Spacer()
                }

                GitHubMarkdownView(markdown: msg.content)

                if !isStreaming || msg.id != messages.last?.id {
                    HStack(spacing: 14) {
                        Button {
                            UIPasteboard.general.string = msg.content
                            HapticFeedback.selection()
                            copiedMessageID = msg.id
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: copiedMessageID == msg.id ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 12.5, weight: .medium))
                                if copiedMessageID == msg.id {
                                    Text("Copied")
                                        .font(.system(size: 12))
                                }
                            }
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copy response")

                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func errorBannerCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(PrimerPalette.fgAttention)
                    .padding(.top, 1)

                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(PrimerPalette.fgDefault)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }

            HStack(spacing: 12) {
                if let lastUser = messages.last(where: { $0.role == .user })?.content {
                    Button("Retry") {
                        HapticFeedback.tap()
                        inputText = lastUser
                        if messages.last?.role == .user {
                            messages.removeLast()
                        }
                        sendPrompt()
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgAccent)
                }

                if message.lowercased().contains("copilot") || message.contains("403"),
                   let activateURL = URL(string: "https://github.com/copilot") {
                    Link("Open github.com/copilot", destination: activateURL)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgAccent)
                }
            }
        }
        .padding(14)
        .background(PrimerPalette.canvasElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
    }

    private var suggestionCarousel: some View {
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
                        .frame(width: 238, alignment: .leading)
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

    /// Exact `ChatInputView` (`photo_14_2026-12-01_01-37-59.jpg`): dark `#161B22` capsule + hairline border.
    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask Copilot", text: $inputText, axis: .vertical)
                .font(.system(size: 16))
                .foregroundStyle(PrimerPalette.fgDefault)
                .focused($composerFocused)
                .lineLimit(1...5)
                .submitLabel(.send)
                .onSubmit {
                    if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        sendPrompt()
                    }
                }
                .padding(.leading, 18)
                .padding(.trailing, 6)
                .padding(.vertical, 12)

            if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isStreaming {
                Button {
                    sendPrompt()
                } label: {
                    ZStack {
                        Circle()
                            .fill(isStreaming ? PrimerPalette.canvasCard : PrimerPalette.fgAccent)
                            .frame(width: 32, height: 32)
                        Image(systemName: isStreaming ? "stop.fill" : "arrow.up")
                            .font(.system(size: isStreaming ? 12 : 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.trailing, 8)
                .padding(.bottom, 7)
                .accessibilityLabel(isStreaming ? "Stop generating" : "Send message")
            }
        }
        .background(Color(red: 0.098, green: 0.118, blue: 0.149), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(PrimerPalette.hairline, lineWidth: 0.9)
        )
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
        let existingRemote = remoteThreadID
        isStreaming = true

        streamingTask = Task {
            let token = await GitHubAPIClient.shared.currentToken()
            do {
                let result = try await GitHubAPIClient.shared.copilotClient.streamCompletion(
                    messages: historySnapshot,
                    modelID: modelID,
                    token: token,
                    existingRemoteThreadID: existingRemote
                ) { delta in
                    await MainActor.run {
                        if let idx = messages.firstIndex(where: { $0.id == assistantID }) {
                            messages[idx].content += delta
                        }
                    }
                }
                if let newRemote = result.remoteThreadID {
                    remoteThreadID = newRemote
                }
                if let idx = messages.firstIndex(where: { $0.id == assistantID }), messages[idx].content.isEmpty {
                    messages.remove(at: idx)
                    errorBanner = "Copilot returned an empty response. Please try again."
                }
                persistThread()
            } catch is CancellationError {
                if let idx = messages.firstIndex(where: { $0.id == assistantID }), messages[idx].content.isEmpty {
                    messages.remove(at: idx)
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
            updatedAt: .now,
            remoteThreadID: remoteThreadID
        )
        sessionStore.upsertCopilotThread(thread)
    }
}

// MARK: - `ThinkingCell` (`Copilot.framework` shimmer indicator)

private struct CopilotThinkingRowView: View {
    @State private var pulse: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.110, green: 0.133, blue: 0.172))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 0.6))
                OcticonView(name: "copilot", size: 14)
                    .foregroundStyle(Color(red: 0.68, green: 0.52, blue: 1.0))
            }

            Text("Thinking…")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(PrimerPalette.fgMuted)
                .opacity(pulse ? 0.45 : 1.0)
                .animation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true), value: pulse)

            Spacer()
        }
        .onAppear {
            pulse = true
        }
    }
}

// MARK: - `AllModelsView` Sheet (`Copilot.framework` model selector)

private struct CopilotModelPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedModel: CopilotModelOption

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    Divider().background(PrimerPalette.hairline)

                    ForEach(Array(CopilotModelOption.catalog.enumerated()), id: \.element.displayName) { idx, opt in
                        Button {
                            HapticFeedback.selection()
                            selectedModel = opt
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                NativeBrandIcon(name: opt.providerBrandIcon, size: 22, tinted: true)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .frame(width: 28, height: 28)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(opt.displayName)
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                    Text(opt.contextSummary)
                                        .font(.system(size: 13))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                }

                                Spacer()

                                if selectedModel.displayName == opt.displayName {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .background(PrimerPalette.canvasElevated)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if idx + 1 < CopilotModelOption.catalog.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                                .padding(.leading, 58)
                                .background(PrimerPalette.canvasElevated)
                        }
                    }

                    Divider().background(PrimerPalette.hairline)
                }
            }
            .background(PrimerPalette.bgDefault)
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
