import Foundation

enum FountainError: LocalizedError, Equatable {
    case invalidUTF8
    case malformedContent(String)
    case emptyDocument
    case unsupportedTabularAVMode

    var errorDescription: String? {
        let lang = AppLanguage.current
        switch self {
        case .invalidUTF8:
            return AppStrings.fountainErrorInvalidUTF8(lang)
        case .malformedContent(let detail):
            return AppStrings.fountainErrorMalformedContent(detail, lang)
        case .emptyDocument:
            return AppStrings.fountainErrorEmptyDocument(lang)
        case .unsupportedTabularAVMode:
            return AppStrings.exportUnsupportedForAVTable(lang)
        }
    }
}

enum FountainSyntax {
    static let posix = Locale(identifier: "en_US_POSIX")

    static let standardScenePrefixes = [
        "INT./EXT.", "INT/EXT.", "INT./EXT ", "INT/EXT ",
        "I/E.", "I/E ", "INT.", "EXT.", "EST.", "INT ", "EXT ", "EST ",
        "BRENDA.", "JASHTË."
    ]

    static func matchesSceneHeadingPrefix(_ text: String) -> Bool {
        let upper = text.precomposedStringWithCanonicalMapping.uppercased(with: posix)
        return standardScenePrefixes.contains { upper.hasPrefix($0) }
    }

    static func isAllUppercaseWithLetter(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        let hasLetter = trimmed.unicodeScalars.contains { CharacterSet.letters.contains($0) }
        guard hasLetter else { return false }
        return trimmed == trimmed.uppercased(with: posix)
    }

    static func isStandardTransition(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return isAllUppercaseWithLetter(trimmed) && trimmed.hasSuffix("TO:")
    }

    static func isNaturalCharacter(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if let first = trimmed.first, [".", "!", "@", ">", "~", "#", "="].contains(first) {
            return false
        }
        let base = String(trimmed.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty else { return false }
        return isAllUppercaseWithLetter(base)
    }
}

enum FountainExporter {
    static func export(_ document: StudioDocument, episodeIndex: Int? = nil) throws -> Data {
        let text = try exportString(document, episodeIndex: episodeIndex)
        guard let data = text.data(using: .utf8) else {
            throw FountainError.invalidUTF8
        }
        return data
    }

    static func exportString(_ document: StudioDocument, episodeIndex: Int? = nil) throws -> String {
        guard !document.isTabularAVMode else {
            throw FountainError.unsupportedTabularAVMode
        }
        try document.validate()

        var blocks: [String] = []
        let header = formatTitlePage(document.titlePage, customData: document.customData)
        if !header.isEmpty {
            blocks.append(header)
        }

        let episodesToExport: [Episode]
        if let idx = episodeIndex, document.episodes.indices.contains(idx) {
            episodesToExport = [document.episodes[idx]]
        } else {
            episodesToExport = document.episodes
        }

        var bodyLines: [String] = []
        var previousType: ElementType?

        for episode in episodesToExport {
            for act in episode.acts {
                if let actTitle = act.title?.trimmingCharacters(in: .whitespacesAndNewlines), !actTitle.isEmpty {
                    if !bodyLines.isEmpty { bodyLines.append("") }
                    bodyLines.append("# \(actTitle.precomposedStringWithCanonicalMapping)")
                    previousType = nil
                }
                for scene in act.scenes {
                    var emittedSceneNumber = false
                    for (index, element) in scene.elements.enumerated() {
                        let nextElement: ScriptElement? = (index + 1 < scene.elements.count) ? scene.elements[index + 1] : nil
                        let sceneNumber: String?
                        if !emittedSceneNumber, element.type == .sceneHeading,
                           let num = scene.number?.trimmingCharacters(in: .whitespacesAndNewlines), !num.isEmpty {
                            sceneNumber = num
                            emittedSceneNumber = true
                        } else {
                            sceneNumber = nil
                        }

                        let formatted = formatElement(element, sceneNumber: sceneNumber, nextElement: nextElement)
                        let staysInDialogueBlock = (element.type == .dialogue || element.type == .parenthetical)
                            && (previousType == .character || previousType == .dialogue || previousType == .parenthetical)

                        if !bodyLines.isEmpty && !staysInDialogueBlock {
                            bodyLines.append("")
                        }
                        bodyLines.append(formatted)
                        previousType = element.type
                    }
                }
            }
        }

        let body = bodyLines.joined(separator: "\n")
        if !body.isEmpty {
            blocks.append(body)
        }

        let output = blocks.joined(separator: "\n\n").precomposedStringWithCanonicalMapping
        return output.hasSuffix("\n") ? output : output + "\n"
    }

    private static func formatTitlePage(_ page: TitlePage, customData: Properties) -> String {
        var lines: [String] = []

        func addKey(_ key: String, _ value: String?) {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return }
            lines.append("\(key): \(trimmed.precomposedStringWithCanonicalMapping)")
        }

        addKey("Title", page.title)
        addKey("Episode/Draft", page.episodeDraft)
        addKey("Source", page.basedOn)
        addKey("Author", page.author)
        addKey("Draft date", page.date)

        let contactLines = [page.contact.location, page.contact.email, page.contact.phone]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !contactLines.isEmpty {
            lines.append("Contact:")
            for line in contactLines {
                lines.append("    \(line.precomposedStringWithCanonicalMapping)")
            }
        }

        if case .object(let fountainMeta) = customData["fountain"],
           case .object(let extras) = fountainMeta["titlePageExtras"] {
            let canonicalKeys: Set<String> = ["title", "episode/draft", "source", "author", "draft date", "contact"]
            for key in extras.keys.sorted() where !canonicalKeys.contains(key.lowercased()) {
                if case .string(let val) = extras[key] {
                    let parts = val.components(separatedBy: "\n")
                    if parts.count > 1 {
                        lines.append("\(key):")
                        for part in parts {
                            lines.append("    \(part.precomposedStringWithCanonicalMapping)")
                        }
                    } else if !val.isEmpty {
                        lines.append("\(key): \(val.precomposedStringWithCanonicalMapping)")
                    }
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func formatElement(_ element: ScriptElement, sceneNumber: String?, nextElement: ScriptElement?) -> String {
        let content = formatRuns(element.runs)
        let plain = element.text.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)

        switch element.type {
        case .sceneHeading:
            var line = content
            if !plain.isEmpty && !FountainSyntax.matchesSceneHeadingPrefix(plain) {
                line = "." + line
            }
            if let sceneNumber, !sceneNumber.isEmpty {
                line += " #\(sceneNumber.precomposedStringWithCanonicalMapping)#"
            }
            return line

        case .character:
            var line = content
            if !plain.isEmpty && !FountainSyntax.isNaturalCharacter(plain) {
                line = "@" + line
            }
            if element.attributes["dualDialogue"] == .bool(true) {
                line += " ^"
            }
            return line

        case .parenthetical:
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return "()" }
            if trimmed.hasPrefix("(") && trimmed.hasSuffix(")") {
                return trimmed
            }
            return "(\(trimmed))"

        case .dialogue:
            return content.isEmpty ? "  " : content

        case .transition:
            if FountainSyntax.isStandardTransition(plain) {
                return content
            }
            return "> " + content

        case .action:
            if case .object(let fountainMeta) = element.sourceMetadata?["fountain"] {
                if fountainMeta["centered"] == .bool(true) {
                    return "> \(content) <"
                }
                if fountainMeta["lyrics"] == .bool(true) {
                    return "~\(content)"
                }
            }
            if needsForcedActionPrefix(plain, nextElement: nextElement) {
                return "!" + content
            }
            return content
        }
    }

    private static func needsForcedActionPrefix(_ plain: String, nextElement: ScriptElement?) -> Bool {
        guard !plain.isEmpty else { return false }
        if plain.hasPrefix("!") || plain.hasPrefix("@") || plain.hasPrefix(">") || plain.hasPrefix("~") || plain.hasPrefix("#") || plain.hasPrefix("=") {
            return true
        }
        if plain.hasPrefix(".") && !plain.hasPrefix("...") {
            return true
        }
        if FountainSyntax.matchesSceneHeadingPrefix(plain) {
            return true
        }
        if FountainSyntax.isStandardTransition(plain) {
            return true
        }
        if FountainSyntax.isNaturalCharacter(plain) && (nextElement?.type == .dialogue || nextElement?.type == .parenthetical) {
            return true
        }
        return false
    }

    private static func escapeInlineMarkup(_ text: String) -> String {
        guard text.contains(where: { $0 == "\\" || $0 == "*" || $0 == "_" }) else {
            return text
        }
        var escaped = ""
        escaped.reserveCapacity(text.count + 4)
        for ch in text {
            if ch == "\\" || ch == "*" || ch == "_" {
                escaped.append("\\")
            }
            escaped.append(ch)
        }
        return escaped
    }

    static func formatRuns(_ runs: [TextRun]) -> String {
        var result = ""
        for run in runs {
            let text = run.text.precomposedStringWithCanonicalMapping
            guard !text.isEmpty else { continue }
            let styled = run.isBold || run.isItalic || run.isUnderline
            guard styled else {
                result += escapeInlineMarkup(text)
                continue
            }
            let leading = String(text.prefix(while: { $0 == " " || $0 == "\t" }))
            let withoutLeading = String(text.dropFirst(leading.count))
            let trailingCount = withoutLeading.reversed().prefix(while: { $0 == " " || $0 == "\t" }).count
            let trailing = trailingCount > 0 ? String(withoutLeading.suffix(trailingCount)) : ""
            let core = String(withoutLeading.dropLast(trailingCount))

            guard !core.isEmpty else {
                result += escapeInlineMarkup(text)
                continue
            }

            var wrapped = escapeInlineMarkup(core)
            if run.isBold && run.isItalic {
                wrapped = "***\(wrapped)***"
            } else if run.isBold {
                wrapped = "**\(wrapped)**"
            } else if run.isItalic {
                wrapped = "*\(wrapped)*"
            }
            if run.isUnderline {
                wrapped = "_\(wrapped)_"
            }
            result += leading + wrapped + trailing
        }
        return result
    }
}
