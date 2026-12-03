import Foundation

enum Normalization {
    static func key(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct ScreenplayTemplate {
    let intros = ["INT.", "EXT.", "I/E."]
    let times = ["DITË", "NATË", "MËNGJES", "MBRËMJE", "VAZHDIM", "MË VONË"]
    let extensions = ["(V.O.)", "(O.S.)", "(CONT'D)", "(NË TELEFON)"]
    let transitions = ["CUT TO:", "SMASH CUT TO:", "FADE OUT."]
}

extension FormatProfile {
    static let screenplayA4 = ScreenplayTemplate()
}

struct CharacterIndex {
    var cast = [String: Int]()
    var episode = [String]()
    var scene = [String]()
}

struct SceneHeadingIndex {
    var local = [String]()
    var project = [String]()

    var locations: [String] {
        func ranked(_ items: [String]) -> [String] {
            let counts = Dictionary(grouping: items, by: { $0 }).mapValues(\.count)
            let recency = Dictionary(items.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: max)
            return counts.keys.sorted { (counts[$0]!, recency[$0]!) > (counts[$1]!, recency[$1]!) }
        }
        let first = ranked(local)
        let known = Set(first)
        return first + ranked(project).filter { !known.contains($0) }
    }
}

enum SuggestionRanker {
    static func speakers(_ index: CharacterIndex, prefix: String) -> [String] {
        func recent(_ items: [String]) -> [String] {
            var seen = Set<String>()
            return items.reversed().filter { seen.insert($0).inserted }
        }
        let scene = recent(index.scene), episode = recent(index.episode)
        let cast = index.cast.keys.sorted { (-(index.cast[$0]!), $0) < (-(index.cast[$1]!), $1) }
        let query = Normalization.key(prefix)
        var scored = [(String, Int)]()
        for (rank, name) in cast.enumerated() {
            let key = Normalization.key(name)
            let exact = key.hasPrefix(query)
            let token = key.split(separator: " ").dropFirst().contains { $0.hasPrefix(query) }
            guard query.isEmpty || exact || token else { continue }
            let base: Int
            if scene.first == name { base = 400 }
            else if scene.dropFirst().first == name { base = 1000 }
            else if let i = scene.firstIndex(of: name) { base = 800 - 20 * (i - 2) }
            else if let i = episode.firstIndex(of: name) { base = 500 - 10 * i }
            else { base = 250 - rank }
            scored.append((name, base + (query.isEmpty ? 0 : exact ? 80 : 25)))
        }
        return scored.sorted { (-$0.1, $0.0) < (-$1.1, $1.0) }.map(\.0)
    }
}

struct Completion {
    let choices: [String]
    let range: NSRange
    var suffix = ""
    var isExtension = false
    var targetElementType: ElementType? = nil
}

final class SmartTypeCache {
    struct Entry {
        let e: Int, a: Int, s: Int, i: Int
        var value: String
    }

    private(set) var isValid = false
    private(set) var characters: [Entry] = []
    private(set) var headings: [Entry] = []
    private var cachedIntros: [String] = []

    func invalidate() { isValid = false }

    private static func extractLocation(from headingText: String, intros: [String]) -> String? {
        let foldedHeading = Normalization.key(headingText)
        guard let intro = intros.first(where: { foldedHeading.hasPrefix(Normalization.key($0 + " ")) }) else {
            return nil
        }
        let remainder = String(headingText.dropFirst(intro.count + 1))
        let location = remainder.components(separatedBy: " - ")[0].trimmingCharacters(in: .whitespaces)
        return location.isEmpty ? nil : location
    }

    func ensureBuilt(_ doc: StudioDocument) {
        let intros = doc.smartTypeConfig.resolvedParsingIntros()
        if isValid && cachedIntros == intros { return }
        cachedIntros = intros
        var chars: [Entry] = []
        var heads: [Entry] = []
        for (e, ep) in doc.episodes.enumerated() {
            for (a, act) in ep.acts.enumerated() {
                for (s, scene) in act.scenes.enumerated() {
                    for (i, el) in scene.elements.enumerated() {
                        if el.type == .character {
                            let name = ElementType.character.normalize(String(el.text.prefix { $0 != "(" })).trimmingCharacters(in: .whitespaces)
                            if !name.isEmpty { chars.append(Entry(e: e, a: a, s: s, i: i, value: name)) }
                        } else if el.type == .sceneHeading,
                                  let location = Self.extractLocation(from: el.text, intros: intros) {
                            heads.append(Entry(e: e, a: a, s: s, i: i, value: location))
                        }
                    }
                }
            }
        }
        characters = chars
        headings = heads
        isValid = true
    }

    func updateSingle(e: Int, a: Int, s: Int, i: Int, element: ScriptElement, intros: [String]? = nil) {
        guard isValid else { return }
        let effectiveIntros = intros ?? (cachedIntros.isEmpty ? SmartTypeConfig.default.resolvedParsingIntros() : cachedIntros)
        let coords = (e, a, s, i)
        characters.removeAll { ($0.e, $0.a, $0.s, $0.i) == coords }
        headings.removeAll { ($0.e, $0.a, $0.s, $0.i) == coords }
        if element.type == .character {
            let name = ElementType.character.normalize(String(element.text.prefix { $0 != "(" })).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                let idx = characters.firstIndex { ($0.e, $0.a, $0.s, $0.i) > coords } ?? characters.endIndex
                characters.insert(Entry(e: e, a: a, s: s, i: i, value: name), at: idx)
            }
        } else if element.type == .sceneHeading,
                  let location = Self.extractLocation(from: element.text, intros: effectiveIntros) {
            let idx = headings.firstIndex { ($0.e, $0.a, $0.s, $0.i) > coords } ?? headings.endIndex
            headings.insert(Entry(e: e, a: a, s: s, i: i, value: location), at: idx)
        }
    }
}

enum SmartTypeEngine {
    static func documentBaseItems(in doc: StudioDocument, category: SmartTypeCategory, cache: SmartTypeCache? = nil) -> [String] {
        guard category.isDocumentBacked else {
            return SmartTypeConfig.defaultItems(for: category)
        }
        let index = cache ?? SmartTypeCache()
        index.ensureBuilt(doc)
        switch category {
        case .characters:
            var counts: [String: Int] = [:]
            for entry in index.characters {
                counts[entry.value, default: 0] += 1
            }
            return counts.keys.sorted { (-(counts[$0] ?? 0), $0) < (-(counts[$1] ?? 0), $1) }
        case .locations:
            var headings = SceneHeadingIndex()
            headings.project = index.headings.map(\.value)
            return headings.locations
        default:
            return SmartTypeConfig.defaultItems(for: category)
        }
    }

    static func matchingActionIntroTrigger(for text: String, config: SmartTypeConfig) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let key = Normalization.key(trimmed)
        return config.resolvedActionIntroTriggers().first { Normalization.key($0) == key }
    }

    static func matchingActionIntroWithTrailingSpace(for text: String, config: SmartTypeConfig) -> String? {
        guard text.hasSuffix(" ") else { return nil }
        let withoutTrailing = String(text.dropLast())
        guard !withoutTrailing.hasSuffix(" ") else { return nil }
        return matchingActionIntroTrigger(for: withoutTrailing, config: config)
    }

    private static func resolvedLocations(
        in doc: StudioDocument,
        row: ParagraphLocation,
        cache: SmartTypeCache?,
        config: SmartTypeConfig
    ) -> [String] {
        let index = cache ?? SmartTypeCache()
        index.ensureBuilt(doc)
        let current = (row.episode, row.act, row.scene, row.index)
        let excluded = config.excludedKeys(for: .locations)
        var headings = SceneHeadingIndex()
        for entry in index.headings where (entry.e, entry.a, entry.s, entry.i) != current {
            guard !excluded.contains(Normalization.key(entry.value)) else { continue }
            headings.project.append(entry.value)
            if entry.e == row.episode { headings.local.append(entry.value) }
        }
        return config.mergedItems(for: .locations, base: headings.locations)
    }

    static func suggest(_ doc: StudioDocument, row: ParagraphLocation, prefix: String, cache: SmartTypeCache? = nil) -> Completion? {
        guard !doc.layoutMode.isLiterary else { return nil }
        let config = doc.smartTypeConfig
        let kind = doc[row].type

        // Action -> Scene Heading auto-detection in screenplay-family templates only.
        if kind == .action {
            guard doc.layoutMode.supportsSceneHeadingAutoDetect else { return nil }
            if let matchedTrigger = matchingActionIntroTrigger(for: prefix, config: config) {
                let locations = resolvedLocations(in: doc, row: row, cache: cache, config: config)
                let choices = [matchedTrigger] + locations.map { "\(matchedTrigger) \($0)" }
                return Completion(
                    choices: choices,
                    range: NSRange(location: row.start, length: prefix.utf16.count),
                    suffix: " ",
                    isExtension: false,
                    targetElementType: .sceneHeading
                )
            }
            let trimmedLeading = String(prefix.drop(while: { $0 == " " || $0 == "\t" }))
            let foldedLeading = Normalization.key(trimmedLeading)
            let parsingIntros = config.resolvedParsingIntros()
            if let matchedTrigger = parsingIntros.first(where: { foldedLeading.hasPrefix(Normalization.key($0 + " ")) }) {
                let locQuery = String(trimmedLeading.dropFirst(matchedTrigger.count + 1))
                let locations = resolvedLocations(in: doc, row: row, cache: cache, config: config)
                    .filter { locQuery.isEmpty || Normalization.key($0).hasPrefix(Normalization.key(locQuery)) }
                let choices = locations.map { "\(matchedTrigger) \($0)" }
                if !choices.isEmpty {
                    return Completion(
                        choices: choices,
                        range: NSRange(location: row.start, length: prefix.utf16.count),
                        suffix: "",
                        isExtension: false,
                        targetElementType: .sceneHeading
                    )
                }
            }
            return nil
        }

        guard [.sceneHeading, .character, .transition].contains(kind) else { return nil }
        let parsingIntros = config.resolvedParsingIntros()
        let foldedPrefix = Normalization.key(prefix)
        let matchedHeadingIntro = kind == .sceneHeading
            ? parsingIntros.first(where: { foldedPrefix.hasPrefix(Normalization.key($0 + " ")) })
            : nil

        var query = prefix
        var choices: [String]
        var suffix = ""
        var ext = false
        if kind == .transition {
            choices = config.mergedItems(for: .transitions)
        } else if kind == .character, let open = prefix.lastIndex(of: "(") {
            query = String(prefix[open...])
            choices = config.mergedItems(for: .extensions)
            ext = true
        } else if kind == .sceneHeading, let dash = prefix.range(of: " - ", options: .backwards) {
            query = String(prefix[dash.upperBound...])
            choices = config.mergedItems(for: .timesOfDay)
        } else if kind == .sceneHeading && matchedHeadingIntro == nil {
            choices = config.mergedItems(for: .sceneIntros)
            suffix = " "
        } else if kind == .character {
            let index = cache ?? SmartTypeCache()
            index.ensureBuilt(doc)
            let current = (row.episode, row.act, row.scene, row.index)
            let excluded = config.excludedKeys(for: .characters)
            var characters = CharacterIndex()
            var castKeys = Set<String>()
            for entry in index.characters where (entry.e, entry.a, entry.s, entry.i) != current {
                let key = Normalization.key(entry.value)
                guard !excluded.contains(key) else { continue }
                characters.cast[entry.value, default: 0] += 1
                castKeys.insert(key)
                if entry.e == row.episode {
                    characters.episode.append(entry.value)
                    if entry.a == row.act && entry.s == row.scene && entry.i < row.index {
                        characters.scene.append(entry.value)
                    }
                }
            }
            for custom in config.characters.added {
                let key = Normalization.key(custom)
                guard !key.isEmpty, !excluded.contains(key), castKeys.insert(key).inserted else { continue }
                characters.cast[custom] = 1
            }
            choices = SuggestionRanker.speakers(characters, prefix: query)
        } else {
            if let intro = matchedHeadingIntro {
                query = String(prefix.dropFirst(intro.count + 1))
            } else {
                query = String(prefix.drop(while: { $0 != " " }).dropFirst())
            }
            choices = resolvedLocations(in: doc, row: row, cache: cache, config: config)
        }

        if kind != .character || ext {
            choices = choices.filter { query.isEmpty || Normalization.key($0).hasPrefix(Normalization.key(query)) }
        }
        choices.removeAll { $0 == query && suffix.isEmpty }
        guard !choices.isEmpty else { return nil }
        return Completion(
            choices: choices,
            range: NSRange(location: row.start + prefix.utf16.count - query.utf16.count, length: query.utf16.count),
            suffix: suffix,
            isExtension: ext
        )
    }
}
