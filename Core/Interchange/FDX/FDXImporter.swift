import Foundation

struct FDXImportResult: Equatable {
    var document: StudioDocument
    var report: InterchangeReport
}

enum FDXImporter {
    static func importDocument(_ data: Data, episodeTitle: String? = nil, language: AppLanguage = .current) throws -> StudioDocument {
        try importWithReport(data, episodeTitle: episodeTitle, language: language).document
    }

    static func importWithReport(_ data: Data, episodeTitle: String? = nil, language: AppLanguage = .current) throws -> FDXImportResult {
        guard String(data: data, encoding: .utf8) != nil else {
            throw FDXError.invalidUTF8
        }

        let xmlDoc: XMLDocument
        do {
            xmlDoc = try XMLDocument(data: data, options: [.nodePreserveWhitespace, .nodeLoadExternalEntitiesNever])
        } catch {
            throw FDXError.invalidXML(error.localizedDescription)
        }

        guard let root = xmlDoc.rootElement() else {
            throw FDXError.invalidXML(AppStrings.fdxErrorMissingRootElement(language))
        }
        guard root.name == "FinalDraft" else {
            throw FDXError.unsupportedRootElement(root.name ?? "")
        }

        guard let contentNode = root.elements(forName: "Content").first else {
            throw FDXError.missingContent
        }

        var report = InterchangeReport()
        var document = StudioDocument()
        document.formatProfile = .screenplay

        var fdxMeta: [String: JSONValue] = [:]

        if let rootAttrs = root.attributes, !rootAttrs.isEmpty {
            var dict: [String: JSONValue] = [:]
            for attr in rootAttrs {
                if let name = attr.name, let value = attr.stringValue {
                    dict[name] = .string(value)
                }
            }
            if !dict.isEmpty {
                fdxMeta["rootAttributes"] = .object(dict)
                report.retainedFeatures.insert("fdx.rootAttributes")
            }
        }

        if let contentAttrs = contentNode.attributes, !contentAttrs.isEmpty {
            var dict: [String: JSONValue] = [:]
            for attr in contentAttrs {
                if let name = attr.name, let value = attr.stringValue {
                    dict[name] = .string(value)
                }
            }
            if !dict.isEmpty {
                fdxMeta["contentAttributes"] = .object(dict)
                report.retainedFeatures.insert("fdx.contentAttributes")
            }
        }

        if let titlePageNode = root.elements(forName: "TitlePage").first {
            if let tpAttrs = titlePageNode.attributes, !tpAttrs.isEmpty {
                var dict: [String: JSONValue] = [:]
                for attr in tpAttrs {
                    if let name = attr.name, let value = attr.stringValue {
                        dict[name] = .string(value)
                    }
                }
                if !dict.isEmpty {
                    fdxMeta["titlePageAttributes"] = .object(dict)
                }
            }
            document.titlePage = parseTitlePage(titlePageNode)
            if TitlePagePrint.hasContent(document.titlePage) {
                report.retainedFeatures.insert("titlePage")
            }
        }

        var preservedNodes: [JSONValue] = []
        for child in root.children ?? [] {
            guard let element = child as? XMLElement else { continue }
            let name = element.name ?? ""
            if name == "Content" || name == "TitlePage" { continue }
            let cleanXML = element.xmlString(options: []).trimmingCharacters(in: .whitespacesAndNewlines)
            preservedNodes.append(.string(cleanXML))
            report.retainedFeatures.insert("fdx.preservedNode:\(name)")
        }
        if !preservedNodes.isEmpty {
            fdxMeta["preservedNodes"] = .list(preservedNodes)
        }

        if !fdxMeta.isEmpty {
            document.customData["fdx"] = .object(fdxMeta)
        }

        var scenes: [Scene] = []
        let paragraphs = contentNode.elements(forName: "Paragraph")
        for paragraph in paragraphs {
            let parsedItems = parseParagraph(paragraph, language: language, report: &report)
            for item in parsedItems {
                if item.element.type == .sceneHeading {
                    if scenes.isEmpty || !scenes[scenes.count - 1].elements.isEmpty {
                        scenes.append(Scene(number: item.sceneNumber, heading: item.element.text, elements: [item.element]))
                    } else {
                        scenes[scenes.count - 1].number = item.sceneNumber
                        scenes[scenes.count - 1].heading = item.element.text
                        scenes[scenes.count - 1].elements.append(item.element)
                    }
                } else {
                    if scenes.isEmpty {
                        scenes.append(Scene(elements: []))
                    }
                    scenes[scenes.count - 1].elements.append(item.element)
                }
            }
        }

        if scenes.isEmpty {
            scenes = [Scene(elements: [ScriptElement(type: .sceneHeading, runs: [TextRun(text: "")])])]
        }

        let trimmedEpisodeTitle = episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedEpisodeTitle = trimmedEpisodeTitle.isEmpty
            ? AppStrings.episodeDefault(1, language)
            : trimmedEpisodeTitle.precomposedStringWithCanonicalMapping
        document.episodes = [Episode(title: resolvedEpisodeTitle, acts: [Act(scenes: scenes)])]

        // If imported FDX scenes contain explicit Number="..." attributes, enable scene numbering cleanly.
        let importedNumbers = scenes.compactMap { $0.number?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !importedNumbers.isEmpty {
            let firstNumeric = importedNumbers.compactMap { Int($0) }.first ?? 1
            document.sceneNumbering = SceneNumberingConfig(mode: .left, startNumber: firstNumeric)
        }

        try document.validate()
        return FDXImportResult(document: document, report: report)
    }

    private struct ParsedParagraphItem {
        var element: ScriptElement
        var sceneNumber: String?
    }

    private static func parseParagraph(_ paragraph: XMLElement, language: AppLanguage, report: inout InterchangeReport) -> [ParsedParagraphItem] {
        // Handle Final Draft <DualDialogue> wrapper without losing dialogue lines.
        if let dualNode = paragraph.elements(forName: "DualDialogue").first {
            report.unsupportedFeatures.insert("fdx.dualDialogue")
            report.warnings.append(AppStrings.fdxWarningDualDialogue(language))
            var items: [ParsedParagraphItem] = []
            for inner in dualNode.elements(forName: "Paragraph") {
                var parsed = parseParagraph(inner, language: language, report: &report)
                for idx in parsed.indices {
                    parsed[idx].element.attributes["dualDialogue"] = .bool(true)
                }
                items.append(contentsOf: parsed)
            }
            return items
        }

        let rawType = paragraph.attribute(forName: "Type")?.stringValue ?? "Action"
        let mapped = FDXElementMapping.elementType(for: rawType)
        if mapped.supported {
            report.retainedFeatures.insert("element:\(mapped.type.rawValue)")
        } else {
            report.unsupportedFeatures.insert("fdx.elementType:\(rawType)")
            report.warnings.append(AppStrings.fdxWarningUnsupportedElement(rawType, language))
        }

        let sceneNumber = paragraph.attribute(forName: "Number")?.stringValue?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
        let nonEmptySceneNumber = (sceneNumber?.isEmpty == false) ? sceneNumber : nil
        if nonEmptySceneNumber != nil {
            report.retainedFeatures.insert("sceneNumber")
        }

        var paragraphAttrs: [String: JSONValue] = [:]
        for attr in paragraph.attributes ?? [] {
            guard let name = attr.name, let value = attr.stringValue else { continue }
            if name == "Type" || name == "Number" { continue }
            paragraphAttrs[name] = .string(value)
        }

        var preservedChildren: [JSONValue] = []
        var textNodes: [XMLElement] = []
        for child in paragraph.children ?? [] {
            guard let childElement = child as? XMLElement else { continue }
            let name = childElement.name ?? ""
            if name == "Text" {
                textNodes.append(childElement)
            } else if name != "DualDialogue" {
                let cleanXML = childElement.xmlString(options: []).trimmingCharacters(in: .whitespacesAndNewlines)
                preservedChildren.append(.string(cleanXML))
                report.retainedFeatures.insert("fdx.paragraphChild:\(name)")
            }
        }

        var fdxElementMeta: [String: JSONValue] = [:]
        if !mapped.supported {
            fdxElementMeta["originalType"] = .string(rawType)
        }
        if !paragraphAttrs.isEmpty {
            fdxElementMeta["paragraphAttributes"] = .object(paragraphAttrs)
            report.retainedFeatures.insert("fdx.paragraphAttributes")
        }
        if !preservedChildren.isEmpty {
            fdxElementMeta["preservedChildren"] = .list(preservedChildren)
        }
        let sourceMetadata: Properties? = fdxElementMeta.isEmpty ? nil : ["fdx": .object(fdxElementMeta)]

        let rawRuns: [TextRun]
        if textNodes.isEmpty {
            let directText = (paragraph.children ?? [])
                .compactMap { ($0.kind == .text) ? $0.stringValue : nil }
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            rawRuns = [TextRun(text: mapped.type.normalize(directText))]
        } else {
            if textNodes.count > 1 {
                report.retainedFeatures.insert("multipleTextRuns")
            }
            rawRuns = textNodes.map { parseTextNode($0, elementType: mapped.type, report: &report) }
        }

        // Split any embedded newlines into consecutive elements so StudioDocument.validate() always succeeds.
        let splitLines = splitRunsOnNewlines(rawRuns)
        return splitLines.enumerated().map { index, lineRuns in
            let runs = lineRuns.isEmpty ? [TextRun(text: "")] : lineRuns
            let element = ScriptElement(
                type: mapped.type,
                runs: runs,
                attributes: [:],
                sourceMetadata: index == 0 ? sourceMetadata : nil
            )
            return ParsedParagraphItem(element: element, sceneNumber: index == 0 ? nonEmptySceneNumber : nil)
        }
    }

    private static func parseTextNode(_ textNode: XMLElement, elementType: ElementType, report: inout InterchangeReport) -> TextRun {
        let rawText = textNode.stringValue ?? ""
        let normalizedText = elementType.normalize(rawText)
        var run = TextRun(text: normalizedText)

        var unknownAttrs: [String: JSONValue] = [:]
        var extraStyles: [JSONValue] = []

        for attr in textNode.attributes ?? [] {
            guard let name = attr.name, let value = attr.stringValue else { continue }
            if name == "Style" {
                let tokens = value.split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }
                for token in tokens where !token.isEmpty {
                    switch token.lowercased() {
                    case "bold":
                        run.isBold = true
                        report.retainedFeatures.insert("style:bold")
                    case "italic":
                        run.isItalic = true
                        report.retainedFeatures.insert("style:italic")
                    case "underline":
                        run.isUnderline = true
                        report.retainedFeatures.insert("style:underline")
                    default:
                        extraStyles.append(.string(token))
                        report.retainedFeatures.insert("fdx.textStyle:\(token)")
                    }
                }
            } else {
                unknownAttrs[name] = .string(value)
                report.retainedFeatures.insert("fdx.textAttribute:\(name)")
            }
        }

        var fdxRunMeta: [String: JSONValue] = [:]
        if !unknownAttrs.isEmpty {
            fdxRunMeta["attributes"] = .object(unknownAttrs)
        }
        if !extraStyles.isEmpty {
            fdxRunMeta["extraStyles"] = .list(extraStyles)
        }
        if !fdxRunMeta.isEmpty {
            run.attributes["fdx"] = .object(fdxRunMeta)
        }

        return run
    }

    private static func splitRunsOnNewlines(_ runs: [TextRun]) -> [[TextRun]] {
        var lines: [[TextRun]] = [[]]
        for run in runs {
            let unified = run.text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            if !unified.contains("\n") {
                lines[lines.count - 1].append(TextRun(text: unified, attributes: run.attributes))
                continue
            }
            let parts = unified.components(separatedBy: "\n")
            for (idx, part) in parts.enumerated() {
                if idx > 0 {
                    lines.append([])
                }
                if !part.isEmpty || parts.count == 1 {
                    lines[lines.count - 1].append(TextRun(text: part, attributes: run.attributes))
                }
            }
        }
        return lines.map { $0.isEmpty ? [TextRun(text: "")] : $0 }
    }

    private static func parseTitlePage(_ titlePageNode: XMLElement) -> TitlePage {
        var page = TitlePage()
        guard let content = titlePageNode.elements(forName: "Content").first else { return page }
        let paragraphs = content.elements(forName: "Paragraph")

        // First pass: check if paragraphs carry explicit StudioField metadata (lossless 1564 round-trip).
        let hasStudioFields = paragraphs.contains { $0.attribute(forName: "StudioField") != nil }
        if hasStudioFields {
            for p in paragraphs {
                guard let field = p.attribute(forName: "StudioField")?.stringValue else { continue }
                let text = paragraphPlainText(p)
                guard !text.isEmpty else { continue }
                switch field {
                case "title":
                    page.title = text
                case "episodeDraft":
                    page.episodeDraft = text
                case "basedOn":
                    page.basedOn = stripBasedOnPrefix(text)
                case "author":
                    page.author = text
                case "date":
                    page.date = text
                case "contactLocation":
                    page.contact.location = text
                case "contactEmail":
                    page.contact.email = text
                case "contactPhone":
                    page.contact.phone = text
                default:
                    break
                }
            }
            return page
        }

        // Heuristic pass for third-party Final Draft 13 <TitlePage> blocks.
        var centerLines: [String] = []
        var leftLines: [String] = []
        var rightLines: [String] = []

        for p in paragraphs {
            let text = paragraphPlainText(p)
            guard !text.isEmpty else { continue }
            let alignment = p.attribute(forName: "Alignment")?.stringValue?.lowercased() ?? "left"
            switch alignment {
            case "center": centerLines.append(text)
            case "right": rightLines.append(text)
            default: leftLines.append(text)
            }
        }

        var expectAuthorNext = false
        for line in centerLines {
            let lowered = line.lowercased()
            if expectAuthorNext {
                if page.author.isEmpty { page.author = line }
                expectAuthorNext = false
                continue
            }
            if isCreditCue(lowered) {
                expectAuthorNext = true
                continue
            }
            if lowered.hasPrefix("based on ") || lowered.hasPrefix("bazuar në ") {
                if page.basedOn == nil { page.basedOn = stripBasedOnPrefix(line) }
                continue
            }
            if page.title.isEmpty {
                page.title = line
            } else if page.episodeDraft == nil {
                page.episodeDraft = line
            } else if page.author.isEmpty {
                page.author = line
            }
        }

        for line in leftLines {
            assignContactLine(line, to: &page)
        }
        if let firstRight = rightLines.first {
            page.date = firstRight
        }

        return page
    }

    private static func paragraphPlainText(_ paragraph: XMLElement) -> String {
        let textNodes = paragraph.elements(forName: "Text")
        let joined = textNodes.isEmpty
            ? (paragraph.stringValue ?? "")
            : textNodes.compactMap(\.stringValue).joined()
        return joined
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripBasedOnPrefix(_ text: String) -> String {
        let prefixes = ["bazuar në ", "based on "]
        let lowered = text.lowercased()
        for prefix in prefixes where lowered.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func isCreditCue(_ lowered: String) -> Bool {
        let cues = ["written by", "by", "screenplay by", "teleplay by", "shkruar nga", "skenari nga"]
        return cues.contains(lowered)
    }

    static func assignContactLine(_ line: String, to page: inout TitlePage) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.contains("@"), !trimmed.contains(" "), page.contact.email == nil {
            page.contact.email = trimmed
        } else if looksLikePhone(trimmed), page.contact.phone == nil {
            page.contact.phone = trimmed
        } else if page.contact.location == nil {
            page.contact.location = trimmed
        } else if page.contact.email == nil, trimmed.contains("@") {
            page.contact.email = trimmed
        } else {
            page.contact.location = [page.contact.location, trimmed].compactMap { $0 }.joined(separator: ", ")
        }
    }

    private static func looksLikePhone(_ text: String) -> Bool {
        let digits = text.filter(\.isNumber)
        guard digits.count >= 6 else { return false }
        let allowed = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "+-() ./"))
        return text.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
