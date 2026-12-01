import Foundation

nonisolated enum RepoForkAvailability: Equatable, Sendable {
    case canCreateFork
    case existingFork(fullName: String, canForkToOrganization: Bool)
    case disabledUnauthenticated
    case disabledOwnRepository
    case disabledEmptyRepository
    case disabledForkingNotAllowed

    var isButtonEnabled: Bool {
        switch self {
        case .canCreateFork, .existingFork:
            true
        case .disabledUnauthenticated, .disabledOwnRepository, .disabledEmptyRepository, .disabledForkingNotAllowed:
            false
        }
    }

    var disabledReason: String? {
        switch self {
        case .canCreateFork, .existingFork:
            nil
        case .disabledUnauthenticated:
            "Sign in to fork repositories."
        case .disabledOwnRepository:
            "You already own this repository."
        case .disabledEmptyRepository:
            "Cannot fork because repository is empty."
        case .disabledForkingNotAllowed:
            "Forking is disabled for this repository."
        }
    }
}

nonisolated struct GitHubRepository: Identifiable, Codable, Hashable, Sendable {
    var id: String { fullName }
    let nodeID: String?
    let databaseID: Int?
    let ownerLogin: String
    let ownerAvatarURL: URL?
    var ownerType: String = "User"
    let name: String
    var fullName: String { "\(ownerLogin)/\(name)" }
    let description: String?
    var stargazerCount: Int
    var forkCount: Int
    var watchersCount: Int
    var openIssuesCount: Int
    var openPullRequestsCount: Int
    let primaryLanguage: String?
    let primaryLanguageHex: String?
    var defaultBranch: String
    let isPrivate: Bool
    let isFork: Bool
    let isArchived: Bool
    let parentFullName: String?
    let homepageURL: String?
    let licenseName: String?
    let openGraphImageURL: URL?
    var contributorsCount: Int?
    let updatedAt: Date?
    var viewerHasStarred: Bool
    var hasDiscussionsEnabled: Bool = false
    var hasIssuesEnabled: Bool = true
    var hasProjectsEnabled: Bool = false
    var forkingAllowed: Bool = true
    var isEmptyRepo: Bool = false
    var viewerCanPush: Bool = false
    var viewerCanAdminister: Bool = false
    var viewerExistingForkFullName: String? = nil
    var commitsCount: Int? = nil
    var releasesCount: Int? = nil
    var latestRelease: RepositoryRelease? = nil
    var viewerSubscription: String = "UNSUBSCRIBED"

    var isOrganizationOwned: Bool {
        ownerType.caseInsensitiveCompare("Organization") == .orderedSame
    }

    var ownerIsOrganization: Bool {
        isOrganizationOwned
    }

    /// Reconstructs the exact `ForkButtonState` rules from `GitHub.app` (`CreateForkViewModel` & `RepoFragment`):
    /// 1. Empty repo -> disabled (`label.fork.repository.empty`)
    /// 2. `forkingAllowed == false` or private fork disallowed -> disabled (`label.fork.not.allowed`)
    /// 3. Unauthenticated viewer -> disabled
    /// 4. Viewer owns this repository AND belongs to 0 organizations -> disabled (matches `photo_4_2026-12-01_01-37-59.jpg` on `williamcachamwri/Qipao`!)
    /// 5. Viewer already owns a fork of this repository -> `.existingFork` (`label.view.existing.fork`)
    /// 6. Otherwise -> `.canCreateFork`
    func forkAvailability(
        viewerLogin: String,
        viewerOrganizationsCount: Int = 0,
        viewerOwnedRepoNamesLowercased: Set<String> = []
    ) -> RepoForkAvailability {
        if isEmptyRepo {
            return .disabledEmptyRepository
        }
        if !forkingAllowed {
            return .disabledForkingNotAllowed
        }
        let cleanViewer = viewerLogin.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanViewer.isEmpty {
            return .disabledUnauthenticated
        }
        if ownerLogin.caseInsensitiveCompare(cleanViewer) == .orderedSame {
            if viewerOrganizationsCount <= 0 {
                return .disabledOwnRepository
            }
            return .canCreateFork
        }
        if let existing = viewerExistingForkFullName, !existing.isEmpty {
            return .existingFork(fullName: existing, canForkToOrganization: viewerOrganizationsCount > 0)
        }
        if !cleanViewer.isEmpty, viewerOwnedRepoNamesLowercased.contains(name.lowercased()) {
            return .existingFork(fullName: "\(cleanViewer)/\(name)", canForkToOrganization: viewerOrganizationsCount > 0)
        }
        return .canCreateFork
    }
}

nonisolated struct TrendingRepositoryItem: Identifiable, Hashable, Sendable {
    var id: String { repository.fullName }
    var repository: GitHubRepository
    let starsInPeriod: Int
    let periodLabel: String
    let contributorsCount: Int
}

nonisolated struct GitHubUserList: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let slug: String
    let name: String
    let description: String?
    let isPrivate: Bool
    let itemsCount: Int
}

nonisolated struct FileTreeItem: Identifiable, Codable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let type: EntryKind // tree or blob
    let size: Int?
    let sha: String?

    enum EntryKind: String, Codable, Hashable, Sendable {
        case tree
        case blob
        case submodule
    }
}

nonisolated struct RepositoryReleaseAsset: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let sizeBytes: Int
    let downloadCount: Int
    let browserDownloadURL: URL?
}

nonisolated struct RepositoryRelease: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var nodeID: String? = nil
    let tagName: String
    let name: String
    let bodyMarkdown: String
    let bodyHTML: String?
    let authorLogin: String
    let authorAvatarURL: URL?
    let publishedAt: Date?
    let isPrerelease: Bool
    let isDraft: Bool
    let isLatest: Bool
    var assets: [RepositoryReleaseAsset] = []
    var htmlURL: URL? = nil
    var reactions: [ReactionSummary] = []
}

nonisolated struct RepositoryCommitSummary: Identifiable, Codable, Hashable, Sendable {
    var id: String { sha }
    let sha: String
    var shortSHA: String { String(sha.prefix(7)) }
    let headline: String
    let body: String?
    let authorLogin: String
    let authorName: String
    let authorAvatarURL: URL?
    let authoredDate: Date?
    var checkState: String? // SUCCESS, FAILURE, PENDING, nil
}

nonisolated struct RepositoryCommitDetail: Sendable {
    let summary: RepositoryCommitSummary
    let parentSHAs: [String]
    let changedFilesCount: Int
    let additions: Int
    let deletions: Int
    let files: [DiffFileItem]
}

// MARK: - GitHub Actions Models (`Actions.framework` parity)

nonisolated struct RepositoryWorkflowDefinition: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let nodeID: String?
    let name: String
    let path: String // e.g. ".github/workflows/ci.yml"
    let state: String // "active", "disabled_manually", "disabled_inactivity"
    let htmlURL: URL?
    var latestRunAt: Date? = nil
    var totalRunsCount: Int? = nil

    var isEnabled: Bool {
        state.lowercased() == "active"
    }
}

nonisolated struct WorkflowDispatchInputSpec: Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    let description: String
    let required: Bool
    let defaultValue: String
    let type: InputKind // string, boolean, choice, environment
    let choices: [String]

    var kind: InputKind { type }
    var options: [String] { choices }

    enum InputKind: String, Hashable, Sendable {
        case string
        case boolean
        case choice
        case number
    }
}

nonisolated struct RepositoryWorkflowRun: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var databaseID: Int? = nil
    var workflowID: Int? = nil
    let name: String
    let displayTitle: String
    let headBranch: String
    let headSHA: String
    var fullHeadSHA: String? = nil
    let event: String
    let status: String // completed, in_progress, queued, waiting
    let conclusion: String? // success, failure, cancelled, skipped, timed_out, action_required, startup_failure
    let actorLogin: String
    let actorAvatarURL: URL?
    let runNumber: Int
    var runAttempt: Int = 1
    let createdAt: Date?
    var updatedAt: Date? = nil
    var durationSeconds: Int? = nil
    var workflowPath: String? = nil
    var pullRequestNumber: Int? = nil
    let htmlURL: URL?

    var triggerSummary: String {
        switch event.lowercased() {
        case "pull_request", "pull_request_target":
            "via pull request by \(actorLogin)"
        case "workflow_dispatch":
            "via manual request by \(actorLogin)"
        case "schedule":
            "via schedule"
        case "push":
            "via commit by \(actorLogin)"
        default:
            "triggered by \(actorLogin)"
        }
    }

    var humanStatusTitle: String {
        if status.lowercased() != "completed" {
            return switch status.lowercased() {
            case "in_progress": "In Progress"
            case "queued": "Queued"
            case "waiting": "Waiting"
            case "requested": "Requested"
            case "pending": "Pending"
            default: status.capitalized
            }
        }
        return switch (conclusion ?? "").lowercased() {
        case "success": "Success"
        case "failure": "Failure"
        case "cancelled": "Cancelled"
        case "skipped": "Skipped"
        case "timed_out": "Timed out"
        case "action_required": "Action Required"
        case "startup_failure": "Startup Failure"
        case "neutral": "Neutral"
        case "stale": "Stale"
        default: "Completed"
        }
    }
}

nonisolated struct WorkflowStepItem: Identifiable, Codable, Hashable, Sendable {
    var id: Int { number }
    let number: Int
    let name: String
    let status: String
    let conclusion: String?
    let durationSeconds: Int?
    var startedAt: Date? = nil
    var completedAt: Date? = nil
}

nonisolated struct WorkflowJobItem: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let runID: Int
    let name: String
    let status: String
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    let durationSeconds: Int?
    let runnerName: String?
    let steps: [WorkflowStepItem]
    let htmlURL: URL?

    static func formatDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        let mins = seconds / 60
        let secs = seconds % 60
        if mins < 60 {
            return secs > 0 ? "\(mins)m \(secs)s" : "\(mins)m"
        }
        let hrs = mins / 60
        let remMins = mins % 60
        return "\(hrs)h \(remMins)m"
    }

    var humanSubtitle: String {
        let st = status.lowercased()
        if st != "completed" {
            return switch st {
            case "in_progress": "In progress"
            case "queued": "Queued"
            case "waiting": "Waiting"
            default: status.capitalized
            }
        }
        let durText = durationSeconds.map(Self.formatDuration)
        return switch (conclusion ?? "").lowercased() {
        case "failure", "timed_out", "startup_failure", "action_required":
            if let durText { "Failed after \(durText)" } else { "Failed" }
        case "success":
            if let durText { "Successful in \(durText)" } else { "Successful" }
        case "cancelled":
            if let durText { "Cancelled after \(durText)" } else { "Cancelled" }
        case "skipped":
            "Skipped"
        default:
            durText ?? "Completed"
        }
    }
}

nonisolated struct WorkflowLogLine: Identifiable, Hashable, Sendable {
    let id: Int
    let lineNumber: Int
    let timestamp: String?
    let content: String
    let isError: Bool
    let isWarning: Bool
    let isSectionHeader: Bool
    var isGroupHeader: Bool = false
    var groupTitle: String? = nil
    var groupID: Int? = nil
    var parentGroupID: Int? = nil
    var isEndGroupDirective: Bool = false
}

nonisolated enum WorkflowLogProcessor {
    struct ProcessedLog: Sendable {
        let lines: [WorkflowLogLine]
        let totalLineCount: Int
        let isTruncated: Bool
        let firstErrorLineID: Int?
    }

    static func stripANSI(_ input: String) -> String {
        guard input.contains("\u{001B}") else { return input }
        return input.replacingOccurrences(
            of: #"\u001B\[[0-9;?]*[a-zA-Z]"#,
            with: "",
            options: .regularExpression
        )
    }

    /// Parses leading GitHub Actions ISO8601 timestamp (`2026-11-30T19:42:11.1234567Z `) into `Date` for exact step boundary slicing.
    private static func parseLeadingISODate(_ rawLine: String) -> Date? {
        var working = rawLine
        if working.hasPrefix("\u{FEFF}") {
            working.removeFirst()
        }
        guard working.utf8.count > 20 else { return nil }
        let prefix40 = String(working.prefix(40))
        guard let spaceIdx = prefix40.firstIndex(of: " ") else { return nil }
        let token = String(prefix40[..<spaceIdx])
        guard token.contains("T"), token.hasSuffix("Z") else { return nil }
        return RelativeTimeFormatter.parseISO8601(token)
    }

    /// Slices the exact raw log lines belonging to a single `WorkflowStepItem` (`Ảnh 6` `1 ▸ Run set -euo pipefail`, `8 Localization verify passed.`).
    /// Uses step `startedAt`..`completedAt` ISO8601 timestamps combined with `##[group]` boundaries so steps whose YAML `name:`
    /// differs from their `run:` script (e.g. `Verify localization catalogs` or `Verify app bundle`) NEVER fall back to `Set up job`!
    static func extractStepSlice(
        from rawJobLogs: String,
        step: WorkflowStepItem,
        allSteps: [WorkflowStepItem]
    ) -> String {
        guard !rawJobLogs.isEmpty else { return "" }
        let rawLines = rawJobLogs.components(separatedBy: .newlines)
        guard !rawLines.isEmpty else { return rawJobLogs }

        // 1. Primary strategy: timestamp window `[lowerBound, upperBound]` from step metadata + adjacent steps
        if let stepStart = step.startedAt {
            let sortedSteps = allSteps.sorted { $0.number < $1.number }
            let stepPos = sortedSteps.firstIndex(where: { $0.number == step.number })
            let nextStepStart: Date? = {
                guard let pos = stepPos else { return nil }
                for nxt in sortedSteps.dropFirst(pos + 1) {
                    if let s = nxt.startedAt, s >= stepStart {
                        return s
                    }
                }
                return nil
            }()
            let prevStepEnd: Date? = {
                guard let pos = stepPos, pos > 0 else { return nil }
                for prv in sortedSteps[..<pos].reversed() {
                    if let e = prv.completedAt {
                        return e
                    }
                }
                return nil
            }()

            let lower = prevStepEnd.map { max(stepStart.addingTimeInterval(-0.5), $0) } ?? stepStart.addingTimeInterval(-0.5)
            let rawUpper = step.completedAt?.addingTimeInterval(0.95) ?? nextStepStart ?? .distantFuture
            let upper = nextStepStart.map { min(rawUpper, $0) } ?? rawUpper

            var firstMatch: Int?
            var lastMatch: Int?
            for (idx, line) in rawLines.enumerated() {
                guard let d = parseLeadingISODate(line) else { continue }
                if d >= lower && d <= upper {
                    if firstMatch == nil { firstMatch = idx }
                    lastMatch = idx
                } else if firstMatch != nil && d > upper.addingTimeInterval(1.0) {
                    break
                }
            }

            if var sIdx = firstMatch, var eIdx = lastMatch, sIdx <= eIdx {
                // Snap start forward if the first line is trailing `##[endgroup]` or blank from the previous step,
                // or snap to `##[group]Run ` within 3 lines when present.
                while sIdx < eIdx {
                    let l = rawLines[sIdx]
                    if l.contains("##[endgroup]") || l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        sIdx += 1
                    } else {
                        break
                    }
                }
                if step.number > 1 && !step.name.lowercased().hasPrefix("complete job") {
                    for probe in sIdx...min(eIdx, sIdx + 3) {
                        if rawLines[probe].contains("##[group]Run ") {
                            sIdx = probe
                            break
                        }
                    }
                }
                // Trim trailing next-step `##[group]Run ` if timestamps shared the same second
                while eIdx > sIdx {
                    let tailLine = rawLines[eIdx]
                    if tailLine.contains("##[group]Run ") && eIdx > sIdx + 1 {
                        eIdx -= 1
                    } else if tailLine.contains("Cleaning up orphan processes") && !step.name.lowercased().contains("complete") {
                        eIdx -= 1
                    } else {
                        break
                    }
                }
                let sliced = rawLines[sIdx...eIdx].joined(separator: "\n")
                if !sliced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return sliced
                }
            }
        }

        // 2. Secondary strategy: ordinal `##[group]Run ` / step index matching
        let needle = step.name.lowercased()
        if needle == "set up job" {
            if let secondStepIdx = rawLines.firstIndex(where: { $0.contains("##[group]Run ") }) {
                return rawLines[0..<secondStepIdx].joined(separator: "\n")
            }
        }
        if let nameIdx = rawLines.firstIndex(where: { line in
            let l = line.lowercased()
            return l.contains("##[group]") && l.contains(needle)
        }) {
            var endIdx = nameIdx + 1
            while endIdx < rawLines.count {
                if endIdx > nameIdx + 2 && rawLines[endIdx].contains("##[group]Run ") {
                    break
                }
                endIdx += 1
            }
            return rawLines[nameIdx..<endIdx].joined(separator: "\n")
        }

        // Match N-th `##[group]Run ` block by step ordinal among user steps (excluding `Set up job` and `Complete job`)
        let runGroupIndices = rawLines.indices.filter { rawLines[$0].contains("##[group]Run ") }
        let userSteps = allSteps.filter {
            let n = $0.name.lowercased()
            return n != "set up job" && n != "complete job" && !n.hasPrefix("post ")
        }
        if let ord = userSteps.firstIndex(where: { $0.number == step.number }),
           ord < runGroupIndices.count {
            let start = runGroupIndices[ord]
            let end = (ord + 1 < runGroupIndices.count) ? runGroupIndices[ord + 1] : rawLines.count
            return rawLines[start..<end].joined(separator: "\n")
        }

        return rawJobLogs
    }

    static func parseAllLines(_ raw: String) -> [WorkflowLogLine] {
        guard !raw.isEmpty else { return [] }
        let rawLines = raw.components(separatedBy: .newlines)
        var parsed: [WorkflowLogLine] = []
        parsed.reserveCapacity(rawLines.count)
        var groupStack: [Int] = []

        for (idx, original) in rawLines.enumerated() {
            if idx == rawLines.count - 1 && original.isEmpty { continue }
            var working = stripANSI(original)
            if working.hasPrefix("\u{FEFF}") {
                working.removeFirst()
            }
            var ts: String? = nil
            // Strip leading GitHub Actions ISO8601 timestamp (`2026-11-30T19:42:11.1234567Z `)
            let bytes = working.utf8
            if bytes.count > 29 {
                let prefix35 = String(working.prefix(35))
                if let spaceIdx = prefix35.firstIndex(of: " "),
                   prefix35[..<spaceIdx].contains("T"),
                   prefix35[..<spaceIdx].hasSuffix("Z") {
                    let isoToken = String(prefix35[..<spaceIdx])
                    if isoToken.count >= 20 {
                        ts = String(isoToken.dropFirst(11).prefix(8)) // HH:mm:ss
                        let afterSpace = working.index(working.startIndex, offsetBy: isoToken.count + 1)
                        working = String(working[afterSpace...])
                    }
                }
            }

            let lineNum = idx + 1
            let trimmedCmd = working.trimmingCharacters(in: .whitespaces)
            if trimmedCmd == "##[endgroup]" {
                _ = groupStack.popLast()
                parsed.append(
                    WorkflowLogLine(
                        id: lineNum,
                        lineNumber: lineNum,
                        timestamp: ts,
                        content: "",
                        isError: false,
                        isWarning: false,
                        isSectionHeader: false,
                        isEndGroupDirective: true
                    )
                )
                continue
            }

            let lower = working.lowercased()
            let isExplicitGroup = lower.hasPrefix("##[group]")
            let activeParentGroup = groupStack.last
            var extractedGroupTitle: String? = nil
            var assignedGroupID: Int? = nil

            if isExplicitGroup {
                let rawTitle = String(working.dropFirst("##[group]".count))
                extractedGroupTitle = rawTitle
                assignedGroupID = lineNum
                groupStack.append(lineNum)
            }

            let hasErrorMarker = lower.contains("##[error]")
                || lower.hasPrefix("error:")
                || lower.hasPrefix("fatal:")
                || working.contains("FAIL ")
                || working.contains("✗")
                || working.contains("❌")
            let hasWarningMarker = lower.contains("##[warning]") || lower.hasPrefix("warning:")
            let isSection = isExplicitGroup || working.hasPrefix("Run ")

            working = working
                .replacingOccurrences(of: "##[group]", with: "▸ ")
                .replacingOccurrences(of: "##[endgroup]", with: "")
                .replacingOccurrences(of: "##[error]", with: "Error: ")
                .replacingOccurrences(of: "##[warning]", with: "Warning: ")
                .replacingOccurrences(of: "##[command]", with: "$ ")

            parsed.append(
                WorkflowLogLine(
                    id: lineNum,
                    lineNumber: lineNum,
                    timestamp: ts,
                    content: working,
                    isError: hasErrorMarker,
                    isWarning: hasWarningMarker,
                    isSectionHeader: isSection,
                    isGroupHeader: isExplicitGroup,
                    groupTitle: extractedGroupTitle,
                    groupID: assignedGroupID,
                    parentGroupID: activeParentGroup,
                    isEndGroupDirective: false
                )
            )
        }
        return parsed
    }

    /// Preserves head setup lines, EVERY `##[error]` window (±5 lines), and the tail lines where build/test failures occur!
    static func process(_ raw: String, limit: Int = 3500, showAll: Bool = false) -> ProcessedLog {
        let all = parseAllLines(raw)
        let firstErrorID = all.first(where: \.isError)?.id
        guard !showAll, all.count > limit, limit >= 200 else {
            return ProcessedLog(
                lines: all,
                totalLineCount: all.count,
                isTruncated: false,
                firstErrorLineID: firstErrorID
            )
        }

        let headCount = min(400, limit / 6)
        let tailCount = max(100, limit - headCount)
        var keepIndices = Set<Int>()
        for i in 0..<min(headCount, all.count) {
            keepIndices.insert(i)
        }
        let tailStart = max(0, all.count - tailCount)
        for i in tailStart..<all.count {
            keepIndices.insert(i)
        }
        // Always preserve every error line and ±5 lines of surrounding context anywhere in the log!
        for (idx, line) in all.enumerated() where line.isError {
            let lo = max(0, idx - 5)
            let hi = min(all.count - 1, idx + 5)
            for c in lo...hi {
                keepIndices.insert(c)
            }
        }

        let sortedIndices = keepIndices.sorted()
        let selected = sortedIndices.map { all[$0] }
        return ProcessedLog(
            lines: selected,
            totalLineCount: all.count,
            isTruncated: selected.count < all.count,
            firstErrorLineID: firstErrorID
        )
    }
}

// MARK: - Explore `Activity` Feed Models (`FeedItemFragment` parity)

nonisolated struct GitHubActivityEvent: Identifiable, Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case publishedRelease
        case mergedPR
        case openedPR
        case recommendedRepo
        case starred
        case forked
        case createdRepo
        case createdDiscussion
        case openedIssue
        case pushed
        case madePublic

        var filterCategory: String {
            switch self {
            case .publishedRelease: "Releases"
            case .mergedPR, .openedPR, .pushed: "Pull Requests"
            case .recommendedRepo: "Recommendations"
            case .starred: "Stars"
            case .forked, .createdRepo, .madePublic: "Repositories"
            case .createdDiscussion, .openedIssue: "Discussions & Issues"
            }
        }
    }

    let id: String
    let kind: Kind
    let actorLogin: String
    let actorAvatarURL: URL?
    let repoOwner: String
    let repoName: String
    var repoFullName: String { "\(repoOwner)/\(repoName)" }
    let actionHeadline: String
    let detailTitle: String?
    let detailBody: String?
    var detailBodyHTML: String? = nil
    let releaseTag: String?
    let targetNumber: Int?
    let createdAt: Date?
    var repository: GitHubRepository? = nil
    var release: RepositoryRelease? = nil
    var pullRequest: GitHubPullRequestSummary? = nil
    var reactions: [ReactionSummary] = []

    var openGraphImageURL: URL? {
        if let repoOG = repository?.openGraphImageURL {
            return repoOG
        }
        return URL(string: "https://opengraph.githubassets.com/1/\(repoFullName)")
    }

    var baseRefName: String? {
        pullRequest?.baseRefName
    }

    var headRefName: String? {
        pullRequest?.headRefName
    }

    var subjectNodeID: String? {
        if let prNode = pullRequest?.nodeID, !prNode.isEmpty, !prNode.contains("/") {
            return prNode
        }
        if let relNode = release?.nodeID, !relNode.isEmpty, !relNode.contains("/") {
            return relNode
        }
        return nil
    }
}
