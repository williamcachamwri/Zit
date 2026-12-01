import SwiftUI

nonisolated struct ProgrammingLanguageDescriptor: Sendable, Hashable {
    enum IconKind: String, Sendable, Hashable {
        case git
        case twinKeys
        case makefile
        case infoCircle
        case markdown
        case swift
        case rust
        case typescript
        case react
        case javascript
        case python
        case go
        case cLang
        case header
        case cpp
        case objc
        case csharp
        case java
        case kotlin
        case ruby
        case php
        case html
        case css
        case shell
        case json
        case npm
        case yaml
        case config
        case sql
        case xml
        case zig
        case dart
        case lua
        case elixir
        case graphql
        case vue
        case svelte
        case docker
        case apple
        case image
        case archive
        case lock
        case diff
        case genericCode
        case plainFile
    }

    let id: String
    let displayName: String
    let badgeText: String
    let sfSymbol: String?
    let colorHex: String
    let darkForegroundOnBadge: Bool
    var iconKind: IconKind = .genericCode

    static func resolve(languageOrPath raw: String?) -> ProgrammingLanguageDescriptor {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Self.genericCode
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let filename = (lower as NSString).lastPathComponent
        let ext = (filename as NSString).pathExtension

        // Exact Seti UI special filename rules (`media_1796148822391_c231269c.png`)
        switch filename {
        case ".gitignore", ".gitattributes", ".gitmodules", ".gitkeep", ".mailmap":
            return gitConfig
        case "contributing.md", "contributing", "code_of_conduct.md", "security.md", "codeowners":
            return contributingKeys
        case "license", "license.md", "license.txt", "licence", "copying", "notice":
            return licenseKeys
        case "makefile", "gnumakefile", "cmakelists.txt", "justfile":
            return makefile
        case "readme.md", "readme", "readme.txt":
            return readmeInfo
        case "package.swift":
            return swift
        case "cargo.toml", "cargo.lock":
            return rust
        case "dockerfile", "containerfile", ".dockerignore", "docker-compose.yml", "docker-compose.yaml":
            return docker
        case "gemfile", "rakefile", "podfile", "fastfile", "appfile":
            return ruby
        case "package.json":
            return npmPackage
        case "tsconfig.json", "jsconfig.json":
            return json
        default:
            if filename.hasPrefix(".env") {
                return configFile
            }
            if filename.hasPrefix("license.") || filename.hasPrefix("copying.") {
                return licenseKeys
            }
        }

        let key = ext.isEmpty ? lower : ext
        switch key {
        case "swift":
            return swift
        case "rs", "rust":
            return rust
        case "tsx":
            return ProgrammingLanguageDescriptor(
                id: "typescript",
                displayName: "TSX",
                badgeText: "TS",
                sfSymbol: nil,
                colorHex: "61DAFB",
                darkForegroundOnBadge: true,
                iconKind: .react
            )
        case "ts", "typescript":
            return typescript
        case "jsx":
            return ProgrammingLanguageDescriptor(
                id: "javascript",
                displayName: "JSX",
                badgeText: "JS",
                sfSymbol: nil,
                colorHex: "61DAFB",
                darkForegroundOnBadge: true,
                iconKind: .react
            )
        case "js", "mjs", "cjs", "javascript":
            return javascript
        case "py", "pyi", "python":
            return python
        case "go", "golang", "mod", "sum":
            return go
        case "h":
            return ProgrammingLanguageDescriptor(
                id: "c",
                displayName: "C Header",
                badgeText: "H",
                sfSymbol: nil,
                colorHex: "A074C4",
                darkForegroundOnBadge: false,
                iconKind: .header
            )
        case "c":
            return cLang
        case "cpp", "cc", "cxx", "hpp", "hxx", "c++":
            return cpp
        case "m", "mm", "objc", "objective-c":
            return objc
        case "cs", "csharp", "c#":
            return csharp
        case "java", "gradle":
            return java
        case "kt", "kts", "kotlin":
            return kotlin
        case "rb", "ruby", "podspec":
            return ruby
        case "php":
            return php
        case "html", "htm":
            return html
        case "scss", "sass":
            return ProgrammingLanguageDescriptor(
                id: "css",
                displayName: "SCSS",
                badgeText: "CSS",
                sfSymbol: nil,
                colorHex: "F55385",
                darkForegroundOnBadge: false,
                iconKind: .css
            )
        case "css", "less":
            return css
        case "sh", "bash", "zsh", "fish", "shell", "console":
            return shell
        case "json", "jsonc", "jsonl", "xcstrings", "stringsdict":
            return json
        case "yml", "yaml":
            return yaml
        case "toml", "ini", "cfg", "conf", "xcconfig", "editorconfig":
            return toml
        case "md", "mdx", "markdown":
            return markdown
        case "sql", "pgsql", "sqlite", "db":
            return sql
        case "plist", "entitlements", "xcodeproj", "pbxproj", "xcworkspace", "storyboard", "xib":
            return appleProject
        case "xml":
            return xml
        case "svg", "png", "jpg", "jpeg", "gif", "webp", "ico", "heic":
            return imageAsset
        case "zip", "tar", "gz", "xz", "bz2", "7z", "ipa", "dmg":
            return archiveAsset
        case "lock", "resolved":
            return lockFile
        case "mk", "cmake":
            return makefile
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
                colorHex: "8B949E",
                darkForegroundOnBadge: false,
                iconKind: .plainFile
            )
        }
    }

    static let gitConfig = ProgrammingLanguageDescriptor(id: "git", displayName: "Git", badgeText: "GIT", sfSymbol: nil, colorHex: "6D8086", darkForegroundOnBadge: false, iconKind: .git)
    static let contributingKeys = ProgrammingLanguageDescriptor(id: "contributing", displayName: "Contributing", badgeText: "KEY", sfSymbol: nil, colorHex: "E5534B", darkForegroundOnBadge: false, iconKind: .twinKeys)
    static let licenseKeys = ProgrammingLanguageDescriptor(id: "license", displayName: "License", badgeText: "LIC", sfSymbol: nil, colorHex: "D4B830", darkForegroundOnBadge: true, iconKind: .twinKeys)
    static let makefile = ProgrammingLanguageDescriptor(id: "makefile", displayName: "Makefile", badgeText: "MK", sfSymbol: nil, colorHex: "E37933", darkForegroundOnBadge: false, iconKind: .makefile)
    static let readmeInfo = ProgrammingLanguageDescriptor(id: "markdown", displayName: "Markdown", badgeText: "MD", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .infoCircle)
    static let npmPackage = ProgrammingLanguageDescriptor(id: "json", displayName: "JSON", badgeText: "NPM", sfSymbol: nil, colorHex: "8DC149", darkForegroundOnBadge: true, iconKind: .npm)
    static let configFile = ProgrammingLanguageDescriptor(id: "config", displayName: "Config", badgeText: "CFG", sfSymbol: nil, colorHex: "6D8086", darkForegroundOnBadge: false, iconKind: .config)
    static let appleProject = ProgrammingLanguageDescriptor(id: "xml", displayName: "Apple Xcode", badgeText: "XC", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .apple)
    static let imageAsset = ProgrammingLanguageDescriptor(id: "image", displayName: "Image", badgeText: "IMG", sfSymbol: nil, colorHex: "A074C4", darkForegroundOnBadge: false, iconKind: .image)
    static let archiveAsset = ProgrammingLanguageDescriptor(id: "archive", displayName: "Archive", badgeText: "ZIP", sfSymbol: nil, colorHex: "6D8086", darkForegroundOnBadge: false, iconKind: .archive)
    static let lockFile = ProgrammingLanguageDescriptor(id: "lock", displayName: "Lockfile", badgeText: "LCK", sfSymbol: nil, colorHex: "6D8086", darkForegroundOnBadge: false, iconKind: .lock)

    static let swift = ProgrammingLanguageDescriptor(id: "swift", displayName: "Swift", badgeText: "SW", sfSymbol: "swift", colorHex: "F05138", darkForegroundOnBadge: false, iconKind: .swift)
    static let rust = ProgrammingLanguageDescriptor(id: "rust", displayName: "Rust", badgeText: "RS", sfSymbol: "gearshape.fill", colorHex: "DEA584", darkForegroundOnBadge: true, iconKind: .rust)
    static let typescript = ProgrammingLanguageDescriptor(id: "typescript", displayName: "TypeScript", badgeText: "TS", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .typescript)
    static let javascript = ProgrammingLanguageDescriptor(id: "javascript", displayName: "JavaScript", badgeText: "JS", sfSymbol: nil, colorHex: "CBCB41", darkForegroundOnBadge: true, iconKind: .javascript)
    static let python = ProgrammingLanguageDescriptor(id: "python", displayName: "Python", badgeText: "PY", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .python)
    static let go = ProgrammingLanguageDescriptor(id: "go", displayName: "Go", badgeText: "GO", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: true, iconKind: .go)
    static let cLang = ProgrammingLanguageDescriptor(id: "c", displayName: "C", badgeText: "C", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .cLang)
    static let cpp = ProgrammingLanguageDescriptor(id: "cpp", displayName: "C++", badgeText: "C+", sfSymbol: nil, colorHex: "F34B7D", darkForegroundOnBadge: false, iconKind: .cpp)
    static let objc = ProgrammingLanguageDescriptor(id: "objc", displayName: "Objective-C", badgeText: "OC", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .objc)
    static let csharp = ProgrammingLanguageDescriptor(id: "csharp", displayName: "C#", badgeText: "C#", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .csharp)
    static let java = ProgrammingLanguageDescriptor(id: "java", displayName: "Java", badgeText: "JV", sfSymbol: "cup.and.saucer.fill", colorHex: "CC3E44", darkForegroundOnBadge: false, iconKind: .java)
    static let kotlin = ProgrammingLanguageDescriptor(id: "kotlin", displayName: "Kotlin", badgeText: "KT", sfSymbol: nil, colorHex: "A97BFF", darkForegroundOnBadge: true, iconKind: .kotlin)
    static let ruby = ProgrammingLanguageDescriptor(id: "ruby", displayName: "Ruby", badgeText: "RB", sfSymbol: "suit.diamond.fill", colorHex: "CC3E44", darkForegroundOnBadge: false, iconKind: .ruby)
    static let php = ProgrammingLanguageDescriptor(id: "php", displayName: "PHP", badgeText: "PHP", sfSymbol: nil, colorHex: "A074C4", darkForegroundOnBadge: false, iconKind: .php)
    static let html = ProgrammingLanguageDescriptor(id: "html", displayName: "HTML", badgeText: "<>", sfSymbol: nil, colorHex: "E37933", darkForegroundOnBadge: false, iconKind: .html)
    static let css = ProgrammingLanguageDescriptor(id: "css", displayName: "CSS", badgeText: "CSS", sfSymbol: nil, colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .css)
    static let shell = ProgrammingLanguageDescriptor(id: "shell", displayName: "Shell", badgeText: "$_", sfSymbol: "terminal.fill", colorHex: "89E051", darkForegroundOnBadge: true, iconKind: .shell)
    static let json = ProgrammingLanguageDescriptor(id: "json", displayName: "JSON", badgeText: "{}", sfSymbol: "curlybraces", colorHex: "CBCB41", darkForegroundOnBadge: true, iconKind: .json)
    static let yaml = ProgrammingLanguageDescriptor(id: "yaml", displayName: "YAML", badgeText: "YML", sfSymbol: nil, colorHex: "A074C4", darkForegroundOnBadge: false, iconKind: .yaml)
    static let toml = ProgrammingLanguageDescriptor(id: "toml", displayName: "TOML", badgeText: "TML", sfSymbol: nil, colorHex: "6D8086", darkForegroundOnBadge: false, iconKind: .config)
    static let markdown = ProgrammingLanguageDescriptor(id: "markdown", displayName: "Markdown", badgeText: "MD", sfSymbol: "text.document.fill", colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .markdown)
    static let sql = ProgrammingLanguageDescriptor(id: "sql", displayName: "SQL", badgeText: "SQL", sfSymbol: "cylinder.split.1x2.fill", colorHex: "519ABA", darkForegroundOnBadge: true, iconKind: .sql)
    static let xml = ProgrammingLanguageDescriptor(id: "xml", displayName: "XML", badgeText: "XML", sfSymbol: "chevron.left.forwardslash.chevron.right", colorHex: "E37933", darkForegroundOnBadge: false, iconKind: .xml)
    static let zig = ProgrammingLanguageDescriptor(id: "zig", displayName: "Zig", badgeText: "ZIG", sfSymbol: "bolt.fill", colorHex: "F7A41D", darkForegroundOnBadge: true, iconKind: .zig)
    static let dart = ProgrammingLanguageDescriptor(id: "dart", displayName: "Dart", badgeText: "DT", sfSymbol: nil, colorHex: "00B4AB", darkForegroundOnBadge: true, iconKind: .dart)
    static let lua = ProgrammingLanguageDescriptor(id: "lua", displayName: "Lua", badgeText: "LUA", sfSymbol: "moon.stars.fill", colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .lua)
    static let elixir = ProgrammingLanguageDescriptor(id: "elixir", displayName: "Elixir", badgeText: "EX", sfSymbol: "drop.fill", colorHex: "A074C4", darkForegroundOnBadge: false, iconKind: .elixir)
    static let graphql = ProgrammingLanguageDescriptor(id: "graphql", displayName: "GraphQL", badgeText: "GQL", sfSymbol: "hexagon.fill", colorHex: "E10098", darkForegroundOnBadge: false, iconKind: .graphql)
    static let vue = ProgrammingLanguageDescriptor(id: "vue", displayName: "Vue", badgeText: "VUE", sfSymbol: nil, colorHex: "8DC149", darkForegroundOnBadge: true, iconKind: .vue)
    static let svelte = ProgrammingLanguageDescriptor(id: "svelte", displayName: "Svelte", badgeText: "SV", sfSymbol: nil, colorHex: "FF3E00", darkForegroundOnBadge: false, iconKind: .svelte)
    static let docker = ProgrammingLanguageDescriptor(id: "docker", displayName: "Dockerfile", badgeText: "DKR", sfSymbol: "shippingbox.fill", colorHex: "519ABA", darkForegroundOnBadge: false, iconKind: .docker)
    static let diff = ProgrammingLanguageDescriptor(id: "diff", displayName: "Diff", badgeText: "±", sfSymbol: nil, colorHex: "8B949E", darkForegroundOnBadge: false, iconKind: .diff)
    static let genericCode = ProgrammingLanguageDescriptor(id: "code", displayName: "Code", badgeText: "</>", sfSymbol: "chevron.left.forwardslash.chevron.right", colorHex: "8B949E", darkForegroundOnBadge: false, iconKind: .genericCode)
}

/// Renders authentic VS Code Seti / Devicon vector file & language glyphs on a transparent background
/// matching `media_1796148822391_c231269c.png` (`.gitignore` gray Git diamond, `CONTRIBUTING.md` red twin keys,
/// `LICENSE` yellow twin keys, `Makefile` orange slanted `M`, `.swift` Swift bird, etc.).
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

    private var iconColor: Color {
        Color(hex: descriptor.colorHex) ?? PrimerPalette.fgMuted
    }

    var body: some View {
        Group {
            switch descriptor.iconKind {
            case .git:
                gitDiamondGlyph
            case .twinKeys:
                setiTwinKeysGlyph
            case .makefile:
                setiMakefileGlyph
            case .infoCircle:
                OcticonView(name: "info", size: size * 0.88)
                    .foregroundStyle(iconColor)
            case .markdown:
                setiMarkdownGlyph
            case .swift:
                Image(systemName: "swift")
                    .font(.system(size: size * 0.86, weight: .regular))
                    .foregroundStyle(iconColor)
            case .rust:
                setiRustGlyph
            case .typescript:
                setiMonogram("TS", sizeScale: 0.62)
            case .javascript:
                setiMonogram("JS", sizeScale: 0.64)
            case .react:
                reactAtomGlyph
            case .python:
                pythonGlyph
            case .go:
                setiMonogram("GO", sizeScale: 0.58)
            case .cLang:
                setiMonogram("C", sizeScale: 0.78)
            case .header:
                setiMonogram("H", sizeScale: 0.74)
            case .cpp:
                setiMonogram("C++", sizeScale: 0.48)
            case .objc:
                setiMonogram("M", sizeScale: 0.74)
            case .csharp:
                setiMonogram("C#", sizeScale: 0.58)
            case .java:
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: size * 0.78, weight: .semibold))
                    .foregroundStyle(iconColor)
            case .kotlin:
                kotlinRibbonGlyph
            case .ruby:
                rubyGemGlyph
            case .php:
                setiMonogram("php", sizeScale: 0.48)
            case .html, .xml, .genericCode:
                OcticonView(name: "code", size: size * 0.88)
                    .foregroundStyle(iconColor)
            case .css:
                setiMonogram("#", sizeScale: 0.82)
            case .shell:
                setiShellGlyph
            case .json:
                setiMonogram("{}", sizeScale: 0.72)
            case .npm:
                OcticonView(name: "package", size: size * 0.88)
                    .foregroundStyle(iconColor)
            case .yaml:
                setiMonogram("!", sizeScale: 0.82)
            case .config:
                OcticonView(name: "gear", size: size * 0.86)
                    .foregroundStyle(iconColor)
            case .sql:
                OcticonView(name: "database", size: size * 0.86)
                    .foregroundStyle(iconColor)
            case .zig:
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.80, weight: .bold))
                    .foregroundStyle(iconColor)
            case .dart:
                Image(systemName: "location.north.fill")
                    .font(.system(size: size * 0.76, weight: .bold))
                    .rotationEffect(.degrees(45))
                    .foregroundStyle(iconColor)
            case .lua:
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: size * 0.78))
                    .foregroundStyle(iconColor)
            case .elixir:
                Image(systemName: "drop.fill")
                    .font(.system(size: size * 0.78))
                    .foregroundStyle(iconColor)
            case .graphql:
                graphqlGlyph
            case .vue:
                vueGlyph
            case .svelte:
                setiMonogram("S", sizeScale: 0.78)
            case .docker:
                dockerGlyph
            case .apple:
                Image(systemName: "apple.logo")
                    .font(.system(size: size * 0.82))
                    .foregroundStyle(iconColor)
            case .image:
                OcticonView(name: "image", size: size * 0.86)
                    .foregroundStyle(iconColor)
            case .archive:
                OcticonView(name: "file-zip", size: size * 0.86)
                    .foregroundStyle(iconColor)
            case .lock:
                OcticonView(name: "lock", size: size * 0.84)
                    .foregroundStyle(iconColor)
            case .diff:
                OcticonView(name: "file-diff", size: size * 0.86)
                    .foregroundStyle(iconColor)
            case .plainFile:
                OcticonView(name: "file", size: size * 0.88)
                    .foregroundStyle(iconColor)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // MARK: - Exact Seti UI Vector Glyphs (`media_1796148822391_c231269c.png`)

    private func setiMonogram(_ text: String, sizeScale: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size * sizeScale, weight: .heavy, design: .rounded))
            .foregroundStyle(iconColor)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }

    /// `.gitignore` Seti rotated diamond with internal Git branch & 3 commit dots (`media_1796148822391_c231269c.png`).
    private var gitDiamondGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let cx = w * 0.5
            let cy = h * 0.5
            let r = min(w, h) * 0.46

            var diamond = Path()
            diamond.move(to: CGPoint(x: cx, y: cy - r))
            diamond.addLine(to: CGPoint(x: cx + r, y: cy))
            diamond.addLine(to: CGPoint(x: cx, y: cy + r))
            diamond.addLine(to: CGPoint(x: cx - r, y: cy))
            diamond.closeSubpath()
            ctx.fill(diamond, with: .color(iconColor))

            // Cutout git branch lines & nodes inside diamond
            var cutoutCtx = ctx
            cutoutCtx.blendMode = .destinationOut
            let lw = max(1.3, w * 0.085)

            var stem = Path()
            stem.move(to: CGPoint(x: cx - r * 0.24, y: cy - r * 0.56))
            stem.addLine(to: CGPoint(x: cx, y: cy - r * 0.32))
            stem.addLine(to: CGPoint(x: cx, y: cy + r * 0.34))
            cutoutCtx.stroke(stem, with: .color(.black), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            var branch = Path()
            branch.move(to: CGPoint(x: cx, y: cy - r * 0.28))
            branch.addLine(to: CGPoint(x: cx + r * 0.28, y: cy))
            cutoutCtx.stroke(branch, with: .color(.black), style: StrokeStyle(lineWidth: lw, lineCap: .round))

            let dotR = max(1.5, w * 0.095)
            for pt in [
                CGPoint(x: cx, y: cy - r * 0.30),
                CGPoint(x: cx, y: cy + r * 0.34),
                CGPoint(x: cx + r * 0.28, y: cy),
            ] {
                cutoutCtx.fill(
                    Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)),
                    with: .color(.black)
                )
            }
        }
        .compositingGroup()
    }

    /// `CONTRIBUTING.md` (red `#E5534B`) and `LICENSE` (yellow `#D4B830`) Seti twin keys on a top keyring (`media_1796148822391_c231269c.png`).
    private var setiTwinKeysGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let c = iconColor

            // Top small split keyring
            let ringRect = CGRect(x: w * 0.39, y: h * 0.06, width: w * 0.22, height: h * 0.16)
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(c), lineWidth: max(1.2, w * 0.065))

            // Helper to draw a slanted key from bow center
            func drawKey(bowCenter: CGPoint, angleDeg: Double, flipTeeth: Bool) {
                var kCtx = ctx
                kCtx.translateBy(x: bowCenter.x, y: bowCenter.y)
                kCtx.rotate(by: .degrees(angleDeg))

                let bowR = w * 0.155
                let bowOuter = Path(ellipseIn: CGRect(x: -bowR, y: -bowR, width: bowR * 2, height: bowR * 2))
                kCtx.fill(bowOuter, with: .color(c))

                var shaft = Path()
                let sw = w * 0.095
                let sh = h * 0.50
                shaft.addRoundedRect(in: CGRect(x: -sw * 0.5, y: bowR * 0.65, width: sw, height: sh), cornerSize: CGSize(width: sw * 0.4, height: sw * 0.4))
                let dir: CGFloat = flipTeeth ? -1.0 : 1.0
                shaft.addRect(CGRect(x: flipTeeth ? -sw * 1.45 : sw * 0.45, y: bowR * 0.65 + sh * 0.56, width: sw * 1.0, height: sh * 0.14))
                shaft.addRect(CGRect(x: flipTeeth ? -sw * 1.65 : sw * 0.45, y: bowR * 0.65 + sh * 0.78, width: sw * 1.2 * abs(dir), height: sh * 0.15))
                kCtx.fill(shaft, with: .color(c))

                var hole = kCtx
                hole.blendMode = .destinationOut
                let holeR = bowR * 0.46
                hole.fill(Path(ellipseIn: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2)), with: .color(.black))
            }

            // Back-right slanted key + front-left vertical-slanted key matching Seti `license` SVG
            drawKey(bowCenter: CGPoint(x: w * 0.54, y: h * 0.30), angleDeg: -16, flipTeeth: false)
            drawKey(bowCenter: CGPoint(x: w * 0.42, y: h * 0.32), angleDeg: 10, flipTeeth: true)
        }
        .compositingGroup()
    }

    /// `Makefile` orange `#E37933` Seti slanted bold `M` (`media_1796148822391_c231269c.png`).
    private var setiMakefileGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var p = Path()
            // Crisp slanted geometric M matching Seti `makefile`
            p.move(to: CGPoint(x: w * 0.10, y: h * 0.84))
            p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.41, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.52))
            p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.84))
            p.addLine(to: CGPoint(x: w * 0.61, y: h * 0.84))
            p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.43))
            p.addLine(to: CGPoint(x: w * 0.51, y: h * 0.76))
            p.addLine(to: CGPoint(x: w * 0.39, y: h * 0.76))
            p.addLine(to: CGPoint(x: w * 0.32, y: h * 0.43))
            p.addLine(to: CGPoint(x: w * 0.26, y: h * 0.84))
            p.closeSubpath()
            ctx.fill(p, with: .color(iconColor))
        }
    }

    /// Seti Markdown `[M↓]` outline emblem (`#519ABA`).
    private var setiMarkdownGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let c = iconColor
            let box = CGRect(x: w * 0.06, y: h * 0.20, width: w * 0.88, height: h * 0.60)
            ctx.stroke(
                Path(roundedRect: box, cornerRadius: w * 0.10),
                with: .color(c),
                lineWidth: max(1.3, w * 0.075)
            )
            var mPath = Path()
            mPath.move(to: CGPoint(x: w * 0.20, y: h * 0.65))
            mPath.addLine(to: CGPoint(x: w * 0.20, y: h * 0.36))
            mPath.addLine(to: CGPoint(x: w * 0.34, y: h * 0.52))
            mPath.addLine(to: CGPoint(x: w * 0.48, y: h * 0.36))
            mPath.addLine(to: CGPoint(x: w * 0.48, y: h * 0.65))
            ctx.stroke(mPath, with: .color(c), style: StrokeStyle(lineWidth: max(1.3, w * 0.08), lineCap: .round, lineJoin: .round))

            var arrow = Path()
            arrow.move(to: CGPoint(x: w * 0.70, y: h * 0.35))
            arrow.addLine(to: CGPoint(x: w * 0.70, y: h * 0.63))
            arrow.move(to: CGPoint(x: w * 0.59, y: h * 0.52))
            arrow.addLine(to: CGPoint(x: w * 0.70, y: h * 0.65))
            arrow.addLine(to: CGPoint(x: w * 0.81, y: h * 0.52))
            ctx.stroke(arrow, with: .color(c), style: StrokeStyle(lineWidth: max(1.3, w * 0.08), lineCap: .round, lineJoin: .round))
        }
    }

    private var setiRustGlyph: some View {
        ZStack {
            Image(systemName: "gearshape")
                .font(.system(size: size * 0.86, weight: .semibold))
                .foregroundStyle(iconColor)
            Text("R")
                .font(.system(size: size * 0.40, weight: .heavy, design: .serif))
                .foregroundStyle(iconColor)
        }
    }

    private var reactAtomGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let c = iconColor
            let orbitRect = CGRect(x: w * 0.08, y: h * 0.32, width: w * 0.84, height: h * 0.36)
            for deg in [0.0, 60.0, -60.0] {
                var sub = ctx
                sub.translateBy(x: w * 0.5, y: h * 0.5)
                sub.rotate(by: .degrees(deg))
                sub.translateBy(x: -w * 0.5, y: -h * 0.5)
                sub.stroke(Path(ellipseIn: orbitRect), with: .color(c), lineWidth: max(1.1, w * 0.06))
            }
            let r = w * 0.09
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.5 - r, y: h * 0.5 - r, width: r * 2, height: r * 2)), with: .color(c))
        }
    }

    private var pythonGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let blue = Color(hex: "519ABA") ?? iconColor
            let yellow = Color(hex: "FFD43B") ?? .yellow

            var topSnake = Path()
            topSnake.addRoundedRect(in: CGRect(x: w * 0.28, y: h * 0.12, width: w * 0.44, height: h * 0.36), cornerSize: CGSize(width: w * 0.14, height: w * 0.14))
            topSnake.addRoundedRect(in: CGRect(x: w * 0.12, y: h * 0.28, width: w * 0.54, height: h * 0.24), cornerSize: CGSize(width: w * 0.10, height: w * 0.10))
            ctx.fill(topSnake, with: .color(blue))

            var bottomSnake = Path()
            bottomSnake.addRoundedRect(in: CGRect(x: w * 0.28, y: h * 0.52, width: w * 0.44, height: h * 0.36), cornerSize: CGSize(width: w * 0.14, height: w * 0.14))
            bottomSnake.addRoundedRect(in: CGRect(x: w * 0.34, y: h * 0.48, width: w * 0.54, height: h * 0.24), cornerSize: CGSize(width: w * 0.10, height: w * 0.10))
            ctx.fill(bottomSnake, with: .color(yellow))
        }
    }

    private var kotlinRibbonGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var p = Path()
            p.move(to: CGPoint(x: w * 0.16, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.16))
            p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.50))
            p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.84))
            p.addLine(to: CGPoint(x: w * 0.16, y: h * 0.84))
            p.closeSubpath()
            ctx.fill(p, with: .color(iconColor))
        }
    }

    private var rubyGemGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var gem = Path()
            gem.move(to: CGPoint(x: w * 0.26, y: h * 0.18))
            gem.addLine(to: CGPoint(x: w * 0.74, y: h * 0.18))
            gem.addLine(to: CGPoint(x: w * 0.90, y: h * 0.42))
            gem.addLine(to: CGPoint(x: w * 0.50, y: h * 0.84))
            gem.addLine(to: CGPoint(x: w * 0.10, y: h * 0.42))
            gem.closeSubpath()
            ctx.stroke(gem, with: .color(iconColor), style: StrokeStyle(lineWidth: max(1.4, w * 0.08), lineJoin: .round))

            var facet = Path()
            facet.move(to: CGPoint(x: w * 0.12, y: h * 0.42))
            facet.addLine(to: CGPoint(x: w * 0.88, y: h * 0.42))
            ctx.stroke(facet, with: .color(iconColor), lineWidth: max(1.1, w * 0.065))
        }
    }

    private var setiShellGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var p = Path()
            p.move(to: CGPoint(x: w * 0.18, y: h * 0.28))
            p.addLine(to: CGPoint(x: w * 0.46, y: h * 0.50))
            p.addLine(to: CGPoint(x: w * 0.18, y: h * 0.72))
            p.move(to: CGPoint(x: w * 0.52, y: h * 0.72))
            p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.72))
            ctx.stroke(p, with: .color(iconColor), style: StrokeStyle(lineWidth: max(1.5, w * 0.09), lineCap: .round, lineJoin: .round))
        }
    }

    private var vueGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var outer = Path()
            outer.move(to: CGPoint(x: w * 0.10, y: h * 0.20))
            outer.addLine(to: CGPoint(x: w * 0.50, y: h * 0.84))
            outer.addLine(to: CGPoint(x: w * 0.90, y: h * 0.20))
            outer.addLine(to: CGPoint(x: w * 0.70, y: h * 0.20))
            outer.addLine(to: CGPoint(x: w * 0.50, y: h * 0.54))
            outer.addLine(to: CGPoint(x: w * 0.30, y: h * 0.20))
            outer.closeSubpath()
            ctx.fill(outer, with: .color(iconColor))
        }
    }

    private var graphqlGlyph: some View {
        Image(systemName: "hexagon")
            .font(.system(size: size * 0.84, weight: .semibold))
            .foregroundStyle(iconColor)
    }

    private var dockerGlyph: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let c = iconColor
            // Container stack
            let bw = w * 0.14
            let bh = h * 0.13
            for col in 0..<3 {
                ctx.fill(Path(CGRect(x: w * 0.18 + CGFloat(col) * (bw + 1.5), y: h * 0.36, width: bw, height: bh)), with: .color(c))
            }
            ctx.fill(Path(CGRect(x: w * 0.18 + (bw + 1.5), y: h * 0.21, width: bw, height: bh)), with: .color(c))
            // Whale hull
            var hull = Path()
            hull.move(to: CGPoint(x: w * 0.10, y: h * 0.53))
            hull.addLine(to: CGPoint(x: w * 0.78, y: h * 0.53))
            hull.addQuadCurve(to: CGPoint(x: w * 0.92, y: h * 0.40), control: CGPoint(x: w * 0.88, y: h * 0.52))
            hull.addQuadCurve(to: CGPoint(x: w * 0.76, y: h * 0.76), control: CGPoint(x: w * 0.90, y: h * 0.68))
            hull.addQuadCurve(to: CGPoint(x: w * 0.10, y: h * 0.53), control: CGPoint(x: w * 0.34, y: h * 0.84))
            ctx.fill(hull, with: .color(c))
        }
    }
}
