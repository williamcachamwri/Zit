import SwiftUI
import UIKit

/// Coordinates cursor-accurate Markdown formatting, smart list continuation, and `@` / `#` autocomplete
/// on the underlying `UITextView`, matching `github.ipa`'s `EditIssueCommentViewController` + `MarkdownTextBarView`.
@MainActor
@Observable
final class MarkdownEditorBridge {
    weak var textView: UITextView?
    var activeTrigger: AutocompleteTrigger?

    enum AutocompleteTrigger: Equatable {
        case mention(query: String, tokenLocation: Int, tokenLength: Int)
        case reference(query: String, tokenLocation: Int, tokenLength: Int)
    }

    func focus() {
        textView?.becomeFirstResponder()
    }

    func dismissKeyboard() {
        textView?.resignFirstResponder()
    }

    func wrapSelection(prefix: String, suffix: String, placeholder: String, textBinding: Binding<String>) {
        guard let tv = textView else {
            let addition = "\(prefix)\(placeholder)\(suffix)"
            textBinding.wrappedValue += addition
            return
        }
        let nsText = tv.text as NSString
        let range = tv.selectedRange
        if range.length > 0, range.location + range.length <= nsText.length {
            let selected = nsText.substring(with: range)
            let replacement = "\(prefix)\(selected)\(suffix)"
            replace(range: range, with: replacement, cursorOffset: prefix.utf16.count + selected.utf16.count, selectionLength: 0, in: tv, textBinding: textBinding)
        } else {
            let replacement = "\(prefix)\(placeholder)\(suffix)"
            replace(range: range, with: replacement, cursorOffset: prefix.utf16.count, selectionLength: placeholder.utf16.count, in: tv, textBinding: textBinding)
        }
    }

    func toggleLinePrefix(_ prefix: String, textBinding: Binding<String>) {
        guard let tv = textView else {
            let sep = textBinding.wrappedValue.isEmpty || textBinding.wrappedValue.hasSuffix("\n") ? "" : "\n"
            textBinding.wrappedValue += "\(sep)\(prefix)"
            return
        }
        let nsText = tv.text as NSString
        let safeLoc = min(tv.selectedRange.location, nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: safeLoc, length: 0))
        let currentLine = nsText.substring(with: lineRange)

        if currentLine.hasPrefix(prefix) {
            let stripped = String(currentLine.dropFirst(prefix.count))
            let nextCursor = max(lineRange.location, safeLoc - prefix.utf16.count)
            replace(range: lineRange, with: stripped, absoluteCursor: nextCursor, selectionLength: 0, in: tv, textBinding: textBinding)
        } else {
            let updated = prefix + currentLine
            let nextCursor = safeLoc + prefix.utf16.count
            replace(range: lineRange, with: updated, absoluteCursor: nextCursor, selectionLength: 0, in: tv, textBinding: textBinding)
        }
    }

    func cycleHeading(textBinding: Binding<String>) {
        guard let tv = textView else {
            let sep = textBinding.wrappedValue.isEmpty || textBinding.wrappedValue.hasSuffix("\n") ? "" : "\n"
            textBinding.wrappedValue += "\(sep)### "
            return
        }
        let nsText = tv.text as NSString
        let safeLoc = min(tv.selectedRange.location, nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: safeLoc, length: 0))
        let line = nsText.substring(with: lineRange)

        let nextLine: String
        let delta: Int
        if line.hasPrefix("### ") {
            nextLine = "## " + line.dropFirst(4)
            delta = -1
        } else if line.hasPrefix("## ") {
            nextLine = "# " + line.dropFirst(3)
            delta = -1
        } else if line.hasPrefix("# ") {
            nextLine = String(line.dropFirst(2))
            delta = -2
        } else {
            nextLine = "### " + line
            delta = 4
        }
        let nextCursor = max(lineRange.location, safeLoc + delta)
        replace(range: lineRange, with: nextLine, absoluteCursor: nextCursor, selectionLength: 0, in: tv, textBinding: textBinding)
    }

    func insertCode(textBinding: Binding<String>) {
        guard let tv = textView else {
            textBinding.wrappedValue += "`code`"
            return
        }
        let nsText = tv.text as NSString
        let range = tv.selectedRange
        if range.length > 0, range.location + range.length <= nsText.length {
            let selected = nsText.substring(with: range)
            if selected.contains("\n") {
                wrapSelection(prefix: "```\n", suffix: "\n```", placeholder: "code", textBinding: textBinding)
                return
            }
        }
        wrapSelection(prefix: "`", suffix: "`", placeholder: "code", textBinding: textBinding)
    }

    func insertSuggestionBlock(textBinding: Binding<String>) {
        wrapSelection(prefix: "```suggestion\n", suffix: "\n```", placeholder: "", textBinding: textBinding)
    }

    func insertLink(textBinding: Binding<String>) {
        let clipboardURL: String? = {
            if let url = UIPasteboard.general.url {
                return url.absoluteString
            }
            if let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               str.hasPrefix("https://") || str.hasPrefix("http://") {
                return str
            }
            return nil
        }()

        guard let tv = textView else {
            textBinding.wrappedValue += "[\("title")](\(clipboardURL ?? "url"))"
            return
        }
        let nsText = tv.text as NSString
        let range = tv.selectedRange
        let urlTarget = clipboardURL ?? "url"

        if range.length > 0, range.location + range.length <= nsText.length {
            let selected = nsText.substring(with: range)
            let replacement = "[\(selected)](\(urlTarget))"
            if clipboardURL != nil {
                replace(range: range, with: replacement, cursorOffset: replacement.utf16.count, selectionLength: 0, in: tv, textBinding: textBinding)
            } else {
                let urlStart = 1 + selected.utf16.count + 2
                replace(range: range, with: replacement, cursorOffset: urlStart, selectionLength: urlTarget.utf16.count, in: tv, textBinding: textBinding)
            }
        } else {
            let label = "link"
            let replacement = "[\(label)](\(urlTarget))"
            replace(range: range, with: replacement, cursorOffset: 1, selectionLength: label.utf16.count, in: tv, textBinding: textBinding)
        }
    }

    func insertTriggerSymbol(_ symbol: String, textBinding: Binding<String>) {
        guard let tv = textView else {
            let needsSpace = !textBinding.wrappedValue.isEmpty && !textBinding.wrappedValue.hasSuffix(" ") && !textBinding.wrappedValue.hasSuffix("\n")
            textBinding.wrappedValue += (needsSpace ? " " : "") + symbol
            return
        }
        let nsText = tv.text as NSString
        let range = tv.selectedRange
        var prefix = ""
        if range.location > 0 && range.location <= nsText.length {
            let prevChar = nsText.substring(with: NSRange(location: range.location - 1, length: 1))
            if prevChar != " " && prevChar != "\n" && prevChar != "\t" {
                prefix = " "
            }
        }
        let ins = prefix + symbol
        replace(range: range, with: ins, cursorOffset: ins.utf16.count, selectionLength: 0, in: tv, textBinding: textBinding)
        evaluateAutocomplete(in: tv)
    }

    func indentLine(outdent: Bool, textBinding: Binding<String>) {
        guard let tv = textView else { return }
        let nsText = tv.text as NSString
        let safeLoc = min(tv.selectedRange.location, nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: safeLoc, length: 0))
        let line = nsText.substring(with: lineRange)
        if outdent {
            if line.hasPrefix("  ") {
                let updated = String(line.dropFirst(2))
                replace(range: lineRange, with: updated, absoluteCursor: max(lineRange.location, safeLoc - 2), selectionLength: 0, in: tv, textBinding: textBinding)
            } else if line.hasPrefix("\t") {
                let updated = String(line.dropFirst(1))
                replace(range: lineRange, with: updated, absoluteCursor: max(lineRange.location, safeLoc - 1), selectionLength: 0, in: tv, textBinding: textBinding)
            }
        } else {
            let updated = "  " + line
            replace(range: lineRange, with: updated, absoluteCursor: safeLoc + 2, selectionLength: 0, in: tv, textBinding: textBinding)
        }
    }

    func applyAutocompleteReplacement(_ replacementToken: String, textBinding: Binding<String>) {
        guard let tv = textView, let trigger = activeTrigger else { return }
        let nsText = tv.text as NSString
        let loc: Int
        let len: Int
        switch trigger {
        case .mention(_, let l, let n), .reference(_, let l, let n):
            loc = l
            len = n
        }
        guard loc >= 0, loc + len <= nsText.length else { return }
        let fullReplacement = replacementToken + " "
        replace(
            range: NSRange(location: loc, length: len),
            with: fullReplacement,
            cursorOffset: fullReplacement.utf16.count,
            selectionLength: 0,
            in: tv,
            textBinding: textBinding
        )
        activeTrigger = nil
    }

    func evaluateAutocomplete(in tv: UITextView) {
        let nsText = tv.text as NSString
        let cursor = tv.selectedRange.location
        guard tv.selectedRange.length == 0, cursor > 0, cursor <= nsText.length else {
            activeTrigger = nil
            return
        }

        // Scan backwards up to 36 UTF-16 units until whitespace/newline
        var start = cursor
        let minScan = max(0, cursor - 36)
        while start > minScan {
            let ch = nsText.character(at: start - 1)
            if ch == 32 || ch == 10 || ch == 13 || ch == 9 { // space, \n, \r, \t
                break
            }
            start -= 1
        }

        let tokenLen = cursor - start
        guard tokenLen >= 1 else {
            activeTrigger = nil
            return
        }
        // Must be at start of text or preceded by whitespace/paren/quote
        if start > 0 {
            let prev = nsText.character(at: start - 1)
            let validBoundary = (prev == 32 || prev == 10 || prev == 13 || prev == 9 || prev == 40 || prev == 91)
            if !validBoundary {
                activeTrigger = nil
                return
            }
        }

        let token = nsText.substring(with: NSRange(location: start, length: tokenLen))
        if token.hasPrefix("@") {
            let query = String(token.dropFirst())
            if !query.contains("/") {
                activeTrigger = .mention(query: query, tokenLocation: start, tokenLength: tokenLen)
                return
            }
        } else if token.hasPrefix("#") && !token.hasPrefix("##") {
            let query = String(token.dropFirst())
            activeTrigger = .reference(query: query, tokenLocation: start, tokenLength: tokenLen)
            return
        }
        activeTrigger = nil
    }

    private func replace(
        range: NSRange,
        with replacement: String,
        cursorOffset: Int,
        selectionLength: Int,
        in tv: UITextView,
        textBinding: Binding<String>
    ) {
        replace(
            range: range,
            with: replacement,
            absoluteCursor: range.location + cursorOffset,
            selectionLength: selectionLength,
            in: tv,
            textBinding: textBinding
        )
    }

    private func replace(
        range: NSRange,
        with replacement: String,
        absoluteCursor: Int,
        selectionLength: Int,
        in tv: UITextView,
        textBinding: Binding<String>
    ) {
        let ns = tv.text as NSString
        guard range.location >= 0, range.location + range.length <= ns.length else { return }
        let updated = ns.replacingCharacters(in: range, with: replacement)
        tv.text = updated
        textBinding.wrappedValue = updated
        let safeCursor = min(max(0, absoluteCursor), (updated as NSString).length)
        let safeLen = min(selectionLength, max(0, (updated as NSString).length - safeCursor))
        tv.selectedRange = NSRange(location: safeCursor, length: safeLen)
        HapticFeedback.selection()
    }
}

/// Native UIKit `UITextView` wrapper with placeholder, smart Markdown list continuation on Return,
/// and live cursor tracking for `MarkdownEditorBridge`.
struct MarkdownEditorTextView: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let bridge: MarkdownEditorBridge
    var autoFocusOnAppear: Bool = true

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = .clear
        tv.font = UIFont.systemFont(ofSize: 16.5, weight: .regular)
        tv.textColor = UIColor(PrimerPalette.fgDefault)
        tv.tintColor = UIColor(PrimerPalette.fgAccent)
        tv.keyboardDismissMode = .interactive
        tv.alwaysBounceVertical = true
        tv.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 24, right: 12)
        tv.autocapitalizationType = .sentences
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.text = text

        let placeholderLabel = UILabel()
        placeholderLabel.tag = 9912
        placeholderLabel.text = placeholder
        placeholderLabel.font = UIFont.systemFont(ofSize: 16.5, weight: .regular)
        placeholderLabel.textColor = UIColor(PrimerPalette.fgSubtle)
        placeholderLabel.numberOfLines = 0
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.isHidden = !text.isEmpty
        tv.addSubview(placeholderLabel)

        NSLayoutConstraint.activate([
            placeholderLabel.topAnchor.constraint(equalTo: tv.topAnchor, constant: 14),
            placeholderLabel.leadingAnchor.constraint(equalTo: tv.leadingAnchor, constant: 17),
            placeholderLabel.widthAnchor.constraint(lessThanOrEqualTo: tv.widthAnchor, constant: -34),
        ])

        bridge.textView = tv
        if autoFocusOnAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if tv.window != nil {
                    tv.becomeFirstResponder()
                }
            }
        }
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.parent = self
        bridge.textView = uiView
        if uiView.text != text {
            uiView.text = text
        }
        if let lbl = uiView.viewWithTag(9912) as? UILabel {
            lbl.text = placeholder
            lbl.isHidden = !text.isEmpty
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MarkdownEditorTextView

        init(parent: MarkdownEditorTextView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            if let lbl = textView.viewWithTag(9912) as? UILabel {
                lbl.isHidden = !textView.text.isEmpty
            }
            parent.bridge.evaluateAutocomplete(in: textView)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            parent.bridge.evaluateAutocomplete(in: textView)
        }

        /// Smart Markdown list auto-continuation (`- `, `* `, `- [ ] `, `1. `) matching `github.ipa`!
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", range.length == 0 else { return true }
            let ns = textView.text as NSString
            guard range.location <= ns.length else { return true }
            let lineRange = ns.lineRange(for: NSRange(location: range.location, length: 0))
            let lineBeforeCursor = ns.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))

            // 1. Task list (`- [ ] ` or `- [x] `)
            let leadingSpaces = String(lineBeforeCursor.prefix { $0 == " " || $0 == "\t" })
            let trimmedLead = String(lineBeforeCursor.dropFirst(leadingSpaces.count))

            if trimmedLead.hasPrefix("- [ ] ") || trimmedLead.hasPrefix("- [x] ") || trimmedLead.hasPrefix("- [X] ") {
                let contentAfterPrefix = String(trimmedLead.dropFirst(6))
                if contentAfterPrefix.trimmingCharacters(in: .whitespaces).isEmpty {
                    // Empty task item -> exit list cleanly
                    let updated = ns.replacingCharacters(in: NSRange(location: lineRange.location, length: range.location - lineRange.location), with: "")
                    textView.text = updated
                    parent.text = updated
                    textView.selectedRange = NSRange(location: lineRange.location, length: 0)
                    return false
                } else {
                    let insertion = "\n\(leadingSpaces)- [ ] "
                    let updated = ns.replacingCharacters(in: range, with: insertion)
                    textView.text = updated
                    parent.text = updated
                    textView.selectedRange = NSRange(location: range.location + insertion.utf16.count, length: 0)
                    return false
                }
            }

            // 2. Unordered list (`- ` or `* `)
            for marker in ["- ", "* "] {
                if trimmedLead.hasPrefix(marker) {
                    let contentAfter = String(trimmedLead.dropFirst(marker.count))
                    if contentAfter.trimmingCharacters(in: .whitespaces).isEmpty {
                        let updated = ns.replacingCharacters(in: NSRange(location: lineRange.location, length: range.location - lineRange.location), with: "")
                        textView.text = updated
                        parent.text = updated
                        textView.selectedRange = NSRange(location: lineRange.location, length: 0)
                        return false
                    } else {
                        let insertion = "\n\(leadingSpaces)\(marker)"
                        let updated = ns.replacingCharacters(in: range, with: insertion)
                        textView.text = updated
                        parent.text = updated
                        textView.selectedRange = NSRange(location: range.location + insertion.utf16.count, length: 0)
                        return false
                    }
                }
            }

            // 3. Numbered list (`1. `, `2. `, ...)
            if let dotRange = trimmedLead.range(of: #"^(\d+)\.\s"#, options: .regularExpression) {
                let prefixStr = String(trimmedLead[dotRange])
                let numDigits = prefixStr.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                let currentNum = Int(numDigits) ?? 1
                let contentAfter = String(trimmedLead[dotRange.upperBound...])
                if contentAfter.trimmingCharacters(in: .whitespaces).isEmpty {
                    let updated = ns.replacingCharacters(in: NSRange(location: lineRange.location, length: range.location - lineRange.location), with: "")
                    textView.text = updated
                    parent.text = updated
                    textView.selectedRange = NSRange(location: lineRange.location, length: 0)
                    return false
                } else {
                    let insertion = "\n\(leadingSpaces)\(currentNum + 1). "
                    let updated = ns.replacingCharacters(in: range, with: insertion)
                    textView.text = updated
                    parent.text = updated
                    textView.selectedRange = NSRange(location: range.location + insertion.utf16.count, length: 0)
                    return false
                }
            }

            return true
        }
    }
}

/// 100% IPA-identical Comment & Reply Composer (`EditIssueCommentViewController` + `MarkdownTextBarView` + `MarkdownPreviewWebView`).
struct NativeCommentComposerSheet: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.dismiss) private var dismiss

    enum ComposerMode: Equatable {
        case newIssueOrPRComment(isPullRequest: Bool)
        case editIssueOrPRComment(commentDatabaseID: Int, isPullRequest: Bool)
        case discussionReply(discussionNodeID: String)
    }

    let owner: String
    let repo: String
    let number: Int
    var contextTitle: String? = nil
    var mode: ComposerMode = .newIssueOrPRComment(isPullRequest: false)
    var initialMarkdown: String = ""
    var autoFocus: Bool = true
    var onPostedTimelineItem: ((TimelineItem) -> Void)? = nil
    var onUpdatedMarkdown: ((String) -> Void)? = nil
    var onUpdatedComment: ((String, String?) -> Void)? = nil
    var onPostedDiscussionComment: ((GitHubDiscussionComment) -> Void)? = nil

    private enum EditorTab: String, CaseIterable {
        case write = "Write"
        case preview = "Preview"
    }

    @State private var selectedTab: EditorTab = .write
    @State private var bodyText: String = ""
    @State private var didSeedInitial: Bool = false
    @State private var showContextExpanded: Bool = false
    @State private var previewHTML: String = ""
    @State private var isLoadingPreview: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?
    @State private var showDiscardConfirmation: Bool = false
    @State private var bridge = MarkdownEditorBridge()

    // Live `@mention` & `#reference` autocomplete candidates
    @State private var mentionCandidates: [(login: String, avatarURL: URL?)] = []
    @State private var referenceCandidates: [(number: Int, title: String, isPR: Bool, isOpen: Bool)] = []

    private var isPullRequestContext: Bool {
        switch mode {
        case .newIssueOrPRComment(let isPR), .editIssueOrPRComment(_, let isPR):
            isPR
        case .discussionReply:
            false
        }
    }

    private var headerPrimaryTitle: String {
        switch mode {
        case .newIssueOrPRComment: "Add Comment"
        case .editIssueOrPRComment: "Edit Comment"
        case .discussionReply: "Write Comment"
        }
    }

    private var headerSecondarySubtitle: String {
        switch mode {
        case .newIssueOrPRComment(let isPR), .editIssueOrPRComment(_, let isPR):
            "\(isPR ? "Pull Request" : "Issue") #\(String(number)) · \(owner)/\(repo)"
        case .discussionReply:
            "Discussion #\(String(number)) · \(owner)/\(repo)"
        }
    }

    private var hasUnsavedChanges: Bool {
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let origTrimmed = initialMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != origTrimmed
    }

    private var canSubmit: Bool {
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return false }
        if case .editIssueOrPRComment = mode {
            return trimmed != initialMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return true
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let contextTitle, !contextTitle.isEmpty {
                    contextBanner(contextTitle)
                    Divider().background(PrimerPalette.hairline)
                }

                writePreviewTabStrip

                Divider().background(PrimerPalette.hairline)

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(PrimerPalette.fgDanger)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(PrimerPalette.fgDanger)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(PrimerPalette.bgDangerMuted)
                }

                if selectedTab == .write {
                    MarkdownEditorTextView(
                        text: $bodyText,
                        placeholder: sessionStore.activeLogin.isEmpty
                            ? "Leave a comment…"
                            : "Leave a comment as \(sessionStore.activeLogin)…",
                        bridge: bridge,
                        autoFocusOnAppear: autoFocus
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    previewSurface
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(PrimerPalette.canvasPrimary)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if selectedTab == .write {
                    VStack(spacing: 0) {
                        autocompleteStrip
                        markdownFormattingBar
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if hasUnsavedChanges {
                            showDiscardConfirmation = true
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                    }
                    .accessibilityLabel("Close Composer")
                }

                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(headerPrimaryTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PrimerPalette.fgDefault)
                        Text(headerSecondarySubtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(PrimerPalette.fgMuted)
                            .lineLimit(1)
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submitComment() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else if case .editIssueOrPRComment = mode {
                            Text("Save")
                                .font(.system(size: 15, weight: .semibold))
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(PrimerPalette.bgAccentEmphasis)
                    .disabled(!canSubmit)
                    .accessibilityLabel("Submit Comment")
                }
            }
            .confirmationDialog(
                "Are you sure you want to discard your comment?",
                isPresented: $showDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard Comment", role: .destructive) {
                    dismiss()
                }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                guard !didSeedInitial else { return }
                didSeedInitial = true
                bodyText = initialMarkdown
            }
            .task(id: bridge.activeTrigger) {
                await refreshAutocompleteSuggestions()
            }
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
    }

    private func contextBanner(_ title: String) -> some View {
        Button {
            HapticFeedback.selection()
            withAnimation(FluidMotion.snappy) {
                showContextExpanded.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                OcticonView(
                    name: isPullRequestContext ? "git-pull-request" : "issue-opened",
                    size: 15
                )
                .foregroundStyle(PrimerPalette.fgOpen)

                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .lineLimit(showContextExpanded ? 6 : 1)
                    .multilineTextAlignment(.leading)

                Spacer()

                Image(systemName: showContextExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(PrimerPalette.fgSubtle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(PrimerPalette.canvasElevated.opacity(0.65))
        }
        .buttonStyle(.plain)
    }

    private var writePreviewTabStrip: some View {
        HStack(spacing: 0) {
            ForEach(EditorTab.allCases, id: \.self) { tab in
                let isSelected = selectedTab == tab
                Button {
                    HapticFeedback.selection()
                    selectedTab = tab
                    if tab == .preview {
                        bridge.dismissKeyboard()
                        Task { await loadMarkdownPreview() }
                    } else {
                        bridge.focus()
                    }
                } label: {
                    VStack(spacing: 8) {
                        Text(tab.rawValue)
                            .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                            .padding(.top, 10)

                        Rectangle()
                            .fill(isSelected ? PrimerPalette.fgAccent : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .background(PrimerPalette.canvasPrimary)
    }

    @ViewBuilder
    private var previewSurface: some View {
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            VStack(spacing: 10) {
                OcticonView(name: "markdown", size: 28)
                    .foregroundStyle(PrimerPalette.fgSubtle)
                Text("Nothing to preview")
                    .font(.system(size: 15.5))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isLoadingPreview && previewHTML.isEmpty {
            ProgressView("Rendering Markdown…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                GitHubMarkdownView(
                    markdown: bodyText,
                    bodyHTML: previewHTML.isEmpty ? nil : previewHTML,
                    owner: owner,
                    repo: repo
                )
                .padding(16)
            }
        }
    }

    @ViewBuilder
    private var autocompleteStrip: some View {
        if let trigger = bridge.activeTrigger {
            switch trigger {
            case .mention:
                if !mentionCandidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(mentionCandidates, id: \.login) { user in
                                Button {
                                    bridge.applyAutocompleteReplacement("@\(user.login)", textBinding: $bodyText)
                                } label: {
                                    HStack(spacing: 7) {
                                        AsyncImage(url: user.avatarURL) { phase in
                                            if case .success(let img) = phase {
                                                img.resizable().scaledToFill()
                                            } else {
                                                Circle().fill(PrimerPalette.canvasCard)
                                            }
                                        }
                                        .frame(width: 20, height: 20)
                                        .clipShape(.circle)

                                        Text("@\(user.login)")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(PrimerPalette.fgDefault)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(PrimerPalette.canvasCard, in: .capsule)
                                    .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .background(PrimerPalette.canvasElevated)
                    .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
                }

            case .reference:
                if !referenceCandidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(referenceCandidates, id: \.number) { ref in
                                Button {
                                    bridge.applyAutocompleteReplacement("#\(ref.number)", textBinding: $bodyText)
                                } label: {
                                    HStack(spacing: 6) {
                                        OcticonView(
                                            name: ref.isPR ? "git-pull-request" : "issue-opened",
                                            size: 13
                                        )
                                        .foregroundStyle(ref.isOpen ? PrimerPalette.fgOpen : PrimerPalette.fgDone)

                                        Text(verbatim: "#\(ref.number)")
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundStyle(PrimerPalette.fgDefault)

                                        Text(ref.title)
                                            .font(.system(size: 13))
                                            .foregroundStyle(PrimerPalette.fgMuted)
                                            .lineLimit(1)
                                            .frame(maxWidth: 180, alignment: .leading)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(PrimerPalette.canvasCard, in: .capsule)
                                    .overlay(Capsule().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .background(PrimerPalette.canvasElevated)
                    .overlay(alignment: .top) { Divider().background(PrimerPalette.hairline) }
                }
            }
        }
    }

    /// Exact `MarkdownTextBarView` horizontal formatting bar docked above the keyboard:
    /// Heading, Bold, Italic, Strikethrough, Quote, Code, Link, Bullet list, Numbered list, Task list, `@`, `#`, `±` (PR), Indent/Outdent, Dismiss Keyboard.
    private var markdownFormattingBar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    toolbarButton(octicon: "heading", accessibility: "Heading") {
                        bridge.cycleHeading(textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "bold", accessibility: "Bold") {
                        bridge.wrapSelection(prefix: "**", suffix: "**", placeholder: "bold text", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "italic", accessibility: "Italic") {
                        bridge.wrapSelection(prefix: "_", suffix: "_", placeholder: "italic text", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "strikethrough", accessibility: "Strikethrough") {
                        bridge.wrapSelection(prefix: "~~", suffix: "~~", placeholder: "strikethrough", textBinding: $bodyText)
                    }

                    toolbarDivider

                    toolbarButton(octicon: "tasklist", accessibility: "Task list") {
                        bridge.toggleLinePrefix("- [ ] ", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "list-unordered", accessibility: "Unordered list") {
                        bridge.toggleLinePrefix("- ", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "list-ordered", accessibility: "Ordered list") {
                        bridge.toggleLinePrefix("1. ", textBinding: $bodyText)
                    }

                    toolbarDivider

                    toolbarButton(octicon: "mention", accessibility: "Mention user") {
                        bridge.insertTriggerSymbol("@", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "cross-reference", accessibility: "Reference issue or pull request") {
                        bridge.insertTriggerSymbol("#", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "quote", accessibility: "Quote") {
                        bridge.toggleLinePrefix("> ", textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "code", accessibility: "Code") {
                        bridge.insertCode(textBinding: $bodyText)
                    }
                    toolbarButton(octicon: "link", accessibility: "Insert link") {
                        bridge.insertLink(textBinding: $bodyText)
                    }

                    if isPullRequestContext {
                        toolbarButton(octicon: "file-diff", accessibility: "Insert code suggestion") {
                            bridge.insertSuggestionBlock(textBinding: $bodyText)
                        }
                    }

                    toolbarDivider

                    toolbarSystemButton(systemName: "increase.indent", accessibility: "Indent") {
                        bridge.indentLine(outdent: false, textBinding: $bodyText)
                    }
                    toolbarSystemButton(systemName: "decrease.indent", accessibility: "Outdent") {
                        bridge.indentLine(outdent: true, textBinding: $bodyText)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }

            Divider()
                .frame(height: 24)
                .background(PrimerPalette.hairline)

            Button {
                HapticFeedback.tap()
                bridge.dismissKeyboard()
            } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PrimerPalette.fgMuted)
                    .frame(width: 42, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss Keyboard")
        }
        .background(PrimerPalette.canvasElevated)
        .overlay(alignment: .top) {
            Divider().background(PrimerPalette.hairline)
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(PrimerPalette.hairline)
            .frame(width: 1, height: 20)
            .padding(.horizontal, 3)
    }

    private func toolbarButton(octicon: String, accessibility: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            OcticonView(name: octicon, size: 17)
                .foregroundStyle(PrimerPalette.fgDefault)
                .frame(width: 36, height: 34)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }

    private func toolbarSystemButton(systemName: String, accessibility: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(PrimerPalette.fgDefault)
                .frame(width: 36, height: 34)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }

    private func loadMarkdownPreview() async {
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            previewHTML = ""
            return
        }
        isLoadingPreview = true
        previewHTML = await GitHubAPIClient.shared.renderMarkdownPreviewHTML(
            markdown: bodyText,
            contextRepo: "\(owner)/\(repo)"
        ) ?? ""
        isLoadingPreview = false
    }

    private func refreshAutocompleteSuggestions() async {
        guard let trigger = bridge.activeTrigger else {
            mentionCandidates = []
            referenceCandidates = []
            return
        }
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled else { return }

        switch trigger {
        case .mention(let q, _, _):
            let allMentions = await GitHubAPIClient.shared.fetchMentionSuggestions(owner: owner, name: repo)
            let cleanQ = q.lowercased()
            mentionCandidates = cleanQ.isEmpty
                ? allMentions
                : allMentions.filter { $0.login.lowercased().contains(cleanQ) }
            referenceCandidates = []
        case .reference(let q, _, _):
            let allRefs = await GitHubAPIClient.shared.fetchReferenceSuggestions(owner: owner, name: repo)
            let cleanQ = q.lowercased()
            referenceCandidates = cleanQ.isEmpty
                ? allRefs
                : allRefs.filter { "\($0.number)".hasPrefix(cleanQ) || $0.title.lowercased().contains(cleanQ) }
            mentionCandidates = []
        }
    }

    private func submitComment() async {
        isSubmitting = true
        errorMessage = nil
        do {
            switch mode {
            case .newIssueOrPRComment:
                let item = try await GitHubAPIClient.shared.postComment(
                    owner: owner,
                    name: repo,
                    number: number,
                    body: bodyText
                )
                onPostedTimelineItem?(item)
                HapticFeedback.success()
                dismiss()

            case .editIssueOrPRComment(let commentDatabaseID, _):
                let updated = try await GitHubAPIClient.shared.updateIssueComment(
                    owner: owner,
                    name: repo,
                    commentDatabaseID: commentDatabaseID,
                    body: bodyText
                )
                onUpdatedMarkdown?(updated.body)
                onUpdatedComment?(updated.body, updated.bodyHTML)
                HapticFeedback.success()
                dismiss()

            case .discussionReply(let discussionNodeID):
                let reply = try await GitHubAPIClient.shared.postDiscussionComment(
                    discussionNodeID: discussionNodeID,
                    body: bodyText
                )
                onPostedDiscussionComment?(reply)
                HapticFeedback.success()
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
            HapticFeedback.error()
        }
        isSubmitting = false
    }
}

/// Interactive Primer Reaction Bar (`(☺)` picker menu + tappable reaction pills) used across
/// Issues, Pull Requests, Timeline Comments, and Explore Activity cards (`photo_2`, `photo_3`, `photo_8`).
struct NativeReactionBarView: View {
    let subjectNodeID: String?
    @Binding var reactions: [ReactionSummary]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(ReactionSummary.allCatalog, id: \.code) { item in
                        let existing = reactions.first(where: { $0.content == item.code })
                        Button {
                            Task { await toggleReaction(content: item.code) }
                        } label: {
                            if existing?.viewerHasReacted == true {
                                Label("\(item.emoji)  \(item.label)", systemImage: "checkmark")
                            } else {
                                Text("\(item.emoji)  \(item.label)")
                            }
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(PrimerPalette.canvasCard)
                            .frame(width: 32, height: 32)
                            .overlay(Circle().strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
                        OcticonView(name: "smiley", size: 16)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add reaction")

                ForEach(reactions.filter { $0.count > 0 }) { reaction in
                    Button {
                        Task { await toggleReaction(content: reaction.content) }
                    } label: {
                        HStack(spacing: 4) {
                            Text(reaction.displayEmoji)
                                .font(.system(size: 13.5))
                            Text("\(reaction.count)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(reaction.viewerHasReacted ? PrimerPalette.fgAccent : PrimerPalette.fgDefault)
                                .contentTransition(.numericText())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            reaction.viewerHasReacted ? PrimerPalette.bgAccentMuted : PrimerPalette.canvasCard,
                            in: .capsule
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                reaction.viewerHasReacted ? PrimerPalette.fgAccent.opacity(0.65) : PrimerPalette.hairline,
                                lineWidth: 0.8
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toggleReaction(content: String) async {
        HapticFeedback.selection()
        let existingIdx = reactions.firstIndex(where: { $0.content == content })
        let wasReacted = existingIdx.map { reactions[$0].viewerHasReacted } ?? false

        // Optimistic update
        if let idx = existingIdx {
            reactions[idx].viewerHasReacted = !wasReacted
            reactions[idx].count = max(0, reactions[idx].count + (wasReacted ? -1 : 1))
            if reactions[idx].count == 0 {
                reactions.remove(at: idx)
            }
        } else {
            reactions.append(ReactionSummary(content: content, count: 1, viewerHasReacted: true))
        }

        guard let nodeID = subjectNodeID, !nodeID.isEmpty else { return }
        do {
            let synced = try await GitHubAPIClient.shared.toggleGraphQLReaction(
                subjectNodeID: nodeID,
                reactionCode: content,
                currentlyReacted: wasReacted
            )
            reactions = synced
        } catch {
            // Rollback on failure
            if let idx = reactions.firstIndex(where: { $0.content == content }) {
                reactions[idx].viewerHasReacted = wasReacted
                reactions[idx].count = max(0, reactions[idx].count + (wasReacted ? 1 : -1))
                if reactions[idx].count == 0 {
                    reactions.remove(at: idx)
                }
            } else if wasReacted {
                reactions.append(ReactionSummary(content: content, count: 1, viewerHasReacted: true))
            }
        }
    }
}
