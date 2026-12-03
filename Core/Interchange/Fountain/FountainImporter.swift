import Foundation

struct FountainImportResult: Equatable {
    var document: StudioDocument
    var report: InterchangeReport
}

enum FountainImporter {
    private static let recognizedTitleKeys: Set<String> = [
        "title", "credit", "author", "authors", "source",
        "draft date", "date", "contact", "copyright", "notes",
        "episode/draft", "episode", "draft", "revision", "series"
    ]

    static func importDocument(_ data: Data, episodeTitle: String? = nil, language: AppLanguage = .current) throws -> StudioDocument {
        try importWithReport(data, episodeTitle: episodeTitle, language: language).document
    }

    static func importWithReport(_ data: Data, episodeTitle: String? = nil, language: AppLanguage = .current) throws -> FountainImportResult {
        guard !data.isEmpty else {
            throw FountainError.emptyDocument
        }
        if data.contains(0) {
            throw FountainError.malformedContent(AppStrings.fountainErrorBinaryNUL(language))
        }
        guard var rawString = String(data: data, encoding: .utf8) else {
            throw FountainError.invalidUTF8
        }
        if rawString.hasPrefix("\u{FEFF}") {
            rawString.removeFirst()
        }
        let normalized = rawString
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping

        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FountainError.emptyDocument
        }

        var report = InterchangeReport()
        let (withoutBoneyard, boneyards) = stripBoneyards(normalized, language: language, report: &report)

        let rawLines = withoutBoneyard.components(separatedBy: "\n")
        var cursor = 0
        while cursor < rawLines.count && rawLines[cursor].trimmingCharacters(in: .whitespaces).isEmpty {
            cursor += 1
        }

        var titlePage = TitlePage()
        var titleExtras: [String: JSONValue] = [:]

        if cursor < rawLines.count && startsTitlePageBlock(rawLines, from: cursor) {
            cursor = parseTitlePageBlock(rawLines, from: cursor, into: &titlePage, extras: &titleExtras)
            if TitlePagePrint.hasContent(titlePage) {
                report.retainedFeatures.insert("titlePage")
            }
        }

        var acts: [Act] = []
        var currentActTitle: String? = nil
        var currentScenes: [Scene] = []
        var inDialogueBlock = false
        var synopses: [JSONValue] = []
        var subSections: [JSONValue] = []

        func flushActIfNeeded(nextTitle: String?) {
            if !currentScenes.isEmpty {
                acts.append(Act(title: currentActTitle, scenes: currentScenes))
                currentScenes = []
            }
            currentActTitle = nextTitle
        }

        func appendElement(_ element: ScriptElement, sceneNumber: String? = nil) {
            if element.type == .sceneHeading {
                if currentScenes.isEmpty || !currentScenes[currentScenes.count - 1].elements.isEmpty {
                    currentScenes.append(Scene(number: sceneNumber, heading: element.text, elements: [element]))
                } else {
                    currentScenes[currentScenes.count - 1].number = sceneNumber
                    currentScenes[currentScenes.count - 1].heading = element.text
                    currentScenes[currentScenes.count - 1].elements.append(element)
                }
            } else {
                if currentScenes.isEmpty {
                    currentScenes.append(Scene(elements: []))
                }
                currentScenes[currentScenes.count - 1].elements.append(element)
            }
        }

        var i = cursor
        while i < rawLines.count {
            let line = rawLines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Blank line ends any active dialogue block.
            if trimmed.isEmpty {
                // In Fountain, two or more spaces on a line inside dialogue is an intentional empty dialogue line.
                if inDialogueBlock && line.count >= 2 && line.allSatisfy({ $0 == " " }) {
                    appendElement(ScriptElement(type: .dialogue, runs: [TextRun(text: "")]))
                } else {
                    inDialogueBlock = false
                }
                i += 1
                continue
            }

            // Page break: === (3 or more '=' characters)
            if trimmed.count >= 3 && trimmed.allSatisfy({ $0 == "=" }) {
                inDialogueBlock = false
                report.unsupportedFeatures.insert("fountain.pageBreak")
                i += 1
                continue
            }

            // Section headings: # Act / ## Sequence
            if trimmed.hasPrefix("#") {
                inDialogueBlock = false
                let level = trimmed.prefix(while: { $0 == "#" }).count
                let sectionTitle = String(trimmed.dropFirst(level)).trimmingCharacters(in: .whitespaces)
                if level == 1 {
                    flushActIfNeeded(nextTitle: sectionTitle.isEmpty ? nil : sectionTitle)
                    report.retainedFeatures.insert("fountain.actSection")
                } else {
                    subSections.append(.string(trimmed))
                    report.unsupportedFeatures.insert("fountain.subSection")
                }
                i += 1
                continue
            }

            // Synopsis: = ...
            if trimmed.hasPrefix("=") {
                inDialogueBlock = false
                let synopsis = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                if !synopsis.isEmpty {
                    synopses.append(.string(synopsis))
                }
                report.unsupportedFeatures.insert("fountain.synopsis")
                i += 1
                continue
            }

            // Extract inline Fountain notes [[ ... ]] before classifying element.
            let (cleanedLine, lineNotes) = extractNotes(from: line, language: language, report: &report)
            let cleanedTrimmed = cleanedLine.trimmingCharacters(in: .whitespaces)
            if cleanedTrimmed.isEmpty && !lineNotes.isEmpty {
                // Standalone note line
                i += 1
                continue
            }

            let prevIsBlank = (i == cursor) || rawLines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty
            let nextIsBlank = (i + 1 >= rawLines.count) || rawLines[i + 1].trimmingCharacters(in: .whitespaces).isEmpty

            var extraMeta: [String: JSONValue] = [:]
            if !lineNotes.isEmpty {
                extraMeta["notes"] = .list(lineNotes.map { .string($0) })
            }

            // Dialogue continuation block (Parenthetical or Dialogue)
            if inDialogueBlock {
                if cleanedTrimmed.hasPrefix("(") && cleanedTrimmed.hasSuffix(")") {
                    let runs = parseInlineRuns(cleanedTrimmed, as: .parenthetical, report: &report)
                    let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                    appendElement(ScriptElement(type: .parenthetical, runs: runs, sourceMetadata: meta))
                    report.retainedFeatures.insert("element:parenthetical")
                } else {
                    let runs = parseInlineRuns(cleanedTrimmed, as: .dialogue, report: &report)
                    let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                    appendElement(ScriptElement(type: .dialogue, runs: runs, sourceMetadata: meta))
                    report.retainedFeatures.insert("element:dialogue")
                }
                i += 1
                continue
            }

            // Forced Action: !...
            if cleanedTrimmed.hasPrefix("!") {
                let body = String(cleanedTrimmed.dropFirst())
                let runs = parseInlineRuns(body, as: .action, report: &report)
                let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                appendElement(ScriptElement(type: .action, runs: runs, sourceMetadata: meta))
                report.retainedFeatures.insert("element:action")
                report.retainedFeatures.insert("fountain.forcedAction")
                i += 1
                continue
            }

            // Centered Text: >...<
            if cleanedTrimmed.hasPrefix(">") && cleanedTrimmed.hasSuffix("<") && cleanedTrimmed.count >= 2 {
                let body = String(cleanedTrimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                let runs = parseInlineRuns(body, as: .action, report: &report)
                extraMeta["centered"] = .bool(true)
                appendElement(ScriptElement(type: .action, runs: runs, sourceMetadata: ["fountain": .object(extraMeta)]))
                report.unsupportedFeatures.insert("fountain.centeredText")
                i += 1
                continue
            }

            // Forced Transition: >...
            if cleanedTrimmed.hasPrefix(">") {
                let body = String(cleanedTrimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                let runs = parseInlineRuns(body, as: .transition, report: &report)
                let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                appendElement(ScriptElement(type: .transition, runs: runs, sourceMetadata: meta))
                report.retainedFeatures.insert("element:transition")
                report.retainedFeatures.insert("fountain.forcedTransition")
                i += 1
                continue
            }

            // Lyrics: ~...
            if cleanedTrimmed.hasPrefix("~") {
                let body = String(cleanedTrimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                let runs = parseInlineRuns(body, as: .action, report: &report)
                extraMeta["lyrics"] = .bool(true)
                appendElement(ScriptElement(type: .action, runs: runs, sourceMetadata: ["fountain": .object(extraMeta)]))
                report.unsupportedFeatures.insert("fountain.lyrics")
                i += 1
                continue
            }

            // Forced Scene Heading: .SOMETHING (not ellipsis '...')
            if prevIsBlank && cleanedTrimmed.hasPrefix(".") && !cleanedTrimmed.hasPrefix("..") && cleanedTrimmed.count > 1 {
                let rawBody = String(cleanedTrimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                let (headingText, sceneNumber) = extractSceneNumber(from: rawBody)
                let runs = parseInlineRuns(headingText, as: .sceneHeading, report: &report)
                let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                appendElement(ScriptElement(type: .sceneHeading, runs: runs, sourceMetadata: meta), sceneNumber: sceneNumber)
                report.retainedFeatures.insert("element:sceneHeading")
                report.retainedFeatures.insert("fountain.forcedSceneHeading")
                if sceneNumber != nil { report.retainedFeatures.insert("sceneNumber") }
                i += 1
                continue
            }

            // Standard Scene Heading
            if prevIsBlank && FountainSyntax.matchesSceneHeadingPrefix(cleanedTrimmed) {
                let (headingText, sceneNumber) = extractSceneNumber(from: cleanedTrimmed)
                let runs = parseInlineRuns(headingText, as: .sceneHeading, report: &report)
                let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                appendElement(ScriptElement(type: .sceneHeading, runs: runs, sourceMetadata: meta), sceneNumber: sceneNumber)
                report.retainedFeatures.insert("element:sceneHeading")
                if sceneNumber != nil { report.retainedFeatures.insert("sceneNumber") }
                i += 1
                continue
            }

            // Standard Transition: preceded and followed by blank line, ALL-CAPS ending in TO:
            if prevIsBlank && nextIsBlank && FountainSyntax.isStandardTransition(cleanedTrimmed) {
                let runs = parseInlineRuns(cleanedTrimmed, as: .transition, report: &report)
                let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                appendElement(ScriptElement(type: .transition, runs: runs, sourceMetadata: meta))
                report.retainedFeatures.insert("element:transition")
                i += 1
                continue
            }

            // Forced Character: @NAME
            if prevIsBlank && cleanedTrimmed.hasPrefix("@") && cleanedTrimmed.count > 1 {
                var body = String(cleanedTrimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                var attrs: Properties = [:]
                if body.hasSuffix("^") {
                    body = String(body.dropLast()).trimmingCharacters(in: .whitespaces)
                    attrs["dualDialogue"] = .bool(true)
                    report.unsupportedFeatures.insert("fountain.dualDialogue")
                }
                let runs = parseInlineRuns(body, as: .character, report: &report)
                let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                appendElement(ScriptElement(type: .character, runs: runs, attributes: attrs, sourceMetadata: meta))
                report.retainedFeatures.insert("element:character")
                report.retainedFeatures.insert("fountain.forcedCharacter")
                inDialogueBlock = !nextIsBlank
                i += 1
                continue
            }

            // Standard Character: preceded by blank line, followed by non-blank line, ALL-CAPS
            if prevIsBlank && !nextIsBlank {
                var candidate = cleanedTrimmed
                var isDual = false
                if candidate.hasSuffix("^") {
                    candidate = String(candidate.dropLast()).trimmingCharacters(in: .whitespaces)
                    isDual = true
                }
                if FountainSyntax.isNaturalCharacter(candidate) {
                    var attrs: Properties = [:]
                    if isDual {
                        attrs["dualDialogue"] = .bool(true)
                        report.unsupportedFeatures.insert("fountain.dualDialogue")
                    }
                    let runs = parseInlineRuns(candidate, as: .character, report: &report)
                    let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
                    appendElement(ScriptElement(type: .character, runs: runs, attributes: attrs, sourceMetadata: meta))
                    report.retainedFeatures.insert("element:character")
                    inDialogueBlock = true
                    i += 1
                    continue
                }
            }

            // Default: Action
            let runs = parseInlineRuns(cleanedTrimmed, as: .action, report: &report)
            let meta: Properties? = extraMeta.isEmpty ? nil : ["fountain": .object(extraMeta)]
            appendElement(ScriptElement(type: .action, runs: runs, sourceMetadata: meta))
            report.retainedFeatures.insert("element:action")
            i += 1
        }

        if !currentScenes.isEmpty {
            acts.append(Act(title: currentActTitle, scenes: currentScenes))
        }
        if acts.isEmpty {
            acts = [Act(scenes: [Scene(elements: [ScriptElement(type: .sceneHeading, runs: [TextRun(text: "")])])])]
        }

        var document = StudioDocument()
        document.formatProfile = .screenplay
        document.titlePage = titlePage

        var fountainMeta: [String: JSONValue] = [:]
        if !titleExtras.isEmpty { fountainMeta["titlePageExtras"] = .object(titleExtras) }
        if !boneyards.isEmpty { fountainMeta["boneyard"] = .list(boneyards.map { .string($0) }) }
        if !synopses.isEmpty { fountainMeta["synopses"] = .list(synopses) }
        if !subSections.isEmpty { fountainMeta["subSections"] = .list(subSections) }
        if !fountainMeta.isEmpty {
            document.customData["fountain"] = .object(fountainMeta)
        }

        let trimmedEpisodeTitle = episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedEpisodeTitle = trimmedEpisodeTitle.isEmpty
            ? AppStrings.episodeDefault(1, language)
            : trimmedEpisodeTitle.precomposedStringWithCanonicalMapping
        document.episodes = [Episode(title: resolvedEpisodeTitle, acts: acts)]

        try document.validate()
        return FountainImportResult(document: document, report: report)
    }

    // MARK: - Title Page Parsing

    private static func startsTitlePageBlock(_ lines: [String], from start: Int) -> Bool {
        let first = lines[start]
        guard !first.hasPrefix(" "), !first.hasPrefix("\t"),
              let parsed = splitTitleKeyValue(first) else { return false }
        let keyLower = parsed.key.lowercased()
        if recognizedTitleKeys.contains(keyLower) {
            return true
        }
        // Reject uppercase screenplay cues like "FADE IN:" or "CUT TO:"
        if FountainSyntax.isAllUppercaseWithLetter(parsed.key) && parsed.value.isEmpty {
            return false
        }
        // Check if followed by an indented continuation line or another key:value line before blank line
        if start + 1 < lines.count {
            let next = lines[start + 1]
            if isIndentedContinuation(next) { return true }
            if let nextKV = splitTitleKeyValue(next), recognizedTitleKeys.contains(nextKV.key.lowercased()) {
                return true
            }
        }
        return false
    }

    private static func parseTitlePageBlock(_ lines: [String], from start: Int, into page: inout TitlePage, extras: inout [String: JSONValue]) -> Int {
        var pairs: [(key: String, values: [String])] = []
        var i = start
        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1
                break
            }
            if isIndentedContinuation(line), !pairs.isEmpty {
                let value = line.trimmingCharacters(in: .whitespaces)
                if !value.isEmpty {
                    pairs[pairs.count - 1].values.append(value)
                }
            } else if let kv = splitTitleKeyValue(line) {
                var vals: [String] = []
                if !kv.value.isEmpty { vals.append(kv.value) }
                pairs.append((key: kv.key, values: vals))
            } else {
                // Unexpected non-key line inside header: treat as script start instead of dropping it.
                break
            }
            i += 1
        }

        for pair in pairs {
            let joined = pair.values.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else { continue }
            switch pair.key.lowercased() {
            case "title":
                page.title = pair.values.joined(separator: " ")
            case "episode/draft", "episode", "draft":
                page.episodeDraft = pair.values.joined(separator: " ")
            case "source":
                page.basedOn = pair.values.joined(separator: " ")
            case "author", "authors":
                page.author = pair.values.joined(separator: ", ")
            case "draft date", "date":
                page.date = pair.values.joined(separator: " ")
            case "contact":
                for line in pair.values {
                    FDXImporter.assignContactLine(line, to: &page)
                }
            default:
                extras[pair.key] = .string(joined)
            }
        }
        return i
    }

    private static func splitTitleKeyValue(_ line: String) -> (key: String, value: String)? {
        guard !line.hasPrefix(" "), !line.hasPrefix("\t"),
              let colon = line.firstIndex(of: ":") else { return nil }
        let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        // Key characters must be reasonable header characters (letters, digits, spaces, /, -, _)
        let validKey = key.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "/" || $0 == "-" || $0 == "_"
        }
        guard validKey else { return nil }
        let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    private static func isIndentedContinuation(_ line: String) -> Bool {
        line.hasPrefix("   ") || line.hasPrefix("\t")
    }

    // MARK: - Boneyards, Notes, Scene Numbers

    private static func stripBoneyards(_ text: String, language: AppLanguage, report: inout InterchangeReport) -> (String, [String]) {
        var output = ""
        var boneyards: [String] = []
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx...].hasPrefix("/*") {
                let contentStart = text.index(idx, offsetBy: 2)
                if let closeRange = text.range(of: "*/", range: contentStart..<text.endIndex) {
                    let body = String(text[contentStart..<closeRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !body.isEmpty { boneyards.append(body) }
                    report.unsupportedFeatures.insert("fountain.boneyard")
                    idx = closeRange.upperBound
                } else {
                    let body = String(text[contentStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !body.isEmpty { boneyards.append(body) }
                    report.unsupportedFeatures.insert("fountain.boneyard")
                    report.warnings.append(AppStrings.fountainWarningUnclosedBoneyard(language))
                    break
                }
            } else {
                output.append(text[idx])
                idx = text.index(after: idx)
            }
        }
        return (output, boneyards)
    }

    private static func extractNotes(from line: String, language: AppLanguage, report: inout InterchangeReport) -> (String, [String]) {
        guard line.contains("[[") else { return (line, []) }
        var output = ""
        var notes: [String] = []
        var idx = line.startIndex
        while idx < line.endIndex {
            if line[idx...].hasPrefix("[[") {
                let contentStart = line.index(idx, offsetBy: 2)
                if let closeRange = line.range(of: "]]", range: contentStart..<line.endIndex) {
                    let body = String(line[contentStart..<closeRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !body.isEmpty { notes.append(body) }
                    report.unsupportedFeatures.insert("fountain.note")
                    idx = closeRange.upperBound
                } else {
                    report.warnings.append(AppStrings.fountainWarningUnclosedNote(language))
                    output.append(contentsOf: line[idx...])
                    break
                }
            } else {
                output.append(line[idx])
                idx = line.index(after: idx)
            }
        }
        return (output, notes)
    }

    private static func extractSceneNumber(from heading: String) -> (String, String?) {
        let trimmed = heading.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("#") else { return (trimmed, nil) }
        let withoutTrailing = trimmed.dropLast()
        guard let openHash = withoutTrailing.lastIndex(of: "#") else { return (trimmed, nil) }
        let number = String(withoutTrailing[withoutTrailing.index(after: openHash)...]).trimmingCharacters(in: .whitespaces)
        guard !number.isEmpty else { return (trimmed, nil) }
        let before = String(withoutTrailing[..<openHash]).trimmingCharacters(in: .whitespaces)
        guard !before.isEmpty else { return (trimmed, nil) }
        return (before, number)
    }

    // MARK: - Inline Formatting Parser (*, **, ***, _)

    static func parseInlineRuns(_ text: String, as elementType: ElementType, report: inout InterchangeReport) -> [TextRun] {
        var rawRuns: [TextRun] = []
        var buffer = ""
        var bold = false
        var italic = false
        var underline = false

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            var run = TextRun(text: elementType.normalize(buffer))
            if bold {
                run.isBold = true
                report.retainedFeatures.insert("style:bold")
            }
            if italic {
                run.isItalic = true
                report.retainedFeatures.insert("style:italic")
            }
            if underline {
                run.isUnderline = true
                report.retainedFeatures.insert("style:underline")
            }
            if let last = rawRuns.last, last.attributes == run.attributes {
                rawRuns[rawRuns.count - 1].text += run.text
            } else {
                rawRuns.append(run)
            }
            buffer = ""
        }

        func hasClosing(_ delimiter: String, after index: String.Index) -> Bool {
            guard index < text.endIndex else { return false }
            var search = text.index(after: index)
            while search < text.endIndex {
                if text[search] == "\\" {
                    let next = text.index(after: search)
                    if next < text.endIndex {
                        search = text.index(after: next)
                        continue
                    }
                }
                if text[search...].hasPrefix(delimiter) {
                    return true
                }
                search = text.index(after: search)
            }
            return false
        }

        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]

            // Backslash escape for literal *, _, \
            if ch == "\\" {
                let next = text.index(after: idx)
                if next < text.endIndex, ["*", "_", "\\"].contains(text[next]) {
                    buffer.append(text[next])
                    idx = text.index(after: next)
                    continue
                }
            }

            if text[idx...].hasPrefix("***") {
                let after = text.index(idx, offsetBy: 3)
                if (bold && italic) || hasClosing("***", after: after) {
                    flushBuffer()
                    bold.toggle()
                    italic.toggle()
                    idx = after
                    continue
                }
            }

            if text[idx...].hasPrefix("**") {
                let after = text.index(idx, offsetBy: 2)
                if bold || hasClosing("**", after: after) {
                    flushBuffer()
                    bold.toggle()
                    idx = after
                    continue
                }
            }

            if ch == "*" {
                let after = text.index(after: idx)
                if italic || hasClosing("*", after: after) {
                    flushBuffer()
                    italic.toggle()
                    idx = after
                    continue
                }
            }

            if ch == "_" {
                let after = text.index(after: idx)
                if underline || hasClosing("_", after: after) {
                    flushBuffer()
                    underline.toggle()
                    idx = after
                    continue
                }
            }

            buffer.append(ch)
            idx = text.index(after: idx)
        }
        flushBuffer()

        if rawRuns.isEmpty {
            return [TextRun(text: elementType.normalize(""))]
        }
        return rawRuns
    }
}
