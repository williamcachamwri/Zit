import Foundation
import SwiftUI
import UIKit

nonisolated enum SyntaxHighlighter {
    private static let keywords: Set<String> = [
        // Swift / Apple
        "func", "struct", "class", "enum", "actor", "protocol", "extension", "import",
        "let", "var", "if", "else", "guard", "switch", "case", "default", "for", "while",
        "repeat", "do", "catch", "return", "throw", "throws", "rethrows", "try", "await",
        "async", "nonisolated", "isolated", "sending", "borrowing", "consuming", "inout",
        "private", "fileprivate", "public", "internal", "open", "package", "static", "final",
        "override", "mutating", "some", "any", "where", "in", "init", "deinit", "subscript",
        "typealias", "associatedtype", "defer", "true", "false", "nil", "self", "Self", "super",
        // Rust
        "fn", "pub", "impl", "mut", "match", "use", "mod", "crate", "trait", "dyn", "move",
        "unsafe", "extern", "ref", "loop", "break", "continue", "as",
        // TypeScript / JavaScript
        "const", "export", "interface", "type", "from", "function", "new", "this", "typeof",
        "instanceof", "keyof", "readonly", "implements", "extends", "null", "undefined", "void",
        // Python
        "def", "lambda", "yield", "with", "pass", "raise", "except", "finally", "elif",
        "global", "nonlocal", "True", "False", "None", "and", "or", "not", "is",
        // Go / C / C++ / Java / Kotlin / SQL
        "go", "select", "chan", "map", "range", "fallthrough",
        "int", "float", "double", "char", "bool", "auto", "constexpr", "namespace", "template",
        "typename", "virtual", "nullptr", "sizeof", "include", "define", "pragma",
        "val", "when", "object", "companion", "data", "sealed", "suspend",
        "SELECT", "FROM", "WHERE", "INSERT", "INTO", "UPDATE", "DELETE", "JOIN", "LEFT",
        "INNER", "GROUP", "BY", "ORDER", "LIMIT", "CREATE", "TABLE", "INDEX", "PRIMARY", "KEY",
    ]

    static func highlightAttributedString(_ source: String, language: String? = nil) -> AttributedString {
        var result = AttributedString()
        let lines = source.components(separatedBy: "\n")
        let lang = (language ?? "").lowercased()
        var inBlockComment = false

        for (lineIdx, line) in lines.enumerated() {
            result.append(tokenizeSwiftUILine(line, language: lang, inBlockComment: &inBlockComment))
            if lineIdx + 1 < lines.count {
                result.append(AttributedString("\n"))
            }
        }
        return result
    }

    static func highlightUIKitLine(_ line: String, language: String? = nil, fontSize: CGFloat = 12.5) -> NSAttributedString {
        let baseFont = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let boldFont = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold)
        let out = NSMutableAttributedString()
        let lang = (language ?? "").lowercased()
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        let colorComment = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.545, green: 0.580, blue: 0.620, alpha: 1) : UIColor(red: 0.341, green: 0.376, blue: 0.416, alpha: 1) }
        let colorKeyword = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 1.0, green: 0.482, blue: 0.447, alpha: 1) : UIColor(red: 0.812, green: 0.133, blue: 0.180, alpha: 1) }
        let colorType = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 1.0, green: 0.651, blue: 0.341, alpha: 1) : UIColor(red: 0.584, green: 0.220, blue: 0.0, alpha: 1) }
        let colorString = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.647, green: 0.839, blue: 1.0, alpha: 1) : UIColor(red: 0.039, green: 0.188, blue: 0.412, alpha: 1) }
        let colorAttr = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.824, green: 0.659, blue: 1.0, alpha: 1) : UIColor(red: 0.510, green: 0.314, blue: 0.875, alpha: 1) }
        let colorNumber = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.475, green: 0.753, blue: 1.0, alpha: 1) : UIColor(red: 0.020, green: 0.314, blue: 0.682, alpha: 1) }
        let colorFunc = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.824, green: 0.659, blue: 1.0, alpha: 1) : UIColor(red: 0.435, green: 0.259, blue: 0.757, alpha: 1) }
        let colorPlain = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.902, green: 0.929, blue: 0.953, alpha: 1) : UIColor(red: 0.122, green: 0.137, blue: 0.157, alpha: 1) }

        if line.isEmpty {
            return NSAttributedString(string: " ", attributes: [.font: baseFont, .foregroundColor: colorPlain])
        }

        if trimmed.hasPrefix("//") || (trimmed.hasPrefix("#") && !trimmed.hasPrefix("#include") && !trimmed.hasPrefix("#define") && !trimmed.hasPrefix("#pragma") && !trimmed.hasPrefix("#[") && !trimmed.hasPrefix("#!")) && (lang != "markdown" && lang != "md") {
            return NSAttributedString(string: line, attributes: [.font: baseFont, .foregroundColor: colorComment])
        }

        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]

            // Inline `//` comment
            if ch == "/", line.index(after: index) < line.endIndex, line[line.index(after: index)] == "/" {
                let rest = String(line[index...])
                out.append(NSAttributedString(string: rest, attributes: [.font: baseFont, .foregroundColor: colorComment]))
                break
            }

            // String literals ("..." or '...')
            if ch == "\"" || ch == "'" || ch == "`" {
                let quote = ch
                var end = line.index(after: index)
                while end < line.endIndex {
                    if line[end] == quote && line[line.index(before: end)] != "\\" {
                        end = line.index(after: end)
                        break
                    }
                    end = line.index(after: end)
                }
                let seg = String(line[index..<end])
                out.append(NSAttributedString(string: seg, attributes: [.font: baseFont, .foregroundColor: colorString]))
                index = end
                continue
            }

            // Attributes / Macros (`@MainActor`, `#[derive]`, `#include`)
            if ch == "@" || ch == "#" {
                var end = line.index(after: index)
                while end < line.endIndex && (line[end].isLetter || line[end].isNumber || line[end] == "_" || line[end] == "[") {
                    end = line.index(after: end)
                }
                if end > line.index(after: index) {
                    let seg = String(line[index..<end])
                    out.append(NSAttributedString(string: seg, attributes: [.font: baseFont, .foregroundColor: colorAttr]))
                    index = end
                    continue
                }
            }

            // Identifiers, Keywords, Types, Function Calls
            if ch.isLetter || ch == "_" {
                var end = index
                while end < line.endIndex && (line[end].isLetter || line[end].isNumber || line[end] == "_") {
                    end = line.index(after: end)
                }
                let word = String(line[index..<end])
                let nextChar: Character? = end < line.endIndex ? line[end] : nil
                if keywords.contains(word) {
                    out.append(NSAttributedString(string: word, attributes: [.font: boldFont, .foregroundColor: colorKeyword]))
                } else if let first = word.first, first.isUppercase {
                    out.append(NSAttributedString(string: word, attributes: [.font: baseFont, .foregroundColor: colorType]))
                } else if nextChar == "(" {
                    out.append(NSAttributedString(string: word, attributes: [.font: baseFont, .foregroundColor: colorFunc]))
                } else if nextChar == ":" && (lang == "yaml" || lang == "yml" || lang == "toml" || lang == "json") {
                    out.append(NSAttributedString(string: word, attributes: [.font: boldFont, .foregroundColor: colorNumber]))
                } else {
                    out.append(NSAttributedString(string: word, attributes: [.font: baseFont, .foregroundColor: colorPlain]))
                }
                index = end
                continue
            }

            // Numbers
            if ch.isNumber {
                var end = index
                while end < line.endIndex && (line[end].isNumber || line[end] == "." || line[end] == "x" || line[end] == "_" || ("a"..."f").contains(line[end]) || ("A"..."F").contains(line[end])) {
                    end = line.index(after: end)
                }
                let seg = String(line[index..<end])
                out.append(NSAttributedString(string: seg, attributes: [.font: baseFont, .foregroundColor: colorNumber]))
                index = end
                continue
            }

            out.append(NSAttributedString(string: String(ch), attributes: [.font: baseFont, .foregroundColor: colorPlain]))
            index = line.index(after: index)
        }

        return out
    }

    private static func tokenizeSwiftUILine(_ line: String, language: String, inBlockComment: inout Bool) -> AttributedString {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if inBlockComment {
            var seg = AttributedString(line)
            seg.foregroundColor = Color(red: 0.545, green: 0.580, blue: 0.620)
            if trimmed.contains("*/") { inBlockComment = false }
            return seg
        }
        if trimmed.hasPrefix("/*") {
            if !trimmed.contains("*/") { inBlockComment = true }
            var seg = AttributedString(line)
            seg.foregroundColor = Color(red: 0.545, green: 0.580, blue: 0.620)
            return seg
        }
        if trimmed.hasPrefix("//") || (trimmed.hasPrefix("#") && !trimmed.hasPrefix("#include") && !trimmed.hasPrefix("#define") && !trimmed.hasPrefix("#[") && language != "markdown") {
            var commentAttr = AttributedString(line)
            commentAttr.foregroundColor = Color(red: 0.545, green: 0.580, blue: 0.620)
            return commentAttr
        }

        var out = AttributedString()
        var index = line.startIndex

        while index < line.endIndex {
            let ch = line[index]

            if ch == "/", line.index(after: index) < line.endIndex, line[line.index(after: index)] == "/" {
                var seg = AttributedString(String(line[index...]))
                seg.foregroundColor = Color(red: 0.545, green: 0.580, blue: 0.620)
                out.append(seg)
                break
            }

            if ch == "\"" || ch == "'" || ch == "`" {
                let quote = ch
                var end = line.index(after: index)
                while end < line.endIndex {
                    if line[end] == quote && line[line.index(before: end)] != "\\" {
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

            if ch == "@" || ch == "#" {
                var end = line.index(after: index)
                while end < line.endIndex && (line[end].isLetter || line[end].isNumber || line[end] == "_" || line[end] == "[") {
                    end = line.index(after: end)
                }
                if end > line.index(after: index) {
                    var seg = AttributedString(String(line[index..<end]))
                    seg.foregroundColor = Color(red: 0.824, green: 0.659, blue: 1.0)
                    out.append(seg)
                    index = end
                    continue
                }
            }

            if ch.isLetter || ch == "_" {
                var end = index
                while end < line.endIndex && (line[end].isLetter || line[end].isNumber || line[end] == "_") {
                    end = line.index(after: end)
                }
                let word = String(line[index..<end])
                let nextChar: Character? = end < line.endIndex ? line[end] : nil
                var seg = AttributedString(word)
                if keywords.contains(word) {
                    seg.foregroundColor = Color(red: 1.0, green: 0.482, blue: 0.447)
                } else if let first = word.first, first.isUppercase {
                    seg.foregroundColor = Color(red: 1.0, green: 0.651, blue: 0.341)
                } else if nextChar == "(" {
                    seg.foregroundColor = Color(red: 0.824, green: 0.659, blue: 1.0)
                } else {
                    seg.foregroundColor = Color(red: 0.902, green: 0.929, blue: 0.953)
                }
                out.append(seg)
                index = end
                continue
            }

            if ch.isNumber {
                var end = index
                while end < line.endIndex && (line[end].isNumber || line[end] == "." || line[end] == "x" || line[end] == "_") {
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
