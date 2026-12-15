import Foundation
import SQLite3

/// Read-only resolver extracting session titles, concise work summaries, key highlights,
/// and missing project names from local Antigravity metadata (`conversation_summaries.db`,
/// `brain/<cascadeId>/`, and `annotations/<cascadeId>.pbtxt`) within the authorized directory.
public enum LocalSessionMetadataResolver {
    public struct SessionMetadata: Equatable, Sendable {
        public let projectName: String?
        public let explicitTitle: String?
        public let derivedTitle: String?
        public let summary: String?
        public let highlights: [String]

        public init(
            projectName: String? = nil,
            explicitTitle: String? = nil,
            derivedTitle: String? = nil,
            summary: String? = nil,
            highlights: [String] = []
        ) {
            self.projectName = projectName
            self.explicitTitle = explicitTitle
            self.derivedTitle = derivedTitle
            self.summary = summary
            self.highlights = highlights
        }

        public var resolvedTitle: String? {
            explicitTitle ?? derivedTitle
        }

        public var isEmpty: Bool {
            projectName == nil && resolvedTitle == nil && summary == nil && highlights.isEmpty
        }
    }

    private struct DBRow {
        var title: String?
        var preview: String?
        var workspaceURIs: String?
        var projectId: String?
        var ftsTitle: String?
        var ftsProject: String?
        var ftsWorkspace: String?
        var ftsUserBody: String?
        var ftsAgentBody: String?
    }

    private struct ArtifactMetadataJSON: Decodable {
        let title: String?
        let summary: String?
        let description: String?
        let project: String?
        let projectName: String?
        let workspace: String?
    }

    private struct TranscriptLine: Decodable {
        let type: String?
        let content: String?
    }

    // MARK: - SQLite (`conversation_summaries.db`)

    /// Reads `conversation_summaries.db` (replaying `-wal` via a short-lived temp copy so
    /// read-only Security-Scoped Bookmarks under App Sandbox never fail or lock the live DB).
    public static func loadDatabaseMetadata(
        in directoryURL: URL,
        fileManager: FileManager = .default
    ) -> [String: SessionMetadata] {
        let dbURL = directoryURL.appendingPathComponent("conversation_summaries.db", isDirectory: false)
        guard fileManager.fileExists(atPath: dbURL.path) else {
            return [:]
        }

        let tempDir = fileManager.temporaryDirectory
            .appendingPathComponent("GQuotaSQLite-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            return [:]
        }
        defer {
            try? fileManager.removeItem(at: tempDir)
        }

        let tempDBURL = tempDir.appendingPathComponent("conversation_summaries.db", isDirectory: false)
        do {
            try fileManager.copyItem(at: dbURL, to: tempDBURL)
        } catch {
            return [:]
        }

        for suffix in ["-wal", "-shm"] {
            let sidecar = directoryURL.appendingPathComponent("conversation_summaries.db\(suffix)", isDirectory: false)
            if fileManager.fileExists(atPath: sidecar.path) {
                let dest = tempDir.appendingPathComponent("conversation_summaries.db\(suffix)", isDirectory: false)
                try? fileManager.copyItem(at: sidecar, to: dest)
            }
        }

        var db: OpaquePointer?
        let openFlags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        var openCode = sqlite3_open_v2(tempDBURL.path, &db, openFlags, nil)
        if openCode != SQLITE_OK {
            if let db { sqlite3_close(db) }
            db = nil
            openCode = sqlite3_open_v2(tempDBURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        }
        guard openCode == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return [:]
        }
        defer { sqlite3_close(db) }

        sqlite3_exec(db, "PRAGMA query_only = ON;", nil, nil, nil)

        var rowsById: [String: DBRow] = [:]

        // 1. Inspect `conversation_summaries` columns defensively
        let summaryCols = tableColumns(db: db, tableName: "conversation_summaries")
        if summaryCols.contains("conversation_id") {
            let wanted = ["conversation_id", "title", "preview", "workspace_uris", "project_id"]
            let selected = wanted.filter { summaryCols.contains($0) }
            let sql = "SELECT \(selected.joined(separator: ", ")) FROM conversation_summaries;"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                defer { sqlite3_finalize(stmt) }
                let indexMap = Dictionary(uniqueKeysWithValues: selected.enumerated().map { ($0.element, Int32($0.offset)) })
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let cidIdx = indexMap["conversation_id"],
                          let cid = columnString(stmt, index: cidIdx),
                          !cid.isEmpty else { continue }
                    var row = rowsById[cid] ?? DBRow()
                    if let idx = indexMap["title"] { row.title = columnString(stmt, index: idx) }
                    if let idx = indexMap["preview"] { row.preview = columnString(stmt, index: idx) }
                    if let idx = indexMap["workspace_uris"] { row.workspaceURIs = columnString(stmt, index: idx) }
                    if let idx = indexMap["project_id"] { row.projectId = columnString(stmt, index: idx) }
                    rowsById[cid] = row
                }
            }
        }

        // 2. Inspect `conversations_fts` if present for rich user/agent bodies (concatenating chunks)
        let ftsCols = tableColumns(db: db, tableName: "conversations_fts")
        if ftsCols.contains("conversation_id") {
            let wanted = ["conversation_id", "title", "project", "workspace", "user_body", "agent_body"]
            let selected = wanted.filter { ftsCols.contains($0) }
            let orderClause = ftsCols.contains("chunk_index") ? " ORDER BY CAST(chunk_index AS INTEGER) ASC" : ""
            let sql = "SELECT \(selected.joined(separator: ", ")) FROM conversations_fts\(orderClause);"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                defer { sqlite3_finalize(stmt) }
                let indexMap = Dictionary(uniqueKeysWithValues: selected.enumerated().map { ($0.element, Int32($0.offset)) })
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let cidIdx = indexMap["conversation_id"],
                          let cid = columnString(stmt, index: cidIdx),
                          !cid.isEmpty else { continue }
                    var row = rowsById[cid] ?? DBRow()
                    if row.ftsTitle == nil, let idx = indexMap["title"] { row.ftsTitle = nonEmpty(columnString(stmt, index: idx)) }
                    if row.ftsProject == nil, let idx = indexMap["project"] { row.ftsProject = nonEmpty(columnString(stmt, index: idx)) }
                    if row.ftsWorkspace == nil, let idx = indexMap["workspace"] { row.ftsWorkspace = nonEmpty(columnString(stmt, index: idx)) }
                    if let idx = indexMap["user_body"], let chunk = nonEmpty(columnString(stmt, index: idx)) {
                        if let existing = row.ftsUserBody {
                            if existing.count < 1600 && !existing.contains(chunk) {
                                row.ftsUserBody = existing + " " + chunk
                            }
                        } else {
                            row.ftsUserBody = chunk
                        }
                    }
                    if let idx = indexMap["agent_body"], let chunk = nonEmpty(columnString(stmt, index: idx)) {
                        if let existing = row.ftsAgentBody {
                            if existing.count < 1600 && !existing.contains(chunk) {
                                row.ftsAgentBody = existing + "\n" + chunk
                            }
                        } else {
                            row.ftsAgentBody = chunk
                        }
                    }
                    rowsById[cid] = row
                }
            }
        }

        var result: [String: SessionMetadata] = [:]
        result.reserveCapacity(rowsById.count)

        for (cid, row) in rowsById {
            let projectName = resolveProjectName(
                workspaceURIsJSON: row.workspaceURIs,
                ftsProject: row.ftsProject,
                ftsWorkspace: row.ftsWorkspace,
                projectId: row.projectId
            )

            let rawExplicitTitle = nonEmpty(row.title) ?? nonEmpty(row.ftsTitle)
            let explicitTitle = rawExplicitTitle.map { truncateSingleLine($0, maxLength: 80) }

            let cleanedPreview = nonEmpty(row.preview).map { stripWrapperTags($0) }
            let cleanedUserBody = nonEmpty(row.ftsUserBody).map { stripWrapperTags($0) }

            let derivedTitle: String? = if explicitTitle == nil {
                (cleanedPreview ?? cleanedUserBody).flatMap { deriveTitle(from: $0) }
            } else {
                nil
            }

            let validPreview = cleanedPreview.flatMap { isEffectivelyEqual($0, explicitTitle) ? nil : $0 }
            let validUserBody = cleanedUserBody.flatMap { isEffectivelyEqual($0, explicitTitle) ? nil : $0 }
            let summaryCandidate: String? = switch (validUserBody, validPreview) {
            case (let body?, let preview?):
                body.count >= preview.count ? body : preview
            case (let body?, nil):
                body
            case (nil, let preview?):
                preview
            case (nil, nil):
                nil
            }
            let summary = summaryCandidate.map { truncateSummary($0, maxLength: 1000) }

            var highlights: [String] = []
            if let agentBody = nonEmpty(row.ftsAgentBody) {
                highlights = extractBulletHighlights(from: agentBody, excluding: [explicitTitle, summary], limit: 5)
            }
            if highlights.isEmpty, let userBody = cleanedUserBody, userBody != summaryCandidate {
                highlights = extractBulletHighlights(from: userBody, excluding: [explicitTitle, summary], limit: 4)
            }

            let meta = SessionMetadata(
                projectName: projectName,
                explicitTitle: explicitTitle,
                derivedTitle: derivedTitle,
                summary: summary,
                highlights: highlights
            )
            if !meta.isEmpty {
                result[cid] = meta
            }
        }

        return result
    }

    // MARK: - Brain Directory & Annotations (`brain/<cascadeId>/`, `annotations/<cascadeId>.pbtxt`)

    /// Resolves metadata for a single `cascadeId` from `brain/<cascadeId>/` (artifact metadata JSON,
    /// `task.md`, `implementation_plan.md`, `walkthrough.md`, and `.system_generated/logs/transcript.jsonl`)
    /// plus `annotations/<cascadeId>.pbtxt` fallback.
    public static func parseSessionFiles(
        sessionId: String,
        in directoryURL: URL,
        fileManager: FileManager = .default
    ) -> SessionMetadata? {
        let brainSessionDir = directoryURL
            .appendingPathComponent("brain", isDirectory: true)
            .appendingPathComponent(sessionId, isDirectory: true)
        let brainMeta = parseBrainDirectory(at: brainSessionDir, fileManager: fileManager)

        let annotationURL = directoryURL
            .appendingPathComponent("annotations", isDirectory: true)
            .appendingPathComponent("\(sessionId).pbtxt", isDirectory: false)
        let annotationTitle = parseAnnotationTitle(at: annotationURL, fileManager: fileManager)

        return merge(
            primary: brainMeta,
            fallback: annotationTitle.map { SessionMetadata(explicitTitle: $0) }
        )
    }

    public static func parseBrainDirectory(
        at sessionDir: URL,
        fileManager: FileManager = .default
    ) -> SessionMetadata? {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: sessionDir.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }

        var projectName: String?
        var explicitTitle: String?
        var derivedTitle: String?
        var summary: String?
        var highlights: [String] = []

        let topEntries = (try? fileManager.contentsOfDirectory(
            at: sessionDir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        // 1. Artifact `*.metadata.json`
        let metadataFiles = topEntries
            .filter { $0.lastPathComponent.hasSuffix(".metadata.json") }
            .sorted { metadataPriority($0.lastPathComponent) < metadataPriority($1.lastPathComponent) }

        for metaURL in metadataFiles {
            guard let data = readSmallFile(at: metaURL, maxBytes: 262_144),
                  let meta = try? JSONDecoder().decode(ArtifactMetadataJSON.self, from: data) else {
                continue
            }
            if projectName == nil {
                let candidate = LocalTokenArchiveParser.sanitizeProjectName(candidates: [meta.projectName, meta.project, meta.workspace])
                if candidate != SessionTokenRecord.outsideOfProjectName {
                    projectName = candidate
                }
            }
            if explicitTitle == nil, let t = nonEmpty(meta.title) {
                explicitTitle = truncateSingleLine(t, maxLength: 80)
            }
            if summary == nil, let s = nonEmpty(meta.summary) ?? nonEmpty(meta.description) {
                summary = truncateSummary(stripWrapperTags(s), maxLength: 1000)
            }
        }

        // 2. Artifact Markdown files (`task.md`, `implementation_plan.md`, `walkthrough.md`, then any other top-level `.md`)
        let priorityMarkdownNames = ["task.md", "implementation_plan.md", "walkthrough.md"]
        let prioritySet = Set(priorityMarkdownNames)
        let extraMarkdownNames = topEntries
            .map(\.lastPathComponent)
            .filter { $0.lowercased().hasSuffix(".md") && !prioritySet.contains($0) }
            .sorted()
        for mdName in priorityMarkdownNames + extraMarkdownNames {
            let mdURL = sessionDir.appendingPathComponent(mdName, isDirectory: false)
            guard fileManager.fileExists(atPath: mdURL.path),
                  let data = readSmallFile(at: mdURL, maxBytes: 262_144),
                  let text = String(data: data, encoding: .utf8) else {
                continue
            }
            let parsed = parseMarkdownArtifact(text)
            if explicitTitle == nil, let heading = parsed.title {
                explicitTitle = truncateSingleLine(heading, maxLength: 80)
            }
            if let para = parsed.summary {
                let candidate = truncateSummary(para, maxLength: 1000)
                if summary == nil || candidate.count > (summary?.count ?? 0) {
                    summary = candidate
                }
            }
            if highlights.isEmpty, !parsed.highlights.isEmpty {
                highlights = parsed.highlights
            }
        }

        // 3. Transcript fallback (`.system_generated/logs/transcript.jsonl`) — reads only head chunk
        if explicitTitle == nil || summary == nil || (summary?.count ?? 0) < 450 {
            let transcriptURL = sessionDir
                .appendingPathComponent(".system_generated", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("transcript.jsonl", isDirectory: false)
            if fileManager.fileExists(atPath: transcriptURL.path),
               let headText = readTranscriptHead(at: transcriptURL, maxBytes: 524_288) {
                let parsed = parseTranscriptHead(headText)
                if derivedTitle == nil && explicitTitle == nil {
                    derivedTitle = parsed.derivedTitle
                }
                if let parsedSummary = parsed.summary,
                   summary == nil || parsedSummary.count > (summary?.count ?? 0) {
                    summary = parsedSummary
                }
                if highlights.isEmpty {
                    highlights = parsed.highlights
                }
            }
        }

        let resolved = SessionMetadata(
            projectName: projectName,
            explicitTitle: explicitTitle,
            derivedTitle: derivedTitle,
            summary: summary,
            highlights: highlights
        )
        return resolved.isEmpty ? nil : resolved
    }

    public static func merge(primary: SessionMetadata?, fallback: SessionMetadata?) -> SessionMetadata? {
        switch (primary, fallback) {
        case (nil, nil):
            return nil
        case (let p?, nil):
            return p
        case (nil, let f?):
            return f
        case (let p?, let f?):
            let mergedExplicit = p.explicitTitle ?? f.explicitTitle
            let mergedDerived = mergedExplicit == nil ? (p.derivedTitle ?? f.derivedTitle) : nil
            let mergedSummary: String? = switch (p.summary, f.summary) {
            case (let ps?, let fs?):
                ps.count >= fs.count ? ps : fs
            case (let ps?, nil):
                ps
            case (nil, let fs?):
                fs
            case (nil, nil):
                nil
            }
            let mergedHighlights = !p.highlights.isEmpty ? p.highlights : f.highlights
            let mergedProject = p.projectName ?? f.projectName
            let merged = SessionMetadata(
                projectName: mergedProject,
                explicitTitle: mergedExplicit,
                derivedTitle: mergedDerived,
                summary: mergedSummary,
                highlights: mergedHighlights
            )
            return merged.isEmpty ? nil : merged
        }
    }

    // MARK: - Helpers

    private static func metadataPriority(_ filename: String) -> Int {
        if filename.hasPrefix("task.md") { return 0 }
        if filename.hasPrefix("implementation_plan.md") { return 1 }
        if filename.hasPrefix("walkthrough.md") { return 2 }
        return 3
    }

    private static func resolveProjectName(
        workspaceURIsJSON: String?,
        ftsProject: String?,
        ftsWorkspace: String?,
        projectId: String?
    ) -> String? {
        var candidates: [String?] = []

        if let workspaceURIsJSON,
           let data = workspaceURIsJSON.data(using: .utf8),
           let uris = try? JSONDecoder().decode([String].self, from: data) {
            for rawURI in uris {
                if let url = URL(string: rawURI), url.isFileURL {
                    candidates.append(url.path)
                } else {
                    candidates.append(rawURI)
                }
            }
        }

        candidates.append(ftsProject)
        candidates.append(ftsWorkspace)

        if let pid = nonEmpty(projectId), UUID(uuidString: pid) == nil {
            candidates.append(pid)
        }

        let resolved = LocalTokenArchiveParser.sanitizeProjectName(candidates: candidates)
        return resolved == SessionTokenRecord.outsideOfProjectName ? nil : resolved
    }

    private static func parseMarkdownArtifact(_ text: String) -> (title: String?, summary: String?, highlights: [String]) {
        var title: String?
        var summaryParagraphLines: [String] = []
        var collectingSummary = false
        var highlights: [String] = []

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                if collectingSummary && !summaryParagraphLines.isEmpty {
                    collectingSummary = false
                }
                continue
            }

            if line.hasPrefix("#") {
                if title == nil {
                    let stripped = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty {
                        title = stripped
                    }
                }
                if collectingSummary && !summaryParagraphLines.isEmpty {
                    collectingSummary = false
                }
                continue
            }

            if line == "---" || line == "***" || line.hasPrefix("```") {
                continue
            }

            if let bullet = extractMarkdownListItem(from: line) {
                if highlights.count < 5 && !highlights.contains(bullet) {
                    highlights.append(truncateSingleLine(bullet, maxLength: 140))
                }
                continue
            }

            if summaryParagraphLines.isEmpty {
                collectingSummary = true
                summaryParagraphLines.append(line)
            } else if collectingSummary {
                summaryParagraphLines.append(line)
            }
        }

        let summaryText = summaryParagraphLines.isEmpty ? nil : summaryParagraphLines.joined(separator: " ")
        return (title, summaryText, highlights)
    }

    private static func parseTranscriptHead(_ text: String) -> (derivedTitle: String?, summary: String?, highlights: [String]) {
        let decoder = JSONDecoder()
        var firstUserText: String?
        var firstPlannerText: String?

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let entry = try? decoder.decode(TranscriptLine.self, from: data) else {
                continue
            }
            let type = entry.type ?? ""
            guard let content = nonEmpty(entry.content) else { continue }
            if type == "USER_INPUT" && firstUserText == nil {
                let cleaned = extractUserRequestBody(from: content)
                if !cleaned.isEmpty {
                    firstUserText = cleaned
                }
            } else if type == "PLANNER_RESPONSE" && firstPlannerText == nil {
                let cleaned = stripWrapperTags(content)
                if !cleaned.isEmpty {
                    firstPlannerText = cleaned
                }
            }
            if firstUserText != nil && firstPlannerText != nil {
                break
            }
        }

        let derivedTitle = firstUserText.flatMap { deriveTitle(from: $0) }
        let summary = firstUserText.map { truncateSummary($0, maxLength: 1000) }
        let highlights: [String] = if let firstPlannerText {
            extractBulletHighlights(from: firstPlannerText, excluding: [derivedTitle, summary], limit: 4)
        } else {
            []
        }
        return (derivedTitle, summary, highlights)
    }

    private static func parseAnnotationTitle(at url: URL, fileManager: FileManager) -> String? {
        guard fileManager.fileExists(atPath: url.path),
              let data = readSmallFile(at: url, maxBytes: 65_536),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        if let rawQuoted = extractPbtxtQuotedString(field: "title", from: text) {
            let unescaped = decodePbtxtEscapes(rawQuoted)
            if let cleaned = nonEmpty(unescaped) {
                return truncateSingleLine(cleaned, maxLength: 80)
            }
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("title:") else { continue }
            let value = String(trimmed.dropFirst("title:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.hasPrefix("\"") else { continue }
            let unescaped = decodePbtxtEscapes(value)
            if let cleaned = nonEmpty(unescaped) {
                return truncateSingleLine(cleaned, maxLength: 80)
            }
        }
        return nil
    }

    /// Extracts the quoted string value for a pbtxt field (e.g. `title: "My Title" last_user_view_time:{...}`),
    /// stopping cleanly at the first unescaped closing quote so trailing inline fields never leak.
    private static func extractPbtxtQuotedString(field: String, from text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9_])" + NSRegularExpression.escapedPattern(for: field) + "\\s*:\\s*\"", options: []) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let matchRange = Range(match.range, in: text) else {
            return nil
        }
        var cursor = matchRange.upperBound
        var escaped = false
        var captured = ""
        while cursor < text.endIndex {
            let ch = text[cursor]
            if escaped {
                captured.append("\\")
                captured.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                return captured
            } else {
                captured.append(ch)
            }
            cursor = text.index(after: cursor)
        }
        return nil
    }

    private static func extractUserRequestBody(from raw: String) -> String {
        if let startRange = raw.range(of: "<USER_REQUEST>"),
           let endRange = raw.range(of: "</USER_REQUEST>", range: startRange.upperBound..<raw.endIndex) {
            let inner = String(raw[startRange.upperBound..<endRange.lowerBound])
            return stripWrapperTags(inner)
        }
        return stripWrapperTags(raw)
    }

    private static func stripWrapperTags(_ raw: String) -> String {
        var text = raw
        let blockTags = ["ADDITIONAL_METADATA", "USER_SETTINGS_CHANGE", "SYSTEM_MESSAGE"]
        for tag in blockTags {
            if let regex = try? NSRegularExpression(pattern: "<\(tag)>.*?</\(tag)>", options: [.dotMatchesLineSeparators]) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
            }
        }
        if let tagRegex = try? NSRegularExpression(pattern: "</?(?:USER_REQUEST|ADDITIONAL_METADATA|USER_SETTINGS_CHANGE|SYSTEM_MESSAGE)>", options: []) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = tagRegex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractMarkdownListItem(from line: String) -> String? {
        let checklistPrefixes = ["- [x] ", "- [X] ", "- [/] ", "- [ ] ", "* [x] ", "* [X] ", "* [ ] "]
        for prefix in checklistPrefixes where line.hasPrefix(prefix) {
            let rawBody = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            let body = stripInlineMarkdown(rawBody)
            guard !body.isEmpty else { return nil }
            let isDone = prefix.contains("x") || prefix.contains("X")
            return isDone ? "✓ \(body)" : body
        }
        if line.hasPrefix("- ") || line.hasPrefix("* ") {
            let rawBody = String(line.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
            let body = stripInlineMarkdown(rawBody)
            return body.isEmpty ? nil : body
        }
        if let dotRange = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
            let rawBody = String(line[dotRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let body = stripInlineMarkdown(rawBody)
            return body.isEmpty ? nil : body
        }
        return nil
    }

    /// Removes common inline Markdown formatting (`[label](url)`, `**bold**`, `__bold__`,
    /// `~~strike~~`, and `` `code` ``) so highlights render as clean readable text.
    public static func stripInlineMarkdown(_ raw: String) -> String {
        var text = raw
        let patterns: [(String, String)] = [
            (#"\[([^\]\n]+)\]\([^\)\n]+\)"#, "$1"),
            (#"\[([^\]\n]+)\]\([^\)\n]*$"#, "$1"),
            (#"\*\*([^\*\n]+)\*\*"#, "$1"),
            (#"__([^_\n]+)__"#, "$1"),
            (#"~~([^~\n]+)~~"#, "$1"),
            (#"`([^`\n]+)`"#, "$1")
        ]
        for (pattern, template) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
            }
        }
        text = text.replacingOccurrences(of: "**", with: "")
        text = text.replacingOccurrences(of: "`", with: "")
        return collapseWhitespace(text)
    }

    private static func extractBulletHighlights(
        from text: String,
        excluding: [String?],
        limit: Int
    ) -> [String] {
        var items: [String] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let item = extractMarkdownListItem(from: trimmed) else { continue }
            let clean = truncateSingleLine(item, maxLength: 140)
            if excluding.contains(where: { isEffectivelyEqual(clean, $0) }) {
                continue
            }
            if !items.contains(clean) {
                items.append(clean)
            }
            if items.count >= limit {
                break
            }
        }
        return items
    }

    /// Shortens deep Unix-like absolute paths (`/Users/<user>/.../parent/file`, `/Volumes/...`,
    /// `/tmp/...`) and home-relative paths (`~/.../parent/file`) inside derived display titles
    /// to `…/<parent>/<file>` (preserving 1–2 layer paths unchanged) without hardcoding any
    /// project-specific names or directories, while keeping surrounding prompt text intact.
    public static func compactPathsForDisplayTitle(_ text: String) -> String {
        guard text.contains("/") else { return text }

        let chars = Array(text)
        var result = ""
        result.reserveCapacity(text.count)

        var i = 0
        while i < chars.count {
            if chars[i] == "~", i + 1 < chars.count, chars[i + 1] == "/",
               isValidPathStartBoundary(chars: chars, index: i, isTilde: true),
               let match = parsePathMatch(chars: chars, startIndex: i) {
                result.append(formatCompactedPath(match, originalChars: chars))
                i = match.endIndex
                continue
            }

            if chars[i] == "/",
               isValidPathStartBoundary(chars: chars, index: i, isTilde: false),
               let match = parsePathMatch(chars: chars, startIndex: i) {
                result.append(formatCompactedPath(match, originalChars: chars))
                i = match.endIndex
                continue
            }

            result.append(chars[i])
            i += 1
        }

        return result
    }

    private struct PathMatch {
        let isTilde: Bool
        let startIndex: Int
        let endIndex: Int
        let components: [String]
        let hasTrailingSlash: Bool
    }

    private static let pathHardDelimiters: Set<Character> = [
        "\"", "'", "`", "(", ")", "[", "]", "{", "}", "<", ">",
        ",", ";", ":", "!", "?", "=", "|",
        "，", "。", "、", "；", "：", "！", "？",
        "（", "）", "「", "」", "『", "』", "【", "】",
        "《", "》", "〈", "〉", "“", "”", "‘", "’", "…", "—"
    ]

    private static let segmentConnectorStopWords: Set<String> = [
        "and", "or", "with", "for", "from", "to", "into", "onto",
        "vs", "versus", "then", "please",
        "並", "與", "和", "及", "或", "請", "的", "在", "中", "把", "將"
    ]

    private static func isASCIIAlphaNumeric(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else {
            return false
        }
        return (scalar >= "0" && scalar <= "9")
            || (scalar >= "A" && scalar <= "Z")
            || (scalar >= "a" && scalar <= "z")
    }

    private static func isPathHardDelimiter(_ ch: Character) -> Bool {
        if ch.isWhitespace && ch != " " {
            return true
        }
        return pathHardDelimiters.contains(ch)
    }

    private static func isValidPathStartBoundary(chars: [Character], index: Int, isTilde: Bool) -> Bool {
        guard index > 0 else { return true }
        let prev = chars[index - 1]
        if prev == "/" || isASCIIAlphaNumeric(prev) {
            return false
        }
        if isTilde && prev == "~" {
            return false
        }
        return true
    }

    private static func matchingClosingQuoteIndex(chars: [Character], startIndex: Int) -> Int? {
        guard startIndex > 0 else { return nil }
        let opener = chars[startIndex - 1]
        guard opener == "\"" || opener == "'" || opener == "`" else { return nil }
        var idx = startIndex
        while idx < chars.count {
            let ch = chars[idx]
            if ch == "\n" || ch == "\r" {
                return nil
            }
            if ch == opener {
                // Avoid treating an apostrophe inside a contraction (e.g. `it's`) as a closing quote
                if idx + 1 < chars.count {
                    let next = chars[idx + 1]
                    if !next.isWhitespace && !isPathHardDelimiter(next) {
                        idx += 1
                        continue
                    }
                }
                return idx
            }
            idx += 1
        }
        return nil
    }

    private static func parsePathMatch(chars: [Character], startIndex: Int) -> PathMatch? {
        let isTilde = chars[startIndex] == "~"
        var cursor = startIndex + (isTilde ? 2 : 1)
        guard cursor < chars.count else { return nil }

        let quoteEndIndex = matchingClosingQuoteIndex(chars: chars, startIndex: startIndex)
        let upperBound = quoteEndIndex ?? chars.count

        // Require a valid initial component character after `/` or `~/`
        let firstChar = chars[cursor]
        if firstChar == "/" || firstChar.isWhitespace || isPathHardDelimiter(firstChar) {
            return nil
        }

        var components: [String] = []
        var hasTrailingSlash = false

        while cursor < upperBound {
            if quoteEndIndex != nil {
                var segEnd = cursor
                while segEnd < upperBound && chars[segEnd] != "/" {
                    segEnd += 1
                }
                let segment = String(chars[cursor..<segEnd]).trimmingCharacters(in: .whitespaces)
                guard !segment.isEmpty else { break }
                components.append(segment)
                if segEnd < upperBound && chars[segEnd] == "/" {
                    hasTrailingSlash = true
                    cursor = segEnd + 1
                    continue
                } else {
                    hasTrailingSlash = false
                    cursor = segEnd
                    break
                }
            }

            // Unquoted scan: read segment word by word
            let segStart = cursor
            var pos = cursor
            var currentSegment = ""
            var closedBySlash = false

            while pos < upperBound {
                let ch = chars[pos]
                if ch == "/" {
                    closedBySlash = true
                    break
                }
                if isPathHardDelimiter(ch) {
                    break
                }
                if ch == "\\" && pos + 1 < upperBound && chars[pos + 1] == " " {
                    currentSegment.append("\\ ")
                    pos += 2
                    continue
                }
                if ch == " " {
                    // Only continue across a single space if this looks like an intermediate directory segment closed by `/`
                    if !isLikelyFilenameWithExtension(currentSegment),
                       let slashIndex = lookaheadDirectorySlash(chars: chars, fromSpaceAt: pos, upperBound: upperBound) {
                        currentSegment = String(chars[segStart..<slashIndex])
                        pos = slashIndex
                        closedBySlash = true
                    }
                    break
                }
                currentSegment.append(ch)
                pos += 1
            }

            if currentSegment.isEmpty {
                break
            }

            if closedBySlash {
                components.append(currentSegment)
                hasTrailingSlash = true
                cursor = pos + 1
                // Stop if next char is whitespace, delimiter, or another `/`
                if cursor < upperBound {
                    let next = chars[cursor]
                    if next == "/" || next.isWhitespace || isPathHardDelimiter(next) {
                        break
                    }
                }
            } else {
                // Trim a trailing sentence-ending period (e.g. `.../spec.md.`) without breaking `..`
                var finalSeg = currentSegment
                var endPos = pos
                if finalSeg.count >= 2,
                   finalSeg.hasSuffix("."),
                   !finalSeg.hasSuffix(".."),
                   let beforeDot = finalSeg.dropLast().last,
                   beforeDot.isLetter || beforeDot.isNumber {
                    finalSeg.removeLast()
                    endPos -= 1
                }
                components.append(finalSeg)
                hasTrailingSlash = false
                cursor = endPos
                break
            }
        }

        guard !components.isEmpty else { return nil }
        return PathMatch(
            isTilde: isTilde,
            startIndex: startIndex,
            endIndex: cursor,
            components: components,
            hasTrailingSlash: hasTrailingSlash
        )
    }

    private static func lookaheadDirectorySlash(
        chars: [Character],
        fromSpaceAt spaceIndex: Int,
        upperBound: Int
    ) -> Int? {
        let maxLookaheadChars = 60
        let maxSpacesInSegment = 3

        var idx = spaceIndex + 1
        guard idx < upperBound else { return nil }
        // Disallow double space (`  `) or space immediately before slash (` /`)
        if chars[idx] == " " || chars[idx] == "/" || isPathHardDelimiter(chars[idx]) {
            return nil
        }

        var spacesSeen = 1
        var currentWord = ""
        let limit = min(upperBound, spaceIndex + maxLookaheadChars)

        while idx < limit {
            let ch = chars[idx]
            if ch == "/" {
                if currentWord.isEmpty || segmentConnectorStopWords.contains(currentWord.lowercased()) {
                    return nil
                }
                return idx
            }
            if isPathHardDelimiter(ch) {
                return nil
            }
            if ch == " " {
                if currentWord.isEmpty || isLikelyFilenameWithExtension(currentWord) {
                    return nil
                }
                if segmentConnectorStopWords.contains(currentWord.lowercased()) {
                    return nil
                }
                spacesSeen += 1
                if spacesSeen > maxSpacesInSegment {
                    return nil
                }
                if idx + 1 >= limit || chars[idx + 1] == " " || chars[idx + 1] == "/" {
                    return nil
                }
                currentWord = ""
                idx += 1
                continue
            }
            currentWord.append(ch)
            idx += 1
        }
        return nil
    }

    private static func isLikelyFilenameWithExtension(_ token: String) -> Bool {
        guard let dotIndex = token.lastIndex(of: ".") else { return false }
        let base = token[..<dotIndex]
        let ext = token[token.index(after: dotIndex)...]
        guard !base.isEmpty, (1...6).contains(ext.count) else { return false }
        guard let firstExt = ext.first, isASCIIAlpha(firstExt) else { return false }
        return ext.allSatisfy { isASCIIAlphaNumeric($0) }
    }

    private static func isASCIIAlpha(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else {
            return false
        }
        return (scalar >= "A" && scalar <= "Z") || (scalar >= "a" && scalar <= "z")
    }

    private static func formatCompactedPath(_ match: PathMatch, originalChars: [Character]) -> String {
        let count = match.components.count
        guard count >= 3 else {
            return String(originalChars[match.startIndex..<match.endIndex])
        }
        let trailing = match.hasTrailingSlash ? "/" : ""
        // Avoid exposing `/Users/<username>/<file>` or `/home/<username>/<file>` when 3 components total
        if count == 3 && !match.isTilde && (match.components[0] == "Users" || match.components[0] == "home") {
            return "…/\(match.components[2])\(trailing)"
        }
        let parent = match.components[count - 2]
        let leaf = match.components[count - 1]
        return "…/\(parent)/\(leaf)\(trailing)"
    }

    private static func deriveTitle(from text: String) -> String? {
        let singleLine = collapseWhitespace(text)
        guard !singleLine.isEmpty else { return nil }
        let compacted = compactPathsForDisplayTitle(singleLine)
        return truncateSingleLine(compacted, maxLength: 64)
    }

    private static func truncateSingleLine(_ text: String, maxLength: Int) -> String {
        let collapsed = collapseWhitespace(text)
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(max(1, maxLength - 1))).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func truncateSummary(_ text: String, maxLength: Int) -> String {
        let collapsed = collapseWhitespace(text)
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(max(1, maxLength - 1))).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func isEffectivelyEqual(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let l = lhs.map({ collapseWhitespace($0).lowercased() }),
              let r = rhs.map({ collapseWhitespace($0).lowercased() }),
              !l.isEmpty, !r.isEmpty else {
            return false
        }
        return l == r
    }

    private static func decodePbtxtEscapes(_ input: String) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(input.utf8.count)
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count {
                let next = chars[i + 1]
                if next >= "0", next <= "7", i + 3 < chars.count,
                   chars[i + 2] >= "0", chars[i + 2] <= "7",
                   chars[i + 3] >= "0", chars[i + 3] <= "7" {
                    let octStr = String(chars[(i + 1)...(i + 3)])
                    if let val = UInt8(octStr, radix: 8) {
                        bytes.append(val)
                        i += 4
                        continue
                    }
                }
                switch next {
                case "n": bytes.append(0x0A); i += 2; continue
                case "t": bytes.append(0x09); i += 2; continue
                case "\"": bytes.append(0x22); i += 2; continue
                case "\\": bytes.append(0x5C); i += 2; continue
                default: break
                }
            }
            bytes.append(contentsOf: String(chars[i]).utf8)
            i += 1
        }
        return String(bytes: bytes, encoding: .utf8) ?? input
    }

    private static func readSmallFile(at url: URL, maxBytes: Int) -> Data? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.intValue,
              size <= maxBytes else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    private static func readTranscriptHead(at url: URL, maxBytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes), !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func tableColumns(db: OpaquePointer, tableName: String) -> Set<String> {
        var cols: Set<String> = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "PRAGMA table_info(\(tableName));", -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let name = columnString(stmt, index: 1) {
                    cols.insert(name)
                }
            }
        }
        return cols
    }

    private static func columnString(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: cStr)
    }

    private static func nonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
