import SwiftUI

/// 100% IPA-identical Inbox Notifications View (`photo_6` & `photo_12` of `03-13-41`, `photo_1` & `photo_3` of `01-37-59`):
/// Top-left Liquid Glass `Select` button -> `Select Items` multi-select mode (`Cancel`, `Select all`, dimmed filter bar,
/// hidden tab bar, bottom floating Liquid Glass `[ Mark as Read ]` + `[ Mark as Done ]` capsules),
/// solid red circle `✕` CI status icon with blue unread dot stacked directly below it,
/// `owner / repo` spacing, and 3rd-line actor avatar + `"The run for main has failed."` summary!
struct InboxNotificationsView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Binding var navigationPath: NavigationPath

    enum MailboxBucket: String, CaseIterable {
        case inbox = "Inbox"
        case saved = "Saved"
        case done = "Done"
    }

    enum ReasonFilter: String, CaseIterable {
        case all = "All reasons"
        case assign = "Assigned"
        case participating = "Participating"
        case mention = "Mentioned"
        case teamMention = "Team mentioned"
        case reviewRequested = "Review requested"
        case ciActivity = "CI activity"
        case securityAlert = "Security alert"

        var rawReasonKey: String? {
            switch self {
            case .all, .participating: nil
            case .assign: "assign"
            case .mention: "mention"
            case .teamMention: "team_mention"
            case .reviewRequested: "review_requested"
            case .ciActivity: "ci_activity"
            case .securityAlert: "security_alert"
            }
        }
    }

    enum TypeFilter: String, CaseIterable {
        case all = "All types"
        case pullRequests = "Pull Requests"
        case issues = "Issues"
        case checkSuites = "Workflow Runs (CI)"
        case discussions = "Discussions"
        case releases = "Releases"
        case commits = "Commits"
        case alerts = "Security Alerts"

        func matches(_ subjectType: String) -> Bool {
            switch self {
            case .all: true
            case .pullRequests: subjectType == "PullRequest"
            case .issues: subjectType == "Issue"
            case .checkSuites: subjectType == "CheckSuite"
            case .discussions: subjectType == "Discussion"
            case .releases: subjectType == "Release"
            case .commits: subjectType == "Commit"
            case .alerts: subjectType.contains("Vulnerability") || subjectType.contains("Dependabot")
            }
        }
    }

    @State private var mailbox: MailboxBucket = .inbox
    @State private var focusedOnly: Bool = false
    @State private var unreadOnly: Bool = false
    @State private var selectedRepositories: Set<String> = []
    @State private var reasonFilter: ReasonFilter = .all
    @State private var typeFilter: TypeFilter = .all

    @State private var threads: [GitHubNotificationThread] = []
    @State private var isLoading: Bool = false
    @State private var showAuthSheet: Bool = false
    @State private var showRepositoryFilterSheet: Bool = false

    // Multi-select mode (`photo_12_2026-12-01_03-13-41.jpg`)
    @State private var isSelecting: Bool = false
    @State private var selectedThreadIDs: Set<String> = []
    @State private var resolvingThreadID: String? = nil

    private var hasDirtyFilters: Bool {
        focusedOnly || unreadOnly || !selectedRepositories.isEmpty || reasonFilter != .all || typeFilter != .all
    }

    private var repositoryFilterCounts: [(fullName: String, owner: String, repo: String, avatarURL: URL?, count: Int)] {
        var grouped: [String: (owner: String, repo: String, avatar: URL?, count: Int)] = [:]
        for t in threads {
            let key = t.repoFullName
            if var cur = grouped[key] {
                cur.count += 1
                grouped[key] = cur
            } else {
                grouped[key] = (t.repoOwner, t.repoName, t.repoOwnerAvatarURL, 1)
            }
        }
        return grouped
            .map { (fullName: $0.key, owner: $0.value.owner, repo: $0.value.repo, avatarURL: $0.value.avatar, count: $0.value.count) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            }
    }

    private var filteredThreads: [GitHubNotificationThread] {
        threads.filter { t in
            let isSaved = sessionStore.savedNotificationIDs.contains(t.id)
            let isDone = sessionStore.doneNotificationIDs.contains(t.id)

            switch mailbox {
            case .inbox:
                if isDone { return false }
            case .saved:
                if !isSaved { return false }
            case .done:
                if !isDone { return false }
            }

            if focusedOnly && !t.isFocused { return false }
            if unreadOnly && !t.isUnread { return false }
            if !selectedRepositories.isEmpty && !selectedRepositories.contains(t.repoFullName) { return false }
            if let key = reasonFilter.rawReasonKey, t.reason.lowercased() != key { return false }
            if !typeFilter.matches(t.subjectType) { return false }
            return true
        }
    }

    private var allVisibleSelected: Bool {
        let visibleIDs = Set(filteredThreads.map(\.id))
        return !visibleIDs.isEmpty && visibleIDs.isSubset(of: selectedThreadIDs)
    }

    private var selectedThreadsAreAllRead: Bool {
        let chosen = filteredThreads.filter { selectedThreadIDs.contains($0.id) }
        return !chosen.isEmpty && chosen.allSatisfy { !$0.isUnread }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                topNavigationAndTitleHeader

                if !sessionStore.isAuthenticated {
                    Spacer()
                    VStack(spacing: 16) {
                        NativeBrandIcon(name: "ghui-illustration-inbox-filter", size: 96, tinted: false)
                        Text("Sign in for Live Notifications")
                            .font(ZitTypography.title(21))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text("GitHub Inbox notifications require an authenticated Keychain token with `notifications` scope.")
                            .font(.subheadline)
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button("Connect GitHub Token") {
                            showAuthSheet = true
                        }
                        .buttonStyle(.glassProminent)
                    }
                    Spacer()
                } else {
                    filterPillsRow
                        .disabled(isSelecting)
                        .opacity(isSelecting ? 0.42 : 1.0)

                    Divider().background(PrimerPalette.hairline)

                    if isLoading && threads.isEmpty {
                        Spacer()
                        ProgressView()
                        Spacer()
                    } else if filteredThreads.isEmpty {
                        ScrollView {
                            VStack(spacing: 14) {
                                NativeBrandIcon(name: hasDirtyFilters ? "ghui-illustration-inbox-filter" : "ghui-illustration-done", size: 88, tinted: false)
                                Text(hasDirtyFilters ? "No notifications" : "All caught up!")
                                    .font(.headline)
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                Text(
                                    hasDirtyFilters
                                        ? "Use fewer search filters or reset all filters."
                                        : "Take a break, write some code, and do what you do best."
                                )
                                .font(.subheadline)
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)

                                if hasDirtyFilters {
                                    Button("Reset all filters") {
                                        focusedOnly = false
                                        unreadOnly = false
                                        selectedRepositories.removeAll()
                                        reasonFilter = .all
                                        typeFilter = .all
                                    }
                                    .buttonStyle(.glass)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 90)
                        }
                        .refreshable {
                            await loadInbox()
                        }
                    } else {
                        List {
                            ForEach(filteredThreads) { thread in
                                Button {
                                    if isSelecting {
                                        HapticFeedback.selection()
                                        if selectedThreadIDs.contains(thread.id) {
                                            selectedThreadIDs.remove(thread.id)
                                        } else {
                                            selectedThreadIDs.insert(thread.id)
                                        }
                                    } else {
                                        openThread(thread)
                                    }
                                } label: {
                                    notificationRow(thread)
                                }
                                .buttonStyle(.plain)
                                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                                .listRowBackground(
                                    selectedThreadIDs.contains(thread.id) && isSelecting
                                        ? PrimerPalette.bgAccentMuted.opacity(0.35)
                                        : PrimerPalette.canvasPrimary
                                )
                                .swipeActions(edge: .trailing, allowsFullSwipe: !isSelecting) {
                                    if !isSelecting {
                                        Button {
                                            Task {
                                                sessionStore.markNotificationDone(thread.id, done: mailbox != .done)
                                                if mailbox != .done {
                                                    try? await GitHubAPIClient.shared.markNotificationThreadDone(threadID: thread.id)
                                                }
                                                await sessionStore.refreshUnreadBadge()
                                            }
                                        } label: {
                                            Label(mailbox == .done ? "Move to Inbox" : "Done", systemImage: mailbox == .done ? "tray.and.arrow.down" : "checkmark")
                                        }
                                        .tint(PrimerPalette.fgDone)

                                        Button {
                                            Task {
                                                try? await GitHubAPIClient.shared.markNotificationThreadRead(threadID: thread.id)
                                                if let idx = threads.firstIndex(where: { $0.id == thread.id }) {
                                                    threads[idx].isUnread.toggle()
                                                }
                                                await sessionStore.refreshUnreadBadge()
                                            }
                                        } label: {
                                            Label(thread.isUnread ? "Read" : "Unread", systemImage: "circle.fill")
                                        }
                                        .tint(PrimerPalette.fgAccent)
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if !isSelecting {
                                        let saved = sessionStore.savedNotificationIDs.contains(thread.id)
                                        Button {
                                            sessionStore.toggleSavedNotification(thread.id)
                                        } label: {
                                            Label(saved ? "Unsave" : "Save", systemImage: saved ? "bookmark.slash" : "bookmark")
                                        }
                                        .tint(PrimerPalette.fgAttention)
                                    }
                                }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .refreshable {
                            await loadInbox()
                        }
                    }
                }
            }

            if isSelecting {
                multiSelectBottomToolbar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(PrimerPalette.canvasPrimary)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(isSelecting ? .hidden : .visible, for: .tabBar)
        .sheet(isPresented: $showAuthSheet) {
            AuthenticationSheetView()
        }
        .sheet(isPresented: $showRepositoryFilterSheet) {
            InboxFilterByRepositorySheet(
                repositories: repositoryFilterCounts,
                selectedRepositories: $selectedRepositories
            )
        }
        .task(id: "\(sessionStore.isAuthenticated)-\(reasonFilter == .participating)") {
            guard sessionStore.isAuthenticated else { return }
            await loadInbox()
        }
    }

    // MARK: - Top Header (`Select` / `Cancel` + `Select all` + `Inbox` / `Select Items`)

    private var topNavigationAndTitleHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if isSelecting {
                    Button {
                        HapticFeedback.tap()
                        withAnimation(FluidMotion.snappy) {
                            isSelecting = false
                            selectedThreadIDs.removeAll()
                        }
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel Selection")

                    Spacer()

                    Button {
                        HapticFeedback.selection()
                        if allVisibleSelected {
                            selectedThreadIDs.removeAll()
                        } else {
                            selectedThreadIDs = Set(filteredThreads.map(\.id))
                        }
                    } label: {
                        Text(allVisibleSelected ? "Deselect all" : "Select all")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(allVisibleSelected ? "Deselect all" : "Select all")
                } else {
                    if sessionStore.isAuthenticated {
                        Button {
                            HapticFeedback.tap()
                            withAnimation(FluidMotion.snappy) {
                                selectedThreadIDs.removeAll()
                                isSelecting = true
                            }
                        } label: {
                            Text("Select")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(filteredThreads.isEmpty ? PrimerPalette.fgSubtle : PrimerPalette.fgDefault)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .disabled(filteredThreads.isEmpty)
                        .accessibilityLabel("Select Notifications")
                    }

                    Spacer()
                }
            }

            Text(
                isSelecting
                    ? (selectedThreadIDs.isEmpty ? "Select Items" : "\(selectedThreadIDs.count) Selected")
                    : mailbox.rawValue
            )
            .font(ZitTypography.display(34))
            .foregroundStyle(PrimerPalette.fgDefault)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: - Filter Pills Bar (`Inbox ⌄` | `Focused` | `Unread` | `Repository ⌄` | `Reason ⌄` | `Type ⌄`)

    private var filterPillsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(MailboxBucket.allCases, id: \.self) { bucket in
                            Button {
                                mailbox = bucket
                            } label: {
                                if mailbox == bucket {
                                    Label(bucket.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(bucket.rawValue)
                                }
                            }
                        }
                    } label: {
                        inboxChipLabel(mailbox.rawValue, isActive: mailbox != .inbox, hasDropdown: true)
                    }

                    LiquidGlassFilterPill(title: "Focused", isActive: focusedOnly, hasDropdown: false) {
                        focusedOnly.toggle()
                    }

                    LiquidGlassFilterPill(title: "Unread", isActive: unreadOnly, hasDropdown: false) {
                        unreadOnly.toggle()
                    }

                    LiquidGlassFilterPill(
                        title: repositoryChipTitle,
                        isActive: !selectedRepositories.isEmpty,
                        hasDropdown: true
                    ) {
                        showRepositoryFilterSheet = true
                    }

                    Menu {
                        ForEach(ReasonFilter.allCases, id: \.self) { rf in
                            Button(rf.rawValue) { reasonFilter = rf }
                        }
                    } label: {
                        inboxChipLabel(
                            reasonFilter == .all ? "Reason" : reasonFilter.rawValue,
                            isActive: reasonFilter != .all,
                            hasDropdown: true
                        )
                    }

                    Menu {
                        ForEach(TypeFilter.allCases, id: \.self) { tf in
                            Button(tf.rawValue) { typeFilter = tf }
                        }
                    } label: {
                        inboxChipLabel(
                            typeFilter == .all ? "Type" : typeFilter.rawValue,
                            isActive: typeFilter != .all,
                            hasDropdown: true
                        )
                    }

                    if hasDirtyFilters {
                        Button {
                            HapticFeedback.selection()
                            focusedOnly = false
                            unreadOnly = false
                            selectedRepositories.removeAll()
                            reasonFilter = .all
                            typeFilter = .all
                        } label: {
                            Text("Reset")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgAccent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: - Bottom Floating Liquid Glass Action Capsules (`photo_12_2026-12-01_03-13-41.jpg`)

    private var multiSelectBottomToolbar: some View {
        let hasSelection = !selectedThreadIDs.isEmpty
        return GlassEffectContainer(spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    Task { await performBatchReadToggle() }
                } label: {
                    Text(selectedThreadsAreAllRead ? "Mark as Unread" : "Mark as Read")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(hasSelection ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(TactilePressStyle())
                .disabled(!hasSelection)

                Spacer(minLength: 8)

                Button {
                    Task { await performBatchDone() }
                } label: {
                    Text(mailbox == .done ? "Move to Inbox" : "Mark as Done")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(hasSelection ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(TactilePressStyle())
                .disabled(!hasSelection)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .padding(.top, 8)
        }
    }

    private var repositoryChipTitle: String {
        if selectedRepositories.isEmpty {
            return "Repository"
        }
        if selectedRepositories.count == 1, let single = selectedRepositories.first {
            return single.components(separatedBy: "/").last ?? single
        }
        return "Repositories (\(selectedRepositories.count))"
    }

    private func inboxChipLabel(_ title: String, isActive: Bool, hasDropdown: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 14, weight: isActive ? .semibold : .medium))
            if hasDropdown {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isActive ? PrimerPalette.fgAccent : PrimerPalette.fgMuted)
            }
        }
        .foregroundStyle(isActive ? PrimerPalette.fgAccent : PrimerPalette.fgDefault)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(
            isActive ? .regular.tint(PrimerPalette.bgAccentMuted).interactive() : .regular.interactive(),
            in: .capsule
        )
    }

    // MARK: - Notification Row (`photo_6` & `photo_12` of `03-13-41`)

    private func notificationRow(_ thread: GitHubNotificationThread) -> some View {
        let saved = sessionStore.savedNotificationIDs.contains(thread.id)
        let isChecked = selectedThreadIDs.contains(thread.id)
        let avatarURL = thread.summaryActorAvatarURL
            ?? thread.repoOwnerAvatarURL
            ?? URL(string: "https://github.com/\(thread.repoOwner).png?size=64")

        return HStack(alignment: .center, spacing: 14) {
            if isSelecting {
                ZStack {
                    if isChecked {
                        Circle()
                            .fill(PrimerPalette.fgAccent)
                            .frame(width: 22, height: 22)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Circle()
                            .strokeBorder(PrimerPalette.fgSubtle, lineWidth: 1.6)
                            .frame(width: 22, height: 22)
                    }
                }
                .transition(.scale.combined(with: .opacity))
            }

            HStack(alignment: .top, spacing: 14) {
                // Left Status Icon + Stacked Unread Blue Dot (`photo_6_2026-12-01_03-13-41.jpg`)
                VStack(spacing: 8) {
                    statusLeadingBadge(for: thread)
                        .padding(.top, 2)

                    if thread.isUnread {
                        Circle()
                            .fill(Color(red: 0.220, green: 0.545, blue: 0.992))
                            .frame(width: 9, height: 9)
                    }
                }
                .frame(width: 22)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(
                            verbatim: thread.subjectNumber != nil
                                ? "\(thread.repoOwner) / \(thread.repoName) #\(thread.subjectNumber!)"
                                : "\(thread.repoOwner) / \(thread.repoName)"
                        )
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)

                        Spacer()

                        if saved {
                            Image(systemName: "bookmark.fill")
                                .font(.caption2)
                                .foregroundStyle(PrimerPalette.fgAttention)
                        }

                        if resolvingThreadID == thread.id {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text(RelativeTimeFormatter.compactString(from: thread.updatedAt))
                                .font(.system(size: 14))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }

                    Text(thread.subjectTitle)
                        .font(.system(size: 16, weight: thread.isUnread ? .semibold : .medium))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .multilineTextAlignment(.leading)

                    // 3rd-line circular actor avatar + summary (`"The run for main has failed."` / comment preview)
                    HStack(spacing: 7) {
                        AsyncImage(url: avatarURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(PrimerPalette.canvasCard)
                            }
                        }
                        .frame(width: 18, height: 18)
                        .clipShape(.circle)

                        Text(thread.effectiveSummaryLine)
                            .font(.system(size: 14.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .lineLimit(1)
                    }
                    .padding(.top, 1)
                }
            }
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func statusLeadingBadge(for thread: GitHubNotificationThread) -> some View {
        let effectiveState: GitHubNotificationThread.SubjectVisualState = {
            if thread.subjectType == "CheckSuite" && thread.visualState == .open {
                return GitHubNotificationThread.inferCheckSuiteState(from: thread.subjectTitle)
            }
            return thread.visualState
        }()

        switch effectiveState {
        case .ciFailed:
            ZStack {
                Circle()
                    .fill(Color(red: 0.945, green: 0.325, blue: 0.298))
                    .frame(width: 20, height: 20)
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundStyle(PrimerPalette.canvasPrimary)
            }
        case .ciSucceeded:
            ZStack {
                Circle()
                    .fill(PrimerPalette.fgOpen)
                    .frame(width: 20, height: 20)
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundStyle(PrimerPalette.canvasPrimary)
            }
        case .ciCancelled:
            ZStack {
                Circle()
                    .fill(PrimerPalette.fgMuted)
                    .frame(width: 20, height: 20)
                Image(systemName: "slash.circle")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PrimerPalette.canvasPrimary)
            }
        default:
            let spec = thread.nativeIconSpec
            OcticonView(name: spec.octicon, size: 19)
                .foregroundStyle(spec.color)
        }
    }

    // MARK: - Actions

    private func loadInbox() async {
        isLoading = true
        let fetched = (try? await GitHubAPIClient.shared.fetchNotifications(
            all: true,
            participating: reasonFilter == .participating
        )) ?? []
        threads = fetched
        await sessionStore.refreshUnreadBadge()
        isLoading = false
    }

    private func performBatchReadToggle() async {
        let targetUnread = selectedThreadsAreAllRead
        let ids = selectedThreadIDs
        for id in ids {
            if let idx = threads.firstIndex(where: { $0.id == id }) {
                threads[idx].isUnread = targetUnread
            }
            if !targetUnread {
                try? await GitHubAPIClient.shared.markNotificationThreadRead(threadID: id)
            }
        }
        HapticFeedback.success()
        withAnimation(FluidMotion.snappy) {
            selectedThreadIDs.removeAll()
            isSelecting = false
        }
        await sessionStore.refreshUnreadBadge()
    }

    private func performBatchDone() async {
        let markDone = (mailbox != .done)
        let ids = selectedThreadIDs
        for id in ids {
            sessionStore.markNotificationDone(id, done: markDone)
            if markDone {
                if let idx = threads.firstIndex(where: { $0.id == id }) {
                    threads[idx].isUnread = false
                }
                try? await GitHubAPIClient.shared.markNotificationThreadDone(threadID: id)
            }
        }
        HapticFeedback.success()
        withAnimation(FluidMotion.snappy) {
            selectedThreadIDs.removeAll()
            isSelecting = false
        }
        await sessionStore.refreshUnreadBadge()
    }

    private func openThread(_ t: GitHubNotificationThread) {
        if t.isUnread {
            if let idx = threads.firstIndex(where: { $0.id == t.id }) {
                threads[idx].isUnread = false
            }
            Task {
                try? await GitHubAPIClient.shared.markNotificationThreadRead(threadID: t.id)
                await sessionStore.refreshUnreadBadge()
            }
        }

        switch t.subjectType {
        case "PullRequest":
            if let num = t.subjectNumber {
                navigationPath.append(ZitRoute.pullRequestDetail(owner: t.repoOwner, repo: t.repoName, number: num))
            } else {
                navigationPath.append(ZitRoute.pullRequests(login: sessionStore.activeLogin, repoScope: t.repoFullName))
            }
        case "Issue":
            if let num = t.subjectNumber {
                navigationPath.append(ZitRoute.issueDetail(owner: t.repoOwner, repo: t.repoName, number: num))
            } else {
                navigationPath.append(ZitRoute.issues(login: sessionStore.activeLogin, repoScope: t.repoFullName))
            }
        case "CheckSuite":
            guard resolvingThreadID == nil else { return }
            resolvingThreadID = t.id
            Task {
                let matchedRun = await GitHubAPIClient.shared.resolveWorkflowRunForNotification(thread: t)
                resolvingThreadID = nil
                if let matchedRun {
                    navigationPath.append(ZitRoute.workflowRunDetail(owner: t.repoOwner, name: t.repoName, run: matchedRun))
                } else {
                    navigationPath.append(ZitRoute.repoActions(owner: t.repoOwner, name: t.repoName))
                }
            }
        case "Release":
            navigationPath.append(ZitRoute.repoReleases(owner: t.repoOwner, name: t.repoName))
        case "Discussion":
            navigationPath.append(ZitRoute.discussions(login: sessionStore.activeLogin, repoScope: t.repoFullName))
        default:
            navigationPath.append(ZitRoute.repositoryDetail(owner: t.repoOwner, name: t.repoName))
        }
    }
}

/// 100% IPA-identical `Filter by Repository` sheet matching `photo_3_2026-12-01_01-37-59.jpg`:
/// Circular `✕` on left, `Filter by Repository` title, circular `✓` on right,
/// circular owner avatar + `owner` muted above bold `RepoName` + notification count on right!
struct InboxFilterByRepositorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let repositories: [(fullName: String, owner: String, repo: String, avatarURL: URL?, count: Int)]
    @Binding var selectedRepositories: Set<String>

    @State private var draftSelection: Set<String> = []
    @State private var searchQuery: String = ""

    private var visibleItems: [(fullName: String, owner: String, repo: String, avatarURL: URL?, count: Int)] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return repositories }
        return repositories.filter { $0.fullName.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.fullName) { idx, item in
                        let isSelected = draftSelection.contains(item.fullName)
                        Button {
                            HapticFeedback.selection()
                            if isSelected {
                                draftSelection.remove(item.fullName)
                            } else {
                                draftSelection.insert(item.fullName)
                            }
                        } label: {
                            HStack(spacing: 14) {
                                AsyncImage(url: item.avatarURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Circle().fill(PrimerPalette.canvasCard)
                                    }
                                }
                                .frame(width: 38, height: 38)
                                .clipShape(.circle)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.owner)
                                        .font(.system(size: 14))
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(item.repo)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                }

                                Spacer()

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(PrimerPalette.fgAccent)
                                }

                                Text("\(item.count)")
                                    .font(.system(size: 16))
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)

                        if idx + 1 < visibleItems.count {
                            Divider()
                                .background(PrimerPalette.hairline)
                                .padding(.leading, 68)
                        }
                    }
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .safeAreaInset(edge: .bottom) {
                if repositories.count > 12 {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        TextField("Filter repositories", text: $searchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(PrimerPalette.fgDefault)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(PrimerPalette.fgMuted)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
                }
            }
            .navigationTitle("Filter by Repository")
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
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        selectedRepositories = draftSelection
                        HapticFeedback.commit()
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .accessibilityLabel("Apply Repository Filter")
                }
            }
            .onAppear {
                draftSelection = selectedRepositories
            }
        }
    }
}
