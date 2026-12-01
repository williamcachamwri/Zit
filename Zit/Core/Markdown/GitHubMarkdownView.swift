import SwiftUI
import UIKit

struct GitHubMarkdownView: View {
    let markdown: String
    var collapsible: Bool = false
    var collapsedMaxHeight: CGFloat = 250

    @State private var isExpanded: Bool = false
    @State private var measuredHeight: CGFloat = 0

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case paragraph(id: Int, text: String)
        case bullet(id: Int, checked: Bool?, text: String)
        case codeBlock(id: Int, language: String?, code: String)
        case quote(id: Int, text: String)
        case divider(id: Int)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .paragraph(let id, _),
                 .bullet(let id, _, _),
                 .codeBlock(let id, _, _),
                 .quote(let id, _),
                 .divider(let id):
                id
            }
        }
    }

    private var blocks: [Block] {
        Self.parseBlocks(markdown)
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

        case .quote(_, let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(PrimerPalette.borderDefault)
                    .frame(width: 3.5)
                Text(Self.inlineAttributed(text))
                    .font(.system(size: 15))
                    .foregroundStyle(PrimerPalette.fgMuted)
            }
            .padding(.vertical, 2)

        case .codeBlock(_, let language, let code):
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text((language ?? "code").uppercased())
                        .font(ZitTypography.mono(11, weight: .semibold))
                        .foregroundStyle(PrimerPalette.fgMuted)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = code
                        HapticFeedback.selection()
                    } label: {
                        OcticonView(name: "copy", size: 14)
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .accessibilityLabel("Copy code")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(PrimerPalette.hairline.opacity(0.25))

                ScrollView(.horizontal, showsIndicators: false) {
                    Text(SyntaxHighlighter.highlightAttributedString(code))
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

        case .divider:
            Rectangle()
                .fill(PrimerPalette.hairline)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private static func parseBlocks(_ raw: String) -> [Block] {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)

        var out: [Block] = []
        var inCode = false
        var codeLang: String?
        var codeBuffer: [String] = []
        var paraBuffer: [String] = []
        var nextID = 1

        func flushPara() {
            guard !paraBuffer.isEmpty else { return }
            let joined = paraBuffer.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            paraBuffer.removeAll()
            guard !joined.isEmpty else { return }
            out.append(.paragraph(id: nextID, text: joined))
            nextID += 1
        }

        for line in cleaned.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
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

            if trimmed.isEmpty {
                flushPara()
                continue
            }

            if trimmed == "---" || trimmed == "***" {
                flushPara()
                out.append(.divider(id: nextID))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix(while: { $0 == "#" }).count
                if hashes <= 4, trimmed.dropFirst(hashes).first == " " {
                    flushPara()
                    let title = String(trimmed.dropFirst(hashes + 1))
                    out.append(.heading(id: nextID, level: hashes, text: title))
                    nextID += 1
                    continue
                }
            }

            if trimmed.hasPrefix("> ") {
                flushPara()
                out.append(.quote(id: nextID, text: String(trimmed.dropFirst(2))))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("* [x] ") {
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
        flushPara()
        if inCode && !codeBuffer.isEmpty {
            out.append(.codeBlock(id: nextID, language: codeLang, code: codeBuffer.joined(separator: "\n")))
        }
        return out
    }

    private static func inlineAttributed(_ raw: String) -> AttributedString {
        // Strip raw HTML image/br tags gracefully while preserving text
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
