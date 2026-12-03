import CoreText
import Foundation

public enum TypographyTarget: String, CaseIterable, Codable, Hashable, Sendable {
    case general
    case sceneNumbers
    case moresAndContinueds
    case sceneHeading
    case action
    case character
    case parenthetical
    case dialogue
    case transition

    public static var featureTargets: [TypographyTarget] {
        [.general, .sceneNumbers, .moresAndContinueds]
    }

    public static var elementTargets: [TypographyTarget] {
        [.sceneHeading, .action, .character, .parenthetical, .dialogue, .transition]
    }

    init(elementType: ElementType) {
        switch elementType {
        case .sceneHeading: self = .sceneHeading
        case .action: self = .action
        case .character: self = .character
        case .parenthetical: self = .parenthetical
        case .dialogue: self = .dialogue
        case .transition: self = .transition
        }
    }

    var elementType: ElementType? {
        switch self {
        case .sceneHeading: return .sceneHeading
        case .action: return .action
        case .character: return .character
        case .parenthetical: return .parenthetical
        case .dialogue: return .dialogue
        case .transition: return .transition
        case .general, .sceneNumbers, .moresAndContinueds: return nil
        }
    }

    public var defaultCapitalization: TypographyCapitalization {
        switch self {
        case .sceneHeading, .character, .transition, .sceneNumbers, .moresAndContinueds:
            return .allCaps
        case .general, .action, .parenthetical, .dialogue:
            return .normal
        }
    }
}

public enum TypographyCapitalization: String, Codable, Equatable, CaseIterable, Sendable {
    case normal
    case allCaps
}

public struct ResolvedTypographyStyle: Equatable, Codable, Sendable {
    public var fontFamily: String
    public var fontSize: CGFloat
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderline: Bool
    public var capitalization: TypographyCapitalization

    public init(
        fontFamily: String = TypographyFontCatalog.defaultFontFamily,
        fontSize: CGFloat = 12,
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderline: Bool = false,
        capitalization: TypographyCapitalization = .normal
    ) {
        self.fontFamily = fontFamily
        self.fontSize = TypographyProfile.clampSize(fontSize)
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
        self.capitalization = capitalization
    }

    public func formatText(_ text: String) -> String {
        let value = capitalization == .allCaps
            ? text.uppercased(with: Locale(identifier: "en_US_POSIX"))
            : text
        return value.precomposedStringWithCanonicalMapping
    }
}

public struct ElementStyleOverride: Equatable, Codable, Sendable {
    public var fontFamily: String?
    public var fontSize: CGFloat?
    public var isBold: Bool?
    public var isItalic: Bool?
    public var isUnderline: Bool?
    public var capitalization: TypographyCapitalization?

    public init(
        fontFamily: String? = nil,
        fontSize: CGFloat? = nil,
        isBold: Bool? = nil,
        isItalic: Bool? = nil,
        isUnderline: Bool? = nil,
        capitalization: TypographyCapitalization? = nil
    ) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize.map(TypographyProfile.clampSize)
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
        self.capitalization = capitalization
    }

    public var isEmpty: Bool {
        fontFamily == nil && fontSize == nil && isBold == nil
            && isItalic == nil && isUnderline == nil && capitalization == nil
    }
}

public enum TypographyFontCategory: String, CaseIterable, Equatable, Sendable {
    case screenplayMono
    case classicSerif
    case cleanSans
}

public struct CuratedFontEntry: Equatable, Sendable {
    public let name: String
    public let category: TypographyFontCategory
}

public enum TypographyFontCatalog {
    public static let curatedEntries: [CuratedFontEntry] = [
        // Screenplay / Mono (6)
        CuratedFontEntry(name: "Courier Prime", category: .screenplayMono),
        CuratedFontEntry(name: "Courier New", category: .screenplayMono),
        CuratedFontEntry(name: "Courier", category: .screenplayMono),
        CuratedFontEntry(name: "SF Mono", category: .screenplayMono),
        CuratedFontEntry(name: "Menlo", category: .screenplayMono),
        CuratedFontEntry(name: "American Typewriter", category: .screenplayMono),
        // Classic Serif (8)
        CuratedFontEntry(name: "Times New Roman", category: .classicSerif),
        CuratedFontEntry(name: "Garamond", category: .classicSerif),
        CuratedFontEntry(name: "Georgia", category: .classicSerif),
        CuratedFontEntry(name: "Baskerville", category: .classicSerif),
        CuratedFontEntry(name: "Palatino", category: .classicSerif),
        CuratedFontEntry(name: "Charter", category: .classicSerif),
        CuratedFontEntry(name: "Hoefler Text", category: .classicSerif),
        CuratedFontEntry(name: "Iowan Old Style", category: .classicSerif),
        // Clean Sans (6)
        CuratedFontEntry(name: "Helvetica Neue", category: .cleanSans),
        CuratedFontEntry(name: "Helvetica", category: .cleanSans),
        CuratedFontEntry(name: "Arial", category: .cleanSans),
        CuratedFontEntry(name: "Poppins", category: .cleanSans),
        CuratedFontEntry(name: "Avenir Next", category: .cleanSans),
        CuratedFontEntry(name: "SF Pro", category: .cleanSans)
    ]

    public static let systemFamilyNames: Set<String> = {
        let cfArray = CTFontManagerCopyAvailableFontFamilyNames()
        let list = (cfArray as? [String]) ?? []
        return Set(list)
    }()

    public static let defaultFontFamily: String = {
        if systemFamilyNames.contains("Courier Prime") {
            return "Courier Prime"
        }
        return "Courier"
    }()

    public static let defaultStagePlayFontFamily: String = {
        firstInstalled(["Times New Roman", "Georgia", "Times"])
    }()

    public static let defaultProseFontFamily: String = {
        firstInstalled(["Garamond", "Georgia", "Palatino", "Times New Roman"])
    }()

    public static let defaultShortStoryFontFamily: String = {
        firstInstalled(["Georgia", "Garamond", "Palatino", "Times New Roman"])
    }()

    public static let defaultPoetryFontFamily: String = {
        firstInstalled(["Baskerville", "Garamond", "Georgia", "Palatino"])
    }()

    public static let defaultEssayFontFamily: String = {
        firstInstalled(["Charter", "Georgia", "Palatino", "Times New Roman"])
    }()

    private static func firstInstalled(_ candidates: [String]) -> String {
        for candidate in candidates where isInstalled(candidate) {
            return candidate
        }
        return defaultFontFamily
    }

    public static func isInstalled(_ familyName: String) -> Bool {
        if familyName == "SF Mono" || familyName == "SF Pro" || familyName == "Courier" {
            return true
        }
        if systemFamilyNames.contains(familyName) {
            return true
        }
        let probe = CTFontCreateWithName(familyName as CFString, 12, nil)
        let resolved = CTFontCopyFamilyName(probe) as String
        return resolved.caseInsensitiveCompare(familyName) == .orderedSame
    }

    public static func availableCuratedEntries() -> [CuratedFontEntry] {
        var filtered = curatedEntries.filter { isInstalled($0.name) }
        // Guarantee Courier Prime (if installed) or Courier is first.
        if let idx = filtered.firstIndex(where: { $0.name == defaultFontFamily }), idx != 0 {
            let entry = filtered.remove(at: idx)
            filtered.insert(entry, at: 0)
        }
        if filtered.isEmpty {
            filtered = [CuratedFontEntry(name: "Courier", category: .screenplayMono)]
        }
        return filtered
    }

    public static func availableCuratedFontNames() -> [String] {
        availableCuratedEntries().map(\.name)
    }

    public static func resolvedFamilyName(for requested: String) -> String {
        let trimmed = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, isInstalled(trimmed) else {
            return defaultFontFamily
        }
        return trimmed
    }
}

public struct TypographyProfile: Equatable, Codable, Sendable {
    public static let minSize: CGFloat = 9
    public static let maxSize: CGFloat = 18

    public var general: ResolvedTypographyStyle
    public var overrides: [TypographyTarget: ElementStyleOverride]

    public static let a4Standard = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultFontFamily,
            fontSize: 12,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [:]
    )

    public static let stagePlayModern = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultStagePlayFontFamily,
            fontSize: 12,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [
            .sceneHeading: ElementStyleOverride(isBold: true),
            .action: ElementStyleOverride(isItalic: true),
            .parenthetical: ElementStyleOverride(isItalic: true)
        ]
    )

    public static let stagePlayTraditional = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultStagePlayFontFamily,
            fontSize: 12,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [
            .sceneHeading: ElementStyleOverride(isBold: true)
        ]
    )

    public static let literaryProse = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultProseFontFamily,
            fontSize: 12,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [
            .sceneHeading: ElementStyleOverride(fontSize: 15, isBold: true, capitalization: .normal),
            .character: ElementStyleOverride(isBold: true, capitalization: .normal),
            .parenthetical: ElementStyleOverride(isItalic: true, capitalization: .normal),
            .dialogue: ElementStyleOverride(capitalization: .normal),
            .transition: ElementStyleOverride(capitalization: .normal)
        ]
    )

    public static let literaryShortStory = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultShortStoryFontFamily,
            fontSize: 12,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [
            .sceneHeading: ElementStyleOverride(fontSize: 15, isBold: true, capitalization: .normal),
            .character: ElementStyleOverride(isBold: true, capitalization: .normal),
            .parenthetical: ElementStyleOverride(isItalic: true, capitalization: .normal),
            .dialogue: ElementStyleOverride(capitalization: .normal),
            .transition: ElementStyleOverride(capitalization: .normal)
        ]
    )

    public static let literaryPoetry = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultPoetryFontFamily,
            fontSize: 12,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [
            .sceneHeading: ElementStyleOverride(fontSize: 15, isBold: true, capitalization: .normal),
            .character: ElementStyleOverride(isItalic: true, capitalization: .normal),
            .parenthetical: ElementStyleOverride(isItalic: true, capitalization: .normal),
            .dialogue: ElementStyleOverride(isItalic: true, capitalization: .normal),
            .transition: ElementStyleOverride(capitalization: .normal)
        ]
    )

    public static let literaryEssay = TypographyProfile(
        general: ResolvedTypographyStyle(
            fontFamily: TypographyFontCatalog.defaultEssayFontFamily,
            fontSize: 11.5,
            isBold: false,
            isItalic: false,
            isUnderline: false,
            capitalization: .normal
        ),
        overrides: [
            .sceneHeading: ElementStyleOverride(fontSize: 15, isBold: true, capitalization: .normal),
            .character: ElementStyleOverride(fontSize: 12.5, isBold: true, capitalization: .normal),
            .parenthetical: ElementStyleOverride(fontSize: 10.5, isItalic: true, capitalization: .normal),
            .dialogue: ElementStyleOverride(isItalic: true, capitalization: .normal),
            .transition: ElementStyleOverride(capitalization: .normal)
        ]
    )

    private enum CodingKeys: String, CodingKey {
        case general
        case overrides
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedGeneral = try container.decodeIfPresent(ResolvedTypographyStyle.self, forKey: .general) ?? Self.a4Standard.general
        let rawOverrides = try container.decodeIfPresent([String: ElementStyleOverride].self, forKey: .overrides) ?? [:]
        var mapped: [TypographyTarget: ElementStyleOverride] = [:]
        for (key, value) in rawOverrides {
            if let target = TypographyTarget(rawValue: key), target != .general, !value.isEmpty {
                mapped[target] = value
            }
        }
        self.init(general: decodedGeneral, overrides: mapped)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(general, forKey: .general)
        if !overrides.isEmpty {
            var rawOverrides: [String: ElementStyleOverride] = [:]
            for (target, value) in overrides where target != .general && !value.isEmpty {
                rawOverrides[target.rawValue] = value
            }
            if !rawOverrides.isEmpty {
                try container.encode(rawOverrides, forKey: .overrides)
            }
        }
    }

    public init(
        general: ResolvedTypographyStyle = TypographyProfile.a4Standard.general,
        overrides: [TypographyTarget: ElementStyleOverride] = [:]
    ) {
        self.general = general
        self.overrides = overrides.filter { $0.key != .general && !$0.value.isEmpty }
    }

    public static func clampSize(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 12 }
        let halfPoint = (value * 2).rounded() / 2
        return Swift.min(maxSize, Swift.max(minSize, halfPoint))
    }

    public func resolved(for target: TypographyTarget) -> ResolvedTypographyStyle {
        if target == .general {
            return ResolvedTypographyStyle(
                fontFamily: TypographyFontCatalog.resolvedFamilyName(for: general.fontFamily),
                fontSize: Self.clampSize(general.fontSize),
                isBold: general.isBold,
                isItalic: general.isItalic,
                isUnderline: general.isUnderline,
                capitalization: general.capitalization
            )
        }
        let ov = overrides[target]
        let family = TypographyFontCatalog.resolvedFamilyName(for: ov?.fontFamily ?? general.fontFamily)
        let size = Self.clampSize(ov?.fontSize ?? general.fontSize)
        let bold = ov?.isBold ?? general.isBold
        let italic = ov?.isItalic ?? general.isItalic
        let underline = ov?.isUnderline ?? general.isUnderline
        let defaultCap: TypographyCapitalization = general.capitalization == .allCaps
            ? .allCaps
            : target.defaultCapitalization
        let cap = ov?.capitalization ?? defaultCap
        return ResolvedTypographyStyle(
            fontFamily: family,
            fontSize: size,
            isBold: bold,
            isItalic: italic,
            isUnderline: underline,
            capitalization: cap
        )
    }

    func resolved(for elementType: ElementType) -> ResolvedTypographyStyle {
        resolved(for: TypographyTarget(elementType: elementType))
    }

    public func hasCustomOverride(for target: TypographyTarget) -> Bool {
        if target == .general {
            return general != Self.a4Standard.general
        }
        guard let ov = overrides[target] else { return false }
        return !ov.isEmpty
    }

    public mutating func update(_ target: TypographyTarget, style: ResolvedTypographyStyle) {
        let clamped = ResolvedTypographyStyle(
            fontFamily: style.fontFamily,
            fontSize: Self.clampSize(style.fontSize),
            isBold: style.isBold,
            isItalic: style.isItalic,
            isUnderline: style.isUnderline,
            capitalization: style.capitalization
        )
        if target == .general {
            general = clamped
            return
        }
        let defaultCap: TypographyCapitalization = general.capitalization == .allCaps
            ? .allCaps
            : target.defaultCapitalization
        let ov = ElementStyleOverride(
            fontFamily: clamped.fontFamily == general.fontFamily ? nil : clamped.fontFamily,
            fontSize: abs(clamped.fontSize - general.fontSize) < 0.01 ? nil : clamped.fontSize,
            isBold: clamped.isBold == general.isBold ? nil : clamped.isBold,
            isItalic: clamped.isItalic == general.isItalic ? nil : clamped.isItalic,
            isUnderline: clamped.isUnderline == general.isUnderline ? nil : clamped.isUnderline,
            capitalization: clamped.capitalization == defaultCap ? nil : clamped.capitalization
        )
        if ov.isEmpty {
            overrides.removeValue(forKey: target)
        } else {
            overrides[target] = ov
        }
    }

    public var isA4Standard: Bool {
        self == Self.a4Standard
    }

    public var fingerprint: String {
        if isA4Standard {
            return ElementMetrics.fingerprint
        }
        let parts = TypographyTarget.allCases.map { target -> String in
            let s = resolved(for: target)
            let sizeKey = Int((s.fontSize * 10).rounded())
            return "\(target.rawValue):\(s.fontFamily):\(sizeKey):\(s.isBold ? 1 : 0)\(s.isItalic ? 1 : 0)\(s.isUnderline ? 1 : 0):\(s.capitalization.rawValue)"
        }
        return "a4-typo-v1|" + parts.joined(separator: ";")
    }

    // MARK: - JSONValue Serialization

    private static let ownedRootJSONKeys: Set<String> = ["general", "overrides"]
    private static let ownedStyleJSONKeys: Set<String> = [
        "fontFamily", "fontSize", "bold", "italic", "underline", "capitalization"
    ]

    func toJSONValue() -> JSONValue {
        mergedJSONValue(preserving: nil, omitWhenA4Standard: false) ?? .object([:])
    }

    func mergedJSONValue(preserving existing: JSONValue?, omitWhenA4Standard: Bool = true) -> JSONValue? {
        let existingRoot = LosslessJSON.objectDictionary(existing)
        let hasUnknownRoot = LosslessJSON.hasUnknownKeys(in: existing, ownedKeys: Self.ownedRootJSONKeys)
        let hasUnknownGeneral = LosslessJSON.hasUnknownKeys(in: existingRoot["general"], ownedKeys: Self.ownedStyleJSONKeys)

        let existingOverrides = LosslessJSON.objectDictionary(existingRoot["overrides"])
        let hasOpaqueOverrides: Bool
        if let rawOverrides = existingRoot["overrides"] {
            if case .object = rawOverrides {
                hasOpaqueOverrides = false
            } else {
                hasOpaqueOverrides = true
            }
        } else {
            hasOpaqueOverrides = false
        }

        var mergedOverrides: [String: JSONValue] = [:]
        // Preserve unknown target keys inside "overrides" verbatim.
        for (key, value) in existingOverrides {
            if let target = TypographyTarget(rawValue: key), target != .general {
                continue
            }
            mergedOverrides[key] = value
        }

        for target in TypographyTarget.allCases where target != .general {
            let existingEntry = existingOverrides[target.rawValue]
            if let ov = overrides[target], !ov.isEmpty {
                mergedOverrides[target.rawValue] = LosslessJSON.mergeObject(
                    existing: existingEntry,
                    ownedKeys: Self.ownedStyleJSONKeys
                ) { entry in
                    if let f = ov.fontFamily { entry["fontFamily"] = .string(f) } else { entry.removeValue(forKey: "fontFamily") }
                    if let s = ov.fontSize { entry["fontSize"] = .number(Decimal(Double(s))) } else { entry.removeValue(forKey: "fontSize") }
                    if let b = ov.isBold { entry["bold"] = .bool(b) } else { entry.removeValue(forKey: "bold") }
                    if let i = ov.isItalic { entry["italic"] = .bool(i) } else { entry.removeValue(forKey: "italic") }
                    if let u = ov.isUnderline { entry["underline"] = .bool(u) } else { entry.removeValue(forKey: "underline") }
                    if let c = ov.capitalization { entry["capitalization"] = .string(c.rawValue) } else { entry.removeValue(forKey: "capitalization") }
                }
            } else if case .object(let entryDict) = existingEntry {
                let preservedUnknowns = LosslessJSON.unknownFields(in: entryDict, ownedKeys: Self.ownedStyleJSONKeys)
                if !preservedUnknowns.isEmpty {
                    mergedOverrides[target.rawValue] = .object(preservedUnknowns)
                }
            } else if let opaqueEntry = existingEntry {
                mergedOverrides[target.rawValue] = opaqueEntry
            }
        }

        if omitWhenA4Standard
            && isA4Standard
            && !hasUnknownRoot
            && !hasUnknownGeneral
            && mergedOverrides.isEmpty
            && !hasOpaqueOverrides {
            return nil
        }

        let mergedGeneral = LosslessJSON.mergeObject(
            existing: existingRoot["general"],
            ownedKeys: Self.ownedStyleJSONKeys
        ) { g in
            g["fontFamily"] = .string(general.fontFamily)
            g["fontSize"] = .number(Decimal(Double(general.fontSize)))
            g["bold"] = .bool(general.isBold)
            g["italic"] = .bool(general.isItalic)
            g["underline"] = .bool(general.isUnderline)
            g["capitalization"] = .string(general.capitalization.rawValue)
        }

        return LosslessJSON.mergeObject(
            existing: existing,
            ownedKeys: Self.ownedRootJSONKeys
        ) { root in
            root["general"] = mergedGeneral
            if !mergedOverrides.isEmpty {
                root["overrides"] = .object(mergedOverrides)
            } else if !hasOpaqueOverrides {
                root.removeValue(forKey: "overrides")
            }
        }
    }

    init(jsonValue: JSONValue?) {
        guard case .object(let root) = jsonValue else {
            self = .a4Standard
            return
        }
        var generalStyle = Self.a4Standard.general
        if case .object(let g) = root["general"] {
            if case .string(let family) = g["fontFamily"], !family.isEmpty {
                generalStyle.fontFamily = family
            }
            if case .number(let num) = g["fontSize"] {
                generalStyle.fontSize = Self.clampSize(CGFloat(NSDecimalNumber(decimal: num).doubleValue))
            }
            if case .bool(let b) = g["bold"] { generalStyle.isBold = b }
            if case .bool(let i) = g["italic"] { generalStyle.isItalic = i }
            if case .bool(let u) = g["underline"] { generalStyle.isUnderline = u }
            if case .string(let capRaw) = g["capitalization"],
               let cap = TypographyCapitalization(rawValue: capRaw) {
                generalStyle.capitalization = cap
            }
        }
        var parsedOverrides: [TypographyTarget: ElementStyleOverride] = [:]
        if case .object(let ovDict) = root["overrides"] {
            for (key, value) in ovDict {
                guard let target = TypographyTarget(rawValue: key), target != .general,
                      case .object(let entry) = value else { continue }
                var ov = ElementStyleOverride()
                if case .string(let family) = entry["fontFamily"], !family.isEmpty {
                    ov.fontFamily = family
                }
                if case .number(let num) = entry["fontSize"] {
                    ov.fontSize = Self.clampSize(CGFloat(NSDecimalNumber(decimal: num).doubleValue))
                }
                if case .bool(let b) = entry["bold"] { ov.isBold = b }
                if case .bool(let i) = entry["italic"] { ov.isItalic = i }
                if case .bool(let u) = entry["underline"] { ov.isUnderline = u }
                if case .string(let capRaw) = entry["capitalization"],
                   let cap = TypographyCapitalization(rawValue: capRaw) {
                    ov.capitalization = cap
                }
                if !ov.isEmpty {
                    parsedOverrides[target] = ov
                }
            }
        }
        self.init(general: generalStyle, overrides: parsedOverrides)
    }
}

extension StudioDocument {
    static let typographyCustomDataKey = "typography"

    var typographyProfile: TypographyProfile {
        get {
            TypographyProfile(jsonValue: customData[Self.typographyCustomDataKey])
        }
        set {
            if let merged = newValue.mergedJSONValue(preserving: customData[Self.typographyCustomDataKey]) {
                customData[Self.typographyCustomDataKey] = merged
            } else {
                customData.removeValue(forKey: Self.typographyCustomDataKey)
            }
        }
    }
}
