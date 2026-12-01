import Foundation
import SwiftUI
import UIKit

nonisolated enum SyntaxHighlighter {
    private static let keywords: Set<String> = [
        "func", "struct", "class", "enum", "actor", "protocol", "extension", "import",
        "let", "var", "if", "else", "guard", "switch", "case", "default", "for", "while",
        "return", "throw", "throws", "try", "await", "async", "nonisolated", "private",
        "public", "internal", "static", "final", "some", "any", "where", "in", "init",
        "defer", "true", "false", "nil", "self", "Self", "fn", "pub", "impl", "mut",
        "match", "use", "mod", "crate", "const", "export", "interface", "type", "from",
        "def", "lambda", "yield", "package", "go", "select",
    ]

    static func highlightAttributedString(_ source: String) -> AttributedString {
        var result = AttributedString()
        let lines = source.components(separatedBy: "\n")

        for (lineIdx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("# ") {
                var commentAttr = AttributedString(line)
                commentAttr.foregroundColor = Color(red: 0.545, green: 0.580, blue: 0.620)
                result.append(commentAttr)
            } else {
                result.append(tokenizeLine(line))
            }
            if lineIdx + 1 < lines.count {
                result.append(AttributedString("\n"))
            }
        }
        return result
    }

    private static func tokenizeLine(_ line: String) -> AttributedString {
        var out = AttributedString()
        var index = line.startIndex

        while index < line.endIndex {
            let ch = line[index]

            // String literal
            if ch == "\"" {
                var end = line.index(after: index)
                while end < line.endIndex {
                    if line[end] == "\"" && line[line.index(before: end)] != "\\" {
                        end = line.index(after: end)
                        break
                    }
                    end = line.index(after: end)
                }
                var seg = AttributedString(String(line[index..<end]))
                seg.foregroundColor = Color(red: 0.647, green: 0.839, blue: 1.0)
                out.append(seg)
                index = end
                continue
            }

            // Attribute (@MainActor, @Observable, @concurrent)
            if ch == "@" {
                var end = line.index(after: index)
                while end < line.endIndex && (line[end].isLetter || line[end].isNumber || line[end] == "_") {
                    end = line.index(after: end)
                }
                var seg = AttributedString(String(line[index..<end]))
                seg.foregroundColor = Color(red: 0.824, green: 0.659, blue: 1.0)
                out.append(seg)
                index = end
                continue
            }

            // Identifier / Keyword / Type
            if ch.isLetter || ch == "_" {
                var end = index
                while end < line.endIndex && (line[end].isLetter || line[end].isNumber || line[end] == "_") {
                    end = line.index(after: end)
                }
                let word = String(line[index..<end])
                var seg = AttributedString(word)
                if keywords.contains(word) {
                    seg.foregroundColor = Color(red: 1.0, green: 0.482, blue: 0.447)
                } else if let first = word.first, first.isUppercase {
                    seg.foregroundColor = Color(red: 1.0, green: 0.651, blue: 0.341)
                } else {
                    seg.foregroundColor = Color(red: 0.902, green: 0.929, blue: 0.953)
                }
                out.append(seg)
                index = end
                continue
            }

            // Number
            if ch.isNumber {
                var end = index
                while end < line.endIndex && (line[end].isNumber || line[end] == "." || line[end] == "x") {
                    end = line.index(after: end)
                }
                var seg = AttributedString(String(line[index..<end]))
                seg.foregroundColor = Color(red: 0.475, green: 0.753, blue: 1.0)
                out.append(seg)
                index = end
                continue
            }

            var plain = AttributedString(String(ch))
            plain.foregroundColor = Color(red: 0.85, green: 0.88, blue: 0.92)
            out.append(plain)
            index = line.index(after: index)
        }
        return out
    }
}
