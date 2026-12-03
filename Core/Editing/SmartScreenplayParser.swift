import Foundation

typealias Paragraph = ScriptElement

enum FormatIssueKind: Equatable, Sendable {
    case strayWhitespace
    case redundantEmptyParagraph
    case actionShouldBeSceneHeading
    case orphanCharacter
    case orphanDialogue
    case orphanParenthetical
}

struct FormatIssue: Equatable, Identifiable, Sendable {
    let id: String
    let paragraphIndex: Int
    let elementID: UUID
    let elementType: ElementType
    let kind: FormatIssueKind
    let excerpt: String
    let suggestedType: ElementType?
    let removesParagraph: Bool
}

enum SmartScreenplayParser {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static let dotScenePrefixes: [String] = [
        "INT./EXT.",
        "EXT./INT.",
        "INT/EXT.",
        "EXT/INT.",
        "I/E.",
        "INT.",
        "EXT.",
        "EST.",
        "BRENDA.",
        "JASHTË.",
        "BR.",
        "JASH."
    ]

    private static let spaceScenePrefixes: [String] = [
        "INT./EXT ",
        "EXT./INT ",
        "INT/EXT ",
        "EXT/INT ",
        "I/E "
    ]

    private static let upperOnlySpaceScenePrefixes: [String] = [
        "INT ",
        "EXT ",
        "EST "
    ]

    private static let knownExactTransitions: Set<String> = [
        "FADE OUT.",
        "FADE OUT",
        "FADE TO BLACK.",
        "FADE TO BLACK",
        "CUT TO BLACK.",
        "CUT TO BLACK",
        "THE END.",
        "THE END",
        "FUND.",
        "FUNDI.",
        "SHUARJE.",
        "ERRËSIRË.",
        "BLACKOUT.",
        "BLACKOUT",
        "INTERCUT.",
        "FLASHBACK.",
        "END FLASHBACK."
    ]

    private static let knownTransitionColonSuffixes: [String] = [
        "TO:",
        "NË:",
        "IN:",
        "OUT:",
        "UP:",
        "DOWN:",
        "WITH:",
        "ON:",
        "BACK:"
    ]

    private struct RawLine {
        let indent: Int
        let trimmed: String
        var isEmpty: Bool { trimmed.isEmpty }
    }

    // MARK: - Public API

    /// Single-pass screenplay detection and parsing: returns parsed screenplay paragraphs
    /// when multi-line plain text exhibits recognizable screenplay structure, or `nil` otherwise.
    static func parseIfScreenplay(_ rawText: String) -> [Paragraph]? {
        let normalized = normalizeLineEndingsAndNFC(rawText)
        guard normalized.contains("\n") else { return nil }
        let parsed = parseNormalized(normalized)
        guard !parsed.isEmpty else { return nil }

        if parsed.contains(where: { $0.type == .sceneHeading }) {
            return parsed
        }
        for i in parsed.indices {
            if parsed[i].type == .character,
               i + 1 < parsed.count,
               parsed[i + 1].type == .dialogue || parsed[i + 1].type == .parenthetical {
                return parsed
            }
        }
        if parsed.count >= 2 && parsed.contains(where: { $0.type == .transition }) {
            return parsed
        }
        return nil
    }

    /// Returns `true` when multi-line plain text exhibits recognizable screenplay structure
    /// (scene headings, character + dialogue/parenthetical blocks, or screenplay transitions).
    static func looksLikeScreenplay(_ rawText: String) -> Bool {
        parseIfScreenplay(rawText) != nil
    }

    /// Parses raw plain text (including indented Final Draft / LLM / `.txt` exports)
    /// into clean, NFC-normalized screenplay paragraphs with zero leading/trailing indentation
    /// spaces and zero empty spacer paragraphs.
    static func parse(_ rawText: String) -> [Paragraph] {
        parseNormalized(normalizeLineEndingsAndNFC(rawText))
    }

    private static func parseNormalized(_ normalized: String) -> [Paragraph] {
        let splitLines = normalized.components(separatedBy: "\n")
        let lines: [RawLine] = splitLines.map { raw in
            RawLine(indent: leadingIndentWidth(raw), trimmed: trimHorizontalWhitespace(raw))
        }
        return parseRawLines(lines, joinSoftWraps: true)
    }

    /// Reformats existing document paragraphs cleanly.
    /// - If paragraphs contain blank separator lines or leading indentation (e.g. raw pasted lines),
    ///   joins and parses them as raw text (collapsing blank spacers and joining soft-wrapped lines).
    /// - If paragraphs are already separated without blank spacers or indentation, reclassifies and
    ///   normalizes each paragraph while preserving intentional paragraph breaks.
    static func reformat(paragraphs: [Paragraph]) -> [Paragraph] {
        guard !paragraphs.isEmpty else { return [] }
        let hasBlankOrIndented = paragraphs.contains { el in
            let text = normalizeNFC(el.text)
            let trimmed = trimHorizontalWhitespace(text)
            if trimmed.isEmpty { return true }
            return leadingIndentWidth(text) >= 2
        }
        if hasBlankOrIndented {
            let joined = paragraphs.map(\.text).joined(separator: "\n")
            return parse(joined)
        }
        let lines = paragraphs.map { el in
            RawLine(indent: leadingIndentWidth(el.text), trimmed: trimHorizontalWhitespace(normalizeNFC(el.text)))
        }
        return parseRawLines(lines, joinSoftWraps: false)
    }

    /// Scans paragraphs for screenplay formatting anomalies:
    /// 1. Leading/trailing stray indentation spaces.
    /// 2. Redundant empty spacer paragraphs.
    /// 3. Action line starting with `INT.`/`EXT.`/`I/E.` (should be Scene Heading).
    /// 4. Character not followed by Dialogue or Parenthetical.
    /// 5. Parenthetical or Dialogue appearing without a preceding Character.
    static func diagnose(paragraphs: [Paragraph]) -> [FormatIssue] {
        guard !paragraphs.isEmpty else { return [] }
        var issues: [FormatIssue] = []
        let hasNonEmpty = paragraphs.contains { !trimHorizontalWhitespace(normalizeNFC($0.text)).isEmpty }

        for (index, element) in paragraphs.enumerated() {
            let rawText = normalizeNFC(element.text)
            let trimmed = trimHorizontalWhitespace(rawText)

            // Rule 2: Redundant empty paragraphs (never flag the sole paragraph of an empty document).
            if trimmed.isEmpty {
                if paragraphs.count > 1 && (hasNonEmpty || index > 0) {
                    issues.append(FormatIssue(
                        id: "\(index)-redundantEmpty",
                        paragraphIndex: index,
                        elementID: element.id,
                        elementType: element.type,
                        kind: .redundantEmptyParagraph,
                        excerpt: "",
                        suggestedType: nil,
                        removesParagraph: true
                    ))
                }
                continue
            }

            // Rule 1: Leading/trailing stray indentation spaces.
            if rawText != trimmed {
                issues.append(FormatIssue(
                    id: "\(index)-strayWhitespace",
                    paragraphIndex: index,
                    elementID: element.id,
                    elementType: element.type,
                    kind: .strayWhitespace,
                    excerpt: rawText,
                    suggestedType: element.type,
                    removesParagraph: false
                ))
            }

            // Rule 3: Action line starting with INT./EXT./I/E.
            if element.type == .action && isSceneHeading(trimmed) {
                issues.append(FormatIssue(
                    id: "\(index)-actionSceneHeading",
                    paragraphIndex: index,
                    elementID: element.id,
                    elementType: element.type,
                    kind: .actionShouldBeSceneHeading,
                    excerpt: trimmed,
                    suggestedType: .sceneHeading,
                    removesParagraph: false
                ))
            }

            // Rule 4: Character not followed by Dialogue or Parenthetical.
            if element.type == .character {
                let nextType = (index + 1 < paragraphs.count) ? paragraphs[index + 1].type : nil
                let nextIsEmpty = (index + 1 < paragraphs.count)
                    ? trimHorizontalWhitespace(normalizeNFC(paragraphs[index + 1].text)).isEmpty
                    : true
                if nextIsEmpty || (nextType != .dialogue && nextType != .parenthetical) {
                    let target: ElementType = isSceneHeading(trimmed) ? .sceneHeading : .action
                    issues.append(FormatIssue(
                        id: "\(index)-orphanCharacter",
                        paragraphIndex: index,
                        elementID: element.id,
                        elementType: element.type,
                        kind: .orphanCharacter,
                        excerpt: trimmed,
                        suggestedType: target,
                        removesParagraph: false
                    ))
                }
            }

            // Rule 5: Parenthetical or Dialogue without a preceding Character.
            if element.type == .dialogue || element.type == .parenthetical {
                if !hasPrecedingCharacter(at: index, in: paragraphs) {
                    issues.append(FormatIssue(
                        id: "\(index)-\(element.type == .parenthetical ? "orphanParenthetical" : "orphanDialogue")",
                        paragraphIndex: index,
                        elementID: element.id,
                        elementType: element.type,
                        kind: element.type == .parenthetical ? .orphanParenthetical : .orphanDialogue,
                        excerpt: trimmed,
                        suggestedType: .action,
                        removesParagraph: false
                    ))
                }
            }
        }

        return issues
    }

    /// Applies a targeted fix for a single `FormatIssue`, returning updated paragraphs.
    static func fix(issue: FormatIssue, in paragraphs: [Paragraph]) -> [Paragraph] {
        guard paragraphs.indices.contains(issue.paragraphIndex) else { return paragraphs }
        var result = paragraphs
        let idx = issue.paragraphIndex

        switch issue.kind {
        case .redundantEmptyParagraph:
            guard result.count > 1 else { return result }
            result.remove(at: idx)
            return result

        case .strayWhitespace:
            var element = result[idx]
            let cleaned = trimHorizontalWhitespace(normalizeNFC(element.text))
            element.runs = [TextRun(text: element.type.normalize(cleaned), attributes: inheritedAttributes(from: element))]
            result[idx] = element
            return result

        case .actionShouldBeSceneHeading:
            var element = result[idx]
            let cleaned = trimHorizontalWhitespace(normalizeNFC(element.text))
            element.type = .sceneHeading
            element.runs = [TextRun(text: ElementType.sceneHeading.normalize(cleaned), attributes: inheritedAttributes(from: element))]
            result[idx] = element
            return result

        case .orphanCharacter:
            var element = result[idx]
            let cleaned = trimHorizontalWhitespace(normalizeNFC(element.text))
            let target: ElementType = isSceneHeading(cleaned) ? .sceneHeading : .action
            element.type = target
            element.runs = [TextRun(text: target.normalize(cleaned), attributes: inheritedAttributes(from: element))]
            result[idx] = element
            return result

        case .orphanDialogue, .orphanParenthetical:
            var element = result[idx]
            let cleaned = trimHorizontalWhitespace(normalizeNFC(element.text))
            element.type = .action
            element.runs = [TextRun(text: ElementType.action.normalize(cleaned), attributes: inheritedAttributes(from: element))]
            result[idx] = element
            return result
        }
    }

    /// Resolves all detected formatting issues cleanly in a single deterministic pass.
    /// Removes redundant empty paragraphs first so accidental blank lines between Character
    /// and Dialogue repair the block rather than converting both to Action.
    static func fixAll(paragraphs: [Paragraph]) -> (elements: [Paragraph], fixedCount: Int) {
        guard !paragraphs.isEmpty else { return ([], 0) }
        let initialIssues = diagnose(paragraphs: paragraphs)
        guard !initialIssues.isEmpty else { return (paragraphs, 0) }

        var cleaned: [Paragraph] = []
        cleaned.reserveCapacity(paragraphs.count)
        var fixedCount = 0

        // Pass 1: Remove redundant empty paragraphs, trim whitespace, fix Action -> Scene Heading.
        for element in paragraphs {
            let rawText = normalizeNFC(element.text)
            let trimmed = trimHorizontalWhitespace(rawText)
            if trimmed.isEmpty {
                fixedCount += 1
                continue
            }

            var updated = element
            var changed = false

            if rawText != trimmed {
                changed = true
                fixedCount += 1
            }

            if updated.type == .action && isSceneHeading(trimmed) {
                updated.type = .sceneHeading
                changed = true
                fixedCount += 1
            }

            if changed || !updated.text.utf8.elementsEqual(updated.type.normalize(trimmed).utf8) {
                updated.runs = [TextRun(text: updated.type.normalize(trimmed), attributes: inheritedAttributes(from: updated))]
            }
            cleaned.append(updated)
        }

        if cleaned.isEmpty {
            let fallback = Paragraph(id: paragraphs[0].id, type: paragraphs[0].type, runs: [TextRun(text: "")])
            return ([fallback], max(0, paragraphs.count - 1))
        }

        // Pass 2: Repair orphan Dialogue/Parenthetical (without preceding Character).
        for i in cleaned.indices {
            if (cleaned[i].type == .dialogue || cleaned[i].type == .parenthetical),
               !hasPrecedingCharacter(at: i, in: cleaned) {
                let text = trimHorizontalWhitespace(normalizeNFC(cleaned[i].text))
                cleaned[i].type = .action
                cleaned[i].runs = [TextRun(text: ElementType.action.normalize(text), attributes: inheritedAttributes(from: cleaned[i]))]
                fixedCount += 1
            }
        }

        // Pass 3: Repair orphan Character (not followed by Dialogue or Parenthetical).
        for i in cleaned.indices where cleaned[i].type == .character {
            let nextType = (i + 1 < cleaned.count) ? cleaned[i + 1].type : nil
            if nextType != .dialogue && nextType != .parenthetical {
                let text = trimHorizontalWhitespace(normalizeNFC(cleaned[i].text))
                let target: ElementType = isSceneHeading(text) ? .sceneHeading : .action
                cleaned[i].type = target
                cleaned[i].runs = [TextRun(text: target.normalize(text), attributes: inheritedAttributes(from: cleaned[i]))]
                fixedCount += 1
            }
        }

        return (cleaned, max(fixedCount, 1))
    }

    // MARK: - Core Line State Machine

    private static func parseRawLines(_ lines: [RawLine], joinSoftWraps: Bool) -> [Paragraph] {
        var result: [Paragraph] = []
        result.reserveCapacity(lines.count)

        var inDialogueBlock = false
        var blockWasIndented = false
        var dialogueIndent: Int? = nil

        func appendOrJoin(_ type: ElementType, text: String, canJoinPrevious: Bool) {
            let normalizedText = type.normalize(text)
            if joinSoftWraps && canJoinPrevious, let last = result.last, last.type == type {
                let joined = last.text + " " + normalizedText
                result[result.count - 1].runs = [TextRun(text: type.normalize(joined))]
            } else {
                result.append(Paragraph(type: type, runs: [TextRun(text: normalizedText)]))
            }
        }

        var prevWasBlank = true
        var i = 0
        while i < lines.count {
            let line = lines[i]

            // Collapse blank separator lines cleanly.
            if line.isEmpty {
                inDialogueBlock = false
                blockWasIndented = false
                dialogueIndent = nil
                prevWasBlank = true
                i += 1
                continue
            }

            let nextLine: RawLine? = (i + 1 < lines.count) ? lines[i + 1] : nil
            let nextIsBlank = nextLine?.isEmpty ?? true
            let nextTrimmed = nextLine?.trimmed ?? ""

            // 1. Scene Heading
            if isSceneHeading(line.trimmed) {
                inDialogueBlock = false
                blockWasIndented = false
                dialogueIndent = nil
                appendOrJoin(.sceneHeading, text: line.trimmed, canJoinPrevious: false)
                prevWasBlank = false
                i += 1
                continue
            }

            // 2. Transition
            let nextIsBoundary = nextIsBlank || isSceneHeading(nextTrimmed)
            if isTransition(line.trimmed, indent: line.indent, nextIsBlankOrBoundary: nextIsBoundary) {
                inDialogueBlock = false
                blockWasIndented = false
                dialogueIndent = nil
                appendOrJoin(.transition, text: line.trimmed, canJoinPrevious: false)
                prevWasBlank = false
                i += 1
                continue
            }

            // 3. Inside an active Dialogue block: check if block should terminate.
            if inDialogueBlock {
                let startsNewIndentedCharacter = line.indent >= 10
                    && isCharacterCandidate(line.trimmed)
                    && (!nextIsBlank && !isSceneHeading(nextTrimmed) && !isTransition(nextTrimmed, indent: nextLine?.indent ?? 0, nextIsBlankOrBoundary: true))

                let dropsBackToFlushLeftAction = blockWasIndented
                    && (dialogueIndent ?? 0) >= 4
                    && line.indent == 0
                    && !isParenthetical(line.trimmed)

                if startsNewIndentedCharacter || dropsBackToFlushLeftAction {
                    inDialogueBlock = false
                    blockWasIndented = false
                    dialogueIndent = nil
                }
            }

            // 4. Dialogue block continuation (Parenthetical or Dialogue)
            if inDialogueBlock {
                if isParenthetical(line.trimmed) {
                    appendOrJoin(.parenthetical, text: line.trimmed, canJoinPrevious: false)
                    prevWasBlank = false
                    i += 1
                    continue
                }

                // Multi-line wrapped parenthetical: starts with '(' without ')' and next line ends with ')'.
                if line.trimmed.hasPrefix("("),
                   !line.trimmed.contains(")"),
                   let next = nextLine,
                   !next.isEmpty,
                   next.trimmed.hasSuffix(")") {
                    let combined = line.trimmed + " " + next.trimmed
                    appendOrJoin(.parenthetical, text: combined, canJoinPrevious: false)
                    prevWasBlank = false
                    i += 2
                    continue
                }

                if dialogueIndent == nil {
                    dialogueIndent = line.indent
                }
                let canJoin = !prevWasBlank && result.last?.type == .dialogue
                appendOrJoin(.dialogue, text: line.trimmed, canJoinPrevious: canJoin)
                prevWasBlank = false
                i += 1
                continue
            }

            // 5. Character cue
            if isCharacterCandidate(line.trimmed) {
                let nextIsDialogueOrParenthetical: Bool = {
                    guard let next = nextLine, !next.isEmpty else { return false }
                    if isSceneHeading(next.trimmed) { return false }
                    let afterNextBlank = (i + 2 >= lines.count) || lines[i + 2].isEmpty
                    if isTransition(next.trimmed, indent: next.indent, nextIsBlankOrBoundary: afterNextBlank) { return false }
                    if isParenthetical(next.trimmed) { return true }
                    // Avoid mistaking two stacked ALL-CAPS headings/credits for Character + Dialogue unless indented.
                    if isCharacterCandidate(next.trimmed) && line.indent < 10 && next.indent < 4 {
                        return false
                    }
                    return true
                }()

                if nextIsDialogueOrParenthetical || line.indent >= 10 {
                    appendOrJoin(.character, text: line.trimmed, canJoinPrevious: false)
                    inDialogueBlock = !nextIsBlank
                    blockWasIndented = line.indent >= 10
                    dialogueIndent = nil
                    prevWasBlank = false
                    i += 1
                    continue
                }
            }

            // 6. Action (default)
            let canJoinAction = !prevWasBlank && result.last?.type == .action
            appendOrJoin(.action, text: line.trimmed, canJoinPrevious: canJoinAction)
            prevWasBlank = false
            i += 1
        }

        return result
    }

    // MARK: - Classification Helpers

    static func normalizeNFC(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
    }

    static func normalizeLineEndingsAndNFC(_ rawText: String) -> String {
        var text = rawText
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
    }

    static func trimHorizontalWhitespace(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }

    static func leadingIndentWidth(_ line: String) -> Int {
        var width = 0
        for scalar in line.unicodeScalars {
            if scalar == " " || scalar == "\u{00A0}" {
                width += 1
            } else if scalar == "\t" {
                width += 4
            } else if CharacterSet.whitespaces.contains(scalar) {
                width += 1
            } else {
                break
            }
        }
        return width
    }

    static func isSceneHeading(_ trimmed: String) -> Bool {
        guard !trimmed.isEmpty else { return false }
        let nfc = normalizeNFC(trimmed)
        let upper = nfc.uppercased(with: posixLocale)

        for prefix in dotScenePrefixes {
            if upper == prefix || upper.hasPrefix(prefix + " ") || upper.hasPrefix(prefix + "/") || upper.hasPrefix(prefix + "-") {
                return true
            }
        }
        for prefix in spaceScenePrefixes {
            if upper.hasPrefix(prefix) && upper.count > prefix.count {
                return true
            }
        }
        for prefix in upperOnlySpaceScenePrefixes {
            if nfc.hasPrefix(prefix) && nfc.count > prefix.count && isAllCapsWithLetter(nfc) {
                return true
            }
        }
        return false
    }

    static func isAllCapsWithLetter(_ text: String) -> Bool {
        let trimmed = trimHorizontalWhitespace(normalizeNFC(text))
        guard !trimmed.isEmpty else { return false }
        let hasLetter = trimmed.unicodeScalars.contains { CharacterSet.letters.contains($0) }
        guard hasLetter else { return false }
        return trimmed == trimmed.uppercased(with: posixLocale)
            && trimmed != trimmed.lowercased(with: posixLocale)
    }

    static func isTransition(_ trimmed: String, indent: Int = 0, nextIsBlankOrBoundary: Bool = true) -> Bool {
        guard !trimmed.isEmpty, trimmed.count <= 45 else { return false }
        let nfc = normalizeNFC(trimmed)
        guard isAllCapsWithLetter(nfc), !isSceneHeading(nfc) else { return false }

        if knownExactTransitions.contains(nfc) {
            return true
        }
        if nfc.hasSuffix(":") {
            if knownTransitionColonSuffixes.contains(where: { nfc.hasSuffix($0) }) {
                return true
            }
            if nextIsBlankOrBoundary || indent >= 20 {
                return true
            }
        }
        return false
    }

    static func isParenthetical(_ trimmed: String) -> Bool {
        guard trimmed.count >= 2, trimmed.hasPrefix("("), trimmed.hasSuffix(")") else { return false }
        var depth = 0
        for (offset, ch) in trimmed.enumerated() {
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
                if depth == 0 && offset < trimmed.count - 1 {
                    return false
                }
                if depth < 0 {
                    return false
                }
            }
        }
        return depth == 0
    }

    static func isCharacterCandidate(_ trimmed: String) -> Bool {
        let nfc = trimHorizontalWhitespace(normalizeNFC(trimmed))
        guard !nfc.isEmpty, nfc.count <= 45 else { return false }
        if let first = nfc.first, [".", "!", "@", ">", "~", "#", "=", "(", "-", "—"].contains(first) {
            return false
        }
        if isSceneHeading(nfc) { return false }
        if knownExactTransitions.contains(nfc) { return false }

        // Strip trailing parenthetical extension(s) such as (V.O.), (O.S.), (CONT'D), (NË TELEFON)
        var base = nfc
        while base.hasSuffix(")"), let openIdx = base.lastIndex(of: "(") {
            let extContent = trimHorizontalWhitespace(String(base[base.index(after: openIdx)..<base.index(before: base.endIndex)]))
            guard !extContent.isEmpty else { return false }
            let before = trimHorizontalWhitespace(String(base[..<openIdx]))
            guard !before.isEmpty else { return false }
            base = before
        }

        guard !base.isEmpty, base.count <= 40 else { return false }
        if let last = base.last, [".", "!", "?", ":", ",", ";"].contains(last) {
            return false
        }
        if base.contains(" - ") || base.contains(" — ") {
            return false
        }
        return isAllCapsWithLetter(base)
    }

    private static func hasPrecedingCharacter(at index: Int, in paragraphs: [Paragraph]) -> Bool {
        guard index > 0 else { return false }
        var cursor = index - 1
        while cursor >= 0 {
            let candidate = paragraphs[cursor]
            let trimmed = trimHorizontalWhitespace(normalizeNFC(candidate.text))
            if trimmed.isEmpty {
                return false
            }
            switch candidate.type {
            case .character:
                return true
            case .dialogue, .parenthetical:
                cursor -= 1
            case .sceneHeading, .action, .transition:
                return false
            }
        }
        return false
    }

    private static func inheritedAttributes(from element: Paragraph) -> Properties {
        var attrs = element.runs.first?.attributes ?? [:]
        attrs.removeValue(forKey: "characterExtension")
        return attrs
    }
}
