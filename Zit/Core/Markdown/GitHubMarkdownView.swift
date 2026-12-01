import SwiftUI
import UIKit
import WebKit

/// Rich GitHub Markdown renderer for fast inline comments, Copilot streaming, and issue/PR descriptions,
/// featuring Programming Language logos + full syntax highlighting on fenced code blocks, GFM tables,
/// GitHub `[!NOTE]` / `[!WARNING]` callouts, and inline images.
struct GitHubMarkdownView: View {
    let markdown: String
    var collapsible: Bool = false
    var collapsedMaxHeight: CGFloat = 250
    var baseRawURLString: String? = nil

    @State private var isExpanded: Bool = false
    @State private var copiedBlockID: Int? = nil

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

    private var shouldCollapse: Bool {
        collapsible && !isExpanded && markdown.count > 480
    }

    var body: some View {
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
                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            colors: [
                                PrimerPalette.canvasPrimary.opacity(0.0),
                                PrimerPalette.canvasPrimary.opacity(0.88),
                                PrimerPalette.canvasPrimary,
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
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Read more")
                                    .font(.system(size: 14.5, weight: .semibold))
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
            }
        }
    }

    @ViewBuilder
    private func renderBlock(_ block: Block) -> some View {
        switch block {
        case .heading(_, let level, let text):
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.inlineAttributed(text))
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
            Text(Self.inlineAttributed(text))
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
                Text(Self.inlineAttributed(text))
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
                    Text(Self.inlineAttributed(text))
                        .font(.system(size: 15))
                        .foregroundStyle(alertKind != nil ? PrimerPalette.fgDefault : PrimerPalette.fgMuted)
                }
            }
            .padding(.vertical, 2)

        case .codeBlock(let blockID, let language, let code):
            let descriptor = ProgrammingLanguageDescriptor.resolve(languageOrPath: language)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    ProgrammingLanguageIconView(descriptor: descriptor, size: 18)
                    Text(descriptor.displayName)
                        .font(ZitTypography.mono(11.5, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgDefault)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = code
                        HapticFeedback.selection()
                        copiedBlockID = blockID
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            if copiedBlockID == blockID { copiedBlockID = nil }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            OcticonView(name: copiedBlockID == blockID ? "check" : "copy", size: 13)
                            if copiedBlockID == blockID {
                                Text("Copied")
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                        .foregroundStyle(copiedBlockID == blockID ? PrimerPalette.fgOpen : PrimerPalette.fgMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy code")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(PrimerPalette.hairline.opacity(0.28))

                ScrollView(.horizontal, showsIndicators: false) {
                    Text(SyntaxHighlighter.highlightAttributedString(code, language: language))
                        .font(ZitTypography.mono(12.5))
                        .padding(12)
                        .textSelection(.enabled)
                }
            }
            .background(PrimerPalette.canvasCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(PrimerPalette.hairline, lineWidth: 0.8)
            )

        case .table(_, let headers, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { idx, header in
                            Text(Self.inlineAttributed(header))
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
                                Text(Self.inlineAttributed(cell))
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
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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

            // Markdown table row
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

            // Extract standalone image lines (`![alt](url)` or `<img src="...">`)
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

    private static func inlineAttributed(_ raw: String) -> AttributedString {
        let sanitized = raw
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: #"<img[^>]*alt="([^"]*)"[^>]*>"#, with: "[$1]", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)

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

/// 100% IPA-identical GitHub README & Markdown HTML renderer (`GitHubMarkdown.framework` architecture):
/// Renders GitHub's official GFM HTML (`Accept: application/vnd.github.html+json`) with:
/// - Centered HTML `<div align="center">`, `<picture>`, rounded app icons, inline SVG shields.io badges (`photo_5_2026-12-01_01-37-59.jpg`)
/// - Full GitHub PrettyLights syntax highlighting + injected Programming Language logo badges & Copy buttons on every code block
/// - Automatic relative image resolution (`Docs/qipao-rounded.png` -> `https://raw.githubusercontent.com/{owner}/{repo}/{branch}/...`)
/// - Seamless relative Markdown link routing (`README.zh-TW.md`, `README.en.md`, `/owner/repo/issues/1`, etc.)
struct NativeGitHubReadmeWebView: View {
    let htmlBody: String
    let owner: String
    let repo: String
    let branch: String
    var directoryPath: String = ""
    var onOpenRelativeFile: ((String) -> Void)? = nil
    var onOpenRoute: ((ZitRoute) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var contentHeight: CGFloat = 220

    var body: some View {
        ReadmeWKWebViewRepresentable(
            htmlDocument: Self.buildDocument(
                bodyHTML: htmlBody,
                owner: owner,
                repo: repo,
                branch: branch,
                directoryPath: directoryPath,
                isDark: colorScheme == .dark
            ),
            owner: owner,
            repo: repo,
            branch: branch,
            contentHeight: $contentHeight,
            onOpenRelativeFile: onOpenRelativeFile,
            onOpenRoute: onOpenRoute
        )
        .frame(height: max(contentHeight, 80))
    }

    static func buildDocument(
        bodyHTML: String,
        owner: String,
        repo: String,
        branch: String,
        directoryPath: String,
        isDark: Bool
    ) -> String {
        let cleanDir = directoryPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let rawPrefix = cleanDir.isEmpty
            ? "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)"
            : "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(cleanDir)"

        // Rewrite relative img src="..." and source srcset="..." to raw.githubusercontent.com
        var processed = bodyHTML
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

        let bg = "transparent"
        let fg = isDark ? "#f0f6fc" : "#1f2328"
        let fgMuted = isDark ? "#9198a1" : "#59636e"
        let link = isDark ? "#4493f8" : "#0969da"
        let border = isDark ? "#30363d" : "#d1d9e0"
        let codeBg = isDark ? "#151b23" : "#f6f8fa"
        let inlineCodeBg = isDark ? "rgba(101,108,118,0.28)" : "rgba(129,139,152,0.16)"
        let tableAltBg = isDark ? "#0d1117" : "#f6f8fa"

        let syntaxCSS = isDark ? """
        .pl-c { color: #9198a1; }
        .pl-c1, .pl-s .pl-v { color: #79c0ff; }
        .pl-e, .pl-en { color: #d2a8ff; }
        .pl-smi, .pl-s .pl-s1 { color: #f0f6fc; }
        .pl-ent { color: #7ee787; }
        .pl-k { color: #ff7b72; font-weight: 600; }
        .pl-s, .pl-pds, .pl-s .pl-pse .pl-s1, .pl-sr { color: #a5d6ff; }
        .pl-v, .pl-smw { color: #ffa657; }
        .pl-mh, .pl-mh .pl-en, .pl-ms { font-weight: 700; color: #79c0ff; }
        .pl-mi { font-style: italic; color: #f0f6fc; }
        .pl-mb { font-weight: 700; color: #f0f6fc; }
        .pl-md { color: #ffdcd7; background-color: #67060c; }
        .pl-mi1 { color: #aff5b4; background-color: #033a16; }
        """ : """
        .pl-c { color: #59636e; }
        .pl-c1, .pl-s .pl-v { color: #0550ae; }
        .pl-e, .pl-en { color: #6639ba; }
        .pl-smi, .pl-s .pl-s1 { color: #1f2328; }
        .pl-ent { color: #116329; }
        .pl-k { color: #cf222e; font-weight: 600; }
        .pl-s, .pl-pds, .pl-s .pl-pse .pl-s1, .pl-sr { color: #0a3069; }
        .pl-v, .pl-smw { color: #953800; }
        """

        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
          * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
          html, body {
            margin: 0; padding: 0;
            background: \(bg);
            color: \(fg);
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
            font-size: 16px;
            line-height: 1.55;
            word-wrap: break-word;
            overflow-x: hidden;
          }
          .markdown-body { padding: 4px 16px 20px 16px; }
          a { color: \(link); text-decoration: none; }
          a.anchor, svg.octicon-link { display: none !important; }
          h1, h2, h3, h4, h5, h6 {
            margin-top: 22px; margin-bottom: 12px;
            font-weight: 700; line-height: 1.25; color: \(fg);
          }
          .markdown-heading h1, h1 { font-size: 24px; padding-bottom: 10px; border-bottom: 1px solid \(border); }
          .markdown-heading h2, h2 { font-size: 20px; padding-bottom: 8px; border-bottom: 1px solid \(border); }
          .markdown-heading h3, h3 { font-size: 17px; }
          p, blockquote, ul, ol, dl, table, pre, details { margin-top: 0; margin-bottom: 14px; }
          div[align="center"], p[align="center"] { text-align: center; }
          img { max-width: 100%; height: auto; border-radius: 6px; vertical-align: middle; }
          p img { margin: 2px 2px; }
          hr { height: 1px; border: 0; background: \(border); margin: 20px 0; }
          blockquote {
            margin-left: 0; padding: 2px 14px;
            color: \(fgMuted); border-left: 3.5px solid \(border);
          }
          code, tt {
            font-family: ui-monospace, "SF Mono", Menlo, monospace;
            font-size: 86%;
            padding: 2px 6px;
            border-radius: 6px;
            background: \(inlineCodeBg);
          }
          pre {
            font-family: ui-monospace, "SF Mono", Menlo, monospace;
            font-size: 13px;
            line-height: 1.48;
            overflow-x: auto;
            padding: 12px 14px;
            background: \(codeBg);
            border-radius: 0 0 10px 10px;
            margin: 0;
          }
          pre code { background: transparent; padding: 0; font-size: 13px; }
          .zit-code-card {
            border: 1px solid \(border);
            border-radius: 10px;
            overflow: hidden;
            margin-bottom: 14px;
            background: \(codeBg);
          }
          .zit-code-header {
            display: flex; align-items: center; justify-content: space-between;
            padding: 7px 12px;
            border-bottom: 1px solid \(border);
            background: rgba(127,135,148,0.10);
            font-size: 12px; font-weight: 600;
            color: \(fgMuted);
          }
          .zit-lang-chip {
            display: inline-flex; align-items: center; gap: 7px; color: \(fg);
          }
          .zit-lang-logo {
            display: inline-flex; align-items: center; justify-content: center;
            min-width: 20px; height: 20px; padding: 0 4px;
            border-radius: 5px; font-size: 10px; font-weight: 800;
            font-family: -apple-system, sans-serif;
          }
          .zit-copy-btn {
            background: none; border: 1px solid \(border); color: \(fgMuted);
            border-radius: 6px; padding: 2px 8px; font-size: 11px; font-weight: 600;
          }
          table {
            display: block; width: 100%; overflow-x: auto;
            border-collapse: collapse; border-spacing: 0;
          }
          table th, table td {
            padding: 8px 12px; border: 1px solid \(border); font-size: 14px;
          }
          table th { font-weight: 600; background: \(codeBg); }
          table tr:nth-child(2n) { background: \(tableAltBg); }
          ul, ol { padding-left: 22px; }
          li + li { margin-top: 4px; }
          .markdown-alert {
            padding: 10px 14px; margin-bottom: 14px;
            border-left: 4px solid \(link); border-radius: 6px; background: \(codeBg);
          }
          .markdown-alert-title { display: flex; align-items: center; gap: 6px; font-weight: 700; margin-bottom: 4px; }
          \(syntaxCSS)
        </style>
        </head>
        <body>
          <div class="markdown-body" id="root">\(processed)</div>
          <script>
          (function() {
            const LANG_META = {
              swift: { name: 'Swift', badge: 'SW', bg: '#F05138', fg: '#fff' },
              rust: { name: 'Rust', badge: 'RS', bg: '#DEA584', fg: '#111' },
              rs: { name: 'Rust', badge: 'RS', bg: '#DEA584', fg: '#111' },
              ts: { name: 'TypeScript', badge: 'TS', bg: '#3178C6', fg: '#fff' },
              typescript: { name: 'TypeScript', badge: 'TS', bg: '#3178C6', fg: '#fff' },
              js: { name: 'JavaScript', badge: 'JS', bg: '#F7DF1E', fg: '#111' },
              javascript: { name: 'JavaScript', badge: 'JS', bg: '#F7DF1E', fg: '#111' },
              py: { name: 'Python', badge: 'PY', bg: '#3776AB', fg: '#fff' },
              python: { name: 'Python', badge: 'PY', bg: '#3776AB', fg: '#fff' },
              go: { name: 'Go', badge: 'GO', bg: '#00ADD8', fg: '#111' },
              shell: { name: 'Shell', badge: '$_', bg: '#3FB950', fg: '#111' },
              sh: { name: 'Shell', badge: '$_', bg: '#3FB950', fg: '#111' },
              bash: { name: 'Bash', badge: '$_', bg: '#3FB950', fg: '#111' },
              zsh: { name: 'Zsh', badge: '$_', bg: '#3FB950', fg: '#111' },
              json: { name: 'JSON', badge: '{}', bg: '#F2A900', fg: '#111' },
              yaml: { name: 'YAML', badge: 'YML', bg: '#CB171E', fg: '#fff' },
              yml: { name: 'YAML', badge: 'YML', bg: '#CB171E', fg: '#fff' },
              toml: { name: 'TOML', badge: 'TML', bg: '#9C4221', fg: '#fff' },
              c: { name: 'C', badge: 'C', bg: '#555555', fg: '#fff' },
              cpp: { name: 'C++', badge: 'C+', bg: '#F34B7D', fg: '#fff' },
              java: { name: 'Java', badge: 'JV', bg: '#B07219', fg: '#fff' },
              kotlin: { name: 'Kotlin', badge: 'KT', bg: '#A97BFF', fg: '#111' },
              html: { name: 'HTML', badge: '<>', bg: '#E34F26', fg: '#fff' },
              css: { name: 'CSS', badge: 'CSS', bg: '#563D7C', fg: '#fff' },
              sql: { name: 'SQL', badge: 'SQL', bg: '#E38C00', fg: '#111' },
              diff: { name: 'Diff', badge: '±', bg: '#8B949E', fg: '#fff' }
            };

            document.querySelectorAll('div.highlight, pre').forEach((node) => {
              if (node.closest('.zit-code-card')) return;
              const isHighlightDiv = node.classList && node.classList.contains('highlight');
              if (!isHighlightDiv && node.parentElement && node.parentElement.classList.contains('highlight')) return;

              let langKey = 'code';
              const cls = (node.className || '') + ' ' + ((node.querySelector('code') || {}).className || '');
              const m = cls.match(/highlight-source-([a-z0-9_+-]+)|language-([a-z0-9_+-]+)/i);
              if (m) langKey = (m[1] || m[2] || 'code').toLowerCase();
              const meta = LANG_META[langKey] || {
                name: langKey === 'code' ? 'Code' : langKey.toUpperCase(),
                badge: langKey === 'code' ? '</>' : langKey.slice(0, 3).toUpperCase(),
                bg: '#58A6FF', fg: '#fff'
              };

              const card = document.createElement('div');
              card.className = 'zit-code-card';
              const header = document.createElement('div');
              header.className = 'zit-code-header';
              header.innerHTML = `<span class="zit-lang-chip"><span class="zit-lang-logo" style="background:${meta.bg};color:${meta.fg}">${meta.badge}</span><span>${meta.name}</span></span>`;

              const btn = document.createElement('button');
              btn.className = 'zit-copy-btn';
              btn.textContent = 'Copy';
              btn.onclick = () => {
                const raw = node.innerText || '';
                window.webkit.messageHandlers.zitBridge.postMessage({ type: 'copy', text: raw });
                btn.textContent = 'Copied';
                setTimeout(() => { btn.textContent = 'Copy'; }, 1400);
              };
              header.appendChild(btn);

              node.parentNode.insertBefore(card, node);
              card.appendChild(header);
              card.appendChild(node);
            });

            function sendHeight() {
              const h = Math.ceil(document.getElementById('root').getBoundingClientRect().height);
              window.webkit.messageHandlers.zitBridge.postMessage({ type: 'height', height: h });
            }

            if (typeof ResizeObserver !== 'undefined') {
              new ResizeObserver(sendHeight).observe(document.getElementById('root'));
            }
            document.querySelectorAll('img').forEach((img) => {
              img.addEventListener('load', sendHeight);
              img.addEventListener('error', sendHeight);
            });
            window.addEventListener('load', sendHeight);
            setTimeout(sendHeight, 60);
            setTimeout(sendHeight, 350);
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
        wv.loadHTMLString(htmlDocument, baseURL: URL(string: "https://github.com/\(owner)/\(repo)/blob/\(branch)/"))
        return wv
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loadedHTML != htmlDocument {
            context.coordinator.loadedHTML = htmlDocument
            webView.loadHTMLString(htmlDocument, baseURL: URL(string: "https://github.com/\(owner)/\(repo)/blob/\(branch)/"))
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "zitBridge")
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
            if type == "height", let h = body["height"] as? CGFloat, h > 0 {
                if abs(parent.contentHeight - h) > 2 {
                    parent.contentHeight = h
                }
            } else if type == "copy", let text = body["text"] as? String {
                UIPasteboard.general.string = text
                HapticFeedback.selection()
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                handleLinkTap(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        private func handleLinkTap(_ url: URL) {
            let host = (url.host() ?? "").lowercased()
            if host == "github.com" || host.isEmpty {
                let comps = url.pathComponents.filter { $0 != "/" }
                // /owner/repo/blob/branch/path...
                if comps.count >= 5 && (comps[2] == "blob" || comps[2] == "tree") {
                    let fileOwner = comps[0]
                    let fileRepo = comps[1]
                    let fileRef = comps[3]
                    let subPath = comps.dropFirst(4).joined(separator: "/")
                    if fileOwner.caseInsensitiveCompare(parent.owner) == .orderedSame &&
                       fileRepo.caseInsensitiveCompare(parent.repo) == .orderedSame &&
                       subPath.lowercased().hasSuffix(".md"),
                       let onOpenRelativeFile = parent.onOpenRelativeFile {
                        onOpenRelativeFile(subPath)
                        return
                    }
                    if comps[2] == "tree" {
                        parent.onOpenRoute?(.repoFileTree(owner: fileOwner, name: fileRepo, branch: fileRef, path: subPath))
                    } else {
                        parent.onOpenRoute?(.repoCodeFile(owner: fileOwner, name: fileRepo, branch: fileRef, path: subPath))
                    }
                    return
                }
                if comps.count == 3 && comps[2] == "releases" {
                    parent.onOpenRoute?(.repoReleases(owner: comps[0], name: comps[1]))
                    return
                }
                if comps.count == 4 && comps[2] == "issues", let num = Int(comps[3]) {
                    parent.onOpenRoute?(.issueDetail(owner: comps[0], repo: comps[1], number: num))
                    return
                }
                if comps.count == 4 && comps[2] == "pull", let num = Int(comps[3]) {
                    parent.onOpenRoute?(.pullRequestDetail(owner: comps[0], repo: comps[1], number: num))
                    return
                }
                if comps.count == 2 {
                    parent.onOpenRoute?(.repositoryDetail(owner: comps[0], name: comps[1]))
                    return
                }
            }
            UIApplication.shared.open(url)
        }
    }
}
