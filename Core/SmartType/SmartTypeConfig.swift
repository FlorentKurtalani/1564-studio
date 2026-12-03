import Foundation

public enum SmartTypeCategory: String, CaseIterable, Codable, Equatable, Sendable {
    case characters
    case sceneIntros
    case locations
    case timesOfDay
    case extensions
    case transitions

    public var isDocumentBacked: Bool {
        self == .characters || self == .locations
    }

    public func normalize(_ raw: String) -> String {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
        guard !trimmed.isEmpty else { return "" }
        let upper = trimmed.uppercased(with: Locale(identifier: "en_US_POSIX"))
            .precomposedStringWithCanonicalMapping
        if self == .extensions {
            if upper.hasPrefix("(") && upper.hasSuffix(")") {
                return upper
            }
            let inner = upper
                .trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                .trimmingCharacters(in: .whitespaces)
            guard !inner.isEmpty else { return "" }
            return "(\(inner))"
        }
        return upper
    }
}

public struct SmartTypeListOverride: Codable, Equatable, Sendable {
    public var added: [String]
    public var excluded: [String]

    public static let empty = SmartTypeListOverride(added: [], excluded: [])

    public init(added: [String] = [], excluded: [String] = []) {
        self.added = added
        self.excluded = excluded
    }

    public var isEmpty: Bool {
        added.isEmpty && excluded.isEmpty
    }

    func toJSONValue() -> JSONValue {
        var object: [String: JSONValue] = [:]
        if !added.isEmpty {
            object["added"] = .list(added.map { .string($0) })
        }
        if !excluded.isEmpty {
            object["excluded"] = .list(excluded.map { .string($0) })
        }
        return .object(object)
    }

    init(jsonValue: JSONValue?) {
        guard case .object(let dict) = jsonValue else {
            self = .empty
            return
        }
        var parsedAdded: [String] = []
        if case .list(let items) = dict["added"] {
            for item in items {
                if case .string(let s) = item {
                    let clean = s.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
                    if !clean.isEmpty { parsedAdded.append(clean) }
                }
            }
        }
        var parsedExcluded: [String] = []
        if case .list(let items) = dict["excluded"] {
            for item in items {
                if case .string(let s) = item {
                    let clean = s.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
                    if !clean.isEmpty { parsedExcluded.append(clean) }
                }
            }
        }
        self.init(added: parsedAdded, excluded: parsedExcluded)
    }
}

public struct SmartTypeConfig: Codable, Equatable, Sendable {
    public var characters: SmartTypeListOverride
    public var sceneIntros: SmartTypeListOverride
    public var locations: SmartTypeListOverride
    public var timesOfDay: SmartTypeListOverride
    public var extensions: SmartTypeListOverride
    public var transitions: SmartTypeListOverride

    public static let `default` = SmartTypeConfig()

    /// Built-in intro triggers recognized at the start of an `.action` paragraph in screenplay-family modes.
    public static let actionSceneIntroTriggers: [String] = [
        "INT.", "EXT.", "I/E.", "INT./EXT.", "EXT./INT.", "BR.", "JASH."
    ]

    public init(
        characters: SmartTypeListOverride = .empty,
        sceneIntros: SmartTypeListOverride = .empty,
        locations: SmartTypeListOverride = .empty,
        timesOfDay: SmartTypeListOverride = .empty,
        extensions: SmartTypeListOverride = .empty,
        transitions: SmartTypeListOverride = .empty
    ) {
        self.characters = characters
        self.sceneIntros = sceneIntros
        self.locations = locations
        self.timesOfDay = timesOfDay
        self.extensions = extensions
        self.transitions = transitions
    }

    public var isDefault: Bool {
        self == .default
    }

    public static func defaultItems(for category: SmartTypeCategory) -> [String] {
        let profile = FormatProfile.screenplayA4
        switch category {
        case .characters: return []
        case .sceneIntros: return profile.intros
        case .locations: return []
        case .timesOfDay: return profile.times
        case .extensions: return profile.extensions
        case .transitions: return profile.transitions
        }
    }

    public func listOverride(for category: SmartTypeCategory) -> SmartTypeListOverride {
        switch category {
        case .characters: return characters
        case .sceneIntros: return sceneIntros
        case .locations: return locations
        case .timesOfDay: return timesOfDay
        case .extensions: return extensions
        case .transitions: return transitions
        }
    }

    public mutating func setListOverride(_ value: SmartTypeListOverride, for category: SmartTypeCategory) {
        switch category {
        case .characters: characters = value
        case .sceneIntros: sceneIntros = value
        case .locations: locations = value
        case .timesOfDay: timesOfDay = value
        case .extensions: extensions = value
        case .transitions: transitions = value
        }
    }

    public func excludedKeys(for category: SmartTypeCategory) -> Set<String> {
        Set(listOverride(for: category).excluded.map(Normalization.key))
    }

    public func isCustomAdded(_ value: String, in category: SmartTypeCategory) -> Bool {
        let key = Normalization.key(value)
        return listOverride(for: category).added.contains { Normalization.key($0) == key }
    }

    public func mergedItems(for category: SmartTypeCategory, base: [String]? = nil) -> [String] {
        let override = listOverride(for: category)
        let excluded = Set(override.excluded.map(Normalization.key))
        let baseItems = base ?? Self.defaultItems(for: category)
        var result: [String] = []
        var seen = Set<String>()
        for item in baseItems {
            let key = Normalization.key(item)
            guard !key.isEmpty, !excluded.contains(key), seen.insert(key).inserted else { continue }
            result.append(item)
        }
        for item in override.added {
            let key = Normalization.key(item)
            guard !key.isEmpty, !excluded.contains(key), seen.insert(key).inserted else { continue }
            result.append(item)
        }
        return result
    }

    /// Scene intro triggers active for Action -> Scene Heading detection (includes Albanian & dual intros plus user additions, honoring exclusions).
    public func resolvedActionIntroTriggers() -> [String] {
        mergedItems(for: .sceneIntros, base: Self.actionSceneIntroTriggers)
    }

    /// Scene intros sorted longest-first for reliable prefix extraction (e.g. "INT./EXT." before "INT.").
    public func resolvedParsingIntros() -> [String] {
        resolvedActionIntroTriggers().sorted { $0.count > $1.count }
    }

    @discardableResult
    public mutating func add(_ rawValue: String, to category: SmartTypeCategory, base: [String]? = nil) -> String? {
        let normalized = category.normalize(rawValue)
        guard !normalized.isEmpty else { return nil }
        let key = Normalization.key(normalized)
        var list = listOverride(for: category)
        list.excluded.removeAll { Normalization.key($0) == key }
        let baseKeys = Set((base ?? Self.defaultItems(for: category)).map(Normalization.key))
        if !baseKeys.contains(key), !list.added.contains(where: { Normalization.key($0) == key }) {
            list.added.append(normalized)
        }
        setListOverride(list, for: category)
        return normalized
    }

    public mutating func remove(_ value: String, from category: SmartTypeCategory, base: [String]? = nil) {
        let normalized = category.normalize(value)
        guard !normalized.isEmpty else { return }
        let key = Normalization.key(normalized)
        var list = listOverride(for: category)
        list.added.removeAll { Normalization.key($0) == key }
        let effectiveBase = base ?? Self.defaultItems(for: category)
        let isBaseItem = effectiveBase.contains { Normalization.key($0) == key }
            || (category == .sceneIntros && Self.actionSceneIntroTriggers.contains { Normalization.key($0) == key })
        if isBaseItem && !list.excluded.contains(where: { Normalization.key($0) == key }) {
            list.excluded.append(normalized)
        }
        setListOverride(list, for: category)
    }

    @discardableResult
    public mutating func rename(_ oldValue: String, to rawNewValue: String, in category: SmartTypeCategory, base: [String]? = nil) -> String? {
        let normalizedNew = category.normalize(rawNewValue)
        let normalizedOld = category.normalize(oldValue)
        guard !normalizedNew.isEmpty, !normalizedOld.isEmpty else { return nil }
        let oldKey = Normalization.key(normalizedOld)
        let newKey = Normalization.key(normalizedNew)
        guard oldKey != newKey else { return normalizedNew }

        var list = listOverride(for: category)
        let baseItems = base ?? Self.defaultItems(for: category)
        let baseKeys = Set(baseItems.map(Normalization.key))
        let oldIsBase = baseKeys.contains(oldKey)
            || (category == .sceneIntros && Self.actionSceneIntroTriggers.contains { Normalization.key($0) == oldKey })

        // Un-exclude target if it was previously excluded.
        list.excluded.removeAll { Normalization.key($0) == newKey }

        if let existingIdx = list.added.firstIndex(where: { Normalization.key($0) == oldKey }) {
            if baseKeys.contains(newKey) || list.added.contains(where: { Normalization.key($0) == newKey }) {
                list.added.remove(at: existingIdx)
            } else {
                list.added[existingIdx] = normalizedNew
            }
        } else if !baseKeys.contains(newKey), !list.added.contains(where: { Normalization.key($0) == newKey }) {
            list.added.append(normalizedNew)
        }

        if oldIsBase && !list.excluded.contains(where: { Normalization.key($0) == oldKey }) {
            list.excluded.append(normalizedOld)
        }

        setListOverride(list, for: category)
        return normalizedNew
    }

    public mutating func reset(category: SmartTypeCategory) {
        setListOverride(.empty, for: category)
    }

    public mutating func resetAll() {
        self = .default
    }

    func toJSONValue() -> JSONValue {
        var object: [String: JSONValue] = [:]
        for category in SmartTypeCategory.allCases {
            let list = listOverride(for: category)
            if !list.isEmpty {
                object[category.rawValue] = list.toJSONValue()
            }
        }
        return .object(object)
    }

    init(jsonValue: JSONValue?) {
        guard case .object(let dict) = jsonValue else {
            self = .default
            return
        }
        self.init(
            characters: SmartTypeListOverride(jsonValue: dict[SmartTypeCategory.characters.rawValue]),
            sceneIntros: SmartTypeListOverride(jsonValue: dict[SmartTypeCategory.sceneIntros.rawValue]),
            locations: SmartTypeListOverride(jsonValue: dict[SmartTypeCategory.locations.rawValue]),
            timesOfDay: SmartTypeListOverride(jsonValue: dict[SmartTypeCategory.timesOfDay.rawValue]),
            extensions: SmartTypeListOverride(jsonValue: dict[SmartTypeCategory.extensions.rawValue]),
            transitions: SmartTypeListOverride(jsonValue: dict[SmartTypeCategory.transitions.rawValue])
        )
    }
}

extension StudioDocument {
    static let smartTypeCustomDataKey = "smartType"

    var smartTypeConfig: SmartTypeConfig {
        get {
            SmartTypeConfig(jsonValue: customData[Self.smartTypeCustomDataKey])
        }
        set {
            if newValue.isDefault {
                customData.removeValue(forKey: Self.smartTypeCustomDataKey)
            } else {
                customData[Self.smartTypeCustomDataKey] = newValue.toJSONValue()
            }
        }
    }
}
