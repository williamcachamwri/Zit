import SwiftUI
import UIKit
import WebKit

/// Rich GitHub Markdown renderer supporting BOTH server-rendered GitHub GFM HTML (`bodyHTML` from
/// `GitHubMarkdown.framework` parity — unfurled `#814` PR & `#1667` Issue links with colored Octicons,
/// `Closes #821` auto-linked keywords, `<picture>`, shields.io inline badges, GFM tables, PrettyLights code blocks,
/// `[!NOTE]` / `[!WARNING]` alerts) AND fast native SwiftUI fallback when only raw Markdown is present
/// (such as live streaming Copilot responses).
struct GitHubMarkdownView: View {
    let markdown: String
    var bodyHTML: String? = nil
    var owner: String = ""
    var repo: String = ""
    var branch: String = "main"
    var collapsible: Bool = false
    var collapsedMaxHeight: CGFloat = 250
    var collapseButtonLabel: String = "Read more"
    var collapseButtonIcon: String = "arrow.down"
    var collapseTrailingChevron: Bool = false
    var fadeColor: Color = PrimerPalette.canvasElevated
    var horizontalPadding: CGFloat = 0
    var baseRawURLString: String? = nil
    var knownReferences: [CrossReferenceTarget] = []
    var onCollapsedStateChange: ((Bool) -> Void)? = nil
    var onOpenRoute: ((ZitRoute) -> Void)? = nil

    @State private var isExpanded: Bool = false
    @State private var copiedBlockID: Int? = nil
    @State private var webContentHeight: CGFloat = 96

    private var shouldCollapse: Bool {
        guard collapsible && !isExpanded else { return false }
        if bodyHTML != nil {
            return webContentHeight > (collapsedMaxHeight + 48)
        }
        return markdown.count > 440
    }

    static func parseGitHubURLToRoute(_ url: URL, fallbackOwner: String = "", fallbackRepo: String = "") -> ZitRoute? {
        NativeGitHubReadmeWebView.parseGitHubURLToRoute(url, fallbackOwner: fallbackOwner, fallbackRepo: fallbackRepo)
    }

    var body: some View {
        if let bodyHTML, !bodyHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                NativeGitHubReadmeWebView(
                    htmlBody: bodyHTML,
                    owner: owner,
                    repo: repo,
                    branch: branch,
                    horizontalPadding: horizontalPadding,
                    knownReferences: knownReferences,
                    measuredHeight: $webContentHeight,
                    onOpenRoute: onOpenRoute
                )
                .frame(maxHeight: shouldCollapse ? collapsedMaxHeight : nil, alignment: .top)
                .clipped()
                .overlay(alignment: .bottom) {
                    if shouldCollapse {
                        collapseFadeOverlay
                    }
                }
            }
            .onAppear {
                onCollapsedStateChange?(shouldCollapse)
            }
            .onChange(of: shouldCollapse) { _, collapsed in
                onCollapsedStateChange?(collapsed)
            }
        } else {
            nativeFallbackBody
                .onAppear {
                    onCollapsedStateChange?(shouldCollapse)
                }
                .onChange(of: shouldCollapse) { _, collapsed in
                    onCollapsedStateChange?(collapsed)
                }
        }
    }

    private var collapseFadeOverlay: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: [
                    fadeColor.opacity(0.0),
                    fadeColor.opacity(0.86),
                    fadeColor,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 92)
            .allowsHitTesting(false)

            Button {
                HapticFeedback.tap()
                withAnimation(FluidMotion.standard) {
                    isExpanded = true
                }
            } label: {
                HStack(spacing: 6) {
                    if !collapseTrailingChevron {
                        Image(systemName: collapseButtonIcon)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(collapseButtonLabel)
                        .font(.system(size: 14.5, weight: .semibold))
                    if collapseTrailingChevron {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .foregroundStyle(PrimerPalette.fgDefault)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(TactilePressStyle())
            .padding(.bottom, 6)
        }
    }

    // MARK: - Fast Native Fallback (Streaming Copilot & Short Snippets)

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case paragraph(id: Int, text: String)
        case bullet(id: Int, checked: Bool?, text: String)
        case codeBlock(id: Int, language: String?, code: String)
        case quote(id: Int, alertKind: String?, text: String)
        case table(id: Int, headers: [String], rows: [[String]])
        case imageRow(id: Int, urls: [URL], centered: Bool)
        case divider(id: Int)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .paragraph(let id, _),
                 .bullet(let id, _, _),
                 .codeBlock(let id, _, _),
                 .quote(let id, _, _),
                 .table(let id, _, _),
                 .imageRow(let id, _, _),
                 .divider(let id):
                id
            }
        }
    }

    private var blocks: [Block] {
        Self.parseBlocks(markdown, baseRawURLString: baseRawURLString)
    }

    private var nativeFallbackBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(blocks) { block in
                    renderBlock(block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(maxHeight: shouldCollapse ? collapsedMaxHeight : nil, alignment: .top)
            .clipped()
            .overlay(alignment: .bottom) {
                if shouldCollapse {
                    collapseFadeOverlay
                }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            if let route = NativeGitHubReadmeWebView.parseGitHubURLToRoute(url, fallbackOwner: owner, fallbackRepo: repo),
               let onOpenRoute {
                onOpenRoute(route)
                return .handled
            }
            return .systemAction
        })
    }

    @ViewBuilder
    private func renderBlock(_ block: Block) -> some View {
        switch block {
        case .heading(_, let level, let text):
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.inlineAttributed(text, owner: owner, repo: repo))
                    .font(.system(size: level == 1 ? 22 : (level == 2 ? 19 : 16.5), weight: .bold))
                    .foregroundStyle(PrimerPalette.fgDefault)
                if level <= 2 {
                    Rectangle()
                        .fill(PrimerPalette.hairline)
                        .frame(height: 1)
                }
            }
            .padding(.top, 4)

        case .paragraph(_, let text):
            Text(Self.inlineAttributed(text, owner: owner, repo: repo))
                .font(.system(size: 15.5))
                .lineSpacing(3.5)
                .foregroundStyle(PrimerPalette.fgDefault)

        case .bullet(_, let checked, let text):
            HStack(alignment: .top, spacing: 10) {
                if let checked {
                    Image(checked ? "ghmd-checked" : "ghmd-unchecked")
                        .resizable()
                        .frame(width: 16, height: 16)
                        .padding(.top, 2)
                } else {
                    Circle()
                        .fill(PrimerPalette.fgDefault)
                        .frame(width: 5.5, height: 5.5)
                        .padding(.top, 8)
                }
                Text(Self.inlineAttributed(text, owner: owner, repo: repo))
                    .font(.system(size: 15.5))
                    .lineSpacing(3)
                    .foregroundStyle(PrimerPalette.fgDefault)
            }

        case .quote(_, let alertKind, let text):
            let accentColor: Color = switch (alertKind ?? "").uppercased() {
            case "NOTE": PrimerPalette.fgAccent
            case "TIP": PrimerPalette.fgOpen
            case "IMPORTANT": PrimerPalette.fgDone
            case "WARNING": PrimerPalette.fgAttention
            case "CAUTION": PrimerPalette.fgDanger
            default: PrimerPalette.borderDefault
            }
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(accentColor)
                    .frame(width: 3.5)
                VStack(alignment: .leading, spacing: 4) {
                    if let alertKind {
                        Text(alertKind.capitalized)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(accentColor)
                    }
                    Text(Self.inlineAttributed(text, owner: owner, repo: repo))
                        .font(.system(size: 15))
                        .foregroundStyle(alertKind != nil ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                }
            }
            .padding(.vertical, 2)

        case .codeBlock(let blockID, let language, let code):
            ZStack(alignment: .topTrailing) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(SyntaxHighlighter.highlightAttributedString(code, language: language))
                        .font(ZitTypography.mono(13))
                        .padding(14)
                        .padding(.trailing, 28)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
                )

                Button {
                    UIPasteboard.general.string = code
                    HapticFeedback.selection()
                    copiedBlockID = blockID
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        if copiedBlockID == blockID { copiedBlockID = nil }
                    }
                } label: {
                    OcticonView(name: copiedBlockID == blockID ? "check" : "copy", size: 13)
                        .foregroundStyle(copiedBlockID == blockID ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                        .padding(8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy code")
            }

        case .table(_, let headers, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { idx, header in
                            Text(Self.inlineAttributed(header, owner: owner, repo: repo))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(PrimerPalette.fgDefault)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(minWidth: 96, alignment: .leading)
                            if idx + 1 < headers.count {
                                Divider()
                            }
                        }
                    }
                    .background(PrimerPalette.canvasCard)

                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        Divider()
                        HStack(spacing: 0) {
                            ForEach(Array(row.enumerated()), id: \.offset) { cIdx, cell in
                                Text(Self.inlineAttributed(cell, owner: owner, repo: repo))
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(PrimerPalette.fgDefault)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .frame(minWidth: 96, alignment: .leading)
                                if cIdx + 1 < row.count {
                                    Divider()
                                }
                            }
                        }
                        .background(rIdx.isMultiple(of: 2) ? Color.clear : PrimerPalette.canvasCard.opacity(0.45))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(PrimerPalette.hairline, lineWidth: 0.8))
            }

        case .imageRow(_, let urls, let centered):
            HStack(spacing: 8) {
                if centered { Spacer(minLength: 0) }
                ForEach(urls, id: \.absoluteString) { url in
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 240)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                if centered { Spacer(minLength: 0) }
            }

        case .divider:
            Rectangle()
                .fill(PrimerPalette.hairline)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private static func parseBlocks(_ raw: String, baseRawURLString: String?) -> [Block] {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)

        var out: [Block] = []
        var inCode = false
        var codeLang: String?
        var codeBuffer: [String] = []
        var paraBuffer: [String] = []
        var tableBuffer: [String] = []
        var nextID = 1

        func flushPara() {
            guard !paraBuffer.isEmpty else { return }
            let joined = paraBuffer.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            paraBuffer.removeAll()
            guard !joined.isEmpty else { return }
            out.append(.paragraph(id: nextID, text: joined))
            nextID += 1
        }

        func flushTable() {
            guard tableBuffer.count >= 2 else {
                paraBuffer.append(contentsOf: tableBuffer)
                tableBuffer.removeAll()
                flushPara()
                return
            }
            let parseRow: (String) -> [String] = { line in
                line.trimmingCharacters(in: CharacterSet(charactersIn: "| "))
                    .components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            }
            let headers = parseRow(tableBuffer[0])
            let dataRows = tableBuffer.dropFirst(2).map(parseRow)
            tableBuffer.removeAll()
            out.append(.table(id: nextID, headers: headers, rows: dataRows))
            nextID += 1
        }

        let mdImageRegex = try? NSRegularExpression(pattern: #"!\[[^\]]*\]\(([^)\s]+)\)"#)
        let htmlImageRegex = try? NSRegularExpression(pattern: #"<img[^>]+src="([^"]+)"[^>]*>"#, options: [.caseInsensitive])

        for line in cleaned.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushTable()
                flushPara()
                if inCode {
                    out.append(.codeBlock(id: nextID, language: codeLang, code: codeBuffer.joined(separator: "\n")))
                    nextID += 1
                    codeBuffer.removeAll()
                    codeLang = nil
                    inCode = false
                } else {
                    let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    codeLang = lang.isEmpty ? nil : lang
                    inCode = true
                }
                continue
            }

            if inCode {
                codeBuffer.append(line)
                continue
            }

            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.count > 2 {
                flushPara()
                tableBuffer.append(trimmed)
                continue
            } else if !tableBuffer.isEmpty {
                flushTable()
            }

            if trimmed.isEmpty {
                flushPara()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "<hr>" || trimmed == "<hr/>" {
                flushPara()
                out.append(.divider(id: nextID))
                nextID += 1
                continue
            }

            let ns = trimmed as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            var extractedURLs: [URL] = []
            for m in (mdImageRegex?.matches(in: trimmed, range: fullRange) ?? []) where m.numberOfRanges > 1 {
                if let resolved = resolveURL(ns.substring(with: m.range(at: 1)), baseRaw: baseRawURLString) {
                    extractedURLs.append(resolved)
                }
            }
            for m in (htmlImageRegex?.matches(in: trimmed, range: fullRange) ?? []) where m.numberOfRanges > 1 {
                if let resolved = resolveURL(ns.substring(with: m.range(at: 1)), baseRaw: baseRawURLString) {
                    extractedURLs.append(resolved)
                }
            }
            if !extractedURLs.isEmpty && !extractedURLs.contains(where: { $0.host()?.contains("shields.io") == true }) {
                flushPara()
                out.append(.imageRow(id: nextID, urls: extractedURLs, centered: trimmed.contains("center")))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix(while: { $0 == "#" }).count
                if hashes <= 5, trimmed.dropFirst(hashes).first == " " {
                    flushPara()
                    let title = String(trimmed.dropFirst(hashes + 1))
                    out.append(.heading(id: nextID, level: hashes, text: title))
                    nextID += 1
                    continue
                }
            }

            if trimmed.hasPrefix(">") {
                flushPara()
                let content = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                if let alertMatch = content.range(of: #"^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]"#, options: .regularExpression) {
                    let kind = String(content[alertMatch]).trimmingCharacters(in: CharacterSet(charactersIn: "[]!"))
                    let rest = String(content[alertMatch.upperBound...]).trimmingCharacters(in: .whitespaces)
                    out.append(.quote(id: nextID, alertKind: kind, text: rest.isEmpty ? kind.capitalized : rest))
                } else {
                    out.append(.quote(id: nextID, alertKind: nil, text: content))
                }
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("* [x] ") || trimmed.hasPrefix("- [X] ") {
                flushPara()
                out.append(.bullet(id: nextID, checked: true, text: String(trimmed.dropFirst(6))))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("* [ ] ") {
                flushPara()
                out.append(.bullet(id: nextID, checked: false, text: String(trimmed.dropFirst(6))))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushPara()
                out.append(.bullet(id: nextID, checked: nil, text: String(trimmed.dropFirst(2))))
                nextID += 1
                continue
            }

            paraBuffer.append(trimmed)
        }
        flushTable()
        flushPara()
        if inCode && !codeBuffer.isEmpty {
            out.append(.codeBlock(id: nextID, language: codeLang, code: codeBuffer.joined(separator: "\n")))
        }
        return out
    }

    private static func resolveURL(_ raw: String, baseRaw: String?) -> URL? {
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        guard let baseRaw else { return nil }
        let cleanRel = raw.trimmingCharacters(in: CharacterSet(charactersIn: "./"))
        return URL(string: "\(baseRaw)/\(cleanRel)")
    }

    /// Auto-links `#123` and `owner/repo#123` shorthand references even in raw Markdown fallback!
    private static func inlineAttributed(_ raw: String, owner: String, repo: String) -> AttributedString {
        var sanitized = raw
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: #"<img[^>]*alt="([^"]*)"[^>]*>"#, with: "[$1]", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)

        // Auto-link `owner/repo#123` and standalone `#123` when owner/repo are known
        sanitized = sanitized.replacingOccurrences(
            of: #"(?<![/\w\[])([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)#(\d+)\b"#,
            with: "[$1#$2](https://github.com/$1/issues/$2)",
            options: .regularExpression
        )
        if !owner.isEmpty && !repo.isEmpty {
            sanitized = sanitized.replacingOccurrences(
                of: #"(?<![/\w\[&])#(\d+)\b"#,
                with: "[#$1](https://github.com/\(owner)/\(repo)/issues/$1)",
                options: .regularExpression
            )
        }

        if var parsed = try? AttributedString(markdown: sanitized, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            for run in parsed.runs {
                if run.inlinePresentationIntent?.contains(.code) == true {
                    parsed[run.range].font = .system(size: 13.5, weight: .medium, design: .monospaced)
                    parsed[run.range].backgroundColor = Color(red: 0.16, green: 0.20, blue: 0.26)
                    parsed[run.range].foregroundColor = Color(red: 0.92, green: 0.95, blue: 0.98)
                }
                if run.link != nil {
                    parsed[run.range].foregroundColor = Color(red: 0.345, green: 0.651, blue: 1.0)
                    parsed[run.range].underlineStyle = .single
                }
            }
            return parsed
        }
        return AttributedString(sanitized)
    }
}

/// 100% IPA-identical GitHub Markdown & README HTML renderer built directly on `GitHubMarkdown.framework`'s
/// official `template.html`, `markdown.css`, `syntax.css`, and `markdown.js` (`ResizeObserver`, `/blob/` -> `/raw/`
/// & `media.githubusercontent.com` LFS workarounds, `#gh-light-mode-only` / `#gh-dark-mode-only`, `.issue-link` /
/// `.octicon-issue-opened` / `.octicon-git-pull-request` / `.octicon-git-merge`, `.user-mention`, `.markdown-alert`,
/// inline SVG shields.io badges, `<picture>`, `<details>`, and full in-app `ZitRoute` navigation).
struct NativeGitHubReadmeWebView: View {
    let htmlBody: String
    let owner: String
    let repo: String
    let branch: String
    var directoryPath: String = ""
    var horizontalPadding: CGFloat = 16
    var knownReferences: [CrossReferenceTarget] = []
    var measuredHeight: Binding<CGFloat>? = nil
    var onOpenRelativeFile: ((String) -> Void)? = nil
    var onOpenRoute: ((ZitRoute) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var internalHeight: CGFloat = 120

    private var activeHeightBinding: Binding<CGFloat> {
        measuredHeight ?? $internalHeight
    }

    var body: some View {
        ReadmeWKWebViewRepresentable(
            htmlDocument: Self.buildDocument(
                bodyHTML: htmlBody,
                owner: owner,
                repo: repo,
                branch: branch,
                directoryPath: directoryPath,
                horizontalPadding: Int(horizontalPadding),
                knownReferences: knownReferences,
                isDark: colorScheme == .dark
            ),
            owner: owner,
            repo: repo,
            branch: branch,
            contentHeight: activeHeightBinding,
            onOpenRelativeFile: onOpenRelativeFile,
            onOpenRoute: onOpenRoute
        )
        .frame(height: max(activeHeightBinding.wrappedValue, 32))
    }

    static func parseGitHubURLToRoute(_ url: URL, fallbackOwner: String, fallbackRepo: String) -> ZitRoute? {
        let host = (url.host() ?? "").lowercased()
        guard host == "github.com" || host == "www.github.com" else { return nil }
        let comps = url.pathComponents.filter { $0 != "/" }
        if comps.count >= 4 {
            let o = comps[0]
            let r = comps[1]
            let kind = comps[2].lowercased()
            if (kind == "pull" || kind == "pulls"), let num = Int(comps[3]) {
                return .pullRequestDetail(owner: o, repo: r, number: num)
            }
            if kind == "issues", let num = Int(comps[3]) {
                return .issueDetail(owner: o, repo: r, number: num)
            }
            if kind == "commit" {
                return .repoCommitDetail(owner: o, name: r, sha: comps[3])
            }
            if kind == "actions" {
                return .repoActions(owner: o, name: r)
            }
            if kind == "releases" {
                return .repoReleases(owner: o, name: r)
            }
            if kind == "blob" && comps.count >= 5 {
                let b = comps[3]
                let p = comps.dropFirst(4).joined(separator: "/")
                return .repoCodeFile(owner: o, name: r, branch: b, path: p)
            }
            if kind == "tree" && comps.count >= 4 {
                let b = comps[3]
                let p = comps.count >= 5 ? comps.dropFirst(4).joined(separator: "/") : ""
                return .repoFileTree(owner: o, name: r, branch: b, path: p)
            }
        }
        if comps.count == 3 && comps[2].lowercased() == "releases" {
            return .repoReleases(owner: comps[0], name: comps[1])
        }
        if comps.count == 2 {
            let reserved: Set<String> = ["orgs", "users", "topics", "trending", "settings", "notifications", "login", "sponsors", "apps"]
            if !reserved.contains(comps[0].lowercased()) {
                return .repositoryDetail(owner: comps[0], name: comps[1])
            }
            if comps[0].lowercased() == "apps" {
                return nil
            }
        }
        if comps.count == 1 {
            let reserved: Set<String> = ["explore", "trending", "notifications", "settings", "login", "marketplace", "pulls", "issues"]
            if !reserved.contains(comps[0].lowercased()) {
                return .profile(login: comps[0])
            }
        }
        return nil
    }

    static func buildDocument(
        bodyHTML: String,
        owner: String,
        repo: String,
        branch: String,
        directoryPath: String,
        horizontalPadding: Int,
        knownReferences: [CrossReferenceTarget] = [],
        isDark: Bool
    ) -> String {
        var refMapDict: [String: [String: Any]] = [:]
        for ref in knownReferences {
            let rOwner = ref.repoOwner.isEmpty ? owner : ref.repoOwner
            let rName = ref.repoName.isEmpty ? repo : ref.repoName
            guard !rOwner.isEmpty, !rName.isEmpty else { continue }
            let key = "\(rOwner.lowercased())/\(rName.lowercased())#\(ref.number)"
            refMapDict[key] = [
                "title": ref.title,
                "isPR": ref.isPullRequest,
                "state": ref.state.uppercased(),
                "stateReason": (ref.stateReason ?? "").uppercased(),
                "isDraft": ref.isDraft,
                "owner": rOwner,
                "repo": rName,
                "number": ref.number,
            ]
        }
        let knownRefsJSON: String = {
            guard !refMapDict.isEmpty,
                  let data = try? JSONSerialization.data(withJSONObject: refMapDict, options: [.withoutEscapingSlashes]),
                  let str = String(data: data, encoding: .utf8) else {
                return "{}"
            }
            return str.replacingOccurrences(of: "</", with: "<\\/")
        }()
        let defaultRepoLower = (!owner.isEmpty && !repo.isEmpty) ? "\(owner.lowercased())/\(repo.lowercased())" : ""
        let cleanDir = directoryPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let hasRepoContext = !owner.isEmpty && !repo.isEmpty
        let rawPrefix: String = if hasRepoContext {
            cleanDir.isEmpty
                ? "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)"
                : "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(cleanDir)"
        } else {
            ""
        }

        var processed = bodyHTML
        if !rawPrefix.isEmpty {
            processed = processed.replacingOccurrences(
                of: #"(<img[^>]+src=")(?!https?://|data:|//)/?([^"]+)""#,
                with: "$1\(rawPrefix)/$2\"",
                options: .regularExpression
            )
            processed = processed.replacingOccurrences(
                of: #"(<source[^>]+srcset=")(?!https?://|data:|//)/?([^"]+)""#,
                with: "$1\(rawPrefix)/$2\"",
                options: .regularExpression
            )
        }

        let fg = isDark ? "#fbfbfc" : "#1f2328"
        let fgSecondary = isDark ? "#bfc1c9" : "#41434e"
        let fgTertiary = isDark ? "#9194a1" : "#6a6d7c"
        let link = isDark ? "#2e8fff" : "#0366d6"
        let border = isDark ? "rgba(191, 193, 201, 0.16)" : "rgba(65, 67, 78, 0.22)"
        let borderOpaque = isDark ? "#30363d" : "#d0d7de"
        let preBg = isDark ? "rgba(191, 193, 201, 0.08)" : "#f6f8fa"
        let inlineCodeBg = isDark ? "rgba(191, 193, 201, 0.14)" : "rgba(129, 139, 152, 0.14)"
        let tableAltBg = isDark ? "rgba(191, 193, 201, 0.04)" : "#f6f8fa"
        let modeHideRule = isDark
            ? ##".markdown-body a[href$="#gh-light-mode-only"], .markdown-body img[src$="#gh-light-mode-only"] { display: none !important; }"##
            : ##".markdown-body a[href$="#gh-dark-mode-only"], .markdown-body img[src$="#gh-dark-mode-only"] { display: none !important; }"##

        // Exact `GitHubMarkdown.framework/syntax.css` PrettyLights rules
        let syntaxCSS = isDark ? """
        .pl-c { color: #959da5; }
        .pl-c1, .pl-s .pl-v { color: #c8e1ff; }
        .pl-e, .pl-en { color: #b392f0; }
        .pl-smi, .pl-s .pl-s1 { color: #f6f8fa; }
        .pl-ent { color: #7bcc72; }
        .pl-k { color: #ea4a5a; }
        .pl-s, .pl-pds, .pl-s .pl-pse .pl-s1, .pl-sr, .pl-sr .pl-sre, .pl-sr .pl-sra { color: #79b8ff; }
        .pl-sr .pl-cce { font-weight: bold; color: #7bcc72; }
        .pl-v, .pl-ml { color: #fb8532; }
        .pl-bu { color: #d73a49; }
        .pl-mh, .pl-mh .pl-en, .pl-ms { font-weight: bold; color: #2e8fff; }
        .pl-mi { font-style: italic; color: #f6f8fa; }
        .pl-mb { font-weight: bold; color: #f6f8fa; }
        .pl-md { color: #ffdcd7; background-color: #67060c; }
        .pl-mi1 { color: #aff5b4; background-color: #033a16; }
        .pl-mdr { font-weight: bold; color: #b392f0; }
        """ : """
        .pl-c { color: #6a737d; }
        .pl-c1, .pl-s .pl-v { color: #005cc5; }
        .pl-e, .pl-en { color: #6f42c1; }
        .pl-smi, .pl-s .pl-s1 { color: #24292e; }
        .pl-ent { color: #22863a; }
        .pl-k { color: #d73a49; }
        .pl-s, .pl-pds, .pl-s .pl-pse .pl-s1, .pl-sr { color: #032f62; }
        .pl-v, .pl-smw { color: #e36209; }
        """

        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
          * { box-sizing: border-box; -webkit-tap-highlight-color: rgba(46, 143, 255, 0.10); }
          html, body {
            margin: 0; padding: 0;
            background: transparent;
            color: \(fg);
            font: -apple-system-body;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
            font-size: 16px;
            line-height: 1.5;
            -webkit-text-size-adjust: none;
            word-wrap: break-word;
            overflow-x: hidden;
          }
          .markdown-body { padding: 4px \(horizontalPadding)px 12px \(horizontalPadding)px; }
          .markdown-body > :first-child { margin-top: 0 !important; }
          .markdown-body > :last-child { margin-bottom: 0 !important; }
          a { color: \(link); text-decoration: underline; text-underline-offset: 2px; word-break: break-word; }
          a:has(> img), div[align="center"] a, p[align="center"] a { text-decoration: none; }
          a.anchor, .markdown-body .anchor, svg.octicon-link { display: none !important; }
          \(modeHideRule)

          /* Exact GitHubMarkdown.framework Octicon & Issue/PR Reference Styles */
          .octicon {
            display: inline-block;
            margin-top: 0.14em;
            margin-right: 3px;
            vertical-align: text-top;
            fill: currentColor;
            width: 1em;
            height: 1em;
          }
          .octicon-issue-opened, .color-fg-open { color: #32b24f !important; }
          .octicon-issue-closed, .octicon-git-merge, .color-fg-done { color: #A371F7 !important; }
          .octicon-git-pull-request { color: #32b24f !important; }
          .octicon-git-pull-request-closed { color: #e04352 !important; }
          .octicon-git-pull-request-draft { color: \(fgSecondary) !important; }
          .issue-link { font-weight: 600; color: \(fg); text-decoration: underline; }
          .issue-shorthand { font-weight: 400; color: \(fgTertiary); }
          .issue-keyword { border-bottom: 1px dotted \(fgTertiary); }
          .reference { white-space: normal; }
          .team-mention, .user-mention { font-weight: 600; color: \(fg); text-decoration: none; white-space: nowrap; }

          h1, h2, h3, h4, h5, h6 {
            margin-top: 22px; margin-bottom: 14px;
            font-weight: 600; line-height: 1.25; color: \(fg);
          }
          .markdown-heading { margin-top: 22px; margin-bottom: 14px; }
          .markdown-heading h1, .markdown-heading h2, .markdown-heading h3,
          .markdown-heading h4, .markdown-heading h5, .markdown-heading h6 { margin: 0; }
          h1, .markdown-heading:has(h1) { font-size: 1.75em; padding-bottom: 0.3em; border-bottom: 1px solid \(border); }
          h2, .markdown-heading:has(h2) { font-size: 1.35em; padding-bottom: 0.3em; border-bottom: 1px solid \(border); }
          h3 { font-size: 1.15em; }
          h4 { font-size: 1em; }
          p, blockquote, ul, ol, dl, table, pre, details, .highlight { margin-top: 0; margin-bottom: 14px; }
          div[align="center"], p[align="center"], [align="center"] { text-align: center; }
          img { max-width: 100%; height: auto; background: transparent; vertical-align: middle; }
          img.emoji, .emoji { width: 1.1em; height: 1.1em; vertical-align: text-top; }
          hr { height: 2px; border: 0; background: \(borderOpaque); margin: 20px 0; }
          blockquote {
            margin: 0 0 14px 0; padding: 2px 14px;
            color: \(fgTertiary); border-left: 3px solid \(borderOpaque);
          }
          code, tt {
            font-family: ui-monospace, "SF Mono", Menlo, monospace;
            font-size: 85%;
            padding: 0.2em 0.4em;
            border-radius: 6px;
            background: \(inlineCodeBg);
          }
          .zit-pre-wrap { position: relative; margin-bottom: 14px; }
          .highlight pre, pre {
            font-family: ui-monospace, "SF Mono", Menlo, monospace;
            font-size: 85%;
            line-height: 1.45;
            overflow-x: auto;
            padding: 14px 16px;
            background: \(preBg);
            border-radius: 8px;
            border: 0.5px solid \(border);
            margin: 0;
            touch-action: pan-x;
          }
          pre code, pre tt { background: transparent; padding: 0; font-size: 100%; border: 0; white-space: pre; }
          .zit-copy-btn {
            position: absolute; top: 8px; right: 8px;
            background: rgba(22, 27, 34, 0.75);
            border: 0.5px solid \(borderOpaque);
            color: \(fgSecondary);
            border-radius: 6px; padding: 3px 8px; font-size: 11px; font-weight: 600;
          }
          table {
            display: block; width: 100%; overflow-x: auto;
            border-collapse: collapse; border-spacing: 0;
            touch-action: pan-x;
          }
          table th, table td {
            padding: 6px 13px; border: 1px solid \(borderOpaque); font-size: 14px;
          }
          table th { font-weight: 600; background: \(preBg); }
          table tr:nth-child(2n) { background: \(tableAltBg); }
          ul, ol { padding-left: 1.75em; }
          li + li { margin-top: 0.25em; }
          li.task-list-item { list-style-type: none; margin-left: -1.2em; }
          input[type="checkbox"] { margin-right: 6px; accent-color: #2e8fff; }
          .markdown-alert {
            padding: 8px 14px; margin-bottom: 14px;
            border-left: 3.5px solid #2e8fff;
          }
          .markdown-alert-title { display: flex; align-items: center; gap: 6px; font-weight: 600; margin-bottom: 4px; }
          .markdown-alert-note { border-left-color: #2e8fff; }
          .markdown-alert-note .markdown-alert-title { color: #85beff; }
          .markdown-alert-tip { border-left-color: #32b24f; }
          .markdown-alert-tip .markdown-alert-title { color: #32b24f; }
          .markdown-alert-important { border-left-color: #A371F7; }
          .markdown-alert-important .markdown-alert-title { color: #A371F7; }
          .markdown-alert-warning { border-left-color: #ffe166; }
          .markdown-alert-warning .markdown-alert-title { color: #ffe166; }
          .markdown-alert-caution { border-left-color: #e04352; }
          .markdown-alert-caution .markdown-alert-title { color: #e04352; }
          \(syntaxCSS)
        </style>
        </head>
        <body>
          <main class="markdown-body" id="root">\(processed)</main>
          <script>
          (function() {
            const knownRefs = \(knownRefsJSON);
            const defaultRepoLower = "\(defaultRepoLower)";
            const octicons = {
              issueOpened: '<svg class="octicon octicon-issue-opened" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 9.5a1.5 1.5 0 1 0 0-3 1.5 1.5 0 0 0 0 3Z"></path><path d="M8 0a8 8 0 1 1 0 16A8 8 0 0 1 8 0ZM1.5 8a6.5 6.5 0 1 0 13 0 6.5 6.5 0 0 0-13 0Z"></path></svg>',
              issueClosed: '<svg class="octicon octicon-issue-closed" viewBox="0 0 16 16" aria-hidden="true"><path d="M11.28 6.78a.75.75 0 0 0-1.06-1.06L7.25 8.69 5.78 7.22a.75.75 0 0 0-1.06 1.06l2 2a.75.75 0 0 0 1.06 0l3.5-3.5Z"></path><path d="M16 8A8 8 0 1 1 0 8a8 8 0 0 1 16 0Zm-1.5 0a6.5 6.5 0 1 0-13 0 6.5 6.5 0 0 0 13 0Z"></path></svg>',
              prOpen: '<svg class="octicon octicon-git-pull-request" viewBox="0 0 16 16" aria-hidden="true"><path d="M1.5 3.25a2.25 2.25 0 1 1 3 2.122v5.256a2.251 2.251 0 1 1-1.5 0V5.372A2.25 2.25 0 0 1 1.5 3.25Zm5.677-.177L9.573.677A.25.25 0 0 1 10 .854V2.5h1A2.5 2.5 0 0 1 13.5 5v5.628a2.251 2.251 0 1 1-1.5 0V5a1 1 0 0 0-1-1h-1v1.646a.25.25 0 0 1-.427.177L7.177 3.427a.25.25 0 0 1 0-.354ZM3.75 2.5a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm0 9.5a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm8.25.75a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0Z"></path></svg>',
              prMerged: '<svg class="octicon octicon-git-merge" viewBox="0 0 16 16" aria-hidden="true"><path d="M5.45 5.154A4.25 4.25 0 0 0 9.25 7.5h1.378a2.251 2.251 0 1 1 0 1.5H9.25A5.734 5.734 0 0 1 5 7.123v3.505a2.25 2.25 0 1 1-1.5 0V5.372a2.25 2.25 0 1 1 1.95-.218ZM4.25 13.5a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5Zm8.5-4.5a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5ZM5 3.25a.75.75 0 1 0 0 .005V3.25Z"></path></svg>',
              prClosed: '<svg class="octicon octicon-git-pull-request-closed" viewBox="0 0 16 16" aria-hidden="true"><path d="M3.25 1A2.25 2.25 0 0 1 4 5.372v5.256a2.251 2.251 0 1 1-1.5 0V5.372A2.251 2.251 0 0 1 3.25 1Zm9.5 14a2.25 2.25 0 1 1 0-4.5 2.25 2.25 0 0 1 0 4.5ZM2.5 3.25a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0ZM3.25 12a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm9.5 0a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5ZM14 7.5a1.25 1.25 0 1 1-2.5 0 1.25 1.25 0 0 1 2.5 0Zm0-4.25a1.25 1.25 0 1 1-2.5 0 1.25 1.25 0 0 1 2.5 0Z"></path></svg>',
              prDraft: '<svg class="octicon octicon-git-pull-request-draft" viewBox="0 0 16 16" aria-hidden="true"><path d="M3.25 1A2.25 2.25 0 0 1 4 5.372v5.256a2.251 2.251 0 1 1-1.5 0V5.372A2.251 2.251 0 0 1 3.25 1Zm9.5 14a2.25 2.25 0 1 1 0-4.5 2.25 2.25 0 0 1 0 4.5ZM2.5 3.25a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0ZM3.25 12a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm9.5 0a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5ZM14 7.5a1.25 1.25 0 1 1-2.5 0 1.25 1.25 0 0 1 2.5 0Zm0-4.25a1.25 1.25 0 1 1-2.5 0 1.25 1.25 0 0 1 2.5 0Z"></path></svg>'
            };

            // Unfurl GitHub Issue & Pull Request references (`photo_9_22-33-50.jpg` & `photo_16_22-33-50.jpg` parity!)
            document.querySelectorAll('a[href]').forEach((a) => {
              if (a.querySelector('svg, img')) return;
              const href = a.getAttribute('href') || '';
              let parsedURL = null;
              try { parsedURL = new URL(href); } catch (e) { return; }
              const host = (parsedURL.hostname || '').toLowerCase();
              if (host !== 'github.com' && host !== 'www.github.com') return;
              const segs = parsedURL.pathname.split('/').filter(Boolean);
              if (segs.length !== 4) return;
              const refOwner = segs[0];
              const refRepo = segs[1];
              const urlKind = segs[2].toLowerCase();
              const num = segs[3];
              if ((urlKind !== 'issues' && urlKind !== 'pull') || !/^\\d+$/.test(num)) return;

              const text = (a.textContent || '').trim();
              const cleanText = text.endsWith('/') ? text.slice(0, -1) : text;
              const cleanHref = href.endsWith('/') ? href.slice(0, -1) : href;
              const isBareURL = cleanText === cleanHref || text.startsWith('http://') || text.startsWith('https://');
              const isShorthandRef = /^([A-Za-z0-9_.-]+\\/[A-Za-z0-9_.-]+)?#\\d+$/.test(text);
              if (isShorthandRef) {
                a.classList.add('issue-link');
                return;
              }
              if (!isBareURL) return;

              const key = `${refOwner.toLowerCase()}/${refRepo.toLowerCase()}#${num}`;
              const meta = knownRefs[key];
              const hoverType = (a.getAttribute('data-hovercard-type') || '').toLowerCase();
              const isPR = meta ? !!meta.isPR : (hoverType === 'pull_request' || urlKind === 'pull');
              const state = meta ? (meta.state || 'OPEN') : 'OPEN';
              const isDraft = meta ? !!meta.isDraft : false;

              let svgHTML = octicons.issueOpened;
              if (isPR) {
                if (state === 'MERGED') svgHTML = octicons.prMerged;
                else if (state === 'CLOSED') svgHTML = octicons.prClosed;
                else if (isDraft) svgHTML = octicons.prDraft;
                else svgHTML = octicons.prOpen;
              } else {
                if (state === 'CLOSED') svgHTML = octicons.issueClosed;
                else svgHTML = octicons.issueOpened;
              }

              a.classList.add('issue-link');
              const sameRepo = defaultRepoLower && (`${refOwner.toLowerCase()}/${refRepo.toLowerCase()}` === defaultRepoLower);
              const shorthand = sameRepo ? `#${num}` : `${refOwner}/${refRepo}#${num}`;

              if (meta && meta.title) {
                a.textContent = meta.title + ' ';
                const numSpan = document.createElement('span');
                numSpan.className = 'issue-shorthand';
                numSpan.textContent = shorthand;
                a.appendChild(numSpan);
              } else if (text.startsWith('http')) {
                a.textContent = shorthand;
              }

              const wrapper = document.createElement('span');
              wrapper.className = 'reference';
              wrapper.innerHTML = svgHTML;
              a.parentNode.insertBefore(wrapper, a);
              wrapper.appendChild(a);
            });
            // Exact GitHubMarkdown.framework/markdown.js image workarounds
            document.querySelectorAll('source, img').forEach((node) => {
              ['srcset', 'src'].forEach((attrName) => {
                const attr = node.getAttribute(attrName);
                if (!attr) return;
                try {
                  const url = new URL(attr);
                  if (url.hostname === 'github.com' && attr.indexOf('/blob/') !== -1) {
                    node.setAttribute(attrName, attr.replace('/blob/', '/raw/'));
                  }
                  if (attrName === 'src' && url.hostname === 'raw.githubusercontent.com') {
                    const decoded = decodeURIComponent(url.pathname);
                    if (!decoded.startsWith('//')) {
                      const next = new URL(decoded, 'https://raw.githubusercontent.com');
                      if (next.host === 'raw.githubusercontent.com') {
                        for (const [k, v] of url.searchParams) next.searchParams.append(k, v);
                        node.setAttribute('src', next.href);
                      }
                    }
                  }
                } catch (e) {}
              });
            });

            document.querySelectorAll('img').forEach((img) => {
              img.addEventListener('error', () => {
                const src = img.getAttribute('src');
                if (!src) return;
                try {
                  const u = new URL(src);
                  if (u.hostname === 'raw.githubusercontent.com') {
                    const parts = u.pathname.split('/');
                    if (parts.length >= 4) {
                      img.src = `https://media.githubusercontent.com/media/${parts[1]}/${parts[2]}/${parts[3]}/${parts.slice(4).join('/')}${u.search || ''}`;
                    }
                  }
                } catch (e) {}
              }, { once: true });
            });

            // Clean unobtrusive Copy button on code blocks
            document.querySelectorAll('div.highlight, pre').forEach((node) => {
              if (node.closest('.zit-pre-wrap')) return;
              const isHighlight = node.classList && node.classList.contains('highlight');
              if (!isHighlight && node.parentElement && node.parentElement.classList.contains('highlight')) return;
              const wrap = document.createElement('div');
              wrap.className = 'zit-pre-wrap';
              const btn = document.createElement('button');
              btn.className = 'zit-copy-btn';
              btn.textContent = 'Copy';
              btn.onclick = (ev) => {
                ev.stopPropagation();
                window.webkit.messageHandlers.zitBridge.postMessage({ type: 'copy', text: node.innerText || '' });
                btn.textContent = 'Copied';
                setTimeout(() => { btn.textContent = 'Copy'; }, 1400);
              };
              node.parentNode.insertBefore(wrap, node);
              wrap.appendChild(node);
              wrap.appendChild(btn);
            });

            let lastH = 0;
            function sendHeight() {
              const el = document.getElementById('root');
              if (!el) return;
              const h = Math.ceil(Math.max(el.scrollHeight, el.getBoundingClientRect().height));
              if (h > 0 && Math.abs(h - lastH) >= 1) {
                lastH = h;
                window.webkit.messageHandlers.zitBridge.postMessage({ type: 'height', height: h });
              }
            }

            if (typeof ResizeObserver !== 'undefined') {
              new ResizeObserver(sendHeight).observe(document.body);
            }
            document.querySelectorAll('details').forEach((d) => d.addEventListener('toggle', sendHeight));
            document.querySelectorAll('img, svg, video').forEach((m) => {
              m.addEventListener('load', sendHeight);
              m.addEventListener('error', sendHeight);
            });
            window.addEventListener('load', sendHeight);
            setTimeout(sendHeight, 40);
            setTimeout(sendHeight, 250);
            setTimeout(sendHeight, 700);
          })();
          </script>
        </body>
        </html>
        """
    }
}

private struct ReadmeWKWebViewRepresentable: UIViewRepresentable {
    let htmlDocument: String
    let owner: String
    let repo: String
    let branch: String
    @Binding var contentHeight: CGFloat
    var onOpenRelativeFile: ((String) -> Void)?
    var onOpenRoute: ((ZitRoute) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "zitBridge")
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.navigationDelegate = context.coordinator
        context.coordinator.loadedHTML = htmlDocument
        let baseURLString = (!owner.isEmpty && !repo.isEmpty)
            ? "https://github.com/\(owner)/\(repo)/blob/\(branch)/"
            : "https://github.com/"
        wv.loadHTMLString(htmlDocument, baseURL: URL(string: baseURLString))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loadedHTML != htmlDocument {
            context.coordinator.loadedHTML = htmlDocument
            let baseURLString = (!owner.isEmpty && !repo.isEmpty)
                ? "https://github.com/\(owner)/\(repo)/blob/\(branch)/"
                : "https://github.com/"
            uiView.loadHTMLString(htmlDocument, baseURL: URL(string: baseURLString))
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "zitBridge")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: ReadmeWKWebViewRepresentable
        var loadedHTML: String = ""

        init(parent: ReadmeWKWebViewRepresentable) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            if type == "height", let h = body["height"] as? Double, h > 8 {
                let next = CGFloat(h)
                if abs(parent.contentHeight - next) >= 1.5 {
                    parent.contentHeight = next
                }
            } else if type == "copy", let text = body["text"] as? String {
                UIPasteboard.general.string = text
                HapticFeedback.selection()
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            if url.absoluteString.contains("#") && url.host() == "github.com" && url.path.hasSuffix("/blob/\(parent.branch)/") {
                decisionHandler(.cancel)
                return
            }

            if let host = url.host()?.lowercased(), (host == "github.com" || host == "www.github.com") {
                let prefix = "/\(parent.owner)/\(parent.repo)/blob/\(parent.branch)/"
                if !parent.owner.isEmpty, url.path.hasPrefix(prefix) {
                    let relativePath = String(url.path.dropFirst(prefix.count))
                    if relativePath.lowercased().hasSuffix(".md"), let openMD = parent.onOpenRelativeFile {
                        openMD(relativePath)
                        decisionHandler(.cancel)
                        return
                    }
                    if !relativePath.isEmpty, let openRoute = parent.onOpenRoute {
                        openRoute(.repoCodeFile(owner: parent.owner, name: parent.repo, branch: parent.branch, path: relativePath))
                        decisionHandler(.cancel)
                        return
                    }
                }

                if let route = NativeGitHubReadmeWebView.parseGitHubURLToRoute(
                    url,
                    fallbackOwner: parent.owner,
                    fallbackRepo: parent.repo
                ), let openRoute = parent.onOpenRoute {
                    openRoute(route)
                    decisionHandler(.cancel)
                    return
                }
            }

            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }
    }
}
