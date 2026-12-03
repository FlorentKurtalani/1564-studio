import Foundation

public enum TemplateCategory: String, Codable, Equatable, Sendable, CaseIterable {
    case filmTVStage
    case literaryWorks
}

public enum TemplateKind: String, Codable, Equatable, Sendable, CaseIterable {
    case screenplay
    case tvSeries
    case stagePlayModern
    case stagePlayTraditional
    case commercial
    case documentary
    case novel
    case shortStory
    case poetry
    case essay
    case custom
}

public enum LayoutMode: String, Codable, Equatable, Sendable, CaseIterable {
    case screenplayA4
    case stagePlayModernA4
    case stagePlayTraditionalA4
    case commercialA4
    case documentaryA4
    case proseA4
    case poetryA4
    case essayA4

    public var isStagePlay: Bool {
        self == .stagePlayModernA4 || self == .stagePlayTraditionalA4
    }

    public var isLiterary: Bool {
        self == .proseA4 || self == .poetryA4 || self == .essayA4
    }

    public var supportsSceneHeadingAutoDetect: Bool {
        switch self {
        case .screenplayA4, .commercialA4, .documentaryA4:
            return true
        case .stagePlayModernA4, .stagePlayTraditionalA4, .proseA4, .poetryA4, .essayA4:
            return false
        }
    }

    public var usesChapterLabels: Bool {
        isLiterary
    }

    public var defaultTypography: TypographyProfile {
        switch self {
        case .screenplayA4, .commercialA4, .documentaryA4:
            return .a4Standard
        case .stagePlayModernA4:
            return .stagePlayModern
        case .stagePlayTraditionalA4:
            return .stagePlayTraditional
        case .proseA4:
            return .literaryProse
        case .poetryA4:
            return .literaryPoetry
        case .essayA4:
            return .literaryEssay
        }
    }
}

public struct DocumentTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var kind: TemplateKind
    public var isMultiEpisode: Bool
    public var layoutMode: LayoutMode
    public var typography: TypographyProfile
    public var sceneNumbers: SceneNumberingConfig

    public init(
        id: String,
        name: String,
        kind: TemplateKind,
        isMultiEpisode: Bool,
        layoutMode: LayoutMode,
        typography: TypographyProfile,
        sceneNumbers: SceneNumberingConfig = .default
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isMultiEpisode = isMultiEpisode
        self.layoutMode = layoutMode
        self.typography = typography
        self.sceneNumbers = sceneNumbers
    }

    public var isBuiltIn: Bool {
        kind != .custom
    }

    public var category: TemplateCategory {
        layoutMode.isLiterary ? .literaryWorks : .filmTVStage
    }

    public var supportsTabularAVMode: Bool {
        kind == .documentary
            || kind == .commercial
            || layoutMode == .documentaryA4
            || layoutMode == .commercialA4
    }

    public var symbolName: String {
        switch kind {
        case .screenplay: return "film"
        case .tvSeries: return "rectangle.stack"
        case .stagePlayModern: return "theatermasks"
        case .stagePlayTraditional: return "theatermasks.fill"
        case .commercial: return "megaphone"
        case .documentary: return "video"
        case .novel: return "book.closed"
        case .shortStory: return "text.book.closed"
        case .poetry: return "text.quote"
        case .essay: return "doc.richtext"
        case .custom:
            switch layoutMode {
            case .stagePlayModernA4, .stagePlayTraditionalA4:
                return "theatermasks"
            case .proseA4:
                return isMultiEpisode ? "book.closed" : "text.book.closed"
            case .poetryA4:
                return "text.quote"
            case .essayA4:
                return "doc.richtext"
            case .commercialA4:
                return "megaphone"
            case .documentaryA4:
                return "video"
            case .screenplayA4:
                return isMultiEpisode ? "rectangle.stack" : "doc.text"
            }
        }
    }

    public func localizedName(_ lang: AppLanguage = .current) -> String {
        switch kind {
        case .screenplay: return AppStrings.templateScreenplayTitle(lang)
        case .tvSeries: return AppStrings.templateTVSeriesTitle(lang)
        case .stagePlayModern: return AppStrings.templateStagePlayModernTitle(lang)
        case .stagePlayTraditional: return AppStrings.templateStagePlayTraditionalTitle(lang)
        case .commercial: return AppStrings.templateCommercialTitle(lang)
        case .documentary: return AppStrings.templateDocumentaryTitle(lang)
        case .novel: return AppStrings.templateNovelTitle(lang)
        case .shortStory: return AppStrings.templateShortStoryTitle(lang)
        case .poetry: return AppStrings.templatePoetryTitle(lang)
        case .essay: return AppStrings.templateEssayTitle(lang)
        case .custom: return name
        }
    }

    public func localizedSubtitle(_ lang: AppLanguage = .current) -> String {
        switch kind {
        case .screenplay: return AppStrings.templateScreenplaySubtitle(lang)
        case .tvSeries: return AppStrings.templateTVSeriesSubtitle(lang)
        case .stagePlayModern: return AppStrings.templateStagePlayModernSubtitle(lang)
        case .stagePlayTraditional: return AppStrings.templateStagePlayTraditionalSubtitle(lang)
        case .commercial: return AppStrings.templateCommercialSubtitle(lang)
        case .documentary: return AppStrings.templateDocumentarySubtitle(lang)
        case .novel: return AppStrings.templateNovelSubtitle(lang)
        case .shortStory: return AppStrings.templateShortStorySubtitle(lang)
        case .poetry: return AppStrings.templatePoetrySubtitle(lang)
        case .essay: return AppStrings.templateEssaySubtitle(lang)
        case .custom:
            let layoutLabel: String
            switch layoutMode {
            case .stagePlayModernA4, .stagePlayTraditionalA4:
                layoutLabel = AppStrings.templateBadgeStagePlay(lang)
            case .proseA4:
                layoutLabel = isMultiEpisode
                    ? AppStrings.templateBadgeNovel(lang)
                    : AppStrings.templateBadgeProse(lang)
            case .poetryA4:
                layoutLabel = AppStrings.templateBadgePoetry(lang)
            case .essayA4:
                layoutLabel = AppStrings.templateBadgeEssay(lang)
            case .commercialA4:
                layoutLabel = AppStrings.templateBadgeCommercial(lang)
            case .documentaryA4:
                layoutLabel = AppStrings.templateBadgeDocumentary(lang)
            case .screenplayA4:
                layoutLabel = isMultiEpisode
                    ? AppStrings.templateBadgeSeries(lang)
                    : AppStrings.templateBadgeScreenplay(lang)
            }
            let sizeText = Self.formattedPointSize(typography.general.fontSize)
            return "\(layoutLabel) · \(typography.general.fontFamily) \(sizeText)pt"
        }
    }

    private static func formattedPointSize(_ size: CGFloat) -> String {
        let rounded = size.rounded()
        if abs(size - rounded) < 0.05 {
            return "\(Int(rounded))"
        }
        return String(format: "%.1f", Double(size))
    }

    // MARK: - Category 1: Film, TV & Stage (6 A4 Presets)

    public static let screenplay = DocumentTemplate(
        id: "builtin.screenplay",
        name: "Screenplay",
        kind: .screenplay,
        isMultiEpisode: false,
        layoutMode: .screenplayA4,
        typography: .a4Standard,
        sceneNumbers: .default
    )

    public static let tvSeries = DocumentTemplate(
        id: "builtin.tvSeries",
        name: "TV Series",
        kind: .tvSeries,
        isMultiEpisode: true,
        layoutMode: .screenplayA4,
        typography: .a4Standard,
        sceneNumbers: .default
    )

    public static let stagePlayModern = DocumentTemplate(
        id: "builtin.stagePlayModern",
        name: "Stage Play — Modern",
        kind: .stagePlayModern,
        isMultiEpisode: false,
        layoutMode: .stagePlayModernA4,
        typography: .stagePlayModern,
        sceneNumbers: .default
    )

    public static let stagePlayTraditional = DocumentTemplate(
        id: "builtin.stagePlayTraditional",
        name: "Stage Play — Traditional",
        kind: .stagePlayTraditional,
        isMultiEpisode: false,
        layoutMode: .stagePlayTraditionalA4,
        typography: .stagePlayTraditional,
        sceneNumbers: .default
    )

    public static let commercial = DocumentTemplate(
        id: "builtin.commercial",
        name: "Commercial / Animation",
        kind: .commercial,
        isMultiEpisode: false,
        layoutMode: .commercialA4,
        typography: .a4Standard,
        sceneNumbers: .default
    )

    public static let commercialAnimation = commercial

    public static let documentary = DocumentTemplate(
        id: "builtin.documentary",
        name: "Documentary",
        kind: .documentary,
        isMultiEpisode: false,
        layoutMode: .documentaryA4,
        typography: .a4Standard,
        sceneNumbers: .default
    )

    // MARK: - Category 2: Literary Works (4 A4 Presets)

    public static let novel = DocumentTemplate(
        id: "builtin.novel",
        name: "Novel / Novella",
        kind: .novel,
        isMultiEpisode: true,
        layoutMode: .proseA4,
        typography: .literaryProse,
        sceneNumbers: .default
    )

    public static let shortStory = DocumentTemplate(
        id: "builtin.shortStory",
        name: "Short Story",
        kind: .shortStory,
        isMultiEpisode: false,
        layoutMode: .proseA4,
        typography: .literaryShortStory,
        sceneNumbers: .default
    )

    public static let poetry = DocumentTemplate(
        id: "builtin.poetry",
        name: "Poetry",
        kind: .poetry,
        isMultiEpisode: false,
        layoutMode: .poetryA4,
        typography: .literaryPoetry,
        sceneNumbers: .default
    )

    public static let essay = DocumentTemplate(
        id: "builtin.essay",
        name: "Essay / Article",
        kind: .essay,
        isMultiEpisode: false,
        layoutMode: .essayA4,
        typography: .literaryEssay,
        sceneNumbers: .default
    )

    public static let filmTVStage: [DocumentTemplate] = [
        .screenplay,
        .tvSeries,
        .stagePlayModern,
        .stagePlayTraditional,
        .commercial,
        .documentary
    ]

    public static let literaryWorks: [DocumentTemplate] = [
        .novel,
        .shortStory,
        .poetry,
        .essay
    ]

    public static let builtIn: [DocumentTemplate] = filmTVStage + literaryWorks

    public static func builtIn(in category: TemplateCategory) -> [DocumentTemplate] {
        switch category {
        case .filmTVStage: return filmTVStage
        case .literaryWorks: return literaryWorks
        }
    }

    public static func builtIn(for kind: TemplateKind) -> DocumentTemplate {
        switch kind {
        case .screenplay, .custom: return .screenplay
        case .tvSeries: return .tvSeries
        case .stagePlayModern: return .stagePlayModern
        case .stagePlayTraditional: return .stagePlayTraditional
        case .commercial: return .commercial
        case .documentary: return .documentary
        case .novel: return .novel
        case .shortStory: return .shortStory
        case .poetry: return .poetry
        case .essay: return .essay
        }
    }

    public static func makeCustom(
        id: String = UUID().uuidString,
        name: String,
        baseLayout: LayoutMode,
        fontFamily: String,
        isMultiUnit: Bool
    ) -> DocumentTemplate {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var profile = baseLayout.defaultTypography
        let resolvedFamily = TypographyFontCatalog.resolvedFamilyName(for: fontFamily)
        profile.general.fontFamily = resolvedFamily
        for key in Array(profile.overrides.keys) {
            profile.overrides[key]?.fontFamily = nil
            if profile.overrides[key]?.isEmpty == true {
                profile.overrides.removeValue(forKey: key)
            }
        }
        return DocumentTemplate(
            id: id,
            name: trimmed.isEmpty ? "Custom Template" : trimmed,
            kind: .custom,
            isMultiEpisode: isMultiUnit,
            layoutMode: baseLayout,
            typography: profile,
            sceneNumbers: .default
        )
    }

    // MARK: - Compact Metadata JSONValue for StudioDocument.customData["template"]

    func metadataJSONValue() -> JSONValue {
        .object([
            "id": .string(id),
            "name": .string(name),
            "kind": .string(kind.rawValue),
            "isMultiEpisode": .bool(isMultiEpisode),
            "layoutMode": .string(layoutMode.rawValue)
        ])
    }

    static func parseMetadata(from value: JSONValue?) -> (id: String, name: String, kind: TemplateKind, isMultiEpisode: Bool, layoutMode: LayoutMode) {
        if case .string(let rawKind) = value, let kind = TemplateKind(rawValue: rawKind) {
            let preset = builtIn(for: kind)
            return (preset.id, preset.name, preset.kind, preset.isMultiEpisode, preset.layoutMode)
        }
        guard case .object(let dict) = value else {
            return (screenplay.id, screenplay.name, .screenplay, false, .screenplayA4)
        }
        let parsedKind: TemplateKind
        if case .string(let raw) = dict["kind"], let k = TemplateKind(rawValue: raw) {
            parsedKind = k
        } else {
            parsedKind = .screenplay
        }
        let fallback = builtIn(for: parsedKind)
        let parsedID: String
        if case .string(let id) = dict["id"], !id.isEmpty {
            parsedID = id
        } else {
            parsedID = fallback.id
        }
        let parsedName: String
        if case .string(let name) = dict["name"], !name.isEmpty {
            parsedName = name
        } else {
            parsedName = fallback.name
        }
        let parsedMulti: Bool
        if case .bool(let multi) = dict["isMultiEpisode"] {
            parsedMulti = multi
        } else {
            parsedMulti = fallback.isMultiEpisode
        }
        let parsedLayout: LayoutMode
        if case .string(let rawLayout) = dict["layoutMode"], let layout = LayoutMode(rawValue: rawLayout) {
            parsedLayout = layout
        } else {
            parsedLayout = fallback.layoutMode
        }
        return (parsedID, parsedName, parsedKind, parsedMulti, parsedLayout)
    }
}

extension StudioDocument {
    static let templateCustomDataKey = "template"

    var templateKind: TemplateKind {
        DocumentTemplate.parseMetadata(from: customData[Self.templateCustomDataKey]).kind
    }

    var layoutMode: LayoutMode {
        DocumentTemplate.parseMetadata(from: customData[Self.templateCustomDataKey]).layoutMode
    }

    var documentTemplate: DocumentTemplate {
        get {
            let meta = DocumentTemplate.parseMetadata(from: customData[Self.templateCustomDataKey])
            let isMulti = meta.isMultiEpisode || episodes.count > 1 || customData["projectType"] == .string("series")
            return DocumentTemplate(
                id: meta.id,
                name: meta.name,
                kind: meta.kind,
                isMultiEpisode: isMulti,
                layoutMode: meta.layoutMode,
                typography: typographyProfile,
                sceneNumbers: sceneNumbering
            )
        }
        set {
            applyTemplate(newValue)
        }
    }

    mutating func applyTemplate(_ template: DocumentTemplate) {
        customData[Self.templateCustomDataKey] = template.metadataJSONValue()
        customData["projectType"] = .string(template.isMultiEpisode ? "series" : "single")
        formatProfile = template.layoutMode.isStagePlay ? .stagePlay : .screenplay
        typographyProfile = template.typography
        sceneNumbering = template.sceneNumbers
    }

    func snapshotAsCustomTemplate(id: String = UUID().uuidString, name: String) -> DocumentTemplate {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let isMulti = episodes.count > 1
            || customData["projectType"] == .string("series")
            || DocumentTemplate.parseMetadata(from: customData[Self.templateCustomDataKey]).isMultiEpisode
        return DocumentTemplate(
            id: id,
            name: trimmed.isEmpty ? "Custom Template" : trimmed,
            kind: .custom,
            isMultiEpisode: isMulti,
            layoutMode: layoutMode,
            typography: typographyProfile,
            sceneNumbers: sceneNumbering
        )
    }
}
