import SwiftUI

nonisolated struct ProgrammingLanguageDescriptor: Sendable, Hashable {
    let id: String
    let displayName: String
    let badgeText: String
    let sfSymbol: String?
    let colorHex: String
    let darkForegroundOnBadge: Bool

    static func resolve(languageOrPath raw: String?) -> ProgrammingLanguageDescriptor {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Self.genericCode
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let filename = (lower as NSString).lastPathComponent
        let ext = (filename as NSString).pathExtension

        // Special filenames
        switch filename {
        case "package.swift":
            return swift
        case "cargo.toml", "cargo.lock":
            return rust
        case "dockerfile", "containerfile":
            return docker
        case "makefile", "cmakelists.txt":
            return shell
        case "gemfile", "rakefile", "podfile", "fastfile":
            return ruby
        case "package.json", "tsconfig.json":
            return json
        default:
            break
        }

        let key = ext.isEmpty ? lower : ext
        switch key {
        case "swift":
            return swift
        case "rs", "rust":
            return rust
        case "ts", "tsx", "typescript":
            return typescript
        case "js", "jsx", "mjs", "cjs", "javascript":
            return javascript
        case "py", "pyi", "python":
            return python
        case "go", "golang":
            return go
        case "c", "h":
            return cLang
        case "cpp", "cc", "cxx", "hpp", "hxx", "c++":
            return cpp
        case "m", "mm", "objc", "objective-c":
            return objc
        case "cs", "csharp", "c#":
            return csharp
        case "java":
            return java
        case "kt", "kts", "kotlin":
            return kotlin
        case "rb", "ruby":
            return ruby
        case "php":
            return php
        case "html", "htm":
            return html
        case "css", "scss", "sass", "less":
            return css
        case "sh", "bash", "zsh", "fish", "shell", "console":
            return shell
        case "json", "jsonc", "jsonl":
            return json
        case "yml", "yaml":
            return yaml
        case "toml", "ini", "cfg":
            return toml
        case "md", "mdx", "markdown":
            return markdown
        case "sql", "pgsql", "sqlite":
            return sql
        case "xml", "plist", "svg", "xcodeproj", "pbxproj":
            return xml
        case "zig":
            return zig
        case "dart":
            return dart
        case "lua":
            return lua
        case "ex", "exs", "elixir":
            return elixir
        case " graphql", "graphql", "gql":
            return graphql
        case "vue":
            return vue
        case "svelte":
            return svelte
        case "dockerfile", "docker":
            return docker
        case "diff", "patch":
            return diff
        default:
            return ProgrammingLanguageDescriptor(
                id: key,
                displayName: ext.isEmpty ? trimmed.capitalized : ext.uppercased(),
                badgeText: String((ext.isEmpty ? trimmed : ext).prefix(3)).uppercased(),
                sfSymbol: nil,
                colorHex: "58a6ff",
                darkForegroundOnBadge: false
            )
        }
    }

    static let swift = ProgrammingLanguageDescriptor(id: "swift", displayName: "Swift", badgeText: "SW", sfSymbol: "swift", colorHex: "F05138", darkForegroundOnBadge: false)
    static let rust = ProgrammingLanguageDescriptor(id: "rust", displayName: "Rust", badgeText: "RS", sfSymbol: "gearshape.fill", colorHex: "DEA584", darkForegroundOnBadge: true)
    static let typescript = ProgrammingLanguageDescriptor(id: "typescript", displayName: "TypeScript", badgeText: "TS", sfSymbol: nil, colorHex: "3178C6", darkForegroundOnBadge: false)
    static let javascript = ProgrammingLanguageDescriptor(id: "javascript", displayName: "JavaScript", badgeText: "JS", sfSymbol: nil, colorHex: "F7DF1E", darkForegroundOnBadge: true)
    static let python = ProgrammingLanguageDescriptor(id: "python", displayName: "Python", badgeText: "PY", sfSymbol: nil, colorHex: "3776AB", darkForegroundOnBadge: false)
    static let go = ProgrammingLanguageDescriptor(id: "go", displayName: "Go", badgeText: "GO", sfSymbol: nil, colorHex: "00ADD8", darkForegroundOnBadge: true)
    static let cLang = ProgrammingLanguageDescriptor(id: "c", displayName: "C", badgeText: "C", sfSymbol: nil, colorHex: "555555", darkForegroundOnBadge: false)
    static let cpp = ProgrammingLanguageDescriptor(id: "cpp", displayName: "C++", badgeText: "C+", sfSymbol: nil, colorHex: "F34B7D", darkForegroundOnBadge: false)
    static let objc = ProgrammingLanguageDescriptor(id: "objc", displayName: "Objective-C", badgeText: "OC", sfSymbol: nil, colorHex: "438EFF", darkForegroundOnBadge: false)
    static let csharp = ProgrammingLanguageDescriptor(id: "csharp", displayName: "C#", badgeText: "C#", sfSymbol: nil, colorHex: "178600", darkForegroundOnBadge: false)
    static let java = ProgrammingLanguageDescriptor(id: "java", displayName: "Java", badgeText: "JV", sfSymbol: "cup.and.saucer.fill", colorHex: "B07219", darkForegroundOnBadge: false)
    static let kotlin = ProgrammingLanguageDescriptor(id: "kotlin", displayName: "Kotlin", badgeText: "KT", sfSymbol: nil, colorHex: "A97BFF", darkForegroundOnBadge: true)
    static let ruby = ProgrammingLanguageDescriptor(id: "ruby", displayName: "Ruby", badgeText: "RB", sfSymbol: "suit.diamond.fill", colorHex: "CC342D", darkForegroundOnBadge: false)
    static let php = ProgrammingLanguageDescriptor(id: "php", displayName: "PHP", badgeText: "PHP", sfSymbol: nil, colorHex: "777BB4", darkForegroundOnBadge: false)
    static let html = ProgrammingLanguageDescriptor(id: "html", displayName: "HTML", badgeText: "<>", sfSymbol: nil, colorHex: "E34F26", darkForegroundOnBadge: false)
    static let css = ProgrammingLanguageDescriptor(id: "css", displayName: "CSS", badgeText: "CSS", sfSymbol: nil, colorHex: "563D7C", darkForegroundOnBadge: false)
    static let shell = ProgrammingLanguageDescriptor(id: "shell", displayName: "Shell", badgeText: "$_", sfSymbol: "terminal.fill", colorHex: "3FB950", darkForegroundOnBadge: true)
    static let json = ProgrammingLanguageDescriptor(id: "json", displayName: "JSON", badgeText: "{}", sfSymbol: "curlybraces", colorHex: "F2A900", darkForegroundOnBadge: true)
    static let yaml = ProgrammingLanguageDescriptor(id: "yaml", displayName: "YAML", badgeText: "YML", sfSymbol: nil, colorHex: "CB171E", darkForegroundOnBadge: false)
    static let toml = ProgrammingLanguageDescriptor(id: "toml", displayName: "TOML", badgeText: "TML", sfSymbol: nil, colorHex: "9C4221", darkForegroundOnBadge: false)
    static let markdown = ProgrammingLanguageDescriptor(id: "markdown", displayName: "Markdown", badgeText: "MD", sfSymbol: "text.document.fill", colorHex: "083FA1", darkForegroundOnBadge: false)
    static let sql = ProgrammingLanguageDescriptor(id: "sql", displayName: "SQL", badgeText: "SQL", sfSymbol: "cylinder.split.1x2.fill", colorHex: "E38C00", darkForegroundOnBadge: true)
    static let xml = ProgrammingLanguageDescriptor(id: "xml", displayName: "XML", badgeText: "XML", sfSymbol: "chevron.left.forwardslash.chevron.right", colorHex: "0060AC", darkForegroundOnBadge: false)
    static let zig = ProgrammingLanguageDescriptor(id: "zig", displayName: "Zig", badgeText: "ZIG", sfSymbol: "bolt.fill", colorHex: "F7A41D", darkForegroundOnBadge: true)
    static let dart = ProgrammingLanguageDescriptor(id: "dart", displayName: "Dart", badgeText: "DT", sfSymbol: nil, colorHex: "00B4AB", darkForegroundOnBadge: true)
    static let lua = ProgrammingLanguageDescriptor(id: "lua", displayName: "Lua", badgeText: "LUA", sfSymbol: "moon.stars.fill", colorHex: "000080", darkForegroundOnBadge: false)
    static let elixir = ProgrammingLanguageDescriptor(id: "elixir", displayName: "Elixir", badgeText: "EX", sfSymbol: "drop.fill", colorHex: "6E4A7E", darkForegroundOnBadge: false)
    static let graphql = ProgrammingLanguageDescriptor(id: "graphql", displayName: "GraphQL", badgeText: "GQL", sfSymbol: "hexagon.fill", colorHex: "E10098", darkForegroundOnBadge: false)
    static let vue = ProgrammingLanguageDescriptor(id: "vue", displayName: "Vue", badgeText: "VUE", sfSymbol: nil, colorHex: "41B883", darkForegroundOnBadge: true)
    static let svelte = ProgrammingLanguageDescriptor(id: "svelte", displayName: "Svelte", badgeText: "SV", sfSymbol: nil, colorHex: "FF3E00", darkForegroundOnBadge: false)
    static let docker = ProgrammingLanguageDescriptor(id: "docker", displayName: "Dockerfile", badgeText: "DKR", sfSymbol: "shippingbox.fill", colorHex: "2496ED", darkForegroundOnBadge: false)
    static let diff = ProgrammingLanguageDescriptor(id: "diff", displayName: "Diff", badgeText: "±", sfSymbol: nil, colorHex: "8B949E", darkForegroundOnBadge: false)
    static let genericCode = ProgrammingLanguageDescriptor(id: "code", displayName: "Code", badgeText: "</>", sfSymbol: "chevron.left.forwardslash.chevron.right", colorHex: "6E7681", darkForegroundOnBadge: false)
}

/// Renders the official brand logo badge of a programming language (e.g., Swift bird, Rust gear, TS/JS/PY/GO/RS tiles).
struct ProgrammingLanguageIconView: View {
    let descriptor: ProgrammingLanguageDescriptor
    var size: CGFloat = 20

    init(languageOrPath: String?, size: CGFloat = 20) {
        self.descriptor = ProgrammingLanguageDescriptor.resolve(languageOrPath: languageOrPath)
        self.size = size
    }

    init(descriptor: ProgrammingLanguageDescriptor, size: CGFloat = 20) {
        self.descriptor = descriptor
        self.size = size
    }

    var body: some View {
        let bg = Color(hex: descriptor.colorHex) ?? PrimerPalette.fgAccent
        let fg: Color = descriptor.darkForegroundOnBadge ? Color(red: 0.06, green: 0.08, blue: 0.11) : .white

        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(bg)
                .frame(width: size, height: size)

            if let sfSymbol = descriptor.sfSymbol {
                Image(systemName: sfSymbol)
                    .font(.system(size: size * 0.54, weight: .bold))
                    .foregroundStyle(fg)
            } else {
                Text(descriptor.badgeText)
                    .font(.system(size: descriptor.badgeText.count >= 3 ? size * 0.36 : size * 0.44, weight: .heavy, design: .rounded))
                    .foregroundStyle(fg)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityHidden(true)
    }
}
