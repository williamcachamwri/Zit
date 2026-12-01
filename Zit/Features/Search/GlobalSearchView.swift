import SwiftUI
import UIKit

enum GitHubSearchScopeKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case code
    case repositories
    case issues
    case pullRequests
    case people
    case organizations

    var id: String { rawValue }

    var octicon: String {
        switch self {
        case .code: "code"
        case .repositories: "repo"
        case .issues: "issue-opened"
        case .pullRequests: "git-pull-request"
        case .people: "person"
        case .organizations: "organization"
        }
    }

    var rowPrefixTitle: String {
        switch self {
        case .code: "Code with"
        case .repositories: "Repositories with"
        case .issues: "Issues with"
        case .pullRequests: "Pull Requests with"
        case .people: "People with"
        case .organizations: "Organizations with"
        }
    }

    var navigationTitle: String {
        switch self {
        case .code: "Code"
        case .repositories: "Repositories"
        case .issues: "Issues"
        case .pullRequests: "Pull Requests"
        case .people: "People"
        case .organizations: "Organizations"
        }
    }
}

/// Syntax-highlights GitHub search qualifiers (`org:`, `user:`, `repo:`, `path:`, `symbol:`, `language:`, `is:`)
/// matching `media_1796148720476_386ae8b1.jpg` (`org:` purple `#A371F7`, `user:repo:path:symbol:language:` accent blue `#58A6FF`).
enum SearchQuerySyntaxHighlighter {
    static let purpleQualifierKeys: Set<String> = ["org", "is", "type"]
    static let blueQualifierKeys: Set<String> = ["user", "repo", "path", "symbol", "language", "lang", "author", "assignee", "label", "milestone", "head", "base"]

    static func highlight(_ text: String, font: UIFont = .systemFont(ofSize: 16, weight: .regular)) -> NSAttributedString {
        let defaultColor = UIColor(red: 0.941, green: 0.965, blue: 0.988, alpha: 1.0)
        let purpleColor = UIColor(red: 0.639, green: 0.443, blue: 0.969, alpha: 1.0) // #A371F7
        let blueColor = UIColor(red: 0.345, green: 0.651, blue: 1.0, alpha: 1.0)     // #58A6FF

        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: defaultColor,
            ]
        )
        guard !text.isEmpty else { return attributed }

        let nsText = text as NSString
        let pattern = #"(?i)\b(org|is|type|user|repo|path|symbol|language|lang|author|assignee|label|milestone|head|base):([^\s:]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return attributed }

        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches {
            let keyRange = match.range(at: 1)
            let fullMatchRange = match.range(at: 0)
            let keyLower = nsText.substring(with: keyRange).lowercased()

            if purpleQualifierKeys.contains(keyLower) {
                // `org:` prefix in purple, value in blue if present
                let colonRange = NSRange(location: keyRange.location, length: keyRange.length + 1)
                attributed.addAttribute(.foregroundColor, value: purpleColor, range: colonRange)
                let valueRange = match.range(at: 2)
                if valueRange.location != NSNotFound && valueRange.length > 0 {
                    attributed.addAttribute(.foregroundColor, value: blueColor, range: valueRange)
                }
            } else if blueQualifierKeys.contains(keyLower) {
                attributed.addAttribute(.foregroundColor, value: blueColor, range: fullMatchRange)
            }
        }
        return attributed
    }
}

private struct SyntaxHighlightedSearchTextField: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var autoFocus: Bool
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField(frame: .zero)
        tf.delegate = context.coordinator
        tf.font = .systemFont(ofSize: 16, weight: .regular)
        tf.textColor = UIColor(red: 0.941, green: 0.965, blue: 0.988, alpha: 1.0)
        tf.tintColor = UIColor(red: 0.345, green: 0.651, blue: 1.0, alpha: 1.0)
        tf.autocapitalizationType = .none
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.returnKeyType = .search
        tf.backgroundColor = .clear
        tf.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: UIColor(red: 0.569, green: 0.596, blue: 0.631, alpha: 1.0),
                .font: UIFont.systemFont(ofSize: 16, weight: .regular),
            ]
        )
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        if !text.isEmpty {
            tf.attributedText = SearchQuerySyntaxHighlighter.highlight(text)
            if let startPos = tf.beginningOfDocument as UITextPosition? {
                tf.selectedTextRange = tf.textRange(from: startPos, to: startPos)
            }
        }
        if autoFocus {
            DispatchQueue.main.async {
                tf.becomeFirstResponder()
            }
        }
        return tf
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        // Never overwrite markedTextRange while Vietnamese Telex/VNI IME composition is active!
        guard uiView.markedTextRange == nil else { return }
        if uiView.text != text {
            uiView.attributedText = SearchQuerySyntaxHighlighter.highlight(text)
        } else {
            let savedSelection = uiView.selectedTextRange
            let highlighted = SearchQuerySyntaxHighlighter.highlight(text)
            if uiView.attributedText != highlighted {
                uiView.attributedText = highlighted
                uiView.selectedTextRange = savedSelection
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: SyntaxHighlightedSearchTextField

        init(parent: SyntaxHighlightedSearchTextField) {
            self.parent = parent
        }

        @objc func editingChanged(_ sender: UITextField) {
            let current = sender.text ?? ""
            if parent.text != current {
                parent.text = current
            }
            guard sender.markedTextRange == nil else { return }
            let savedSelection = sender.selectedTextRange
            sender.attributedText = SearchQuerySyntaxHighlighter.highlight(current)
            sender.selectedTextRange = savedSelection
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onSubmit()
            return true
        }
    }
}

/// 100% Official `GitHub.app` Global Search (`media_1796148720476_386ae8b1.jpg` & `photo_13_2026-11-30_22-33-50.jpg`):
/// - Syntax-highlighted query capsule + clear `(⊗)` + circular `( ✕ )` close button
/// - Instant 6 scoped action rows (`Code with`, `Repositories with`, `Issues with`, `Pull Requests with`, `People with`, `Organizations with`)
/// - Floating Liquid Glass qualifier bar `[ org | user | repo | path | symbol | language | is ]` docked above keyboard
/// - Live pushed scoped results across all 6 GitHub search endpoints!
struct GlobalSearchView: View {
    @Environment(\.dismiss) private var dismiss

    let initialQuery: String
    let onSelectRoute: (ZitRoute) -> Void

    @State private var query: String
    @State private var pushedRequest: ScopedSearchRequest?
    @State private var recentQueries: [String] = []

    private let recentQueriesDefaultsKey = "com.zit.github.recentSearches"
    private let qualifiers: [(label: String, token: String)] = [
        ("org", "org:"),
        ("user", "user:"),
        ("repo", "repo:"),
        ("path", "path:"),
        ("symbol", "symbol:"),
        ("language", "language:"),
        ("is", "is:"),
    ]

    struct ScopedSearchRequest: Hashable {
        let scope: GitHubSearchScopeKind
        let query: String
    }

    init(initialQuery: String = "", onSelectRoute: @escaping (ZitRoute) -> Void) {
        self.initialQuery = initialQuery
        self.onSelectRoute = onSelectRoute
        self._query = State(initialValue: initialQuery)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topSearchHeader
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .background(PrimerPalette.canvasElevated)

                Divider().background(PrimerPalette.hairline)

                if trimmedQuery.isEmpty {
                    emptyOrRecentState
                } else {
                    instantScopedActionRows
                }
            }
            .background(PrimerPalette.bgDefault)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                qualifierAccessoryBar
            }
            .navigationDestination(item: $pushedRequest) { req in
                ScopedSearchResultsView(
                    scope: req.scope,
                    query: req.query,
                    onSelectRoute: { route in
                        onSelectRoute(route)
                    }
                )
            }
            .onAppear {
                recentQueries = UserDefaults.standard.stringArray(forKey: recentQueriesDefaultsKey) ?? []
            }
        }
    }

    private var topSearchHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgDefault.opacity(0.85))

                SyntaxHighlightedSearchTextField(
                    text: $query,
                    placeholder: "Search GitHub",
                    autoFocus: true,
                    onSubmit: {
                        submitDefaultScope()
                    }
                )
                .frame(height: 24)

                if !query.isEmpty {
                    Button {
                        HapticFeedback.selection()
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(PrimerPalette.fgDefault.opacity(0.85))
                    }
                    .accessibilityLabel("Clear search query")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .glassEffect(.regular.interactive(), in: .capsule)

            LiquidGlassIconButton(systemImage: "xmark", accessibilityTitle: "Close Search", size: 44) {
                dismiss()
            }
        }
    }

    /// Exact 6 instant scoped rows (`media_1796148720476_386ae8b1.jpg`).
    private var instantScopedActionRows: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(GitHubSearchScopeKind.allCases.enumerated()), id: \.element.id) { idx, scope in
                    Button {
                        HapticFeedback.tap()
                        openScope(scope, for: trimmedQuery)
                    } label: {
                        HStack(spacing: 16) {
                            OcticonView(name: scope.octicon, size: 20)
                                .foregroundStyle(PrimerPalette.fgMuted)
                                .frame(width: 24, height: 24)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(scope.rowPrefixTitle)
                                    .font(.system(size: 16, weight: .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)

                                Text("\"\(query)\"")
                                    .font(.system(size: 15, weight: .regular))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(PrimerPalette.canvasElevated)
                        .contentShape(.rect)
                    }
                    .buttonStyle(TactilePressStyle(pressedScale: 0.995))

                    if idx + 1 < GitHubSearchScopeKind.allCases.count {
                        Divider()
                            .background(PrimerPalette.hairline)
                            .padding(.leading, 56)
                            .background(PrimerPalette.canvasElevated)
                    }
                }

                Divider().background(PrimerPalette.hairline)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var emptyOrRecentState: some View {
        Group {
            if recentQueries.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Text("Find your stuff.")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text("Search all of GitHub for People, Repositories,\nOrganizations, Issues, and Pull Requests.")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                    Spacer()
                }
                .padding(.horizontal, 28)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("Recent Searches")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                            Spacer()
                            Button("Clear") {
                                HapticFeedback.selection()
                                recentQueries.removeAll()
                                UserDefaults.standard.removeObject(forKey: recentQueriesDefaultsKey)
                            }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgAccent)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 18)
                        .padding(.bottom, 10)

                        Divider().background(PrimerPalette.hairline)

                        ForEach(Array(recentQueries.enumerated()), id: \.element) { idx, item in
                            Button {
                                HapticFeedback.selection()
                                query = item
                            } label: {
                                HStack(spacing: 12) {
                                    OcticonView(name: "clock", size: 16)
                                        .foregroundStyle(PrimerPalette.fgMuted)
                                    Text(item)
                                        .font(.system(size: 16))
                                        .foregroundStyle(PrimerPalette.fgDefault)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "arrow.up.left")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(PrimerPalette.fgSubtle)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .background(PrimerPalette.canvasElevated)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            if idx + 1 < recentQueries.count {
                                Divider()
                                    .background(PrimerPalette.hairline)
                                    .padding(.leading, 44)
                                    .background(PrimerPalette.canvasElevated)
                            }
                        }

                        Divider().background(PrimerPalette.hairline)
                    }
                }
            }
        }
    }

    private var qualifierAccessoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(qualifiers.enumerated()), id: \.element.label) { idx, item in
                    Button {
                        HapticFeedback.selection()
                        if !query.isEmpty && !query.hasSuffix(" ") && !query.hasSuffix(":") {
                            query += " "
                        }
                        query += item.token
                    } label: {
                        Text(item.label)
                            .font(ZitTypography.mono(14.5, weight: .medium))
                            .foregroundStyle(PrimerPalette.fgDefault)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                    }
                    if idx + 1 < qualifiers.count {
                        Rectangle()
                            .fill(PrimerPalette.hairline)
                            .frame(width: 1, height: 18)
                    }
                }
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func submitDefaultScope() {
        let q = trimmedQuery
        guard !q.isEmpty else { return }
        let lower = q.lowercased()
        if lower.contains("path:") || lower.contains("symbol:") {
            openScope(.code, for: q)
        } else if lower.contains("is:pr") {
            openScope(.pullRequests, for: q)
        } else if lower.contains("is:issue") {
            openScope(.issues, for: q)
        } else {
            openScope(.repositories, for: q)
        }
    }

    private func openScope(_ scope: GitHubSearchScopeKind, for rawQuery: String) {
        let clean = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        recentQueries.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        recentQueries.insert(clean, at: 0)
        if recentQueries.count > 12 {
            recentQueries = Array(recentQueries.prefix(12))
        }
        UserDefaults.standard.set(recentQueries, forKey: recentQueriesDefaultsKey)
        pushedRequest = ScopedSearchRequest(scope: scope, query: clean)
    }
}

// MARK: - Live Pushed Scoped Search Results (`Code`, `Repositories`, `Issues`, `Pull Requests`, `People`, `Organizations`)

struct ScopedSearchResultsView: View {
    @Environment(\.dismiss) private var dismiss

    let scope: GitHubSearchScopeKind
    let query: String
    let onSelectRoute: (ZitRoute) -> Void

    @State private var codeResults: [GitHubCodeSearchResultItem] = []
    @State private var repoResults: [GitHubRepository] = []
    @State private var issueResults: [GitHubIssueSummary] = []
    @State private var prResults: [GitHubPullRequestSummary] = []
    @State private var peopleResults: [GitHubUserSummary] = []
    @State private var orgResults: [GitHubOrganizationSummary] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    private var isEmptyResults: Bool {
        switch scope {
        case .code: codeResults.isEmpty
        case .repositories: repoResults.isEmpty
        case .issues: issueResults.isEmpty
        case .pullRequests: prResults.isEmpty
        case .people: peopleResults.isEmpty
        case .organizations: orgResults.isEmpty
        }
    }

    var body: some View {
        ScrollView {
            if isLoading {
                ProgressView()
                    .padding(.top, 100)
                    .frame(maxWidth: .infinity)
            } else if isEmptyResults {
                VStack(spacing: 10) {
                    Text(scope == .code ? "Your search didn't match any code" : "Nothing found")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Text(errorMessage ?? "Try searching for something else.")
                        .font(.system(size: 15))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .padding(.top, 110)
            } else {
                LazyVStack(spacing: 0) {
                    Divider().background(PrimerPalette.hairline)

                    switch scope {
                    case .code:
                        ForEach(Array(codeResults.enumerated()), id: \.element.id) { idx, item in
                            codeResultRow(item)
                            if idx + 1 < codeResults.count {
                                Rectangle()
                                    .fill(PrimerPalette.bgDefault)
                                    .frame(height: 10)
                                    .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
                                    .overlay(alignment: .bottom) { Divider().background(PrimerPalette.hairline) }
                            }
                        }
                    case .repositories:
                        ForEach(Array(repoResults.enumerated()), id: \.element.id) { idx, repo in
                            repoResultRow(repo)
                            if idx + 1 < repoResults.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 16).background(PrimerPalette.canvasElevated)
                            }
                        }
                    case .issues:
                        ForEach(Array(issueResults.enumerated()), id: \.element.id) { idx, issue in
                            issueResultRow(issue)
                            if idx + 1 < issueResults.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 48).background(PrimerPalette.canvasElevated)
                            }
                        }
                    case .pullRequests:
                        ForEach(Array(prResults.enumerated()), id: \.element.id) { idx, pr in
                            prResultRow(pr)
                            if idx + 1 < prResults.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 48).background(PrimerPalette.canvasElevated)
                            }
                        }
                    case .people:
                        ForEach(Array(peopleResults.enumerated()), id: \.element.id) { idx, user in
                            userResultRow(login: user.login, avatarURL: user.avatarURL)
                            if idx + 1 < peopleResults.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 64).background(PrimerPalette.canvasElevated)
                            }
                        }
                    case .organizations:
                        ForEach(Array(orgResults.enumerated()), id: \.element.id) { idx, org in
                            userResultRow(login: org.login, avatarURL: org.avatarURL, isOrg: true)
                            if idx + 1 < orgResults.count {
                                Divider().background(PrimerPalette.hairline).padding(.leading, 64).background(PrimerPalette.canvasElevated)
                            }
                        }
                    }

                    Divider().background(PrimerPalette.hairline)
                }
                .padding(.bottom, 80)
            }
        }
        .background(PrimerPalette.bgDefault)
        .navigationTitle(scope.navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NativeToolbarBackButton { dismiss() }
            }
        }
        .task(id: "\(scope.rawValue):\(query)") {
            await executeScopedSearch()
        }
    }

    private func codeResultRow(_ item: GitHubCodeSearchResultItem) -> some View {
        Button {
            HapticFeedback.tap()
            onSelectRoute(.repoCodeFile(owner: item.repoOwner, name: item.repoName, branch: item.branch, path: item.path))
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    AsyncImage(url: item.repoAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 20, height: 20)
                    .clipShape(.circle)

                    Text(item.repoFullName)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    ProgrammingLanguageIconView(languageOrPath: item.path, size: 18)
                    Text(item.path)
                        .font(ZitTypography.mono(13.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .lineLimit(1)
                }

                if let snippet = item.fragments.first {
                    let lang = ProgrammingLanguageDescriptor.resolve(languageOrPath: item.path).id
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(snippet.components(separatedBy: "\n").prefix(6).enumerated()), id: \.offset) { _, line in
                            Text(AttributedString(SyntaxHighlighter.highlightUIKitLine(line, language: lang)))
                                .font(ZitTypography.mono(12))
                                .lineLimit(1)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PrimerPalette.bgDefault, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.7))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PrimerPalette.canvasElevated)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func repoResultRow(_ repo: GitHubRepository) -> some View {
        Button {
            HapticFeedback.tap()
            onSelectRoute(.repositoryDetail(owner: repo.ownerLogin, name: repo.name))
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    AsyncImage(url: repo.ownerAvatarURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(PrimerPalette.canvasCard)
                        }
                    }
                    .frame(width: 20, height: 20)
                    .clipShape(.circle)

                    Text(repo.ownerLogin)
                        .font(.system(size: 14))
                        .foregroundStyle(PrimerPalette.fgMuted)
                }

                Text(repo.name)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)

                if let desc = repo.description, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 14.5))
                        .foregroundStyle(PrimerPalette.fgMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 14) {
                    HStack(spacing: 4) {
                        OcticonView(name: "star-fill", size: 13)
                            .foregroundStyle(Color(red: 0.94, green: 0.75, blue: 0.20))
                        Text("\(repo.stargazerCount.formatted())")
                            .font(.system(size: 13.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }

                    if let lang = repo.primaryLanguage, !lang.isEmpty {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(hex: repo.primaryLanguageHex ?? ProgrammingLanguageDescriptor.resolve(languageOrPath: lang).colorHex) ?? PrimerPalette.fgAccent)
                                .frame(width: 10, height: 10)
                            Text(lang)
                                .font(.system(size: 13.5))
                                .foregroundStyle(PrimerPalette.fgMuted)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PrimerPalette.canvasElevated)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func issueResultRow(_ issue: GitHubIssueSummary) -> some View {
        let isOpen = issue.state.uppercased() == "OPEN"
        return Button {
            HapticFeedback.tap()
            onSelectRoute(.issueDetail(owner: issue.repoOwner, repo: issue.repoName, number: issue.number))
        } label: {
            HStack(alignment: .top, spacing: 12) {
                OcticonView(
                    name: isOpen ? "issue-opened" : "issue-closed",
                    size: 18
                )
                .foregroundStyle(isOpen ? PrimerPalette.fgOpen : PrimerPalette.fgDone)
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: "\(issue.repoOwner)/\(issue.repoName) #\(issue.number)")
                            .font(.system(size: 13.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Spacer()
                        if let updated = issue.updatedAt {
                            Text(RelativeTimeFormatter.compactString(from: updated))
                                .font(.system(size: 13))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                    }
                    Text(issue.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PrimerPalette.canvasElevated)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func prResultRow(_ pr: GitHubPullRequestSummary) -> some View {
        let upper = pr.state.uppercased()
        let isMerged = pr.mergedAt != nil || upper == "MERGED"
        let isClosed = !isMerged && upper == "CLOSED"
        return Button {
            HapticFeedback.tap()
            onSelectRoute(.pullRequestDetail(owner: pr.repoOwner, repo: pr.repoName, number: pr.number))
        } label: {
            HStack(alignment: .top, spacing: 12) {
                OcticonView(
                    name: isMerged ? "git-merge" : (isClosed ? "git-pull-request-closed" : "git-pull-request"),
                    size: 18
                )
                .foregroundStyle(
                    isMerged ? PrimerPalette.fgDone : (isClosed ? PrimerPalette.fgDanger : PrimerPalette.fgOpen)
                )
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: "\(pr.repoOwner)/\(pr.repoName) #\(pr.number)")
                            .font(.system(size: 13.5))
                            .foregroundStyle(PrimerPalette.fgMuted)
                        Spacer()
                        if let updated = pr.updatedAt {
                            Text(RelativeTimeFormatter.compactString(from: updated))
                                .font(.system(size: 13))
                                .foregroundStyle(PrimerPalette.fgSubtle)
                        }
                    }
                    Text(pr.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PrimerPalette.canvasElevated)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func userResultRow(login: String, avatarURL: URL?, isOrg: Bool = false) -> some View {
        Button {
            HapticFeedback.tap()
            onSelectRoute(.profile(login: login))
        } label: {
            HStack(spacing: 12) {
                AsyncImage(url: avatarURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Circle().fill(PrimerPalette.canvasCard)
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(isOrg ? AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) : AnyShape(Circle()))

                Text(login)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgDefault)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(PrimerPalette.canvasElevated)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func executeScopedSearch() async {
        isLoading = true
        errorMessage = nil
        do {
            switch scope {
            case .code:
                codeResults = try await GitHubAPIClient.shared.searchCode(query: query)
            case .repositories:
                repoResults = try await GitHubAPIClient.shared.searchRepositoriesScoped(query: query)
            case .issues:
                let effective = query.lowercased().contains("is:issue") ? query : "\(query) is:issue"
                issueResults = try await GitHubAPIClient.shared.searchIssues(query: effective, perPage: 25)
            case .pullRequests:
                let effective = query.lowercased().contains("is:pr") ? query : "\(query) is:pr"
                prResults = try await GitHubAPIClient.shared.searchPullRequests(query: effective, perPage: 25)
            case .people:
                peopleResults = try await GitHubAPIClient.shared.searchPeopleScoped(query: query)
            case .organizations:
                orgResults = try await GitHubAPIClient.shared.searchOrganizationsScoped(query: query)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
