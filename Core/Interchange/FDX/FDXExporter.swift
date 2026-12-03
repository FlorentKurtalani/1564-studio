import Foundation

enum FDXError: LocalizedError, Equatable {
    case invalidUTF8
    case invalidXML(String)
    case unsupportedRootElement(String)
    case missingContent
    case unsupportedTabularAVMode

    var errorDescription: String? {
        let lang = AppLanguage.current
        switch self {
        case .invalidUTF8:
            return AppStrings.fdxErrorInvalidUTF8(lang)
        case .invalidXML(let detail):
            return AppStrings.fdxErrorInvalidXML(detail, lang)
        case .unsupportedRootElement(let name):
            return AppStrings.fdxErrorUnsupportedRootElement(name, lang)
        case .missingContent:
            return AppStrings.fdxErrorMissingContent(lang)
        case .unsupportedTabularAVMode:
            return AppStrings.exportUnsupportedForAVTable(lang)
        }
    }
}

enum FDXElementMapping {
    static func fdxType(for type: ElementType) -> String {
        switch type {
        case .sceneHeading: return "Scene Heading"
        case .action: return "Action"
        case .character: return "Character"
        case .parenthetical: return "Parenthetical"
        case .dialogue: return "Dialogue"
        case .transition: return "Transition"
        }
    }

    static func elementType(for rawType: String) -> (type: ElementType, supported: Bool) {
        switch rawType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "scene heading": return (.sceneHeading, true)
        case "action": return (.action, true)
        case "character": return (.character, true)
        case "parenthetical": return (.parenthetical, true)
        case "dialogue": return (.dialogue, true)
        case "transition": return (.transition, true)
        default: return (.action, false)
        }
    }
}

enum FDXExporter {
    private static func addAttribute(_ name: String, _ value: String, to element: XMLElement) {
        if let attr = XMLNode.attribute(withName: name, stringValue: value) as? XMLNode {
            element.addAttribute(attr)
        }
    }

    static func export(_ document: StudioDocument, episodeIndex: Int? = nil, language: AppLanguage = .current) throws -> Data {
        guard !document.isTabularAVMode else {
            throw FDXError.unsupportedTabularAVMode
        }
        try document.validate()

        let root = XMLElement(name: "FinalDraft")
        let fdxMeta: [String: JSONValue]
        if case .object(let dict) = document.customData["fdx"] {
            fdxMeta = dict
        } else {
            fdxMeta = [:]
        }

        var rootAttrs: [String: String] = [
            "DocumentType": "Script",
            "Template": "No",
            "Version": "5"
        ]
        if case .object(let savedRootAttrs) = fdxMeta["rootAttributes"] {
            for (key, value) in savedRootAttrs {
                if case .string(let str) = value {
                    rootAttrs[key] = str
                }
            }
        }
        for key in rootAttrs.keys.sorted() {
            if let value = rootAttrs[key] {
                addAttribute(key, value, to: root)
            }
        }

        let content = XMLElement(name: "Content")
        if case .object(let savedContentAttrs) = fdxMeta["contentAttributes"] {
            for key in savedContentAttrs.keys.sorted() {
                if case .string(let str) = savedContentAttrs[key] {
                    addAttribute(key, str, to: content)
                }
            }
        }

        let episodesToExport: [Episode]
        if let idx = episodeIndex, document.episodes.indices.contains(idx) {
            episodesToExport = [document.episodes[idx]]
        } else {
            episodesToExport = document.episodes
        }

        let sceneNumberConfig = document.sceneNumbering
        for episode in episodesToExport {
            let resolvedNumbers = SceneNumbering.resolveNumbersForFDX(in: episode, config: sceneNumberConfig)
            for act in episode.acts {
                for scene in act.scenes {
                    for element in scene.elements {
                        let sceneNumber = element.type == .sceneHeading ? resolvedNumbers[element.id] : nil
                        content.addChild(makeParagraph(from: element, sceneNumber: sceneNumber))
                    }
                }
            }
        }
        root.addChild(content)

        if TitlePagePrint.hasContent(document.titlePage) {
            root.addChild(makeTitlePage(from: document.titlePage, fdxMeta: fdxMeta, language: language))
        }

        if case .list(let preservedNodes) = fdxMeta["preservedNodes"] {
            for item in preservedNodes {
                if case .string(let xmlString) = item,
                   let parsed = try? XMLElement(xmlString: xmlString) {
                    root.addChild(parsed)
                }
            }
        }

        let xmlDoc = XMLDocument(rootElement: root)
        xmlDoc.version = "1.0"
        xmlDoc.characterEncoding = "UTF-8"
        xmlDoc.isStandalone = false
        return xmlDoc.xmlData(options: [.nodePrettyPrint])
    }

    private static func makeParagraph(from element: ScriptElement, sceneNumber: String?) -> XMLElement {
        let paragraph = XMLElement(name: "Paragraph")

        let fdxElementMeta: [String: JSONValue]
        if case .object(let dict) = element.sourceMetadata?["fdx"] {
            fdxElementMeta = dict
        } else {
            fdxElementMeta = [:]
        }

        var attrs: [String: String] = [:]
        if case .object(let savedAttrs) = fdxElementMeta["paragraphAttributes"] {
            for (key, value) in savedAttrs {
                if case .string(let str) = value {
                    attrs[key] = str
                }
            }
        }
        attrs["Type"] = FDXElementMapping.fdxType(for: element.type)
        if let sceneNumber {
            attrs["Number"] = sceneNumber
        } else {
            attrs.removeValue(forKey: "Number")
        }

        for key in attrs.keys.sorted() {
            if let value = attrs[key] {
                addAttribute(key, value, to: paragraph)
            }
        }

        var preTextChildren: [XMLElement] = []
        var postTextChildren: [XMLElement] = []
        if case .list(let preservedChildren) = fdxElementMeta["preservedChildren"] {
            for item in preservedChildren {
                if case .string(let xmlString) = item,
                   let parsed = try? XMLElement(xmlString: xmlString) {
                    if parsed.name == "SceneProperties" {
                        preTextChildren.append(parsed)
                    } else {
                        postTextChildren.append(parsed)
                    }
                }
            }
        }

        for child in preTextChildren {
            paragraph.addChild(child)
        }

        let runs = element.runs.isEmpty ? [TextRun(text: "")] : element.runs
        for run in runs {
            paragraph.addChild(makeTextNode(from: run))
        }

        for child in postTextChildren {
            paragraph.addChild(child)
        }

        return paragraph
    }

    private static func makeTextNode(from run: TextRun) -> XMLElement {
        let textElement = XMLElement(name: "Text")

        var savedAttrs: [String: String] = [:]
        var extraStyles: [String] = []
        if case .object(let fdxRunMeta) = run.attributes["fdx"] {
            if case .object(let rawAttrs) = fdxRunMeta["attributes"] {
                for (key, value) in rawAttrs where key != "Style" {
                    if case .string(let str) = value {
                        savedAttrs[key] = str
                    }
                }
            }
            if case .list(let rawStyles) = fdxRunMeta["extraStyles"] {
                for item in rawStyles {
                    if case .string(let style) = item, !style.isEmpty {
                        extraStyles.append(style)
                    }
                }
            }
        }

        var styles: [String] = []
        if run.isBold { styles.append("Bold") }
        if run.isItalic { styles.append("Italic") }
        if run.isUnderline { styles.append("Underline") }
        for extra in extraStyles where !styles.contains(where: { $0.caseInsensitiveCompare(extra) == .orderedSame }) {
            styles.append(extra)
        }
        if !styles.isEmpty {
            savedAttrs["Style"] = styles.joined(separator: "+")
        }

        for key in savedAttrs.keys.sorted() {
            if let value = savedAttrs[key] {
                addAttribute(key, value, to: textElement)
            }
        }

        let nfcText = run.text.precomposedStringWithCanonicalMapping
        textElement.stringValue = nfcText
        return textElement
    }

    private static func makeTitlePage(from page: TitlePage, fdxMeta: [String: JSONValue], language: AppLanguage) -> XMLElement {
        let titlePageNode = XMLElement(name: "TitlePage")
        if case .object(let savedTitlePageAttrs) = fdxMeta["titlePageAttributes"] {
            for key in savedTitlePageAttrs.keys.sorted() {
                if case .string(let str) = savedTitlePageAttrs[key] {
                    addAttribute(key, str, to: titlePageNode)
                }
            }
        }

        let content = XMLElement(name: "Content")

        func addLine(_ text: String?, alignment: String, style: String? = nil, studioField: String) {
            guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return }
            let p = XMLElement(name: "Paragraph")
            addAttribute("Alignment", alignment, to: p)
            addAttribute("StudioField", studioField, to: p)
            let t = XMLElement(name: "Text")
            if let style, !style.isEmpty {
                addAttribute("Style", style, to: t)
            }
            t.stringValue = trimmed.precomposedStringWithCanonicalMapping
            p.addChild(t)
            content.addChild(p)
        }

        addLine(page.title, alignment: "Center", style: "Bold+AllCaps", studioField: "title")
        addLine(page.episodeDraft, alignment: "Center", studioField: "episodeDraft")

        if let basedOn = page.basedOn?.trimmingCharacters(in: .whitespacesAndNewlines), !basedOn.isEmpty {
            let formatted = TitlePagePrint.formatBasedOn(basedOn, language: language)
            addLine(formatted, alignment: "Center", style: "Italic", studioField: "basedOn")
        }

        let trimmedAuthor = page.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAuthor.isEmpty {
            addLine(AppStrings.titlePageWrittenBy(language), alignment: "Center", studioField: "credit")
            addLine(trimmedAuthor, alignment: "Center", style: "Bold", studioField: "author")
        }

        addLine(page.contact.location, alignment: "Left", studioField: "contactLocation")
        addLine(page.contact.email, alignment: "Left", studioField: "contactEmail")
        addLine(page.contact.phone, alignment: "Left", studioField: "contactPhone")
        addLine(page.date, alignment: "Right", studioField: "date")

        titlePageNode.addChild(content)
        return titlePageNode
    }
}
